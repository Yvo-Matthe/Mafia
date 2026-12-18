extends Node2D
## Root of a match: builds the city, tracks money and victory, and turns
## player input into orders.
##
## The city is a grid of blocks grouped into named districts. Every block is
## lined with businesses that crews extort for protection money and that a
## family can then take over outright; whoever holds most of a district's
## businesses runs it.
##
## Up to four families take part, each run by a player or the computer, and
## families on the same team are allies. Online, the host runs the whole
## simulation (computer families included); joined players' games only draw
## the snapshots the host streams to them and send their orders back.
##
## The police keep order on top of that: gangsters who kill too much are
## wanted, hunted and arrested, unless the precinct's chief is on the take.
##
## Nobody sees the whole board. Every headquarters stands somewhere random and
## stays hidden until one of a family's crew walks close to it, and rival
## gangsters blend in with the crowd of civilians until one of ours is close
## enough (by its `spot` range) to make them out.

const DRAG_THRESHOLD := 6.0
const CAMERA_SPEED := 900.0
const EDGE_MARGIN := 10.0
const ZOOM_MIN := 0.16
const ZOOM_MAX := 1.6
const AUTOPLAY_TIME_LIMIT := 3600.0
const SNAPSHOT_INTERVAL := 1.0 / 20.0
const STATE_EVERY := 4  # city state goes with every 4th unit snapshot

var world: Node2D
var camera: Camera2D
var hud: CanvasLayer
var overlay: Node2D
var districts: Array = []
var businesses: Array = []
## The business shown in the info panel (clicked by the local player).
var selected_business = null
## The precinct whose station the local player clicked, or -1.
var selected_precinct := -1
## The local player clicked the prison.
var prison_selected := false
var _night: CanvasModulate
## In-game minutes per real second (see GameData.CLOCK_SPEEDS).
var clock_speed := 1.0
var _last_hour := -1
signal hour_passed(hour: int, day: int)
## This week's events for the newspaper (host side). Per family unless noted.
var week := {}
var police: Police
## Arrested gangsters: {family, type, time} with time left in jail.
var jail: Array = []
## Per family: how many of its gangsters sit in jail (streamed to clients).
var jail_counts := [0, 0, 0, 0]
var arrests := 0
var bribes := 0
var _snapshots_sent := 0
var _wanted_test := "--wanted-test" in OS.get_cmdline_user_args()
## Per family; null for an empty seat.
var hqs: Array = []
var money: Array = []
## Per family: its team, or -1 for an empty seat.
var teams: Array = []
var eliminated: Array = []
var selected: Array = []
var hq_selected := false
var game_over := false
var winning_team := -1
var match_time := 0.0
var autoplay := false
var attack_move_armed := false

## The family this screen controls.
var local_family := 0
## True everywhere except on a joined client, which only mirrors the host.
var is_authority := true
var online := false

var drag_active := false
var drag_start := Vector2.ZERO
var markers: Array = []  # {pos, age, attack}

var _units_by_id := {}
var _next_unit_id := 1
var _income_timer := 0.0
var _left_down := false
var _pan_drag := false
var _peers_ready := false
var _snapshot_timer := 0.0
var _bot_timer := 0.0
var _orders_received := 0
var _ai_families := {}
var _city_ready := false
## Per family: bit h is set once the family knows where family h's HQ is.
## Shared by allies. Plain ints so a saved game can store them as they are.
var known_hqs := [0, 0, 0, 0]
var civilians: Node2D
var _sight_timer := 0.0
const SIGHT_INTERVAL := 0.2
## Spatial index: grid cell -> businesses whose extortion zone touches it.
var _business_grid := {}
const GRID_CELL := 200.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	autoplay = Net.autoplay
	if not Net.is_online():
		Net.match_seed = randi()  # new HQ spots every single-player match
	clock_speed = GameData.CLOCK_SPEEDS[Net.clock_speed]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			Net.match_seed = int(arg.substr(7))
		elif arg.begins_with("--clock-speed="):
			clock_speed = float(arg.substr(14))  # any speed, for testing
	_reset_week()
	online = Net.is_online()
	is_authority = Net.mode != Net.Mode.CLIENT
	local_family = Net.local_family
	for i in GameData.MAX_FAMILIES:
		var slot: Dictionary = Net.slots[i]
		var active: bool = slot["kind"] == "human" or slot["kind"] == "ai"
		teams.append(slot["team"] if active else -1)
		hqs.append(null)
		money.append(GameData.START_MONEY)
		eliminated.append(not active)

	world = Node2D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	_build_city()
	police = Police.new()
	police.setup(self)
	world.add_child(police)
	_spawn_families()
	civilians = preload("res://scripts/civilians.gd").new()
	civilians.setup(self)
	world.add_child(civilians)
	_update_sight()
	_night = CanvasModulate.new()
	add_child(_night)
	_city_ready = true

	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()
	var toward_center: Vector2 = (GameData.WORLD_SIZE / 2.0 - hqs[local_family].position).normalized()
	center_camera(hqs[local_family].position + toward_center * 280.0)

	overlay = preload("res://scripts/overlay.gd").new()
	overlay.main = self
	overlay.z_index = 100
	add_child(overlay)

	hud = preload("res://scripts/hud.gd").new()
	hud.main = self
	add_child(hud)

	if is_authority:
		for f in GameData.MAX_FAMILIES:
			if Net.slots[f]["kind"] == "ai" or (autoplay and f == local_family):
				_add_ai(f)
	if autoplay:
		print("AUTOPLAY: match started (%s) as %s, families %s" % [
			["single player", "host", "client"][Net.mode], GameData.FAMILY_SHORT[local_family], str(teams)])

	if online:
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		multiplayer.server_disconnected.connect(_on_server_disconnected)
		if is_authority:
			hud.notify("Waiting for the other players to load...")
		Net.announce_loaded()


func _add_ai(family: int) -> void:
	if _ai_families.has(family):
		return
	_ai_families[family] = true
	var ai := RivalAI.new()
	ai.setup(self, family)
	world.add_child(ai)


func active_families() -> Array:
	return range(GameData.MAX_FAMILIES).filter(func(f): return teams[f] >= 0)


func is_enemy(a: int, b: int) -> bool:
	if a == GameData.POLICE or b == GameData.POLICE:
		return a != b and a >= 0 and b >= 0
	return a != b and a >= 0 and b >= 0 and teams[a] != teams[b]


func _build_city() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1931  # same city on every player's machine
	var span := GameData.DISTRICT_SPAN
	for dr in GameData.DISTRICT_ROWS:
		for dc in GameData.DISTRICT_COLS:
			var i := dr * GameData.DISTRICT_COLS + dc
			var rects: Array[Rect2] = []
			for r in span:
				for c in span:
					rects.append(block_rect(dc * span + c, dr * span + r))
			var d := District.new()
			d.setup(i, rects, GameData.DISTRICTS[i])
			d.controller_changed.connect(_on_district_controller_changed)
			world.add_child(d)
			districts.append(d)
			for b in d.generate(rng, businesses.size(), GameData.MIXES[GameData.DISTRICTS[i]["mix"]]):
				b.main = self
				b.owner_changed.connect(_on_business_owner_changed)
				world.add_child(b)
				businesses.append(b)
				_index_business(b)


func block_rect(col: int, row: int) -> Rect2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	return Rect2(Vector2(GameData.STREET, GameData.STREET) + Vector2(col, row) * step, GameData.BLOCK)


func _index_business(b) -> void:
	var zone: Rect2 = b.rect.grow(GameData.EXTORT_ZONE)
	for gy in range(int(zone.position.y / GRID_CELL), int(zone.end.y / GRID_CELL) + 1):
		for gx in range(int(zone.position.x / GRID_CELL), int(zone.end.x / GRID_CELL) + 1):
			var key := Vector2i(gx, gy)
			if not _business_grid.has(key):
				_business_grid[key] = []
			_business_grid[key].append(b)


## The business a gangster at `p` is leaning on: the closest one in reach.
func business_at(p: Vector2, reach := GameData.EXTORT_ZONE):
	var best = null
	var best_d := reach
	for b in _business_grid.get(Vector2i(int(p.x / GRID_CELL), int(p.y / GRID_CELL)), []):
		var dist: float = b.distance_to(p)
		if dist <= best_d:
			best_d = dist
			best = b
	return best


func _spawn_families() -> void:
	var homes := pick_home_districts(Net.match_seed, active_families().size())
	var k := 0
	for f in active_families():
		var home: District = districts[homes[k]]
		k += 1
		var hq := HQ.new()
		hq.setup(self, f, home.center())
		world.add_child(hq)
		hqs[f] = hq
		for g in active_families():
			if teams[g] == teams[f]:
				known_hqs[g] |= 1 << f  # you always know where your allies live
		if not is_authority:
			continue  # the host's snapshots bring the starting crews
		for i in 3:
			var u = spawn_unit(f, "thug", hq.rally_point + Vector2(i * 26 - 26, 0))
			u.command_stop()


## A random district for each headquarters, far enough apart that nobody
## starts on a rival's doorstep. Every player's game gets the same seed from
## the host, so they all agree.
static func pick_home_districts(seed_value: int, count: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var cells := []
	for i in GameData.DISTRICT_COLS * GameData.DISTRICT_ROWS:
		cells.append(i)
	for apart in range(GameData.HQ_MIN_DISTRICTS_APART, -1, -1):
		for attempt in 200:
			var picked := []
			for i in range(cells.size() - 1, 0, -1):  # shuffle with our own rng
				var j := rng.randi() % (i + 1)
				var tmp = cells[i]
				cells[i] = cells[j]
				cells[j] = tmp
			for c in cells:
				var ok := true
				for p in picked:
					var dx := absi(c % GameData.DISTRICT_COLS - p % GameData.DISTRICT_COLS)
					var dy := absi(c / GameData.DISTRICT_COLS - p / GameData.DISTRICT_COLS)
					if maxi(dx, dy) < apart:
						ok = false
						break
				if ok:
					picked.append(c)
					if picked.size() == count:
						return picked
	return cells.slice(0, count)


# --- Who sees what ----------------------------------------------------------

## Whether `viewer` (a family) can tell unit `u` is a gangster: its own and
## its allies' crews always, the police always, rivals only once spotted.
func can_see(viewer: int, u) -> bool:
	if viewer == GameData.POLICE or u.family == GameData.POLICE or u.family == viewer:
		return true
	if viewer < 0 or teams[viewer] < 0:
		return true
	return teams[u.family] == teams[viewer] or (u.spotted >> teams[viewer]) & 1 == 1


## Whether family `viewer` knows where family `f`'s headquarters stands.
func knows_hq(viewer: int, f: int) -> bool:
	return viewer < 0 or viewer == GameData.POLICE or (known_hqs[viewer] >> f) & 1 == 1


## Works out which teams can make out which gangsters, and who has found
## whose headquarters. Runs on every machine: the host needs it for fights
## and the AI, a joined player to draw their own view.
func _update_sight() -> void:
	var units := get_units()
	var spotters := []  # [team, position, range, family]
	var sight := sight_factor()
	for u in units:
		spotters.append([teams[u.family], u.position, u.stats["spot"] * sight, u.family])
	for h in hqs:
		if h != null and h.hp > 0.0:
			spotters.append([teams[h.family], h.position, GameData.HQ_SPOT, h.family])
	for u in units:
		var mask := 0
		var my_team: int = teams[u.family]
		for s in spotters:
			var t: int = s[0]
			if t == my_team or (mask >> t) & 1 == 1:
				continue
			var reach: float = maxf(s[2], GameData.EXPOSED_SIGHT if u.exposed > 0.0 else 0.0)
			if u.position.distance_squared_to(s[1]) <= reach * reach:
				mask |= 1 << t
		u.spotted = mask
	for h in hqs:
		if h == null or h.hp <= 0.0:
			continue
		for u in units:
			if (known_hqs[u.family] >> h.family) & 1 == 0 and u.position.distance_to(h.position) <= GameData.HQ_REVEAL * sight:
				discover_hq(u.family, h.family)
	_update_business_view(units, sight)


## What this screen's family sees of the rackets: businesses near our crew
## (or our allies') show their real owner and meter; the rest stay as last seen.
var _in_view: Array = []
func _update_business_view(units: Array, sight: float) -> void:
	var now := {}
	for u in units:
		if teams[u.family] != teams[local_family]:
			continue
		var reach: float = maxf(u.stats["spot"] * sight, 120.0)
		var lo: Vector2 = u.position - Vector2(reach, reach)
		var hi: Vector2 = u.position + Vector2(reach, reach)
		for gy in range(int(lo.y / GRID_CELL), int(hi.y / GRID_CELL) + 1):
			for gx in range(int(lo.x / GRID_CELL), int(hi.x / GRID_CELL) + 1):
				for b in _business_grid.get(Vector2i(gx, gy), []):
					if not now.has(b) and b.distance_to(u.position) <= reach:
						now[b] = true
	var touched := {}
	for b in _in_view:
		if not now.has(b) and b.observe(false):
			touched[b.district] = true
	for b in now:
		if b.observe(true):
			touched[b.district] = true
	_in_view = now.keys()
	for d in touched:
		districts[d].recompute_view()


# --- The newspaper -------------------------------------------------------------

func _reset_week() -> void:
	week = {
		"rackets": [0, 0, 0, 0], "lost": [0, 0, 0, 0], "dead": [0, 0, 0, 0],
		"arrests": [0, 0, 0, 0], "cops_dead": 0, "bribes": 0, "chiefs": [], "burned": [],
		"districts": active_families().map(func(f): return districts_owned(f)) if _city_ready else [],
	}


## Host side: every Sunday at midnight the paper sums up the week, for
## every player alike. It prints what the street knows, fog or no fog.
func _publish_newspaper(number: int) -> void:
	var w := week
	var fams := active_families().filter(func(f): return not eliminated[f] or w["burned"].has(f))
	var leader := -1
	for f in fams:
		if not eliminated[f] and (leader < 0 or districts_owned(f) > districts_owned(leader)):
			leader = f
	var headline := "QUIET WEEK ON THE STREETS"
	if not w["burned"].is_empty():
		headline = "%s FAMILY FINISHED: HEADQUARTERS BURNED" % GameData.FAMILY_SHORT[w["burned"][0]].to_upper()
	elif not w["chiefs"].is_empty():
		headline = "POLICE CHIEF GUNNED DOWN IN THE STREET"
	elif leader >= 0 and districts_owned(leader) > 0:
		headline = "%sS TIGHTEN THEIR GRIP ON THE CITY" % GameData.FAMILY_SHORT[leader].to_upper()
	var stories := []
	if leader >= 0 and districts_owned(leader) > 0:
		stories.append("The %s family now runs %d of the city's %d districts." % [GameData.FAMILY_SHORT[leader], districts_owned(leader), districts.size()])
	for k in fams.size():
		var f: int = fams[k]
		var gained: int = w["rackets"][f]
		var lost: int = w["lost"][f]
		var was: int = w["districts"][k] if k < w["districts"].size() else 0
		var now := districts_owned(f)
		if gained + lost == 0 and was == now:
			continue
		var line := "Shopkeepers say %s men took %d businesses under their protection this week" % [GameData.FAMILY_SHORT[f], gained]
		line += ", and %d slipped out of their hands." % lost if lost > 0 else "."
		if now != was:
			line += " They %s %d district%s." % ["gained" if now > was else "lost", absi(now - was), "" if absi(now - was) == 1 else "s"]
		stories.append(line)
	var dead: int = w["dead"].reduce(func(a, b): return a + b, 0)
	var held: int = w["arrests"].reduce(func(a, b): return a + b, 0)
	if dead + held > 0:
		stories.append("%s in street fighting; the police made %s." % [
			"One gangster died" if dead == 1 else "%d gangsters died" % dead,
			"one arrest" if held == 1 else "%d arrests" % held])
	if w["cops_dead"] > 0:
		stories.append(("One officer was" if w["cops_dead"] == 1 else "%d officers were" % w["cops_dead"]) + " killed in the line of duty.")
	for c in w["chiefs"]:
		stories.append("%s was shot dead. The commissioner promises a new chief soon." % c)
	if w["bribes"] > 0:
		stories.append("Rumours of envelopes changing hands at %d police station%s." % [w["bribes"], "" if w["bribes"] == 1 else "s"])
	if stories.is_empty():
		stories.append("Nothing much happened. The city held its breath.")
	var paper := {"week": number, "headline": headline, "stories": stories}
	_reset_week()
	if online:
		_net_newspaper.rpc(paper)
	_show_newspaper(paper)


@rpc("authority", "call_remote", "reliable")
func _net_newspaper(paper: Dictionary) -> void:
	_show_newspaper(paper)


func _show_newspaper(paper: Dictionary) -> void:
	if autoplay:
		print("AUTOPLAY NEWSPAPER week %d: %s | %s" % [paper["week"], paper["headline"], " | ".join(paper["stories"])])
		return
	hud.show_newspaper(paper)


# --- Time of day -------------------------------------------------------------

## Real seconds per hour on the city clock.
func seconds_per_hour() -> float:
	return 60.0 / clock_speed


## Hours on the city clock since Monday 0:00 of the first week.
func total_hours() -> float:
	return GameData.START_HOUR + match_time / seconds_per_hour()


## The hour on the city clock, 0..24.
func clock_hours() -> float:
	return fmod(total_hours(), 24.0)


## 1 on the first day.
func day_number() -> int:
	return int(total_hours() / 24.0) + 1


## Raised once every hour on the city clock, everywhere (the host and every
## joined player). `hour` is 0..23; `day` counts from 1.
func _tick_clock() -> void:
	var h := int(total_hours())
	if _last_hour < 0:
		_last_hour = h
	while _last_hour < h:
		_last_hour += 1
		hour_passed.emit(_last_hour % 24, _last_hour / 24 + 1)
		if is_authority and _last_hour % (24 * 7) == 0:
			_publish_newspaper(_last_hour / (24 * 7))


## 0 in broad daylight, 1 in the dead of night, fading at dusk and dawn.
func darkness() -> float:
	var h := clock_hours()
	if h >= 7.0 and h < 18.0:
		return 0.0
	if h >= 6.0 and h < 7.0:
		return 7.0 - h  # dawn
	if h >= 18.0 and h < 19.0:
		return h - 18.0  # dusk
	return 1.0


func sight_factor() -> float:
	return lerpf(1.0, GameData.NIGHT_SIGHT, darkness())


## Family `f` (and its allies) learn where `target`'s headquarters is.
func discover_hq(f: int, target: int) -> void:
	for g in active_families():
		if teams[g] == teams[f] and (known_hqs[g] >> target) & 1 == 0:
			known_hqs[g] |= 1 << target
			if autoplay:
				if is_authority:
					print("AUTOPLAY: %s found the %s headquarters at %.0fs" % [GameData.FAMILY_SHORT[g], GameData.FAMILY_SHORT[target], match_time])
			elif g == local_family and _city_ready:
				hud.notify("We found the %s headquarters!" % GameData.FAMILY_SHORT[target])
			if g == local_family and hqs[target] != null:
				hqs[target].queue_redraw()


# --- Queries used by units, HQs and the AI -------------------------------

func get_units(family := -1) -> Array:
	var out := []
	for n in get_tree().get_nodes_in_group("units"):
		if n.hp > 0.0 and (family < 0 or n.family == family):
			out.append(n)
	return out


func find_enemy_unit_near(pos: Vector2, family: int, radius: float):
	var best = null
	var best_d := radius
	for u in get_tree().get_nodes_in_group("units"):
		if u.hp <= 0.0 or not is_enemy(family, u.family) or not can_see(family, u):
			continue
		var dist: float = pos.distance_to(u.position) - u.radius
		if dist < best_d:
			best_d = dist
			best = u
	return best


func find_enemy_near(pos: Vector2, family: int, radius: float):
	var best = find_enemy_unit_near(pos, family, radius)
	if best != null:
		return best
	var best_d := radius
	for h in hqs:
		if h != null and h.hp > 0.0 and is_enemy(family, h.family) and knows_hq(family, h.family):
			var dist: float = pos.distance_to(h.position) - h.radius
			if dist < best_d:
				best_d = dist
				best = h
	return best


## Push-apart vector so crowds don't stack on one pixel.
func separation(unit) -> Vector2:
	var push := Vector2.ZERO
	for other in get_tree().get_nodes_in_group("units") + get_tree().get_nodes_in_group("cops"):
		if other == unit:
			continue
		var offset: Vector2 = unit.position - other.position
		var min_dist: float = unit.radius + other.radius + 2.0
		var dist := offset.length()
		if dist < min_dist:
			if dist < 0.01:
				offset = Vector2.RIGHT.rotated(randf() * TAU)
				dist = 0.01
			push += offset / dist * (min_dist - dist) * 8.0
	return push


func income_of(family: int) -> int:
	var parts := income_breakdown(family)
	return parts["hq"] + parts["protection"] + parts["owned"] + parts["bonus"]


## Where a family's money comes from each interval.
func income_breakdown(family: int) -> Dictionary:
	var out := {"hq": 0, "protection": 0, "owned": 0, "bonus": 0}
	if hqs[family] != null and hqs[family].hp > 0.0:
		out["hq"] = GameData.HQ_INCOME
	for b in businesses:
		if b.owner_family == family:
			out["owned" if b.status == Business.Status.OWNED else "protection"] += b.income()
	for d in districts:
		if d.controller == family:
			out["bonus"] += d.bonus
	return out


## Districts the family runs.
func districts_owned(family: int) -> int:
	return districts.filter(func(d): return d.controller == family).size()


func businesses_held(family: int, only_owned := false) -> int:
	return businesses.filter(func(b):
		return b.owner_family == family and (not only_owned or b.status == Business.Status.OWNED)).size()


func team_name(team: int) -> String:
	var names := []
	for f in active_families():
		if teams[f] == team:
			names.append(GameData.FAMILY_SHORT[f])
	if names.size() == 1:
		return GameData.FAMILY_NAMES[active_families().filter(func(f): return teams[f] == team)[0]]
	return "The " + " and ".join(names) + " families"


func spawn_unit(family: int, type_id: String, pos: Vector2, id := -1):
	if id < 0:
		id = _next_unit_id
		_next_unit_id = _next_unit_id % 65535 + 1  # ids travel as 16 bits
	var u: Unit = Cop.new() if family == GameData.POLICE else Unit.new()
	u.setup(self, family, type_id, pos)
	u.net_id = id
	_units_by_id[id] = u
	world.add_child(u)
	return u


func issue_move(units: Array, target: Vector2, attacking: bool) -> void:
	var spots := _formation(target, units.size())
	for i in units.size():
		if attacking:
			units[i].command_attack_move(spots[i])
		else:
			units[i].command_move(spots[i])


func issue_attack_move(units: Array, target: Vector2) -> void:
	issue_move(units, target, true)


func _formation(center: Vector2, n: int) -> Array:
	var cols := int(ceil(sqrt(n)))
	var rows := int(ceil(float(n) / cols))
	var spacing := 30.0
	var out := []
	for i in n:
		var cell := Vector2(i % cols, i / cols)
		out.append(center + (cell - Vector2(cols - 1, rows - 1) / 2.0) * spacing)
	return out


func on_unit_died(u) -> void:
	if is_authority and not week.is_empty():
		if u.family == GameData.POLICE:
			week["cops_dead"] += 1
		elif u.family >= 0 and not eliminated[u.family]:
			week["dead"][u.family] += 1
	selected.erase(u)
	_units_by_id.erase(u.net_id)


## Gangsters of this family sitting in jail; they still count toward the cap.
func jailed(family: int) -> int:
	return jail_counts[family]


## Host side: a cop brought this gangster down. It does its time, then
## walks out of its family's headquarters again.
func arrest(u) -> void:
	if u.hp <= 0.0:
		return
	arrests += 1
	week["arrests"][u.family] += 1
	jail.append({"family": u.family, "type": u.type_id, "time": GameData.JAIL_TIME})
	jail_counts[u.family] += 1
	if autoplay:
		print("AUTOPLAY: police arrested a %s %s at %.0fs (heat %.1f)" % [GameData.FAMILY_SHORT[u.family], u.stats["name"], match_time, u.heat])
	elif u.family == local_family:
		hud.notify("The cops arrested our %s. Out in %d seconds." % [u.stats["name"], GameData.JAIL_TIME])
	u.net_remove()


func _update_jail(delta: float) -> void:
	for j in jail:
		j["time"] -= delta
		if j["time"] <= 0.0:
			var f: int = j["family"]
			jail_counts[f] -= 1
			var hq = hqs[f]
			if hq != null and hq.hp > 0.0 and not eliminated[f]:
				# Out through the prison gate, then the long walk home.
				var gate: Vector2 = police.prison_pos() + Vector2(randf_range(-20, 20), Police.PRISON_SIZE.y / 2.0 + 16.0)
				var u = spawn_unit(f, j["type"], gate)
				u.command_move(hq.rally_point)
				if f == local_family and not autoplay:
					hud.notify("Our %s is out of prison and heading home" % u.stats["name"])
	jail = jail.filter(func(j): return j["time"] > 0.0)


## Host side: pay to get all of the family's jailed crew out now. One of
## its gangsters has to be waiting at the prison gate.
func _do_bail(family: int) -> String:
	var err := bail_error(family)
	if err == "":
		var n := jailed(family)
		money[family] -= n * GameData.BAIL_COST
		for j in jail:
			if j["family"] == family:
				j["time"] = 0.0
		_update_jail(0.0)
	return err


func bail_error(family: int) -> String:
	var n := jailed(family)
	if n == 0:
		return "None of our crew is inside"
	if money[family] < n * GameData.BAIL_COST:
		return "Bail for %d costs $%d" % [n, n * GameData.BAIL_COST]
	var gate: Vector2 = police.prison_pos()
	if get_units(family).filter(func(u): return u.position.distance_to(gate) <= GameData.PRISON_REACH).is_empty():
		return "Send one of our crew to the prison gate to pay the bail"
	return ""


func request_bail() -> void:
	if is_authority:
		_do_bail(local_family)
	else:
		_net_bail.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _net_bail() -> void:
	var f := _sender_family()
	if f >= 0:
		_do_bail(f)


func bail_selected() -> void:
	var err := bail_error(local_family)
	if err != "":
		hud.notify(err)
		return
	request_bail()
	hud.notify("We paid the bail. Our crew walks out of prison.")


func on_chief_killed(i: int, killer: int) -> void:
	var p: Dictionary = police.precincts[i]
	week["chiefs"].append("%s of the %s" % [p["chief"], p["name"]])
	if autoplay:
		print("AUTOPLAY: %s shot %s at %.0fs" % [GameData.FAMILY_SHORT[killer] if killer >= 0 else "someone", p["chief"], match_time])
		return
	if online and is_authority:
		_net_chief_killed.rpc(i, killer)
	_announce_chief_killed(i, killer)


@rpc("authority", "call_remote", "reliable")
func _net_chief_killed(i: int, killer: int) -> void:
	_announce_chief_killed(i, killer)


func _announce_chief_killed(i: int, killer: int) -> void:
	if not _city_ready or autoplay:
		return
	var p: Dictionary = police.precincts[i]
	if killer == local_family:
		hud.notify("We shot %s. Every cop in the city wants the shooter." % p["chief"])
	else:
		hud.notify("Somebody shot %s of the %s" % [p["chief"], p["name"]])


func on_new_chief(i: int) -> void:
	if not autoplay and _city_ready:
		var p: Dictionary = police.precincts[i]
		hud.notify("%s takes over the %s" % [p["chief"], p["name"]])


func on_unit_heat_changed(u) -> void:
	if autoplay:
		if is_authority and u.is_wanted():
			print("AUTOPLAY: %s %s is %s at %.0fs" % [GameData.FAMILY_SHORT[u.family], u.stats["name"], "hunted" if u.is_hunted() else "wanted", match_time])
		return
	if u.family != local_family or not _city_ready:
		return
	if u.is_hunted():
		hud.notify("Too many bodies: the cops are hunting our %s down!" % u.stats["name"])
	elif u.is_wanted():
		hud.notify("Our %s is wanted. The cops are searching where it was seen." % u.stats["name"])


func on_payroll_changed(i: int, previous: int) -> void:
	var p: Dictionary = police.precincts[i]
	var now: int = p["payroll"]
	if autoplay:
		if is_authority and now >= 0:
			print("AUTOPLAY: %s bribed %s at %.0fs" % [GameData.FAMILY_SHORT[now], p["name"], match_time])
		return
	if not _city_ready:
		return
	if now == local_family:
		hud.notify("%s of the %s is on our payroll" % [p["chief"], p["name"]])
	elif previous == local_family:
		if now == GameData.NEUTRAL:
			hud.notify("%s of the %s is no longer on our payroll" % [p["chief"], p["name"]])
		else:
			hud.notify("The %ss bought %s away from us" % [GameData.FAMILY_SHORT[now], p["chief"]])


func _on_business_owner_changed(b, previous: int) -> void:
	districts[b.district].recompute()
	if is_authority and _city_ready:
		if b.owner_family >= 0:
			week["rackets"][b.owner_family] += 1
		if previous >= 0:
			week["lost"][previous] += 1
	if previous >= 0 and teams[previous] == teams[local_family]:
		b.seen_owner = b.owner_family  # we know who pushed us out
		b.seen_status = b.status
	if b.in_view or previous >= 0 and teams[previous] == teams[local_family] or b.owner_family >= 0 and teams[b.owner_family] == teams[local_family]:
		b.observe(b.in_view)
		districts[b.district].recompute_view()
	if autoplay or not _city_ready:
		return
	if b.owner_family == local_family:
		hud.notify("%s pays us protection now" % b.business_name)
	elif previous == local_family:
		if b.owner_family == GameData.NEUTRAL:
			hud.notify("We lost our grip on %s" % b.business_name)
		else:
			hud.notify("The %ss muscled us out of %s" % [GameData.FAMILY_SHORT[b.owner_family], b.business_name])


func _on_district_controller_changed(d, previous: int) -> void:
	if autoplay or not _city_ready:
		return
	if d.controller == local_family:
		hud.notify("%s is our turf now" % d.district_name)
	elif previous == local_family:
		hud.notify("We no longer run %s" % d.district_name)
	elif d.controller != GameData.NEUTRAL and teams[d.controller] == teams[local_family]:
		hud.notify("Our allies, the %ss, run %s now" % [GameData.FAMILY_SHORT[d.controller], d.district_name])


# --- Simulation ------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if get_tree().paused or game_over:
		return
	for m in markers:
		m["age"] += delta
	markers = markers.filter(func(m): return m["age"] < 0.6)
	_tick_clock()
	_sight_timer -= delta
	if _sight_timer <= 0.0:
		_sight_timer = SIGHT_INTERVAL
		_update_sight()
	if not is_authority:
		if autoplay:
			_client_bot(delta)
		return
	if online and not _peers_ready:
		for s in Net.slots:
			if s["kind"] == "human" and s["peer"] != 1 and not Net.loaded_peers.has(s["peer"]):
				return
		_peers_ready = true
		hud.notify("Everyone is here. Take the city.")

	match_time += delta
	_income_timer += delta
	if _income_timer >= GameData.INCOME_INTERVAL:
		_income_timer -= GameData.INCOME_INTERVAL
		for f in active_families():
			money[f] += income_of(f)

	_update_extortion(delta)
	_update_jail(delta)
	if autoplay and _wanted_test and match_time >= 120.0:
		# Test switch: put every gangster on the run once to exercise the police.
		_wanted_test = false
		for u in get_units():
			u.add_heat(GameData.HUNT_HEAT)

	_check_victory()
	if online and not game_over:
		_snapshot_timer -= delta
		if _snapshot_timer <= 0.0:
			_snapshot_timer = SNAPSHOT_INTERVAL
			_send_snapshot()
	if autoplay and not game_over and match_time > AUTOPLAY_TIME_LIMIT:
		print("AUTOPLAY RESULT: draw after %.0fs" % match_time)
		get_tree().quit(0)


## Every gangster leans on the closest business in reach.
func _update_extortion(delta: float) -> void:
	var counts := {}
	for u in get_units():
		var b = business_at(u.position)
		if b != null:
			if not counts.has(b):
				counts[b] = [0, 0, 0, 0]
			counts[b][u.family] += 1
	var nobody := [0, 0, 0, 0]
	for b in businesses:
		b.update_extortion(delta, counts.get(b, nobody), teams)


func _check_victory() -> void:
	if game_over:
		return
	for f in active_families():
		if not eliminated[f] and hqs[f].hp <= 0.0:
			_eliminate(f)
	var alive := {}
	for f in active_families():
		if not eliminated[f]:
			alive[teams[f]] = true
	if alive.size() <= 1:
		var team: int = alive.keys()[0] if alive.size() == 1 else -1
		_end_match(team, "Every rival headquarters has been burned to the ground.")
		return
	var owner_teams := {}
	for d in districts:
		owner_teams[teams[d.controller] if d.controller >= 0 else -1] = true
	if owner_teams.size() == 1 and not owner_teams.has(-1):
		var team: int = owner_teams.keys()[0]
		_end_match(team, "%s %s every district in the city." % [team_name(team), "control" if team_name(team).ends_with("families") else "controls"])


## A family whose HQ falls is out: its crew scatters and its blocks go neutral.
func _eliminate(f: int) -> void:
	eliminated[f] = true
	week["burned"].append(f)
	for u in get_units(f):
		u.net_remove()
	for b in businesses:
		if b.owner_family == f or b.control_family == f:
			b.set_owner_family(GameData.NEUTRAL)
	jail = jail.filter(func(j): return j["family"] != f)
	jail_counts[f] = 0
	for i in police.precincts.size():
		if police.precincts[i]["payroll"] == f:
			police.precincts[i]["time_left"] = 0.0
	if online:
		_net_eliminated.rpc(f)
	_announce_elimination(f)


func _announce_elimination(f: int) -> void:
	eliminated[f] = true
	if autoplay:
		print("AUTOPLAY: %s eliminated at %.0fs" % [GameData.FAMILY_SHORT[f], match_time])
		return
	if f == local_family:
		hud.show_eliminated()
	else:
		hud.notify("The %s headquarters has burned. Their family is finished." % GameData.FAMILY_SHORT[f])


@rpc("authority", "call_remote", "reliable")
func _net_eliminated(f: int) -> void:
	_announce_elimination(f)


func _end_match(team: int, reason: String) -> void:
	if online and is_authority and multiplayer.get_peers().size() > 0:
		_send_snapshot(true)
		_net_end_match.rpc(team, reason)
	_show_end(team, reason)


func _show_end(team: int, reason: String) -> void:
	if game_over:
		return
	game_over = true
	winning_team = team
	get_tree().paused = true
	if autoplay:
		var owned := active_families().map(func(f): return "%s %d (%d businesses, %d owned, $%d/interval)" % [
			GameData.FAMILY_SHORT[f], districts_owned(f), businesses_held(f), businesses_held(f, true), income_of(f)])
		print("AUTOPLAY RESULT: winner=%s after %.0fs (%s) districts: %s" % [
			team_name(team) if team >= 0 else "none", match_time, reason, ", ".join(owned)])
		print("AUTOPLAY POLICE: %d arrests, %d bribes, %d cops on the street" % [arrests, bribes, police.cops().size()])
		if online and is_authority:
			print("NET: host applied %d orders from joined players" % _orders_received)
		# Give a reliable end-of-match message time to reach the others.
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
		return
	hud.show_end(team, reason)


## Single player starts a new match; online goes back to the menu.
func restart() -> void:
	get_tree().paused = false
	if online:
		Net.leave()
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
	else:
		get_tree().reload_current_scene()


# --- Networking --------------------------------------------------------------

func _send_snapshot(with_state := false) -> void:
	_receive_units.rpc(_pack_units())
	_snapshots_sent += 1
	if with_state or _snapshots_sent % STATE_EVERY == 0:
		_receive_state.rpc(_make_state())


## Units and cops go as raw bytes, 12 each, so four full families and the
## police (150 or so) stay within a couple of network packets.
func _pack_units() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	for u in get_units() + police.cops():
		buf.put_u16(u.net_id & 0xFFFF)
		buf.put_u8(u.family * 16 + (15 if u.type_id == "cop" else GameData.UNIT_ORDER.find(u.type_id)))
		buf.put_u16(clampi(int(u.position.x), 0, 65535))
		buf.put_u16(clampi(int(u.position.y), 0, 65535))
		buf.put_u8(clampi(int(ceil(u.hp / u.stats["hp"] * 255.0)), 1, 255))
		buf.put_u8(u.shots & 0xFF)
		var shot: Vector2 = (u.shot_to - u.position) / 4.0
		buf.put_8(clampi(int(shot.x), -127, 127))
		buf.put_8(clampi(int(shot.y), -127, 127))
		buf.put_u8(clampi(int(u.heat * 20.0), 0, 255))
	return buf.data_array


func _make_state() -> Array:
	var ds := StreamPeerBuffer.new()
	for b in businesses:
		b.pack(ds)
	var hs := []
	for h in hqs:
		hs.append([] if h == null else [h.hp, Array(h.queue), h.build_progress, h.rally_point, h.shots, h.shot_to])
	return [match_time, money.duplicate(), ds.data_array, hs, jail_counts.duplicate(), police.pack(), known_hqs.duplicate()]


@rpc("authority", "call_remote", "unreliable_ordered", 1)
func _receive_units(data: PackedByteArray) -> void:
	if is_authority:
		return
	var seen := {}
	var buf := StreamPeerBuffer.new()
	buf.data_array = data
	while buf.get_position() < buf.get_size():
		var id := buf.get_u16()
		var kind := buf.get_u8()
		var pos := Vector2(buf.get_u16(), buf.get_u16())
		var hp_frac := buf.get_u8() / 255.0
		var shots := buf.get_u8()
		var shot_to := pos + Vector2(buf.get_8(), buf.get_8()) * 4.0
		var heat := buf.get_u8() / 20.0
		var type_id: String = "cop" if kind % 16 == 15 else GameData.UNIT_ORDER[kind % 16]
		seen[id] = true
		var u = _units_by_id.get(id)
		if u == null or not is_instance_valid(u):
			u = spawn_unit(kind / 16, type_id, pos, id)
		u.apply_net(pos, hp_frac * GameData.stats_of(type_id)["hp"], shots, shot_to, heat)
	for id in _units_by_id.keys():
		if not seen.has(id):
			_units_by_id[id].net_remove()


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _receive_state(s: Array) -> void:
	if is_authority:
		return
	match_time = s[0]
	money = s[1]
	var ds := StreamPeerBuffer.new()
	ds.data_array = s[2]
	for b in businesses:
		b.unpack(ds)
	for f in hqs.size():
		if hqs[f] != null and not s[3][f].is_empty():
			hqs[f].apply_net(s[3][f])
	jail_counts = s[4]
	police.unpack(s[5])
	for f in known_hqs.size():
		for h in GameData.MAX_FAMILIES:
			if (s[6][f] >> h) & 1 == 1 and (known_hqs[f] >> h) & 1 == 0:
				discover_hq(f, h)


@rpc("authority", "call_remote", "reliable")
func _net_end_match(team: int, reason: String) -> void:
	_show_end(team, reason)


## On the host: a player who leaves hands their family to the computer.
func _on_peer_disconnected(id: int) -> void:
	var f := Net.family_of_peer(id)
	if game_over or f < 0:
		return
	Net.slots[f]["kind"] = "ai"
	if autoplay:
		print("NET: %s player left at %.0fs, computer takes over" % [GameData.FAMILY_SHORT[f], match_time])
	if not eliminated[f]:
		_add_ai(f)
		hud.notify("The %s player left. The computer runs their family now." % GameData.FAMILY_SHORT[f])


func _on_server_disconnected() -> void:
	if not game_over:
		_show_end(-1, "Lost the connection to the host.")


func _ids(units: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for u in units:
		out.append(u.net_id)
	return out


func _own_units(family: int, ids: PackedInt32Array) -> Array:
	var out := []
	for id in ids:
		var u = _units_by_id.get(id)
		if u != null and is_instance_valid(u) and u.hp > 0.0 and u.family == family:
			out.append(u)
	return out


## The family a joined player's order is for, or -1 to ignore it.
func _sender_family() -> int:
	if not is_authority:
		return -1
	_orders_received += 1
	var f := Net.family_of_peer(multiplayer.get_remote_sender_id())
	return f if f >= 0 and not eliminated[f] else -1


# --- Orders (applied directly on the host, sent to it from a client) ------

func request_recruit(type_id: String) -> void:
	if is_authority:
		_do_recruit(local_family, type_id)
	else:
		_net_recruit.rpc_id(1, type_id)


func request_move(units: Array, target: Vector2, attacking: bool) -> void:
	if is_authority:
		issue_move(units, target, attacking)
	else:
		_net_move.rpc_id(1, _ids(units), target, attacking)


func request_attack(units: Array, target) -> void:
	if is_authority:
		for u in units:
			u.command_attack(target)
	else:
		var code: int = target.net_id if target is Unit else (-100 - target.precinct if target is Chief else -1 - target.family)
		_net_attack.rpc_id(1, _ids(units), code)


func request_stop(units: Array) -> void:
	if is_authority:
		for u in units:
			u.command_stop()
	else:
		_net_stop.rpc_id(1, _ids(units))


func request_rally(p: Vector2) -> void:
	hqs[local_family].rally_point = p
	if not is_authority:
		_net_rally.rpc_id(1, p)


func request_bribe(i: int) -> void:
	if is_authority:
		_do_bribe(local_family, i)
	else:
		_net_bribe.rpc_id(1, i)


func _do_bribe(family: int, i: int) -> String:
	var err: String = police.bribe_error(i, family, money[family])
	if err == "":
		bribes += 1
		week["bribes"] += 1
		police.bribe(i, family)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_bribe(i: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_bribe(f, i)


func request_takeover(b) -> void:
	if is_authority:
		_do_takeover(local_family, b.index)
	else:
		_net_takeover.rpc_id(1, b.index)


func _do_takeover(family: int, index: int) -> String:
	if index < 0 or index >= businesses.size():
		return "No such business"
	var b = businesses[index]
	var err: String = b.takeover_error(family, money[family])
	if err == "":
		money[family] -= b.takeover_cost()
		b.take_over(family)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_takeover(index: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_takeover(f, index)


func _do_recruit(family: int, type_id: String) -> String:
	var err: String = hqs[family].enqueue_error(type_id)
	if err == "":
		hqs[family].enqueue(type_id)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_recruit(type_id: String) -> void:
	var f := _sender_family()
	if f >= 0 and GameData.UNIT_TYPES.has(type_id):
		_do_recruit(f, type_id)


@rpc("any_peer", "call_remote", "reliable")
func _net_move(ids: PackedInt32Array, target: Vector2, attacking: bool) -> void:
	var f := _sender_family()
	if f >= 0:
		issue_move(_own_units(f, ids), target, attacking)


@rpc("any_peer", "call_remote", "reliable")
func _net_attack(ids: PackedInt32Array, code: int) -> void:
	var f := _sender_family()
	if f < 0:
		return
	var target = null
	if code <= -100 and -100 - code < police.chiefs.size():
		target = police.chiefs[-100 - code]
	elif code < 0 and -1 - code < hqs.size():
		target = hqs[-1 - code]
	elif code >= 0:
		target = _units_by_id.get(code)
	if target == null or not is_instance_valid(target):
		return
	for u in _own_units(f, ids):
		u.command_attack(target)


@rpc("any_peer", "call_remote", "reliable")
func _net_stop(ids: PackedInt32Array) -> void:
	var f := _sender_family()
	if f >= 0:
		for u in _own_units(f, ids):
			u.command_stop()


@rpc("any_peer", "call_remote", "reliable")
func _net_rally(p: Vector2) -> void:
	var f := _sender_family()
	if f >= 0:
		hqs[f].rally_point = p.clamp(Vector2.ZERO, GameData.WORLD_SIZE)


## Test stand-in for a joined player under --autoplay: exercises every order
## type over the network without needing the AI's view of unit state.
func _client_bot(delta: float) -> void:
	_bot_timer -= delta
	if _bot_timer > 0.0 or eliminated[local_family]:
		return
	_bot_timer = 2.0
	request_recruit(GameData.UNIT_ORDER[randi() % GameData.UNIT_ORDER.size()])
	if money[local_family] > 1500 and randf() < 0.1:
		request_bribe(police.precinct_at(hqs[local_family].position))
	for b in businesses:
		if b.takeover_error(local_family, money[local_family]) == "" and money[local_family] > 300:
			request_takeover(b)
			break
	var mine := get_units(local_family)
	if mine.is_empty():
		return
	var hq_pos: Vector2 = hqs[local_family].position
	var targets := businesses.filter(func(b):
		return b.owner_family == GameData.NEUTRAL or is_enemy(local_family, b.owner_family))
	if targets.is_empty() or mine.size() >= 15:
		var enemy = find_enemy_near(hq_pos, local_family, INF)
		if enemy is HQ:
			request_attack(mine, enemy)
		elif enemy != null:
			# Attack-move on the nearest enemy HQ, fighting through its crew.
			var rival_hqs := hqs.filter(func(h): return h != null and h.hp > 0.0 and is_enemy(local_family, h.family) and knows_hq(local_family, h.family))
			rival_hqs.sort_custom(func(a, b): return a.position.distance_to(hq_pos) < b.position.distance_to(hq_pos))
			request_move(mine, rival_hqs[0].position if not rival_hqs.is_empty() else enemy.position, true)
		return
	targets.sort_custom(func(a, b): return a.center().distance_to(hq_pos) < b.center().distance_to(hq_pos))
	for i in mine.size():
		request_move([mine[i]], targets[(i / 2) % targets.size()].center(), true)


# --- Player commands ----------------------------------------------------------

func recruit(type_id: String) -> void:
	if game_over or get_tree().paused:
		return
	var err: String = hqs[local_family].enqueue_error(type_id)
	if err != "":
		hud.notify(err)
		return
	request_recruit(type_id)


func set_selection(units: Array, select_hq := false) -> void:
	for u in selected:
		if is_instance_valid(u):
			u.selected = false
	selected = units.duplicate()
	for u in selected:
		u.selected = true
	hq_selected = select_hq
	hqs[local_family].selected = select_hq


func center_camera(p: Vector2) -> void:
	camera.position = p
	_clamp_camera()


func _clamp_camera() -> void:
	var half := get_viewport_rect().size / camera.zoom / 2.0
	var lo := half - Vector2(200, 200)
	var hi := GameData.WORLD_SIZE - half + Vector2(200, 200)
	camera.position = Vector2(
		clampf(camera.position.x, minf(lo.x, hi.x), maxf(lo.x, hi.x)),
		clampf(camera.position.y, minf(lo.y, hi.y), maxf(lo.y, hi.y)))


func _process(delta: float) -> void:
	selected = selected.filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if not autoplay and DisplayServer.window_is_focused() and not _pan_drag:
		var mp := get_viewport().get_mouse_position()
		var vs := get_viewport_rect().size
		if Rect2(Vector2.ZERO, vs).has_point(mp):
			if mp.x < EDGE_MARGIN:
				dir.x -= 1
			elif mp.x > vs.x - EDGE_MARGIN:
				dir.x += 1
			if mp.y < EDGE_MARGIN:
				dir.y -= 1
			elif mp.y > vs.y - EDGE_MARGIN:
				dir.y += 1
	if dir != Vector2.ZERO:
		camera.position += dir.normalized() * CAMERA_SPEED * delta / camera.zoom.x
		_clamp_camera()
	overlay.queue_redraw()
	_night.color = Color.WHITE.lerp(Color(0.48, 0.52, 0.76), darkness())



func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		if _pan_drag:
			camera.position -= event.relative / camera.zoom
			_clamp_camera()
		elif _left_down and not drag_active:
			if (get_global_mouse_position() - drag_start).length() * camera.zoom.x > DRAG_THRESHOLD:
				drag_active = true


func _handle_key(event: InputEventKey) -> void:
	if game_over:
		if event.keycode == KEY_R:
			restart()
		return
	match event.keycode:
		KEY_P:
			if not online:  # an online match can't be frozen by one player
				get_tree().paused = not get_tree().paused
				hud.set_paused(get_tree().paused)
		KEY_1:
			recruit("thug")
		KEY_2:
			recruit("enforcer")
		KEY_3:
			recruit("hitman")
		KEY_4:
			recruit("lookout")
		KEY_A:
			if not selected.is_empty():
				attack_move_armed = true
		KEY_S:
			request_stop(selected)
		KEY_F:
			set_selection(get_units(local_family))
		KEY_H, KEY_SPACE:
			center_camera(hqs[local_family].position)
		KEY_T:
			takeover_selected()
		KEY_B:
			if prison_selected:
				bail_selected()
			else:
				bribe_selected()
		KEY_TAB:
			hud.toggle_territory()
		KEY_ESCAPE:
			if attack_move_armed:
				attack_move_armed = false
			elif hud.newspaper_visible():
				hud.close_newspaper()
			elif hud.territory_visible():
				hud.toggle_territory()
			else:
				set_selection([])
				select_business(null)
				select_precinct(-1)


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var wp := get_global_mouse_position()
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				var factor := 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1
				var z := clampf(camera.zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
				camera.zoom = Vector2(z, z)
				_clamp_camera()
		MOUSE_BUTTON_MIDDLE:
			_pan_drag = event.pressed
		MOUSE_BUTTON_LEFT:
			if get_tree().paused:
				return
			if event.pressed:
				if attack_move_armed:
					attack_move_armed = false
					_order_at(wp, true)
					return
				_left_down = true
				drag_active = false
				drag_start = wp
			elif _left_down:
				_left_down = false
				_finish_selection(wp, event.shift_pressed)
				drag_active = false
		MOUSE_BUTTON_RIGHT:
			if event.pressed and not get_tree().paused:
				attack_move_armed = false
				_order_at(wp, false)


func _finish_selection(wp: Vector2, additive: bool) -> void:
	var picked := []
	if drag_active:
		var box := Rect2(drag_start, wp - drag_start).abs()
		for u in get_units(local_family):
			if box.has_point(u.position):
				picked.append(u)
	else:
		var best = null
		var best_d := INF
		for u in get_units(local_family):
			var dist: float = wp.distance_to(u.position)
			if dist < u.radius + 6.0 and dist < best_d:
				best = u
				best_d = dist
		if best != null:
			picked.append(best)
		elif not additive and wp.distance_to(hqs[local_family].position) < hqs[local_family].radius:
			set_selection([], true)
			select_business(null)
			select_precinct(-1)
			return
		elif not additive:
			for c in police.chiefs:
				if c.hp > 0.0 and wp.distance_to(c.position) < c.radius + 6.0:
					set_selection([])
					select_precinct(c.precinct)
					return
			if police.prison_at(wp):
				set_selection([])
				select_precinct(-1)
				select_business(null)
				prison_selected = true
				return
			var station := police.station_at(wp)
			if station >= 0:
				set_selection([])
				select_precinct(station)
				return
			var b = business_at(wp, 0.0)
			if b != null:
				set_selection([])
				select_business(b)
				return
	if additive:
		for u in selected:
			if not picked.has(u):
				picked.append(u)
	set_selection(picked)


func _order_at(wp: Vector2, attack_move: bool) -> void:
	if selected.is_empty():
		if hq_selected:
			request_rally(wp)
		return
	var target = find_enemy_near(wp, local_family, 14.0)
	if target == null:
		for c in police.cops() + police.chiefs:
			if c.hp > 0.0 and wp.distance_to(c.position) < c.radius + 6.0:
				target = c
	if target != null:
		request_attack(selected, target)
		markers.append({"pos": target.position, "age": 0.0, "attack": true})
		return
	var b = business_at(wp, 0.0)
	if b != null:
		# Send the crew to lean on that business; spread them along its front.
		var spots := []
		for i in selected.size():
			spots.append(b.center() + Vector2((i % 3 - 1) * 26.0, (i / 3) * 24.0 - 12.0))
		if is_authority:
			for i in selected.size():
				if attack_move:
					selected[i].command_attack_move(spots[i])
				else:
					selected[i].command_move(spots[i])
		else:
			for i in selected.size():
				request_move([selected[i]], spots[i], attack_move)
		select_business(b)
		markers.append({"pos": b.center(), "age": 0.0, "attack": attack_move})
		return
	request_move(selected, wp, attack_move)
	markers.append({"pos": wp, "age": 0.0, "attack": attack_move})


func select_business(b) -> void:
	prison_selected = false
	if selected_business != null and is_instance_valid(selected_business):
		selected_business.highlighted = false
	selected_business = b
	if b != null:
		b.highlighted = true
		select_precinct(-1)


func select_precinct(i: int) -> void:
	selected_precinct = i
	prison_selected = false
	police.queue_redraw()
	if i >= 0:
		select_business(null)


func bribe_selected() -> void:
	var i := selected_precinct
	if i < 0 or game_over:
		return
	var err: String = police.bribe_error(i, local_family, money[local_family])
	if err != "":
		hud.notify(err)
		return
	request_bribe(i)
	hud.notify("We slipped %s an envelope" % police.precincts[i]["chief"])


func takeover_selected() -> void:
	var b = selected_business
	if b == null or game_over:
		return
	var err: String = b.takeover_error(local_family, money[local_family])
	if err != "":
		hud.notify(err)
		return
	request_takeover(b)
	hud.notify("We bought out %s" % b.business_name)


func _draw() -> void:
	# Asphalt and lane markings under the blocks; avenues between districts.
	draw_rect(Rect2(Vector2.ZERO, GameData.WORLD_SIZE), Color(0.11, 0.11, 0.12))
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var dash := Color(0.75, 0.68, 0.35, 0.5)
	for c in GameData.COLS + 1:
		var x: float = GameData.STREET / 2.0 + c * step.x
		var avenue := c % GameData.DISTRICT_SPAN == 0
		for y in range(0, int(GameData.WORLD_SIZE.y), 40):
			if avenue:
				draw_line(Vector2(x - 3, y), Vector2(x - 3, y + 24), dash, 2.0)
				draw_line(Vector2(x + 3, y), Vector2(x + 3, y + 24), dash, 2.0)
			else:
				draw_line(Vector2(x, y), Vector2(x, y + 16), Color(0.6, 0.6, 0.6, 0.25), 2.0)
	for r in GameData.ROWS + 1:
		var y: float = GameData.STREET / 2.0 + r * step.y
		var avenue := r % GameData.DISTRICT_SPAN == 0
		for x in range(0, int(GameData.WORLD_SIZE.x), 40):
			if avenue:
				draw_line(Vector2(x, y - 3), Vector2(x + 24, y - 3), dash, 2.0)
				draw_line(Vector2(x, y + 3), Vector2(x + 24, y + 3), dash, 2.0)
			else:
				draw_line(Vector2(x, y), Vector2(x + 16, y), Color(0.6, 0.6, 0.6, 0.25), 2.0)
	draw_rect(Rect2(Vector2.ZERO, GameData.WORLD_SIZE), Color(0.3, 0.3, 0.32), false, 6.0)

