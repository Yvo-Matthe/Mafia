extends Node2D
## Root of a match: builds the city, tracks money and victory, and turns
## player input into orders.
##
## The city is a grid of blocks grouped into named districts. Every block is
## a ring of eight businesses around an empty lot. Crews walk into a business
## to take it over, after which it pays protection every in-game hour and
## can be bought out; whoever holds most of a district's businesses runs it,
## and a family holding all eight around a lot can open an illegal operation
## in the middle.
##
## Up to four families take part, each run by a player or the computer, and
## families on the same team are allies. Online, the host runs the whole
## simulation (computer families included); joined players' games only draw
## the snapshots the host streams to them and send their orders back.
##
## Every family has a boss: kill a family's boss and that family is out. Its
## HQ is where every new gangster is hired, so losing the HQ hurts but isn't
## the end. Gangsters have names and skills (see GameData) that grow with use.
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
## The empty lots in the middle of every block, one per block.
var backlots: Array = []
## The back lot shown in the info panel, or null.
var selected_lot = null
## The business shown in the info panel (clicked by the local player).
var selected_business = null
## The precinct whose station the local player clicked, or -1.
var selected_precinct := -1
## The cop the local player clicked to look at (cops can't be ordered).
var selected_cop = null
## The local player clicked the prison.
var prison_selected := false
## The banks on their corner lots (see GameData.BANKS).
var banks: Array = []
## The bank shown in the info panel, or null.
var selected_bank = null
var _night: CanvasModulate
## In-game minutes per real second (see GameData.CLOCK_SPEEDS). The host
## can change it during the match (Game menu, or the clock_faster /
## clock_slower keys); see set_clock_speed().
var clock_speed := 10.0
## Game hours since the match started. Counted up frame by frame, so the
## clock can change speed mid-match without jumping.
var game_hours := 0.0
var _last_hour := -1
signal hour_passed(hour: int, day: int)
## This week's events for the newspaper (host side). Per family unless noted.
var week := {}
var police: Police
## Mayors, the governor, permits, tip-offs and elections.
var city_hall: CityHall
## State Security, when the lobby turned it on; otherwise null.
var state_security: StateSecurity = null
var _state_test: bool = Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--state-test"))


func raids_text() -> String:
	return str(police.raids.map(func(r): return "state" if police.is_state(r["home"]) else "local"))
## "hall" (City Hall or a mayor), "state" (State House or the governor), or "".
var selected_hall := ""
## The mayor picked in the City Hall panel (clicked on the street or at home), or -1.
var selected_ward := -1
## Arrested gangsters: {family, type, time} with time left in jail.
var jail: Array = []
## Per family: how many of its gangsters sit in jail (streamed to clients).
var jail_counts := GameData.per_family(0)
var arrests := 0
var bribes := 0
var raids := 0
## Each family's tallies for the score screen at the end (host side).
var score := Score.new()
## Times the Treasury seized dirty money (host side).
var seizures := 0
var _snapshots_sent := 0
var _wanted_test := "--wanted-test" in OS.get_cmdline_user_args()
var _save_test := "--save-test" in OS.get_cmdline_user_args()
var _hitman_test := "--hitman-test" in OS.get_cmdline_user_args()
## Test switch (--score-shot): with autoplay, draw the score screen at the end and save a picture.
var _score_shot := Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--score-shot"))
## Match seconds before --score-shot ends the match (--score-shot=SECONDS, default 240).
var _score_shot_time := 240.0
## Business -> family that held it before it fell back to nobody (host side).
var _last_holder := {}
## The score table shown at the end of the match (Score.table).
var end_score: Array = []
var _bank_test := "--bank-test" in OS.get_cmdline_user_args()
var _politics_test := "--politics-test" in OS.get_cmdline_user_args()
var _den_test := "--den-test" in OS.get_cmdline_user_args()
var _earnings_test := "--earnings-test" in OS.get_cmdline_user_args()
var _pause_test := "--pause-test" in OS.get_cmdline_user_args()
var _hq_pick_test := "--hq-pick-test" in OS.get_cmdline_user_args()
## --guard-test=N: N of our crew guard a building, 3 rivals come to take it.
var _guard_test := -1
var _hired_guards := 0  # --hired-guards=N: the guard test hires N guards too
var _guard_test_state := {}
var _deselect_test := "--deselect-test" in OS.get_cmdline_user_args()
var _ally_test := "--ally-takeover-test" in OS.get_cmdline_user_args()
var _ally_test_state := {}
var _wheel_test := "--wheel-test" in OS.get_cmdline_user_args()
var _sound_test := "--sound-test" in OS.get_cmdline_user_args()
## Test switch: `--clock-test=5` sets the clock to 5 game min/s 10 s into the
## match (a joined player asks the host); the host also saves to slot 3.
var _clock_test := ""
var _cop_intel_test := "--cop-intel-test" in OS.get_cmdline_user_args()
## Test switch: burn the second family's HQ early, then send our crew to take
## the business that opens on its lot.
var _hq_burn_test := 1 if "--hq-burn-test" in OS.get_cmdline_user_args() else 0
var _hq_burn_shop = null
## Test switch (--racketeer-test): the first family gets a whole block with a
## Gambling Den near its HQ; its racketeer, the startup and a raid are logged.
var _racketeer_test: bool = "--racketeer-test" in OS.get_cmdline_user_args() or "--racketeer-test=lost" in OS.get_cmdline_user_args()
## --racketeer-test=lost: instead of a raid, a rival takes one building of the
## block once the racket runs, which must stop it and put the racketeer outside.
var _racketeer_lost_test := "--racketeer-test=lost" in OS.get_cmdline_user_args()
var _racketeer_broke_at := -1.0
var _racketeer_worker = null
## Test switch (--mode-test): small set pieces far from everyone, one per
## attack mode, printing who picked a fight and who ran.
var _mode_test := "--mode-test" in OS.get_cmdline_user_args()
var _mode_cases := []
var _racketeer_lot = null
var _racketeer_raided := false
var _crowd_test := "--crowd-test" in OS.get_cmdline_user_args() or "--crowd-test-cops" in OS.get_cmdline_user_args()
var _crowd: Dictionary = {}
var _save_test_at := 90.0
## True when this match was restored from a save.
var loaded := false
## Per family; null for an empty seat.
var hqs: Array = []
## Per family: clean (legal) cash on hand. See GameData "Money and banks".
var money: Array = []
## Per family: dirty cash on hand, from the street.
var dirty: Array = []
## Per family: clean money in the bank, safe and earning interest.
var savings: Array = []
## Per family: its team, or -1 for an empty seat.
var teams: Array = []
var eliminated: Array = []
## Host side: per family, whether its boss has been killed.
var boss_dead := GameData.per_family(false)
var _hq_burned := GameData.per_family(false)
## Families whose burned HQ lot became an ordinary business, in the order it
## happened: that order is the order the new businesses sit at the end of
## `businesses`, so saves and clients line them up the same way.
var hq_shops: Array = []
## Seconds until the next payday (streamed to clients). `--short-days` makes
## a day one real minute, for testing.
var day_seconds := 24.0 * 60.0
var payday_in := day_seconds
var paydays := 0
var quits := 0
var selected: Array = []
## Control groups: Ctrl + 1-9 stores the selection, 1-9 picks it again.
var groups := {}
var _last_group := -1
var _last_group_time := 0
var hq_selected := false
## Home district -> [lot Rect2, street side] of the building its HQ took.
var hq_lots := {}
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
## Pings allies dropped on the map for each other: {pos, family, age}. Shown
## only to the pinging family's team; computer allies answer them.
var pings: Array = []
## Where people were killed: [{"pos": Vector2, "at": total_hours()}], oldest
## first. Kept for GameData.KILL_MARK_HOURS on the city clock.
var kill_marks: Array = []
var kill_layer: Node2D
var _ping_cooldown := [0.0, 0.0, 0.0, 0.0]
## A family asked its allies for help at a spot (raised where the match is
## simulated, so computer allies can answer).
signal ally_ping(family: int, pos: Vector2)

var _units_by_id := {}
var _next_unit_id := 1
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
var known_hqs := GameData.per_family(0)
var civilians: Node2D
var _sight_timer := 0.0
const SIGHT_INTERVAL := 0.2
## Spatial index: grid cell -> businesses whose extortion zone touches it.
var _business_grid := {}
const GRID_CELL := 200.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().physics_frame.connect(_drop_cache)
	get_tree().process_frame.connect(_drop_cache)
	Sfx.start_street(self)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--score-shot="):
			_score_shot_time = float(a.get_slice("=", 1))
	if _score_shot:
		# Test only: skip drawing until the score screen (needs --fixed-fps; drop this if the game gets GPU particles).
		RenderingServer.render_loop_enabled = false
	autoplay = Net.autoplay
	if not Net.is_online():
		Net.match_seed = randi()  # new HQ spots every single-player match
	clock_speed = GameData.CLOCK_SPEEDS[Net.clock_speed]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			Net.match_seed = int(arg.substr(7))
		elif arg.begins_with("--clock-test="):
			_clock_test = arg.substr(13)
		elif arg.begins_with("--clock-speed="):
			clock_speed = float(arg.substr(14))  # any speed, for testing
		elif arg.begins_with("--guard-test="):
			_guard_test = int(arg.substr(13))
		elif arg.begins_with("--hired-guards="):
			_hired_guards = int(arg.substr(15))
	day_seconds = 60.0 if "--short-days" in OS.get_cmdline_user_args() else 24.0 * seconds_per_hour()
	GameData.set_econ(clock_speed)
	payday_in = day_seconds
	_reset_week()
	online = Net.is_online()
	is_authority = Net.mode != Net.Mode.CLIENT
	local_family = Net.local_family
	var save: Dictionary = Net.pending_load
	Net.pending_load = {}
	loaded = not save.is_empty()
	if loaded and save.has("seed"):
		Net.match_seed = int(save["seed"])  # same HQ buildings, same business list
	if loaded:
		if Net.autoplay:
			print("AUTOPLAY: loaded earnings view %s, %d buildings scouted" % [save.get("earnings_view"), save.get("earnings_known", []).size()])
		Net.difficulty = clampi(int(save.get("difficulty", Net.difficulty)), 0, GameData.DIFFICULTIES.size() - 1)
		Net.ai_level = clampi(int(save.get("ai_level", Net.ai_level)), 0, GameData.AI_LEVELS.size() - 1)
		Net.earnings_view = clampi(int(save.get("earnings_view", 0)), 0, GameData.EARNINGS_VIEWS.size() - 1)
		Net.map_size = int(save.get("map_size", GameData.DEFAULT_MAP_SIZE))  # saves before map sizes were Large
		Net.state_police = bool(save.get("state_police", false))
		Net.state_security = bool(save.get("state_security", false))
	GameData.set_map_size(Net.map_size)
	GameData.apply_styles(Net.slots)
	for i in GameData.MAX_FAMILIES:
		var slot: Dictionary = Net.slots[i]
		var active: bool = slot["kind"] == "human" or slot["kind"] == "ai"
		teams.append(slot["team"] if active else -1)
		hqs.append(null)
		money.append(GameData.START_MONEY)
		dirty.append(0)
		savings.append(0)
		eliminated.append(not active)

	world = Node2D.new()
	world.name = "World"
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	_build_city()
	police = Police.new()
	police.setup(self)
	world.add_child(police)
	city_hall = CityHall.new()
	city_hall.setup(self)
	world.add_child(city_hall)
	if Net.state_security:
		state_security = StateSecurity.new()
		state_security.setup(self)
		world.add_child(state_security)
	_spawn_families(loaded)
	if loaded:
		_apply_save(save)
		_save_test_at = match_time + 90.0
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
	if loaded:
		var z := clampf(float(save["camera_zoom"]), ZOOM_MIN, ZOOM_MAX)
		camera.zoom = Vector2(z, z)
		center_camera(SaveGame.to_vec(save["camera"]))

	kill_layer = preload("res://scripts/kill_marks.gd").new()
	kill_layer.main = self
	kill_layer.z_index = 1  # on the ground: over streets and lots, under people
	add_child(kill_layer)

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
	if loaded:
		if autoplay:
			print("AUTOPLAY: loaded save, %s" % save_summary())
		else:
			_apply_pause(true, local_family)
			hud.notify("Game loaded. Press P to carry on.")
			if eliminated[local_family]:
				hud.show_eliminated()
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
	# Lots taken by police stations, the prison and City Hall.
	var specials := {}
	for s in GameData.special_lots():
		var r := District.lot_rect(block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y)
		specials[Vector2i(r.get_center().round())] = s["kind"]
	var span := GameData.DISTRICT_SPAN
	# Each family's HQ takes a building's lot on the side of one of its home
	# district's blocks, picked from the match seed so every player (and a
	# reloaded save) gets the same city.
	var homes := pick_home_districts(Net.match_seed, active_families().size())
	var spot_rng := RandomNumberGenerator.new()
	spot_rng.seed = Net.match_seed + 77
	for h in homes:
		for attempt in 50:
			var side: Vector2i = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(2, 1), Vector2i(1, 2)][spot_rng.randi() % 4]
			var k := spot_rng.randi() % (span * span)
			var block := block_rect((h % GameData.DISTRICT_COLS) * span + k % span, (h / GameData.DISTRICT_COLS) * span + k / span)
			var r := District.lot_rect(block, side.x, side.y)
			var key := Vector2i(r.get_center().round())
			if not specials.has(key):
				specials[key] = "hq"
				var face := Vector2.UP if side.y == 0 else (Vector2.DOWN if side.y == 2 else (Vector2.LEFT if side.x == 0 else Vector2.RIGHT))
				hq_lots[h] = [r, face]
				break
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
			var made: Dictionary = d.generate(rng, businesses.size(), backlots.size(), GameData.MIXES[GameData.DISTRICTS[i]["mix"]], specials)
			for b in made["businesses"]:
				b.main = self
				b.owner_changed.connect(_on_business_owner_changed)
				world.add_child(b)
				businesses.append(b)
				_index_business(b)
			for l in made["lots"]:
				world.add_child(l)
				backlots.append(l)
	for s in GameData.special_lots():
		if s["kind"] == "bank":
			var k := Bank.new()
			k.setup(s["bank"], District.lot_rect(block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y))
			world.add_child(k)
			banks.append(k)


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


## The business at or next to `p`: the closest one within `reach`.
func business_at(p: Vector2, reach := GameData.EXTORT_ZONE):
	var best = null
	var best_d := reach
	for b in _business_grid.get(Vector2i(int(p.x / GRID_CELL), int(p.y / GRID_CELL)), []):
		var dist: float = b.distance_to(p)
		if dist <= best_d:
			best_d = dist
			best = b
	return best


## The shop front of a rival HQ we haven't found yet, if p is on one. It
## answers clicks like any other shop so it can't give the HQ away.
func disguise_at(p: Vector2):
	for h in hqs:
		if h != null and not h.retired and h._disguise != null and h.family != local_family and not knows_hq(local_family, h.family) and h.covers(p):
			return h._disguise
	return null


func _spawn_families(from_save := false) -> void:
	var homes := pick_home_districts(Net.match_seed, active_families().size())
	var k := 0
	for f in active_families():
		var home: District = districts[homes[k]]
		k += 1
		var hq := HQ.new()
		var spot: Array = hq_lots[homes[k - 1]]
		hq.setup(self, f, spot[0], spot[1])
		hq.disguise_as_shop(spot[0], home, Net.match_seed + 31 * f)
		world.add_child(hq)
		hqs[f] = hq
		for g in active_families():
			if teams[g] == teams[f]:
				known_hqs[g] |= 1 << f  # you always know where your allies live
		if not is_authority or from_save:
			continue  # the host's snapshots (or the save) bring the crews
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		var boss = spawn_unit(f, "boss", Nav.nearest_walkable(hq.rally_point + Vector2(0, -34)))
		boss.apply_skill_state({"name_id": GameData.random_name_id(rng)})
		boss.command_stop()
		for i in 3:
			var u = spawn_unit(f, "thug", Nav.nearest_walkable(hq.rally_point + Vector2(i * 26 - 26, 0)))
			u.apply_skill_state({"name_id": GameData.random_name_id(rng), "skills": GameData.roll_skills("thug", 3, rng)})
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


## Chiefs, mayors and the governor show on the street only while one of our
## team's crew can see them, and each family finds out where one lives once
## one of its Lookouts comes close to his home (it then shows its sign).
func _update_official_sight(units: Array, spotters: Array) -> void:
	var team: int = teams[local_family] if local_family >= 0 else -1
	var all: Array = police.chiefs + city_hall.officials
	for c in all:
		var seen := team < 0
		if not seen and c.hp > 0.0 and c.inside == null:
			for s in spotters:
				if s[0] == team and c.position.distance_squared_to(s[1]) <= s[2] * s[2]:
					seen = true
					break
		c.seen = seen
	for u in units:
		if not Police.is_lookout(u):
			continue
		for c in all:
			if not c.home_known_by(u.family) and u.position.distance_squared_to(c.house) <= GameData.HOME_SPOT * GameData.HOME_SPOT:
				c.home_known |= 1 << u.family
				if u.family == local_family and _city_ready:
					var who: String = c.official_name() if c is Official else police.deal(c.precinct)["chief"]
					hud.notify("Our Lookout found out where %s lives: above %s" % [who, c.home_business.business_name])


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
		spotters.append([teams[u.family], u.position, u.spot_range() * sight, u.family])
	for h in hqs:
		if h != null and h.hp > 0.0:
			spotters.append([teams[h.family], h.position, GameData.HQ_SPOT, h.family])
	_update_official_sight(units, spotters)
	for u in units:
		var mask := 0
		var my_team: int = teams[u.family]
		var hidden := GameData.hidden_mult(u.skill(GameData.STEALTH))
		for s in spotters:
			var t: int = s[0]
			if t == my_team or (mask >> t) & 1 == 1:
				continue
			var reach: float = maxf(s[2] * hidden, GameData.EXPOSED_SIGHT if u.exposed > 0.0 else 0.0)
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
	police.update_cop_intel(sight)


## What this screen's family sees of the rackets: businesses near our crew
## (or our allies') show their real owner and meter; the rest stay as last seen.
var _in_view: Array = []
func _update_business_view(units: Array, sight: float) -> void:
	var now := {}
	for u in units:
		if teams[u.family] != teams[local_family]:
			continue
		var reach: float = maxf(u.spot_range() * sight, 120.0)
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
	if Net.earnings_hidden():
		_scout_earnings(units)


## "Building income: Hidden until scouted": our team's gangsters learn what
## the buildings round them earn; a Lookout from much further away.
func _scout_earnings(units: Array) -> void:
	if local_family < 0:
		return
	for u in units:
		if teams[u.family] != teams[local_family]:
			continue
		var reach: float = GameData.EARNINGS_SCOUT_LOOKOUT if Police.is_lookout(u) else GameData.EARNINGS_SCOUT
		var lo: Vector2 = u.position - Vector2(reach, reach)
		var hi: Vector2 = u.position + Vector2(reach, reach)
		for gy in range(int(lo.y / GRID_CELL), int(hi.y / GRID_CELL) + 1):
			for gx in range(int(lo.x / GRID_CELL), int(hi.x / GRID_CELL) + 1):
				for b in _business_grid.get(Vector2i(gx, gy), []):
					if not b.earnings_known and b.distance_to(u.position) <= reach:
						b.learn_earnings()


# --- The newspaper -------------------------------------------------------------

func _reset_week() -> void:
	week = {
		"rackets": GameData.per_family(0), "lost": GameData.per_family(0), "dead": GameData.per_family(0),
		"arrests": GameData.per_family(0), "cops_dead": 0, "bribes": 0, "chiefs": [], "burned": [],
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
	var godfather := -1
	if Net.win_on(GameData.WIN_GODFATHER):
		var ranking := godfather_ranking()
		var race: Array = ranking.map(func(t): return "%s $%s" % [team_name(t), GameData.money_text(godfather_score(t))])
		var weeks := Net.win_target(GameData.WIN_GODFATHER)
		if number >= weeks and not ranking.is_empty():
			godfather = ranking[0]
			headline = "%s NAMED GODFATHER OF THE CITY" % team_name(godfather).to_upper()
			stories.push_front("After %d week%s %s stand%s above all others. Final standing: %s." % [
				weeks, "" if weeks == 1 else "s", team_name(godfather), "" if team_name(godfather).ends_with("families") else "s", ", ".join(race)])
		elif not ranking.is_empty():
			var left := weeks - number
			stories.push_front("The race to be Godfather, %d week%s to go: %s." % [left, "" if left == 1 else "s", ", ".join(race)])
	var paper := {"week": number, "headline": headline, "stories": stories}
	_reset_week()
	if online:
		_net_newspaper.rpc(paper)
	_show_newspaper(paper)
	if godfather >= 0 and not game_over:
		_end_match(godfather, "%s %s the Godfather after %d week%s, with a score of $%s." % [
			team_name(godfather), "are" if team_name(godfather).ends_with("families") else "is", Net.win_target(GameData.WIN_GODFATHER),
			"" if Net.win_target(GameData.WIN_GODFATHER) == 1 else "s", GameData.money_text(godfather_score(godfather))])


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
	return GameData.START_HOUR + game_hours


## Index into GameData.CLOCK_SPEEDS of the speed closest to the current one.
func clock_speed_index() -> int:
	var best := 0
	for i in GameData.CLOCK_SPEEDS.size():
		if absf(GameData.CLOCK_SPEEDS[i] - clock_speed) < absf(GameData.CLOCK_SPEEDS[best] - clock_speed):
			best = i
	return best


## Change how fast the city clock runs, in game minutes per real second.
## Only the clock changes: walking, fights and cooldowns stay as they are.
## Online the host decides; a joined player's change is sent to the host.
func set_clock_speed(speed: float) -> void:
	if speed <= 0.0 or is_equal_approx(speed, clock_speed):
		return
	if not is_authority:
		_request_clock_speed.rpc_id(1, speed)
		return
	_change_clock_speed(speed, local_family)


## Authority side: set the clock for everybody and tell every player who did.
func _change_clock_speed(speed: float, f: int) -> void:
	_apply_clock_speed(speed, f)
	if online:
		_net_clock_speed.rpc(speed, f)


func step_clock_speed(step: int) -> void:
	var i := clampi(clock_speed_index() + step, 0, GameData.CLOCK_SPEEDS.size() - 1)
	set_clock_speed(GameData.CLOCK_SPEEDS[i])


@rpc("any_peer", "call_remote", "reliable")
func _request_clock_speed(speed: float) -> void:
	if not is_authority or speed <= 0.0:
		return
	var f := Net.family_of_peer(multiplayer.get_remote_sender_id())
	if f >= 0:
		_change_clock_speed(clampf(speed, GameData.CLOCK_SPEEDS[0], GameData.CLOCK_SPEEDS[-1]), f)


@rpc("authority", "call_remote", "reliable")
func _net_clock_speed(speed: float, f: int) -> void:
	_apply_clock_speed(speed, f)


## `f` is the family whose player changed it (-1: none, e.g. loading a save).
func _apply_clock_speed(speed: float, f := -1) -> void:
	var old_day := day_seconds
	clock_speed = speed
	GameData.set_econ(clock_speed)
	if not "--short-days" in OS.get_cmdline_user_args():
		day_seconds = 24.0 * seconds_per_hour()
		payday_in *= day_seconds / old_day  # the same share of the day is left
	Net.clock_speed = clock_speed_index()
	if hud != null and f >= 0:
		var who := "We" if f == local_family else "The %s player" % GameData.FAMILY_SHORT[f]
		hud.notify("%s set the city clock to %s game minutes per second (1 day = %s)." % [who, str(clock_speed), GameData.clock_day_text(clock_speed)])
	if autoplay:
		print("AUTOPLAY: clock speed %s game min per s at %.0fs (by %s), payday in %.0fs" % [clock_speed, match_time, GameData.FAMILY_SHORT[f] if f >= 0 else "save", payday_in])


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
		if is_authority:
			_on_hour()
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
	for n in _frame_cache()["units"]:
		if n.hp > 0.0 and (family < 0 or n.family == family):
			out.append(n)
	return out


# --- Per-frame cache ----------------------------------------------------------
# Units ask about the people round them many times a tick (crowds, targets).
# Looking through everybody for each question made the big map crawl, so the
# lists, a grid of who stands where, and the per-family tallies the HUD and
# HQs read every frame are worked out once per frame and reused.

const CROWD_CELL := 64.0
var _cache := {}


## Thrown away at the start of every physics tick and every frame (the tree's
## signals come before any node runs, and freed units are gone by then).
func _drop_cache() -> void:
	_cache = {}


func _frame_cache() -> Dictionary:
	if _cache.is_empty():
		var units := get_tree().get_nodes_in_group("units")
		var cops := get_tree().get_nodes_in_group("cops")
		_cache = {"units": units, "walkers": units + cops}
	return _cache


## Everyone on the street within reach of `pos` (a superset: callers still
## check the distance). From a grid built once a frame.
func walkers_near(pos: Vector2, r: float) -> Array:
	var c := _frame_cache()
	if not c.has("grid"):
		var grid := {}
		for w in c["walkers"]:
			if w.is_inside():
				continue
			var k := Vector2i((w.position / CROWD_CELL).floor())
			if grid.has(k):
				grid[k].append(w)
			else:
				grid[k] = [w]
		c["grid"] = grid
	var grid: Dictionary = c["grid"]
	# People move a step or two after the grid is made, and are up to ~20 px wide.
	var reach := r + 24.0
	var lo := Vector2i(((pos - Vector2(reach, reach)) / CROWD_CELL).floor())
	var hi := Vector2i(((pos + Vector2(reach, reach)) / CROWD_CELL).floor())
	var out := []
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var cell = grid.get(Vector2i(x, y))
			if cell != null:
				out.append_array(cell)
	return out


## Gangsters the police are after, out on the street (cops look only at these).
func wanted_units() -> Array:
	var c := _frame_cache()
	if not c.has("wanted"):
		c["wanted"] = c["units"].filter(func(u): return u.hp > 0.0 and u.is_wanted() and not u.is_inside())
	return c["wanted"]


func find_enemy_unit_near(pos: Vector2, family: int, radius: float):
	var best = null
	var best_d := radius
	# A wide search (hitmen) is cheaper over the plain list than the grid.
	var pool: Array = _frame_cache()["units"] if radius > CROWD_CELL * 4.0 else walkers_near(pos, radius)
	for u in pool:
		if u.family == GameData.POLICE or u.hp <= 0.0 or u.is_inside() or not is_enemy(family, u.family) or not can_see(family, u):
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


## Everyone out on the streets who takes up room: gangsters and cops.
func walkers() -> Array:
	return _frame_cache()["walkers"]


## How many people out on the street stand within `r` (plus their own size)
## of `pos`, not counting `except`, nor anyone walking along with `heading`
## (the rest of a patrol or crew moving together doesn't block the way).
func crowd_count(pos: Vector2, r: float, except = null, heading := Vector2.ZERO) -> int:
	var n := 0
	for other in walkers_near(pos, r):
		if other == except or other.is_inside() or other.position.distance_to(pos) >= r + other.radius:
			continue
		if heading != Vector2.ZERO and other.walking and other.heading.dot(heading) > 0.5:
			continue
		n += 1
	return n


## Push-apart vector so crowds don't stack on one pixel. Someone walking
## past only nudges people who are standing still (they don't get shoved
## along in front of him); the walker himself gets the full push, which
## together with Unit._steer takes him round them.
func separation(unit) -> Vector2:
	var push := Vector2.ZERO
	if unit.is_inside():
		return push
	for other in walkers_near(unit.position, unit.radius + 2.0):
		if other == unit or other.is_inside():
			continue
		var weight := 1.0
		if other.walking and not unit.walking:
			weight = GameData.PASSER_PUSH
		var offset: Vector2 = unit.position - other.position
		var min_dist: float = unit.radius + other.radius + 2.0
		var dist := offset.length()
		if dist < min_dist:
			if dist < 0.01:
				offset = Vector2.RIGHT.rotated(randf() * TAU)
				dist = 0.01
			push += offset / dist * (min_dist - dist) * 8.0 * weight
	return push


func income_of(family: int) -> int:
	var parts := income_breakdown(family)
	return parts["hq"] + parts["protection"] + parts["owned"] + parts["bonus"] + parts["illegal"]


## The legal part of the hourly income: takings of businesses owned outright.
## The rest comes in dirty.
func clean_income_of(family: int) -> int:
	return income_breakdown(family)["owned"]


## Cash on hand for street costs: dirty and clean together.
func cash(f: int) -> int:
	return money[f] + dirty[f]


## Clean money we can spend on legal purchases: cash, then the bank by cheque.
func legal_cash(f: int) -> int:
	return money[f] + savings[f]


## Host side: pay a street cost, dirty money first.
func pay(f: int, amount: int) -> void:
	var from_dirty := mini(amount, dirty[f])
	dirty[f] -= from_dirty
	money[f] -= amount - from_dirty


## Host side: pay a legal purchase with clean cash, then from the bank.
func pay_legal(f: int, amount: int) -> void:
	var from_cash := mini(amount, maxi(money[f], 0))
	money[f] -= from_cash
	savings[f] -= amount - from_cash


## Host side: hand money to an ally, dirty and clean in the same mix.
func _give(f: int, to: int, amount: int) -> void:
	var from_dirty := mini(amount, dirty[f])
	dirty[f] -= from_dirty
	dirty[to] += from_dirty
	money[f] -= amount - from_dirty
	money[to] += amount - from_dirty


## Dirty dollars the family's fronts (HQ and owned businesses) wash per hour.
func front_launder_of(f: int) -> int:
	var n := businesses_held(f, true) * GameData.FRONT_LAUNDER
	if hqs[f] != null and hqs[f].hp > 0.0:
		n += GameData.HQ_LAUNDER
	return GameData.hourly(n)


## Banks whose manager launders for family f.
func banks_of(f: int) -> Array:
	return banks.filter(func(k): return k.launderer == f)


## Dirty dollars the family can wash per hour, fronts and banks together.
func launder_capacity(f: int) -> int:
	return front_launder_of(f) + banks_of(f).size() * GameData.hourly(GameData.BANK_LAUNDER)


## Host side, on the hour: fronts wash dirty money into clean cash, bought
## banks into the family's account there; each keeps its cut.
func _launder(f: int) -> void:
	var n := mini(dirty[f], front_launder_of(f))
	dirty[f] -= n
	money[f] += int(n * (1.0 - GameData.FRONT_LAUNDER_CUT))
	score.add(f, "laundered", n)
	for k in banks_of(f):
		n = mini(dirty[f], GameData.hourly(GameData.BANK_LAUNDER))
		dirty[f] -= n
		score.add(f, "laundered", n)
		savings[f] += int(n * (1.0 - GameData.BANK_LAUNDER_CUT))


## Host side, on the hour: a family sitting on a pile of dirty cash may lose
## part of it to the Treasury, unless the chief of its HQ's precinct is paid.
func _treasury_check(f: int) -> void:
	if dirty[f] <= GameData.DIRTY_SAFE or hqs[f] == null:
		return
	if police.covers(police.precinct_at(hqs[f].position), f):
		return
	if randf() >= GameData.SEIZE_CHANCE * GameData.econ:
		return
	var n := int(dirty[f] * GameData.SEIZE_SHARE)
	dirty[f] -= n
	seizures += 1
	if autoplay:
		print("AUTOPLAY: Treasury seized $%d of %s dirty money at %.0fs" % [n, GameData.FAMILY_SHORT[f], match_time])
	_money_note(f, "Treasury agents raided our books and seized $%s of dirty money. Launder it or keep less at home." % GameData.money_text(n))


## Family the State Police raided last, so the next raid goes elsewhere.
var _state_raided := -1


## Host side, on the hour: now and then (GameData.STATE_RAID_CHANCE an
## hour) the State Police raid one racket somewhere in the city. The family
## is drawn at random among those running one (each family the same odds,
## however many rackets it has), skipping whoever was raided last when
## anyone else can be picked. Only a deal with their own chief keeps a
## family out of the draw. Everyone is told on screen.
func _state_police_raid() -> void:
	var chance: float = 0.5 if _state_test else GameData.STATE_RAID_CHANCE * GameData.econ  # test: often
	if randf() >= chance:
		return
	var by_family := {}
	for l in backlots:
		if l.is_running() and not police.state_covers(l.owner_family) and not police.raids.any(func(r): return r["lot"] == l):
			if not by_family.has(l.owner_family):
				by_family[l.owner_family] = []
			by_family[l.owner_family].append(l)
	var families: Array = by_family.keys()
	if families.size() > 1:
		families.erase(_state_raided)
	if families.is_empty():
		return
	var f: int = families[randi() % families.size()]
	var lots: Array = by_family[f]
	var l = lots[randi() % lots.size()]
	if not police.start_raid(l, true):
		return
	_state_raided = f
	_announce_lot(l, "STATE POLICE RAID: troopers are on their way to the %s %s in %s. Stop them or it shuts for %d hours" % [
		GameData.FAMILY_SHORT[f], l.type_name(), districts[l.district].district_name, GameData.RAID_CLOSED_HOURS])
	_ping_family(f, l.center())


## Host side: tell everyone else State Security hit a family's books.
func announce_security_strike(f: int, n: int) -> void:
	var text := "State Security raided the books of the %s family and seized $%s" % [GameData.FAMILY_NAMES[f], GameData.money_text(n)] if n >= 0 \
		else "State Security agents are out after the %s family" % GameData.FAMILY_NAMES[f]
	if online:
		_net_security_news.rpc(f, text)
	_security_news(f, text)


@rpc("authority", "call_remote", "reliable")
func _net_security_news(f: int, text: String) -> void:
	_security_news(f, text)


func _security_news(f: int, text: String) -> void:
	if _city_ready and not autoplay and f != local_family:
		hud.notify(text)


## Tell a family's player something about its money (host and clients).
func _money_note(f: int, text: String) -> void:
	if f == local_family and not autoplay:
		hud.notify(text)
	elif online and Net.slots[f]["kind"] == "human" and int(Net.slots[f]["peer"]) > 1:
		_net_money_note.rpc_id(int(Net.slots[f]["peer"]), text)


@rpc("authority", "call_remote", "reliable")
func _net_money_note(text: String) -> void:
	hud.notify(text)


## Where a family's money comes from each hour.
func income_breakdown(family: int) -> Dictionary:
	return _tallies()["income"][family]


## Per-family counts over the whole city. The HUD and every HQ read these
## each frame, so they are worked out at most ten times a second, and again
## straight away when a business changes hands.
const TALLY_MS := 100
var _tally := {}
var _tally_at := -TALLY_MS


func _tallies() -> Dictionary:
	var now := Time.get_ticks_msec()
	if not _tally.is_empty() and now - _tally_at < TALLY_MS:
		return _tally
	_tally_at = now
	var n := GameData.MAX_FAMILIES
	var held := GameData.per_family(0)
	var owned := GameData.per_family(0)
	var dists := GameData.per_family(0)
	var income := []
	var by_district := []  # [district][family] businesses held
	for d in districts:
		by_district.append(GameData.per_family(0))
	for f in n:
		income.append({"hq": 0, "protection": 0, "owned": 0, "bonus": 0, "illegal": 0})
	for b in businesses:
		var f: int = b.owner_family
		if f >= 0 and f < n:
			held[f] += 1
			if b.district >= 0 and b.district < by_district.size():
				by_district[b.district][f] += 1
			if b.status == Business.Status.OWNED:
				owned[f] += 1
				income[f]["owned"] += b.income()
			else:
				income[f]["protection"] += b.income()
	for d in districts:
		var f: int = d.controller
		if f >= 0 and f < n:
			dists[f] += 1
			income[f]["bonus"] += GameData.district_bonus(d.bonus)
	for f in n:
		for l in backlots:
			income[f]["illegal"] += l.income_for(f)
		if f < hqs.size() and hqs[f] != null and hqs[f].hp > 0.0:
			income[f]["hq"] = GameData.earned(GameData.HQ_INCOME)
		if city_hall != null:
			income[f]["owned"] = roundi(income[f]["owned"] * city_hall.trade_mult(f))  # trade licence
	_tally = {"held": held, "owned": owned, "districts": dists, "income": income, "by_district": by_district}
	return _tally


## Districts the family runs.
func districts_owned(family: int) -> int:
	return _tallies()["districts"][family] if family >= 0 and family < GameData.MAX_FAMILIES else 0


func businesses_held(family: int, only_owned := false) -> int:
	if family < 0 or family >= GameData.MAX_FAMILIES:
		return 0
	return _tallies()["owned" if only_owned else "held"][family]


## Businesses held plus a bonus per district run: draws better recruits.
func reputation(family: int) -> int:
	return businesses_held(family) + GameData.REP_PER_DISTRICT * districts_owned(family)


## The family's boss if he is on the street (not dead or in jail).
func boss_of(family: int):
	for u in get_units(family):
		if u.type_id == "boss":
			return u
	return null


## What the family's crew on the street will want at the next payday.
func wages_of(family: int) -> int:
	var total := 0
	for u in get_units(family):
		total += u.wage()
	return total


## Host side: once a day every gangster wants his money. The cheapest are paid
## first; anyone left unpaid may walk out on the family.
func _payday() -> void:
	paydays += 1
	for f in active_families():
		if eliminated[f]:
			continue
		var interest := int(savings[f] * GameData.BANK_INTEREST * GameData.econ)
		savings[f] += interest
		score.add(f, "clean", interest)
		if interest > 0 and f == local_family and not autoplay:
			hud.notify("The bank paid us $%d interest" % interest)
		var crew := get_units(f).filter(func(u): return u.wage() > 0)
		crew.sort_custom(func(a, b): return a.wage() < b.wage())
		var paid := 0
		var unpaid := []
		for u in crew:
			if cash(f) >= u.wage():
				pay(f, u.wage())
				paid += u.wage()
			else:
				unpaid.append(u)
		var walked := []
		for u in unpaid:
			if randf() < GameData.QUIT_CHANCE:
				walked.append(u.display_name())
				quits += 1
				u.arrested = true  # not a death: he just leaves
				u.net_remove()
		if autoplay:
			print("AUTOPLAY: payday %d: %s paid $%d in wages, %d unpaid, %d quit" % [paydays, GameData.FAMILY_SHORT[f], paid, unpaid.size(), walked.size()])
		elif f == local_family:
			if unpaid.is_empty():
				hud.notify("Payday: we paid our crew $%d" % paid)
			elif walked.is_empty():
				hud.notify("Payday: we couldn't pay %d of our crew. They're grumbling." % unpaid.size())
			else:
				hud.notify("Payday: we couldn't pay everyone. %s walked out." % ", ".join(walked))


func specialists(family: int) -> int:
	return get_units(family).filter(func(u): return u.specialty != "").size()


## Best Talk among the family's crew standing inside precinct `i`, or 0.
func best_talk_in_precinct(family: int, i: int) -> int:
	var best := 0
	if police.is_state(i):
		# The State Police chief: whoever of ours is near him does the talking.
		var chief = police.chief_of(i)
		for u in get_units(family):
			if u.position.distance_to(chief.position) <= GameData.LOOKOUT_NEAR:
				best = maxi(best, u.skill(GameData.TALK))
		return best
	var rect: Rect2 = police.precinct_rect(i)
	for u in get_units(family):
		if rect.has_point(u.position):
			best = maxi(best, u.skill(GameData.TALK))
	return best


## Which Numbers and Gambling dens get liquor from a Distillery of their own
## family. Every running Distillery supplies GameData.DISTILLERY_SUPPLIES dens,
## open dens first and the best paying ones first. Worked out from what every
## peer already knows about the lots, so host and clients agree.
func refresh_supply() -> void:
	var stills := {}
	var dens := []
	for l in backlots:
		l.set_runners(runners_for(l))
		if l.kind == "distillery" and l.is_running():
			stills[l.owner_family] = stills.get(l.owner_family, 0) + GameData.DISTILLERY_SUPPLIES
		elif l.needs_supply():
			dens.append(l)
		else:
			l.set_supply(0)
	dens.sort_custom(func(a, b):
		if a.is_running() != b.is_running():
			return a.is_running()
		var ia: float = a.base_income()
		var ib: float = b.base_income()
		if ia != ib:
			return ia > ib
		return a.index < b.index)
	for l in dens:
		var left: int = stills.get(l.owner_family, 0)
		l.set_supply(1 if left > 0 else -1)
		if left > 0:
			stills[l.owner_family] = left - 1


## Businesses the den's family holds in its district outside the den's own
## block: the shops where a Numbers Den's runners sell tickets.
func runners_for(l) -> int:
	return runners_if_opened(l.owner_family, l) if l.has_runners() else 0


## Runners a Numbers Den opened by family f on lot l would have now.
func runners_if_opened(f: int, l) -> int:
	if f < 0 or f >= GameData.MAX_FAMILIES:
		return 0
	var by_district: Array = _tallies()["by_district"]
	if l.district < 0 or l.district >= by_district.size():
		return 0
	return maxi(0, by_district[l.district][f] - l.held_count(f))


## Host side, each evening: every running Gambling Den draws its luck for
## the next 24 hours, and its family hears about a lucky or unlucky night.
func roll_luck() -> void:
	for l in backlots:
		if not l.has_high_rollers():
			continue
		if not l.is_running():
			l.set_luck(0)
			continue
		var r := randf()
		var v := 1 if r < GameData.LUCKY_CHANCE else (2 if r < GameData.LUCKY_CHANCE + GameData.UNLUCKY_CHANCE else 0)
		l.set_luck(v)
		var where: String = districts[l.district].district_name
		if v == 1:
			_money_note(l.owner_family, "Lucky night at our Gambling Den in %s: it pays %d times as much until tomorrow evening." % [where, roundi(GameData.LUCKY_MULT)])
		elif v == 2:
			_money_note(l.owner_family, "A high roller broke the bank at our Gambling Den in %s: it loses money every hour until tomorrow evening." % where)
		if autoplay and v != 0:
			print("AUTOPLAY: %s Gambling Den in %s has a %s night ($%d/h)" % [GameData.FAMILY_SHORT[l.owner_family], where, "lucky" if v == 1 else "unlucky", l.income_per_hour()])


## Dens of the family that no Distillery supplies.
func unsupplied_dens(family: int) -> int:
	return backlots.filter(func(l): return l.owner_family == family and l.supply < 0).size()


## Illegal operations the family runs (built, whether open or not).
func operations_of(family: int) -> int:
	return backlots.filter(func(l): return l.kind != "" and l.owner_family == family).size()


## Blocks where the family holds all eight buildings.
func blocks_held(family: int) -> int:
	return backlots.filter(func(l): return l.holder() == family).size()


## Gangsters inside a business right now.
func units_inside(b) -> Array:
	return get_units().filter(func(u): return u.inside == b)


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


## Send gangsters into a business to take it over.
func issue_enter(units: Array, b) -> void:
	for u in units:
		u.command_enter(b)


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


## Our crew went out of sight (into a building or the HQ). Selected crew
## drop out of the selection for now and rejoin it when they come out.
func on_unit_entered(u) -> void:
	if selected.has(u):
		u.reselect = true
	selected.erase(u)
	u.selected = false


func on_unit_left(u) -> void:
	if u.reselect and u.family == local_family and is_instance_valid(u) and u.hp > 0.0:
		u.reselect = false
		if not selected.has(u):
			selected.append(u)
			u.selected = true


func on_hid_in_hq(u) -> void:
	on_unit_entered(u)
	if hud != null and u.family == local_family and u.type_id == "boss":
		hud.notify("The boss is inside the headquarters, out of harm's way. [%s] brings him out." % Keys.hint("boss_hq"))


## Whether family f's boss is hiding in the HQ. Clients only see that he is
## out of sight right where the HQ stands.
func boss_in_hq(f: int) -> bool:
	var boss = boss_of(f)
	if boss == null or hqs[f] == null:
		return false
	if is_authority:
		return boss.in_hq
	return not boss.visible and boss._net_pos.distance_to(hqs[f].position) < 2.0


## The boss hides in the HQ, or steps out again if he is already in there.
func request_boss_hq() -> void:
	if is_authority:
		_do_boss_hq(local_family)
	else:
		_net_boss_hq.rpc_id(1)


func _do_boss_hq(f: int) -> void:
	var boss = boss_of(f)
	if boss == null:
		return
	if boss.in_hq:
		boss.leave_building()
		boss.command_stop()
		if f == local_family:
			set_selection([boss])
	elif hqs[f] == null or hqs[f].hp <= 0.0:
		if f == local_family:
			hud.notify("The headquarters is gone: the boss has nowhere to hide")
	else:
		boss.command_enter_hq()


## Crew hiding in family f's HQ. Clients only see who is out of sight right
## where the HQ stands.
func units_in_hq(f: int) -> Array:
	if hqs[f] == null:
		return []
	if is_authority:
		return get_units(f).filter(func(u): return u.in_hq)
	return get_units(f).filter(func(u): return not u.visible and u._net_pos.distance_to(hqs[f].position) < 2.0)


func request_enter_hq(units: Array) -> void:
	if is_authority:
		for u in units:
			u.command_enter_hq()
	else:
		_net_enter_hq.rpc_id(1, _ids(units))


@rpc("any_peer", "call_remote", "reliable")
func _net_enter_hq(ids: PackedInt32Array) -> void:
	var f := _sender_family()
	if f >= 0:
		for u in _own_units(f, ids):
			u.command_enter_hq()


## Everyone hiding in the HQ steps out and is selected.
func request_leave_hq() -> void:
	if is_authority:
		_do_leave_hq(local_family)
	else:
		_net_leave_hq.rpc_id(1)


func _do_leave_hq(f: int) -> void:
	_do_leave_hq_units(f, get_units(f))


@rpc("any_peer", "call_remote", "reliable")
func _net_leave_hq() -> void:
	var f := _sender_family()
	if f >= 0:
		_do_leave_hq(f)


## Crew picked in the HQ list (local only). Click a name to pick it,
## Shift+click to add more; "picked_out" sends just those out.
var hq_picked: Array = []


## Pick a unit in the HQ list. Without add, it becomes the only pick (a
## second click on the only pick clears it); with add (Shift), it toggles.
func pick_in_hq(u, add: bool) -> void:
	_prune_hq_picked()
	if add:
		if hq_picked.has(u):
			hq_picked.erase(u)
		else:
			hq_picked.append(u)
	elif hq_picked.size() == 1 and hq_picked[0] == u:
		hq_picked.clear()
	else:
		hq_picked = [u]


func _prune_hq_picked() -> void:
	var inside := units_in_hq(local_family)
	hq_picked = hq_picked.filter(func(u): return is_instance_valid(u) and inside.has(u))


## Only the picked crew step out of the HQ and are selected.
func request_leave_hq_picked() -> void:
	_prune_hq_picked()
	if hq_picked.is_empty():
		if hud != null and not units_in_hq(local_family).is_empty():
			hud.notify("Pick crew in the HQ list first (click a name, Shift+click to add more), or [%s] sends everyone out." % Keys.hint("all_out"))
		return
	request_leave_hq_units(hq_picked)
	hq_picked = []


## These crew (and only these) step out of the HQ.
func request_leave_hq_units(units: Array) -> void:
	if is_authority:
		_do_leave_hq_units(local_family, units)
	else:
		_net_leave_hq_units.rpc_id(1, _ids(units))


func _do_leave_hq_units(f: int, units: Array) -> void:
	var out := []
	for u in units:
		if is_instance_valid(u) and u.family == f and u.in_hq:
			u.leave_building()
			u.command_stop()
			out.append(u)
	if f == local_family and not out.is_empty():
		set_selection(out)


@rpc("any_peer", "call_remote", "reliable")
func _net_leave_hq_units(ids: PackedInt32Array) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_leave_hq_units(f, _own_units(f, ids))


## Switch our HQ's repair mode on or off.
func request_repair_hq() -> void:
	var h = hqs[local_family]
	if h == null or game_over or eliminated[local_family]:
		return
	if h.hp <= 0.0:
		hud.notify("The headquarters has burned down. There is nothing left to repair.")
		return
	if not h.repairing and h.hp >= HQ.MAX_HP:
		hud.notify("The headquarters is in one piece. Nothing to repair.")
		return
	if not h.repairing and cash(local_family) <= 0:
		hud.notify("We have no money to pay for repairs.")
		return
	if is_authority:
		set_hq_repair(local_family, not h.repairing)
	else:
		_net_repair_hq.rpc_id(1, not h.repairing)


@rpc("any_peer", "call_remote", "reliable")
func _net_repair_hq(on: bool) -> void:
	var f := _sender_family()
	if f >= 0:
		set_hq_repair(f, on)


## Authority side: turn family f's HQ repairs on or off.
func set_hq_repair(f: int, on: bool) -> void:
	var h = hqs[f]
	if h == null or h.hp <= 0.0:
		return
	h.repairing = on and h.hp < HQ.MAX_HP
	h.queue_redraw()
	if autoplay:
		print("AUTOPLAY: %s HQ repair %s at %.0fs (hp %.0f)" % [GameData.FAMILY_SHORT[f], "on" if h.repairing else "off", match_time, h.hp])


## Authority side: an HQ's repairs stopped by themselves.
func on_hq_repair_done(f: int, finished: bool) -> void:
	if autoplay:
		print("AUTOPLAY: %s HQ repair %s at %.0fs" % [GameData.FAMILY_SHORT[f], "finished" if finished else "stopped, out of money", match_time])
	if f == local_family:
		hud.notify("The headquarters is fully repaired." if finished else "Repairs stopped: we ran out of money.")


@rpc("any_peer", "call_remote", "reliable")
func _net_boss_hq() -> void:
	var f := _sender_family()
	if f >= 0:
		_do_boss_hq(f)


## Someone was killed at `p` (host only): leave a mark there for everyone.
func add_kill_mark(p: Vector2) -> void:
	if not is_authority:
		return
	_put_kill_mark(p, total_hours())
	if multiplayer.has_multiplayer_peer() and multiplayer.get_peers().size() > 0:
		_net_kill_mark.rpc(p, total_hours())


@rpc("authority", "call_remote", "reliable")
func _net_kill_mark(p: Vector2, at: float) -> void:
	_put_kill_mark(p, at)


func _put_kill_mark(p: Vector2, at: float) -> void:
	kill_marks.append({"pos": p, "at": at})
	if kill_layer != null:
		kill_layer.queue_redraw()


func _prune_kill_marks() -> void:
	var now := total_hours()
	while not kill_marks.is_empty() and now - float(kill_marks[0]["at"]) >= GameData.KILL_MARK_HOURS:
		kill_marks.pop_front()


## Host side: someone shot a gangster or a cop dead (arrests don't count).
func on_unit_killed(u, from) -> void:
	if not is_authority or from == null or not is_instance_valid(from):
		return
	var f = from.get("family")
	if f is int and f >= 0 and f < GameData.MAX_FAMILIES and f != u.family:
		score.add_type(f, "kills", Score.kind_of(u))


func on_unit_died(u) -> void:
	if is_authority and not week.is_empty():
		if u.family == GameData.POLICE:
			week["cops_dead"] += 1
		elif u.family >= 0 and not eliminated[u.family]:
			week["dead"][u.family] += 1
		if u.family >= 0 and u.family < GameData.MAX_FAMILIES and not eliminated[u.family]:
			score.add_type(u.family, "deaths", Score.kind_of(u))
	selected.erase(u)
	_units_by_id.erase(u.net_id)
	if is_authority and u.type_id == "boss" and not u.arrested and u.family >= 0 and u.family < GameData.MAX_FAMILIES:
		boss_dead[u.family] = true


## Test switch (--bank-test): 10 s in, every family gets $6000 of dirty
## money, walks a gangster to the nearest bank, buys its manager and
## deposits $1000 of clean cash. Hourly lines then show the laundering.
func _start_bank_test() -> void:
	_bank_test = false
	for f in active_families():
		dirty[f] += 6000
		var u = boss_of(f)
		var k = banks[0]
		for b in banks:
			if b.door().distance_to(u.position) < k.door().distance_to(u.position):
				k = b
		for g in get_units(f):
			if g.type_id != "boss":
				u = g
				break
		u.position = k.door()
		var errs := [_do_bank(f, k.index, "deal"), _do_bank(f, k.index, "deposit")]
		print("AUTOPLAY: bank test: %s at %s: deal '%s', deposit '%s'; %s" % [GameData.FAMILY_SHORT[f], k.bank_name, errs[0], errs[1], save_summary()])


## Test switch (--ally-takeover-test, needs an ally, e.g. --teams=0,0,1,1):
## hand one shop to our ally, try to take it over with nobody inside (must
## fail), send a gangster in, then take it over (must become ours).
func _step_ally_test() -> void:
	var st := _ally_test_state
	if st.is_empty():
		var ally := -1
		for f in active_families():
			if f != local_family and teams[f] == teams[local_family]:
				ally = f
				break
		var crew = null
		for u in get_units(local_family):
			if u.type_id != "boss" and not u.is_inside() and not u.in_hq:
				crew = u
				break
		if ally < 0 or crew == null:
			print("AUTOPLAY: ally takeover test: no ally (%d) or no crew" % ally)
			get_tree().quit()
			return
		var b = null
		for x in businesses:
			if x.owner_family == GameData.NEUTRAL and (b == null or x.distance_to(crew.position) < b.distance_to(crew.position)):
				b = x
		b.set_owner_family(ally, Business.Status.OWNED)
		select_business(b)
		takeover_selected()
		print("AUTOPLAY: ally takeover test: %s holds %s; empty try -> owner %s, error '%s'" % [GameData.FAMILY_SHORT[ally], b.business_name, b.owner_family, b.ally_takeover_error(local_family)])
		crew.command_enter(b)
		st.merge({"b": b, "crew": crew, "ally": ally, "until": match_time + 90.0})
		return
	var b = st["b"]
	if b.inside[local_family] > 0:
		select_business(b)
		takeover_selected()
		await get_tree().process_frame
		print("AUTOPLAY: ally takeover test: with crew inside -> owner %s (we are %d), status %d, control %d, lot holds %d" % [b.owner_family, local_family, b.status, int(b.control), backlots[b.block].held_count(local_family)])
		_ally_test = false
		get_tree().quit()
	elif match_time > st["until"]:
		print("AUTOPLAY: ally takeover test: crew never got inside")
		get_tree().quit()


## Test switch (--den-test): hands the first family a whole district, the
## richest and the poorest block it can find, and compares a Numbers Den with
## a Gambling Den on each (runners, high rollers), then draws nights of luck.
## --earnings-test (with --earnings-hidden): a Thug learns only the
## buildings right by him, a Lookout a whole block round him.
func _run_earnings_test() -> void:
	_earnings_test = false
	var lf := local_family
	var shown := func(): return businesses.filter(func(b): return b.earnings_shown()).size()
	print("AUTOPLAY: earnings test: hidden %s, %d of %d buildings show earnings at the start" % [Net.earnings_hidden(), shown.call(), businesses.size()])
	# Pick an unscouted building far from everyone.
	var target = null
	for b in businesses:
		if not b.earnings_shown() and b.owner_family == GameData.NEUTRAL:
			target = b
			break
	if target == null:
		print("AUTOPLAY: earnings test: nothing hidden to scout")
		return
	var before: int = shown.call()
	var thug = spawn_unit(lf, "thug", target.door())
	await get_tree().create_timer(0.5).timeout
	print("AUTOPLAY: earnings test: thug at %s's door -> shows %s, %d new buildings known" % [target.business_name, target.earnings_shown(), shown.call() - before])
	thug.queue_free()
	var far = null
	for b in businesses:
		if not b.earnings_shown() and b.owner_family == GameData.NEUTRAL and b.center().distance_to(target.center()) > 1500.0:
			far = b
			break
	before = shown.call()
	var lk = spawn_unit(lf, "lookout", far.door())
	await get_tree().create_timer(0.5).timeout
	print("AUTOPLAY: earnings test: lookout at %s's door -> shows %s, %d new buildings known" % [far.business_name, far.earnings_shown(), shown.call() - before])
	var err := save_to("quick")
	print("AUTOPLAY: earnings test: quick save '%s', known %d" % [err, businesses.filter(func(b): return b.earnings_known).size()])
	center_camera(far.center())


func _run_den_test() -> void:
	_den_test = false
	var f: int = active_families()[0]
	money[f] += 50000
	var by_wealth := backlots.duplicate()
	by_wealth.sort_custom(func(a, b): return a.wealth > b.wealth)
	var rich = by_wealth[0]
	var poor = by_wealth[-1]
	for l in [rich, poor]:
		for b in businesses:
			if b.block == l.index:
				b.set_owner_family(f, Business.Status.OWNED)
		l.recompute()
		print("AUTOPLAY: den test: %s wealth %.1f, runners if opened %d: Numbers $%d, Gambling $%d (before liquor and the clock)" % [
			districts[l.district].district_name, l.wealth, runners_if_opened(f, l), l.value_of("numbers", runners_if_opened(f, l)), l.value_of("gambling", 0)])
	# Now take the rest of the rich block's district too.
	for b in businesses:
		if b.district == rich.district:
			b.set_owner_family(f, Business.Status.OWNED)
	_tally = {}
	print("AUTOPLAY: den test: whole %s held, runners if opened %d: Numbers $%d vs Gambling $%d" % [
		districts[rich.district].district_name, runners_if_opened(f, rich), rich.value_of("numbers", runners_if_opened(f, rich)), rich.value_of("gambling", 0)])
	print("AUTOPLAY: den test: build numbers '%s' on %s, gambling '%s' on %s" % [_do_build(f, rich.index, "numbers"), districts[rich.district].district_name, _do_build(f, poor.index, "gambling"), districts[poor.district].district_name])
	for l in [rich, poor]:
		# As if a racketeer had run them for a day already: full takings.
		l.staffed = true
		l.startup = 1.0
	refresh_supply()
	print("AUTOPLAY: den test: Numbers runners %d supply %d -> $%d/h; poor Gambling x%.2f supply %d -> $%d/h" % [rich.runners, rich.supply, rich.income_per_hour(), poor.high_roller_mult(), poor.supply, poor.income_per_hour()])
	var counts := [0, 0, 0]
	var total := 0
	for i in 200:
		roll_luck()
		counts[poor.luck] += 1
		total += poor.income_per_hour()
	print("AUTOPLAY: den test: 200 nights ordinary/lucky/unlucky %s, average $%d/h" % [counts, total / 200])
	poor.set_luck(2)
	_tally = {}
	var m0: float = money[f]
	dirty[f] = 0.0
	_on_hour()
	print("AUTOPLAY: den test: unlucky hour with no dirty cash: dirty %.0f, clean %.0f -> %.0f (den $%d/h)" % [dirty[f], m0, money[f], poor.income_per_hour()])
	print("AUTOPLAY: den test: pack/unpack luck %d" % ((poor.pack() >> 16) & 3))
	get_tree().quit()


## Test switch (--politics-test): lists the wards, then walks one gangster
## of the first two families to the mayors and the governor and tries every
## City Hall action, an election and a tip-off, printing what happened.
func _run_politics_test() -> void:
	_politics_test = false
	var ch = city_hall
	print("AUTOPLAY: politics: map %s, %d precincts, %d wards" % [GameData.map_size_name(GameData.map_size), police.precincts.size(), ch.wards.size()])
	for w in ch.wards.size():
		print("AUTOPLAY: politics: %s = %s, %s lives above %s" % [ch.wards[w]["name"], ch.ward_precincts_text(w), ch.official_name(w), ch.official(w).home_business.business_name])
	print("AUTOPLAY: politics: %s lives above %s; City Hall %s, State House %s" % [ch.official_name(-1), ch.official(-1).home_business.business_name, ch.hall_rect, ch.state_rect])
	var fams: Array = active_families().slice(0, 2)
	var a: int = fams[0]
	var b: int = fams[1]
	for f in fams:
		money[f] += 40000
		dirty[f] += 40000
	var ua = get_units(a).filter(func(u): return u.type_id != "boss")[0]
	var ub = get_units(b).filter(func(u): return u.type_id != "boss")[0]
	ua.position = ch.official(0).position
	print("AUTOPLAY: politics: %s mayor 0 bribe: '%s' (cost was %d) covers p%d=%s" % [GameData.FAMILY_SHORT[a], _do_city(a, "bribe", 0), ch.bribe_cost(0, a), ch.wards[0]["precincts"][0], police.covers(ch.wards[0]["precincts"][0], a)])
	ub.position = ch.official(0).position
	print("AUTOPLAY: politics: %s buys mayor 0 away for %d: '%s', payroll now %d" % [GameData.FAMILY_SHORT[b], ch.bribe_cost(0, b), _do_city(b, "bribe", 0), ch.wards[0]["payroll"]])
	ua.position = ch.official(-1).position
	print("AUTOPLAY: politics: %s governor bribe for %d: '%s'; covers every precinct: %s" % [GameData.FAMILY_SHORT[a], ch.bribe_cost(-1, a), _do_city(a, "bribe", -1), range(police.precincts.size()).all(func(i): return police.covers(i, a))])
	ua.position = ch.hall_door()
	var before: int = income_breakdown(a)["owned"]
	print("AUTOPLAY: politics: permits '%s' '%s'; trade mult %.2f buyout mult %.2f (owned income %d)" % [_do_city(a, "permit", 0), _do_city(a, "permit", 1), ch.trade_mult(a), ch.buyout_mult(a), before])
	print("AUTOPLAY: politics: campaign '%s' '%s' votes ward0 %d" % [_do_city(a, "campaign", 0), _do_city(a, "campaign", 0), ch.votes(0, a)])
	ub.position = ch.hall_door()
	print("AUTOPLAY: politics: %s campaign far from... '%s'" % [GameData.FAMILY_SHORT[b], _do_city(b, "campaign", 1 if ch.wards.size() > 1 else 0)])
	ch._hold_elections()
	print("AUTOPLAY: politics: after election ward0 payroll %d elected %s; %s tries to buy: '%s'" % [ch.wards[0]["payroll"], ch.wards[0]["elected"], GameData.FAMILY_SHORT[b], ch.bribe_error(0, b)])
	print("AUTOPLAY: politics: next election at hour %d (now %.1f)" % [ch.next_election_hour(), total_hours()])
	# A tip-off on a racket of b's, then one on a racket nobody covers.
	var lot = null
	for l in backlots:
		if l.kind == "":
			lot = l
			break
	lot.owner_family = b
	lot.kind = "numbers"
	lot.owner_family = a
	print("AUTOPLAY: politics: %s tips on %s racket (governor pays): '%s' raids %d" % [GameData.FAMILY_SHORT[b], GameData.FAMILY_SHORT[a], _do_city(b, "tip", lot.index), police.raids.size()])
	ch.governor["payroll"] = GameData.NEUTRAL
	ch.tip_wait[b] = 0.0
	for w in ch.wards.size():
		ch.wards[w]["payroll"] = GameData.NEUTRAL
	police.precincts[police.precinct_at(lot.center())]["payroll"] = GameData.NEUTRAL
	print("AUTOPLAY: politics: uncovered tip: '%s' raids %d; again: '%s'" % [_do_city(b, "tip", lot.index), police.raids.size(), _do_city(b, "tip", lot.index)])
	var save := make_save()
	print("AUTOPLAY: politics: save has city_hall %s" % str(save["city_hall"]).substr(0, 160))
	# Sight: a lookout next to an official's home learns it.
	var lk = spawn_unit(local_family, "lookout", ch.official(1 if ch.wards.size() > 1 else 0).house)
	_update_sight()
	print("AUTOPLAY: politics: lookout at mayor's home -> known %s; chief 0 seen %s" % [ch.official(1 if ch.wards.size() > 1 else 0).home_known_by(local_family), police.chiefs[0].seen])
	lk.hp = 0.0
	select_hall("hall", 0)
	hud._update_business_panel()
	print("AUTOPLAY: politics: hall panel: %s | %s" % [hud._biz_title.text, hud._biz_info.text.replace("\n", " / ")])
	for r in hud._hall_rows:
		print("AUTOPLAY: politics:   %s [%s] [%s]" % [r[0].text, r[1].text, r[2].text])
	select_hall("state")
	hud._update_business_panel()
	print("AUTOPLAY: politics: state panel: %s | %s [%s]" % [hud._biz_title.text, hud._biz_info.text.replace("\n", " / "), hud._biz_button.text])
	get_tree().quit(0)


## Test switch (--deselect-test): click a shop, a bank, a lot and our HQ
## twice each; the second click must clear the selection. Then select each
## again and click the empty street: that must clear it too.
func _run_deselect_test() -> void:
	_deselect_test = false
	var spots := [["shop", businesses[0].center()], ["bank", banks[0].center()],
			["lot", backlots[0].rect.get_center()], ["hq", hqs[local_family].position]]
	for s in spots:
		_finish_selection(s[1], false)
		var first := _anything_selected()
		_finish_selection(s[1], false)
		print("AUTOPLAY: deselect test: %s first click selected=%s, second click selected=%s" % [s[0], first, _anything_selected()])
	var street := Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0)
	for s in spots:
		_finish_selection(s[1], false)
		var first := _anything_selected()
		_finish_selection(street, false)
		print("AUTOPLAY: deselect test: %s selected=%s, after street click selected=%s" % [s[0], first, _anything_selected()])
	get_tree().quit()


## Test switch (--wheel-test): turn the mouse wheel over the hire panel and
## over the open map, through the normal input path. Only the map turn may zoom.
## Needs a real window size (xvfb-run): headless windows are 64x64 px.
func _run_wheel_test() -> void:
	_wheel_test = false
	var panel: Control = hud._hire_panel
	var spots := [["hire panel", panel.get_global_rect().get_center()],
			["map", get_viewport().get_visible_rect().get_center()]]
	for s in spots:
		var move := InputEventMouseMotion.new()
		move.position = s[1]
		move.global_position = s[1]
		get_viewport().push_input(move)
		await get_tree().process_frame  # hover is worked out on the next frame, as with a real mouse
		await get_tree().process_frame
		var before := camera.zoom.x
		for i in 5:
			for pressed in [true, false]:
				var wheel := InputEventMouseButton.new()
				wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
				wheel.pressed = pressed
				wheel.position = s[1]
				wheel.global_position = s[1]
				get_viewport().push_input(wheel)
		var hovered := get_viewport().gui_get_hovered_control()
		print("AUTOPLAY: wheel test: over %s, under mouse %s, zoom %.3f -> %.3f" % [s[0], hovered.get_class() if hovered else "nothing", before, camera.zoom.x])
	get_tree().quit()


## Test switch (--sound-test): click a gangster, the boss, give orders and
## click each kind of building; print which sound each one played.
func _run_clock_test() -> void:
	var speed := float(_clock_test)
	_clock_test = ""
	print("AUTOPLAY: clock test at %.0fs, %s game hours in, speed %s -> %s" % [match_time, game_hours, clock_speed, speed])
	set_clock_speed(speed)
	if is_authority:
		var err := save_to("3")
		print("AUTOPLAY: clock test save: %s" % (err if err != "" else "ok"))


func _run_sound_test() -> void:
	_sound_test = false
	var crew = null
	for u in get_units(local_family):
		if u.type_id != "boss" and not u.is_inside():
			crew = u
			break
	var boss = boss_of(local_family)
	var steps := []
	if crew != null:
		steps.append(["click gangster", func(): _finish_selection(crew.position, false)])
		steps.append(["order move", func(): _order_at(crew.position + Vector2(40, 0), false)])
		steps.append(["order attack-move", func(): _order_at(crew.position + Vector2(40, 0), true)])
		steps.append(["order into a shop", func(): _order_at(businesses[0].center(), false)])
		steps.append(["order home", func(): _order_at(hqs[local_family].position, false)])
	if boss != null:
		steps.append(["select boss", func(): select_boss()])
		steps.append(["boss move", func(): _order_at(boss.position + Vector2(30, 0), false)])
	steps.append(["click shop", func(): clear_selection(); _finish_selection(businesses[3].center(), false)])
	steps.append(["click bank", func(): clear_selection(); _finish_selection(banks[0].center(), false)])
	steps.append(["click lot", func(): clear_selection(); _finish_selection(backlots[0].rect.get_center(), false)])
	steps.append(["click our HQ", func(): clear_selection(); _finish_selection(hqs[local_family].position, false)])
	for s in steps:
		Sfx.last_played = ""
		Sfx._voice_at = -10.0
		s[1].call()
		print("AUTOPLAY: sound test: %s -> %s" % [s[0], Sfx.last_played if Sfx.last_played != "" else "(silent)"])
	print("AUTOPLAY: sound test: street running=%s darkness=%.2f" % [Sfx.street_running(), darkness()])
	get_tree().quit()


func _anything_selected() -> bool:
	return hq_selected or selected_business != null or selected_bank != null or selected_lot != null \
			or selected_precinct >= 0 or prison_selected or not selected.is_empty()


## Test switch (--guard-test=N): 2 s in we hold a building and post N fresh
## gangsters inside as guards; 3 rival gangsters then walk in to take it.
## Prints who is inside, the meter and the owner every 2 s, and at 50 s
## calls the guards out.
func _run_guard_test() -> void:
	var st := _guard_test_state
	var f := local_family
	var r := 1 if f != 1 else 0
	if st.is_empty():
		if match_time < 2.0:
			return
		var b = null
		for x in businesses:
			if x.owner_family == GameData.NEUTRAL and x.position.distance_to(hqs[f].position) > 600.0:
				b = x
				break
		b.set_owner_family(f)
		b.control = 100.0
		st["b"] = b
		st["guards"] = []
		st["rivals"] = []
		for i in _guard_test:
			var g = spawn_unit(f, "thug", Nav.nearest_walkable(b.door() + Vector2(i * 12.0, 0)))
			st["guards"].append(g)
		request_enter(st["guards"], b)
		money[f] += 5000
		var before := cash(f)
		for i in _hired_guards:
			_do_hire_guard(f, b.index)
		st["guards"].append_array(units_inside(b).filter(func(u): return u.type_id == "guard"))
		print("AUTOPLAY: guard test: hired %d guards for $%d (%s, max %d), wage $%d/day each" % [b.guards, int(before - cash(f)), guard_error(f, b), GameData.MAX_GUARDS, GameData.wage_of("guard", GameData.GUARD_SKILLS)])
		st["next"] = match_time
		st["phase"] = 0
		print("AUTOPLAY: guard test: %s held by %s, %d guards sent in" % [b.business_name, GameData.FAMILY_SHORT[f], _guard_test])
		return
	var b = st["b"]
	if st["phase"] == 0 and match_time >= 6.0:
		st["phase"] = 1
		for i in 3:
			var u = spawn_unit(r, "thug", Nav.nearest_walkable(b.door() + Vector2(0, 200.0 + i * 12.0)))
			st["rivals"].append(u)
			u.command_enter(b)
		print("AUTOPLAY: guard test: 3 %s gangsters head for the door" % GameData.FAMILY_SHORT[r])
	if match_time >= st["next"]:
		st["next"] = match_time + 2.0
		var gs: Array = st["guards"].filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
		var rs: Array = st["rivals"].filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
		print("AUTOPLAY: guard test %.0fs: guards alive %d (%s), rivals alive %d (%s), inside %s, owner %s, meter %s %d, contested %s" % [
			match_time, gs.size(), ", ".join(gs.map(func(u): return "%s %d hp" % [u.activity_text(), ceili(u.hp)])),
			rs.size(), ", ".join(rs.map(func(u): return "%s %d hp" % [u.activity_text(), ceili(u.hp)])),
			str(units_inside(b).map(func(u): return "%s %s" % [GameData.FAMILY_SHORT[u.family], u.type_id])), GameData.FAMILY_SHORT[b.owner_family] if b.owner_family >= 0 else "nobody",
			GameData.FAMILY_SHORT[b.control_family] if b.control_family >= 0 else "-", int(b.control), b.contested])
	if st["phase"] == 1 and match_time >= 50.0:
		st["phase"] = 2
		select_business(b)
		guards_out_selected()
		print("AUTOPLAY: guard test: called guards out, %d selected, %d of ours still inside" % [selected.size(), units_inside(b).filter(func(u): return u.family == f).size()])
	if match_time >= 56.0:
		_guard_test = -1
		get_tree().quit()


## Test switch (--hq-pick-test): 5 s in, our whole crew hides in the HQ,
## we pick two of them (click, Shift+click, Shift+click a third and again
## to unpick it) and send only those out. Also reports whether rival HQs
## we haven't found show as an ordinary shop.
func _run_hq_pick_test() -> void:
	_hq_pick_test = false
	var f := local_family
	for u in get_units(f):
		u._go_into_hq(hqs[f])
	var inside := units_in_hq(f)
	pick_in_hq(inside[0], false)
	pick_in_hq(inside[1], true)
	pick_in_hq(inside[2], true)
	pick_in_hq(inside[2], true)
	var picked: Array = hq_picked.map(func(u): return u.display_name())
	request_leave_hq_picked()
	print("AUTOPLAY: hq pick test: %d inside, picked %s, %d stepped out (%s selected), %d still inside" % [
		inside.size(), str(picked), inside.size() - units_in_hq(f).size(), str(selected.map(func(u): return u.display_name())), units_in_hq(f).size()])
	for h in hqs:
		if h != null and h.family != f:
			h._show_disguise()
			print("AUTOPLAY: %s HQ: known %s, looks like a shop: %s (%s)" % [GameData.FAMILY_SHORT[h.family], knows_hq(f, h.family), h._disguise.visible, h._disguise.business_name])
			var fake = disguise_at(h.position)
			if fake != null:
				_finish_selection(h.position, false)
				print("AUTOPLAY: clicking it shows the shop panel for %s (block %d, %s); buy-out says: %s" % [
					selected_business.business_name if selected_business != null else "nothing", fake.block, fake.status_text(), fake.takeover_error(f, legal_cash(f))])
				select_business(null)


## Test switch (--crowd-test): eight gangsters stand bunched up on a
## sidewalk and one more walks past them along it (--crowd-test-cops: a
## four-cop patrol in its usual formation does). Prints how long the walk
## took, how far the crowd got pushed, how far into the road the walkers
## went and whether everybody ended up back on the sidewalk.
func _run_crowd_test() -> void:
	if _crowd.is_empty():
		var f: int = active_families()[0]
		var b := Nav.block_rect(GameData.COLS / 2, GameData.ROWS / 2)
		var y: float = b.position.y + Nav.LANE
		var mid := Vector2(b.position.x + b.size.x / 2.0, y)
		var crowd := []
		for i in 8:
			var u = spawn_unit(f, "thug", Nav.nearest_walkable(mid + Vector2((i % 4) * 14.0 - 21.0, (i / 4) * 6.0)))
			crowd.append(u)
		var walkers := []
		var goals := []
		if "--crowd-test-cops" in OS.get_cmdline_user_args():
			for k in 4:
				var off := Vector2((k % 2) * 24.0 - 12.0, (k / 2) * 24.0 - 12.0)
				walkers.append(spawn_unit(GameData.POLICE, "cop", Nav.nearest_walkable(mid - Vector2(130, 0) + off)))
				goals.append(mid + Vector2(130, 0) + off)
		else:
			walkers.append(spawn_unit(f, "thug", mid - Vector2(130, 0)))
			goals.append(mid + Vector2(130, 0))
		_crowd = {"crowd": crowd, "start": [], "walkers": walkers, "goals": goals, "t0": match_time, "depth": 0.0, "done": -1.0}
		print("CROWD: %d %s set off, 260 px along a sidewalk past 8 standing gangsters" % [walkers.size(), "cops" if walkers[0].family == GameData.POLICE else "gangster"])
		return
	var ws: Array = _crowd["walkers"]
	var t: float = match_time - _crowd["t0"] - 1.0
	if t < 0.0:
		return  # let the crowd settle first
	if _crowd["start"].is_empty():
		_crowd["start"] = _crowd["crowd"].map(func(u): return u.position)
		for k in ws.size():
			if ws[k].family == GameData.POLICE:
				ws[k].command_attack_move(_crowd["goals"][k])  # as patrols are sent
			else:
				ws[k].command_move(_crowd["goals"][k])
	var all_there := true
	for k in ws.size():
		var w = ws[k]
		if not Nav.walkable(w.position):
			_crowd["depth"] = maxf(_crowd["depth"], Nav._road_depth(w.position.y, GameData.BLOCK.y))
		if w.position.x < _crowd["start"].reduce(func(m, q): return maxf(m, q.x), -INF) + 2.0 * w.radius + 10.0:
			all_there = false  # not past the crowd yet
	if _crowd["done"] < 0.0 and all_there:
		_crowd["done"] = t
	if t >= 14.0 or (_crowd["done"] >= 0.0 and t >= _crowd["done"] + 3.0):
		var moved := 0.0
		var on_road := 0
		for i in _crowd["crowd"].size():
			var u = _crowd["crowd"][i]
			moved = maxf(moved, u.position.distance_to(_crowd["start"][i]))
			if not Nav.walkable(u.position):
				on_road += 1
		for w in ws:
			if not Nav.walkable(w.position):
				on_road += 1
		var w0 = ws[0]
		print("CROWD: walkers all past the crowd after %s (unhindered ~%.1f s to the goal); went %.0f px into the road; crowd pushed up to %.0f px; %d left on the road" % [
			"%.1f s" % _crowd["done"] if _crowd["done"] >= 0.0 else "NEVER (14 s)", 260.0 / (w0.stats["speed"] * GameData.MOVE_SPEED * w0.pace()),
			_crowd["depth"], moved, on_road])
		_crowd_test = false
		get_tree().quit()


## Test switch (--hitman-test): 20 s in, the first family hires its hitman
## off the HQ and sends him after the nearest police chief; the second
## family's hitman goes after the first family's boss.
func _run_hq_burn_test() -> void:
	var fams := active_families()
	var victim: int = fams[1]
	var me: int = fams[0]
	if _hq_burn_test == 1:
		_hq_burn_test = 2
		var before := businesses.size()
		var ring_before: int = backlots[hqs[victim]._disguise.block].ring.size()
		hqs[victim].take_damage(HQ.MAX_HP * 2.0, null)
		_check_victory()
		_hq_burn_shop = businesses[-1] if businesses.size() > before else null
		var b = _hq_burn_shop
		print("AUTOPLAY: hq-burn-test businesses %d -> %d, ring %d -> %d, shop at lot: %s, HQ still clickable: %s, on minimap as HQ: %s" % [
			before, businesses.size(), ring_before, backlots[b.block].ring.size() if b != null else -1,
			business_at(b.center(), 1.0) == b if b != null else false, hqs[victim].covers(hqs[victim].position), not hqs[victim].retired])
		if b != null:
			var crew := []
			for i in 3:
				var u = spawn_unit(me, "thug", Nav.nearest_walkable(b.door() + Vector2(i * 10, 0)))
				u.max_hp = 5000.0  # the burned family's crew is still around
				u.hp = u.max_hp
				crew.append(u)
			issue_enter(crew, b)
	elif _hq_burn_shop != null and int(match_time) % 10 == 0 and int(match_time - get_physics_process_delta_time()) % 10 != 0:
		var b = _hq_burn_shop
		print("AUTOPLAY: hq-burn-test %.0fs %s owner %d status %d control %.0f inside %s" % [match_time, b.business_name, b.owner_family, b.status, b.control, str(b.inside)])
		if b.owner_family == me:
			print("AUTOPLAY: hq-burn-test PASS: %s took the old %s HQ lot" % [GameData.FAMILY_SHORT[me], GameData.FAMILY_SHORT[victim]])
			_hq_burn_test = 0


func _start_hitman_test() -> void:
	_hitman_test = false
	var fams := active_families()
	for i in mini(fams.size(), 2):
		var f: int = fams[i]
		var hq = hqs[f]
		dirty[f] += hq.hitman[3]
		var err: String = hq.enqueue_error(GameData.HITMAN_SLOT)
		print("AUTOPLAY: %s hires hitman %s for $%d: %s" % [GameData.FAMILY_SHORT[f], GameData.gangster_name(hq.hitman[1]), hq.hitman[3], err if err != "" else "ok"])
		if err != "":
			continue
		var c: Array = hq.hitman
		hq.enqueue(GameData.HITMAN_SLOT)
		hq.queue.erase(c)
		var u = spawn_unit(f, "hitman", hq.rally_point)
		u.apply_skill_state({"name_id": c[1], "skills": c[2]})
		var target = null
		if i == 0:
			for ch in police.chiefs:
				if ch.hp > 0.0 and ch.inside == null and (target == null or ch.position.distance_to(u.position) < target.position.distance_to(u.position)):
					target = ch
		else:
			target = boss_of(fams[0])
		print("AUTOPLAY: %s hitman (skills %s, wage $%d/day, second hitman allowed: %s) goes after %s, %.0f away" % [
			GameData.FAMILY_SHORT[f], str(u.skills), u.wage(), hq.enqueue_error(GameData.HITMAN_SLOT) == "",
			target.display_name() if target is Unit else chief_name(target), target.position.distance_to(u.position)])
		u.command_attack(target)


## Test switch --cop-intel-test: we pay one precinct, a rival another, and
## a Lookout of ours walks up to one of the rival's cops.
func _run_cop_intel_test() -> void:
	_cop_intel_test = false
	var lf := local_family
	var rival: int = -1
	for f in active_families():
		if teams[f] != teams[lf]:
			rival = f
			break
	var all_cops: Array = police.cops()
	var ours = all_cops[0]
	var theirs = null
	for c in all_cops:
		if c.home != ours.home:
			theirs = c
			break
	police._set_payroll(ours.home, lf)
	police._set_payroll(theirs.home, rival)
	police.precincts[ours.home]["time_left"] = 48.0
	police.precincts[theirs.home]["time_left"] = 48.0
	_update_sight()
	print("AUTOPLAY: cop-intel our cop (%s) shows %d, rival cop (%s) shows %d before a lookout" % [
		police.precincts[ours.home]["name"], police.cop_owner_shown(ours), police.precincts[theirs.home]["name"], police.cop_owner_shown(theirs)])
	var lk = spawn_unit(lf, "lookout", theirs.position + Vector2(30, 0))
	_update_sight()
	print("AUTOPLAY: cop-intel rival cop shows %d after our lookout (%s) came by; expected %d" % [police.cop_owner_shown(theirs), lk.display_name(), rival])
	lk.position = theirs.position + Vector2(GameData.LOOKOUT_NEAR * 3.0, 0)
	_update_sight()
	print("AUTOPLAY: cop-intel rival cop shows %d once our lookout walked off; expected -1" % police.cop_owner_shown(theirs))
	# The info panel for a selected gangster, then for the cop.
	lk.hp = lk.max_hp * 0.6
	set_selection([lk])
	hud._update_business_panel()
	print("AUTOPLAY: unit-info panel: %s | %s" % [hud._biz_title.text, hud._biz_info.text.replace("\n", " / ")])
	clear_selection()
	selected_cop = theirs
	hud._update_business_panel()
	print("AUTOPLAY: cop-info panel: %s | %s" % [hud._biz_title.text, hud._biz_info.text.replace("\n", " / ")])
	selected_cop = null


## A chief's or an official's name.
func chief_name(c) -> String:
	return c.official_name() if c is Official else police.deal(c.precinct)["chief"]


## Host side: a hitman took a long shot. Only contracts (a police chief or a
## boss) make the news, so a hitman picking off street crew stays quiet.
func on_sniper_shot(u, victim, hit: bool) -> void:
	var is_contract: bool = victim is Chief or victim.get("type_id") == "boss"
	if autoplay:
		print("AUTOPLAY: %s hitman %s %s at %.0f from %.0fs%s" % [GameData.FAMILY_SHORT[u.family], "hit" if hit else "missed",
			victim.display_name() if victim is Unit else chief_name(victim), u.position.distance_to(victim.position), match_time,
			" (dead)" if victim.hp <= 0.0 else ""])
		return
	if not is_contract or u.family != local_family or hit:
		return
	hud.notify("%s missed. He lines up another shot." % u.display_name())


## Host side: one of a gangster's skills went up.
func on_skill_up(u, k: int) -> void:
	if autoplay:
		print("AUTOPLAY: %s %s (%s) %s -> %d at %.0fs" % [GameData.FAMILY_SHORT[u.family], u.display_name(), u.stats["name"], GameData.SKILL_NAMES[k], u.skills[k], match_time])
	elif u.family == local_family:
		hud.notify("%s got better: %s %d" % [u.display_name(), GameData.SKILL_NAMES[k], u.skills[k]])


func on_reputation_tier(family: int, tier: int) -> void:
	if autoplay:
		print("AUTOPLAY: %s reputation is now %s at %.0fs" % [GameData.FAMILY_SHORT[family], GameData.REP_TIER_NAMES[tier], match_time])
	elif family == local_family:
		hud.notify("Our name carries weight now (%s): better gangsters want to work for us" % GameData.REP_TIER_NAMES[tier])


## Gangsters of this family sitting in jail; they still count toward the cap.
func jailed(family: int) -> int:
	return jail_counts[family]


## Host side: a cop brought this gangster down. It does its time, then
## walks out of its family's headquarters again.
func arrest(u) -> void:
	if u.hp <= 0.0:
		return
	arrests += 1
	u.arrested = true
	score.add(u.family, "arrested")
	week["arrests"][u.family] += 1
	jail.append({"family": u.family, "type": u.type_id, "time": GameData.JAIL_TIME, "gangster": u.skill_state()})
	jail_counts[u.family] += 1
	if autoplay:
		print("AUTOPLAY: police arrested a %s %s at %.0fs (heat %.1f)" % [GameData.FAMILY_SHORT[u.family], u.stats["name"], match_time, u.heat])
	elif u.family == local_family:
		hud.notify("The cops arrested %s. Out in %d seconds." % [u.display_name(), GameData.JAIL_TIME])
	u.net_remove()


func _update_jail(delta: float) -> void:
	for j in jail:
		j["time"] -= delta
		if j["time"] <= 0.0:
			var f: int = j["family"]
			jail_counts[f] -= 1
			var hq = hqs[f]
			if hq != null and not eliminated[f]:
				# Out through the prison gate, then the long walk home, even
				# to a burned-out HQ.
				var gate: Vector2 = police.prison_pos() + Vector2(randf_range(-20, 20), Police.PRISON_SIZE.y / 2.0 + 16.0)
				var u = spawn_unit(f, j["type"], gate)
				u.apply_skill_state(j.get("gangster", {}))
				u.command_move(hq.rally_point)
				if f == local_family and not autoplay:
					hud.notify("%s is out of prison and heading home" % u.display_name())
	jail = jail.filter(func(j): return j["time"] > 0.0)


## Host side: pay to get all of the family's jailed crew out now. One of
## its gangsters has to be waiting at the prison gate.
func _do_bail(family: int) -> String:
	var err := bail_error(family)
	if err == "":
		var n := jailed(family)
		pay(family, n * GameData.BAIL_COST)
		for j in jail:
			if j["family"] == family:
				j["time"] = 0.0
		_update_jail(0.0)
	return err


func bail_error(family: int) -> String:
	var n := jailed(family)
	if n == 0:
		return "None of our crew is inside"
	if cash(family) < n * GameData.BAIL_COST:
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
	var p: Dictionary = police.deal(i)
	week["chiefs"].append("%s of the %s" % [p["chief"], p["name"]])
	score.add_type(killer, "kills", "chief")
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
	var p: Dictionary = police.deal(i)
	if police.is_agency(i):
		hud.notify("%s of State Security was shot. State Security does nothing until a new director takes office in %d game hours." % [p["chief"], int(GameData.SECURITY_VACANT_HOURS)])
		return
	if killer == local_family:
		hud.notify("We shot %s. Every cop in the city wants the shooter." % p["chief"])
	else:
		hud.notify("Somebody shot %s of the %s" % [p["chief"], p["name"]])


func on_new_chief(i: int) -> void:
	if not autoplay and _city_ready:
		var p: Dictionary = police.deal(i)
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
	var p: Dictionary = police.deal(i)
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
	_tally = {}
	districts[b.district].recompute()
	var lot = backlots[b.block]
	var was: int = lot.holder()
	if lot.recompute() and is_authority:
		_announce_lot(lot, "%s seized the %s in %s" % [GameData.FAMILY_NAMES[lot.owner_family], lot.type_name(), districts[lot.district].district_name])
	if _city_ready and not autoplay:
		if lot.holder() == local_family and was != local_family:
			hud.notify("We hold the whole block around %s's middle lot: click it to start a racket there" % districts[lot.district].district_name if lot.kind == "" else "The whole block is ours again: the %s is back in business" % lot.type_name())
		elif was == local_family and lot.kind != "" and lot.owner_family == local_family:
			hud.notify("We lost part of the block: our %s in %s earns nothing until we take it back" % [lot.type_name(), districts[lot.district].district_name])
	if is_authority and _city_ready:
		if b.owner_family >= 0:
			week["rackets"][b.owner_family] += 1
			score.add(b.owner_family, "takeovers")
			# Taking a rival's shop goes through neutral first: remember who held it.
			var held_by: int = previous if previous >= 0 else _last_holder.get(b, -1)
			if held_by >= 0 and teams[held_by] != teams[b.owner_family]:
				score.add(b.owner_family, "taken_from_rivals")
			_last_holder.erase(b)
		if previous >= 0:
			week["lost"][previous] += 1
			score.add(previous, "lost")
			if b.owner_family < 0:
				_last_holder[b] = previous
	if previous >= 0 and teams[previous] == teams[local_family]:
		b.seen_owner = b.owner_family  # we know who pushed us out
		b.seen_status = b.status
	if b.in_view or previous >= 0 and teams[previous] == teams[local_family] or b.owner_family >= 0 and teams[b.owner_family] == teams[local_family]:
		b.observe(b.in_view)
		districts[b.district].recompute_view()
	if autoplay or not _city_ready:
		return
	if b.owner_family == local_family:
		if previous >= 0 and teams[previous] == teams[local_family]:
			hud.notify("Our allies the %ss handed %s over to us" % [GameData.FAMILY_SHORT[previous], b.business_name])
		else:
			hud.notify("%s pays us protection now" % b.business_name)
	elif previous == local_family:
		if b.owner_family == GameData.NEUTRAL:
			hud.notify("We lost our grip on %s" % b.business_name)
		elif teams[b.owner_family] == teams[local_family]:
			hud.notify("Our allies the %ss took over %s" % [GameData.FAMILY_SHORT[b.owner_family], b.business_name])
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
	for pg in pings:
		pg["age"] += delta
	pings = pings.filter(func(pg): return pg["age"] < GameData.PING_TIME)
	for f in _ping_cooldown.size():
		_ping_cooldown[f] = maxf(0.0, _ping_cooldown[f] - delta)
	_tick_clock()
	if autoplay and _clock_test != "" and match_time >= 10.0:
		_run_clock_test()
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
	game_hours += delta / seconds_per_hour()

	payday_in -= delta
	if payday_in <= 0.0:
		payday_in += day_seconds
		_payday()

	_update_extortion(delta)
	_update_jail(delta)
	if autoplay and _crowd_test and match_time >= 2.0:
		_run_crowd_test()
	if autoplay and _hitman_test and match_time >= 20.0:
		_start_hitman_test()
	if autoplay and _hq_pick_test and match_time >= 5.0:
		_run_hq_pick_test()
	if autoplay and _guard_test >= 0:
		_run_guard_test()
	if autoplay and _deselect_test and match_time >= 3.0:
		_run_deselect_test()
	if autoplay and _ally_test and match_time >= 3.0:
		_step_ally_test()
	if autoplay and _wheel_test and match_time >= 3.0:
		_run_wheel_test()
	if autoplay and _sound_test and match_time >= 3.0:
		_run_sound_test()
	if autoplay and _bank_test and match_time >= 10.0:
		_start_bank_test()
	if autoplay and _politics_test and match_time >= 8.0:
		_run_politics_test()
	if autoplay and _earnings_test and match_time >= 3.0:
		_run_earnings_test()
	if autoplay and _den_test and match_time >= 3.0:
		_run_den_test()
	if autoplay and _cop_intel_test and match_time >= 5.0:
		_run_cop_intel_test()
	if autoplay and _hq_burn_test > 0 and match_time >= 5.0:
		_run_hq_burn_test()
	if autoplay and _racketeer_test and match_time >= 3.0:
		_run_racketeer_test()
	if autoplay and _mode_test and match_time >= 3.0:
		_run_mode_test()
	if autoplay and _wanted_test and match_time >= 120.0:
		# Test switch: put every gangster on the run once to exercise the police.
		_wanted_test = false
		for u in get_units():
			u.add_heat(GameData.HUNT_HEAT)

	if autoplay and _save_test and match_time >= _save_test_at:
		# Test switch: save mid-match so a second run can load it (--load=quick).
		_save_test = false
		var err := save_to("quick")
		print("AUTOPLAY: saved at %.0fs (%s), %s" % [match_time, err if err != "" else "ok", save_summary()])
		get_tree().quit(0)
		return

	_check_victory()
	if online and not game_over:
		_snapshot_timer -= delta
		if _snapshot_timer <= 0.0:
			_snapshot_timer = SNAPSHOT_INTERVAL
			_send_snapshot()
	if _score_shot and is_authority and not game_over and match_time > _score_shot_time:
		_end_match(teams[local_family], "Score test: the match was ended early.")
	if autoplay and not game_over and match_time > AUTOPLAY_TIME_LIMIT:
		print("AUTOPLAY RESULT: draw after %.0fs" % match_time)
		get_tree().quit(0)


## On the hour: rackets pay out and the police may raid an operation.
func _on_hour() -> void:
	refresh_supply()
	city_hall.on_hour(_last_hour)
	_prune_kill_marks()
	if autoplay and is_authority:
		print("AUTOPLAY: kill marks on the ground at hour %d: %d" % [int(clock_hours()), kill_marks.size()])
	if _racketeer_test and _racketeer_lot != null:
		var tl = _racketeer_lot
		print("AUTOPLAY: racketeer test %02d:00 lot staffed %s startup %d%% income %d/h closed %d raid %.2f" % [
			int(clock_hours()), tl.staffed, roundi(tl.startup * 100.0), tl.income_for(tl.owner_family), tl.closed_hours, tl.raid_progress])
	if int(clock_hours()) == GameData.LUCK_HOUR:
		roll_luck()
	if _state_test and is_authority:
		if "--state-test=renew" in OS.get_cmdline_user_args():
			if int(game_hours) == 1:
				# test: the Morettis have the governor and keep paying; ward 0's mayor works for them too
				for w in [-1, 0]:
					var d: Dictionary = city_hall._deal(w)
					d["payroll"] = 1
					d["time_left"] = 1.5
					city_hall.set_renew(w, 1, true)
				money[1] += 20000
			print("AUTOPLAY: state test renew: governor %s %.1f h renew %s, mayor 0 %s %.1f h renew %s, Moretti cash %d" % [
				city_hall.governor["payroll"], city_hall.governor["time_left"], city_hall.governor["renew"],
				city_hall.wards[0]["payroll"], city_hall.wards[0]["time_left"], city_hall.wards[0]["renew"], cash(1)])
		if "--state-test=director" in OS.get_cmdline_user_args() and int(game_hours) == 3 and police.director().hp > 0.0:
			police.director().take_damage(9999.0, null)  # test: no director for two days
			print("AUTOPLAY: state test shot the director at hour %d" % int(game_hours))
		if "--state-test=director" in OS.get_cmdline_user_args() and int(game_hours) == 4 and city_hall.official(0).hp > 0.0:
			city_hall.official(0).take_damage(9999.0, null)  # test: a mayor can be shot too
		if "--state-test=director" in OS.get_cmdline_user_args():
			print("AUTOPLAY: state test mayor 0 %s hp %d, director hp %d" % [city_hall.official_name(0), city_hall.official(0).hp, police.director().hp])
		if game_hours < (80.0 if "--state-test=director" in OS.get_cmdline_user_args() else 30.0) and "--state-test=ai" not in OS.get_cmdline_user_args():
			dirty[1] = max(dirty[1], 15000)  # test: the Morettis sit on a pile of dirty cash
		elif "--state-test=ai" in OS.get_cmdline_user_args() and game_hours >= 2.0:
			for u in get_units(2):
				if u.type_id == "boss":
					u.add_heat(maxf(0.0, GameData.HUNT_HEAT + 0.5 - u.heat))  # test: the police keep hunting him
		elif game_hours < 2.0 and "--state-test=ai" in OS.get_cmdline_user_args():
			# test: the Morettis get a dirty pile to wash; the Bellinis are rich
			# and one of theirs is hunted, so they should buy the State Police chief.
			dirty[1] = 12000
			money[2] += 8000
			for u in get_units(2):
				u.add_heat(GameData.HUNT_HEAT)
				break
		var troopers: Array = police.cops().filter(func(c): return police.is_trooper(c))
		var spread := {}
		for c in troopers:
			spread[police.precinct_at(c.position)] = true
		print("AUTOPLAY: state test %02d:00 troopers %d in %d precincts, raids %s, state chief %s, files %s, dirty %s" % [
			int(clock_hours()), troopers.size(), spread.size(), raids_text(), police.state.get("payroll", -9),
			state_security.files if state_security != null else "off", dirty])
		if state_security != null and not state_security.missions.is_empty():
			print("AUTOPLAY: state test agents %s" % str(state_security.missions.map(func(m): return [m["kind"], m["squad"].size(), snappedf(m["progress"], 0.1), int(m["squad"][0].position.distance_to(m["spot"])) if not m["squad"].is_empty() else -1])))
	for l in backlots:
		l.tick_hour()
		if l.is_running() and not police.covers(police.precinct_at(l.center()), l.owner_family):
			if randf() < GameData.ILLEGAL_TYPES[l.kind]["raid"] * GameData.econ and police.start_raid(l):
				_announce_lot(l, "A police raid is on its way to the %s %s in %s. Stop the squad or it shuts for %d hours" % [
					GameData.FAMILY_SHORT[l.owner_family], l.type_name(), districts[l.district].district_name, GameData.RAID_CLOSED_HOURS])
				_ping_family(l.owner_family, l.center())
	if police.state_on:
		_state_police_raid()
	if state_security != null:
		state_security.on_hour()
	for f in active_families():
		if eliminated[f]:
			continue
		var clean := clean_income_of(f)
		money[f] += clean
		var street := income_of(f) - clean
		dirty[f] += street
		if dirty[f] < 0.0:  # an unlucky night or rackets still starting up ate more than the dirty cash
			money[f] = maxf(0.0, money[f] + dirty[f])
			dirty[f] = 0.0
		score.add(f, "clean", clean)
		if street > 0:
			score.add(f, "dirty", street)
		_launder(f)
		_treasury_check(f)
	if autoplay:
		print("AUTOPLAY: %02d:00 %s" % [int(clock_hours()), save_summary()])


## Host side: a raid squad got there, was beaten, or was called off.
func on_raid_ended(l, how: String) -> void:
	var who := "%s %s in %s" % [GameData.FAMILY_SHORT[l.owner_family], l.type_name(), districts[l.district].district_name]
	match how:
		"raided":
			var w = l.worker
			var jailed_name := ""
			if w != null and is_instance_valid(w) and w.hp > 0.0:
				jailed_name = w.display_name()
				arrest(w)  # leaves the racket without a racketeer
			l.clear_worker()
			l.raid()
			raids += 1
			_announce_lot(l, "The cops raided the %s: shut for %d hours%s" % [who, GameData.RAID_CLOSED_HOURS,
				", and the racketeer %s went to jail" % jailed_name if jailed_name != "" else ""])
		"beaten":
			_announce_lot(l, "The raid on the %s was fought off. It stays open" % who)
		_:
			if autoplay:
				print("AUTOPLAY: raid on the %s called off at %.0fs" % [who, match_time])


## Host side: a map ping that the family and its allies see.
func _ping_family(f: int, p: Vector2) -> void:
	if f < 0:
		return
	if online:
		_net_ping.rpc(f, p)
	_show_ping(f, p)


func ping_family(f: int, p: Vector2) -> void:
	_ping_family(f, p)


func announce_lot_news(l, text: String) -> void:
	_announce_lot(l, text)


## Host side: tell everyone about something that happened at a back lot.
func _announce_lot(l, text: String) -> void:
	if online:
		_net_lot_news.rpc(l.index, text)
	_lot_news(l.index, text)


@rpc("authority", "call_remote", "reliable")
func _net_lot_news(i: int, text: String) -> void:
	_lot_news(i, text)


func _lot_news(i: int, text: String) -> void:
	if autoplay:
		if is_authority:
			print("AUTOPLAY: %s at %.0fs" % [text, match_time])
		return
	hud.notify(text)


## Gangsters inside a business lean on it (good talkers lean harder, and
## learn from it); once it's safely theirs they come back out.
const EXTORT_TURNS := 6
var _extort_turn := 0


func _update_extortion(delta: float) -> void:
	var counts := {}
	var power := {}
	var crew := get_units()
	for u in crew:
		var b = u.inside
		if b != null:
			if not counts.has(b):
				counts[b] = GameData.per_family(0)
				power[b] = GameData.per_family(0.0)
			counts[b][u.family] += 1
			power[b][u.family] += GameData.extort_mult(u.skill(GameData.TALK))
			if not b.is_secured_by(u.family):
				u.gain_xp(GameData.TALK, GameData.XP_EXTORT * delta)
	var nobody := GameData.per_family(0)
	var no_power := GameData.per_family(0.0)
	# Businesses with crew inside update every tick. The empty rest (most of
	# the city) take turns, a slice each tick with that many ticks' time, and
	# are skipped once their meter is at rest.
	for b in counts:
		b.update_extortion(delta, counts[b], teams, power[b])
	_extort_turn = (_extort_turn + 1) % EXTORT_TURNS
	for i in range(_extort_turn, businesses.size(), EXTORT_TURNS):
		var b = businesses[i]
		if counts.has(b) or b.is_settled():
			continue
		b.update_extortion(delta * EXTORT_TURNS, nobody, teams, no_power)
	for b in businesses:
		b.guards = 0
	for u in crew:
		if u.type_id == "guard" and u.inside != null:
			u.inside.guards += 1
	for u in crew:
		var b = u.inside
		if b != null and not u.stationed and not b.contested and b.owner_family >= 0 and teams[b.owner_family] == teams[u.family] and b.control >= 99.9:
			u.leave_building()
			if u.family == local_family and not autoplay and b.owner_family == u.family:
				hud.notify("We took over %s" % b.business_name)


func _check_victory() -> void:
	if game_over:
		return
	for f in active_families():
		if not eliminated[f] and boss_dead[f]:
			_eliminate(f)
		elif not eliminated[f] and hqs[f].hp <= 0.0 and not _hq_burned[f]:
			_hq_burned[f] = true
			_announce_hq_burned(f)
			hq_to_business(f)
			if online:
				_net_hq_burned.rpc(f)
	var alive := {}
	for f in active_families():
		if not eliminated[f]:
			alive[teams[f]] = true
	if alive.size() <= 1:
		# Even with Last family standing off there is nobody left to beat.
		var team: int = alive.keys()[0] if alive.size() == 1 else -1
		_end_match(team, "Every rival boss is dead.")
		return
	if Net.win_on(GameData.WIN_CONTROL):
		var need := districts_needed()
		for team in alive:
			var held := team_districts(team)
			if held >= need:
				var verb := "control" if team_name(team).ends_with("families") else "controls"
				if held >= districts.size():
					_end_match(team, "%s %s every district in the city." % [team_name(team), verb])
				else:
					_end_match(team, "%s %s %d of the city's %d districts." % [team_name(team), verb, held, districts.size()])
				return
	if Net.win_on(GameData.WIN_FORTUNE):
		for team in alive:
			var worth := team_cash(team)
			if worth >= Net.win_target(GameData.WIN_FORTUNE):
				_end_match(team, "%s made a fortune: $%s in clean money." % [team_name(team), GameData.money_text(worth)])
				return


# --- Ways to win ---------------------------------------------------------------

## Districts a side must control to win by City control.
func districts_needed() -> int:
	return maxi(1, ceili(districts.size() * Net.win_target(GameData.WIN_CONTROL) / 100.0))


func team_districts(team: int) -> int:
	var n := 0
	for d in districts:
		if d.controller >= 0 and teams[d.controller] == team:
			n += 1
	return n


## Fortune: the clean money (cash and bank) of a side's living families.
func team_cash(team: int) -> int:
	var n := 0
	for f in active_families():
		if teams[f] == team and not eliminated[f]:
			n += money[f] + savings[f]
	return n


## Godfather by date: a side's clean money plus the worth of its families' reputation.
func godfather_score(team: int) -> int:
	var n := 0
	for f in active_families():
		if teams[f] == team and not eliminated[f]:
			n += money[f] + savings[f] + reputation(f) * GameData.SCORE_PER_REPUTATION
	return n


## Sides with a living family, best Godfather score first.
func godfather_ranking() -> Array:
	var sides := []
	for f in active_families():
		if not eliminated[f] and not sides.has(teams[f]):
			sides.append(teams[f])
	sides.sort_custom(func(a, b): return godfather_score(a) > godfather_score(b))
	return sides


## Weeks left until the Godfather is named; 0 in the final week.
func godfather_weeks_left() -> int:
	return maxi(0, Net.win_target(GameData.WIN_GODFATHER) - int(total_hours() / (24.0 * 7.0)) - 1)


## A family whose boss dies is out: its crew scatters and its blocks go neutral.
func _eliminate(f: int) -> void:
	eliminated[f] = true
	week["burned"].append(f)
	for u in get_units(f):
		u.net_remove()
	for b in businesses:
		if b.owner_family == f or b.control_family == f:
			b.set_owner_family(GameData.NEUTRAL)
	for l in backlots:
		if l.owner_family == f:
			l.owner_family = GameData.NEUTRAL
			l.kind = ""
			l.closed_hours = 0
			l.queue_redraw()
	jail = jail.filter(func(j): return j["family"] != f)
	jail_counts[f] = 0
	for k in banks_of(f):
		k.set_launderer(GameData.NEUTRAL)
	for p in police.all_deals():
		if p["payroll"] == f:
			p["time_left"] = 0.0
	for d in city_hall.wards + [city_hall.governor]:
		if d["payroll"] == f:
			d["time_left"] = 0.0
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
		hud.notify("The %s boss is dead. Their family is finished." % GameData.FAMILY_SHORT[f])


@rpc("authority", "call_remote", "reliable")
func _net_eliminated(f: int) -> void:
	_announce_elimination(f)


func _announce_hq_burned(f: int) -> void:
	if autoplay:
		print("AUTOPLAY: %s headquarters burned at %.0fs" % [GameData.FAMILY_SHORT[f], match_time])
	elif f == local_family:
		hud.notify("Our headquarters burned: we can't hire anyone. Keep the boss alive!")
	else:
		hud.notify("The %s headquarters burned. Their boss is still out there." % GameData.FAMILY_SHORT[f])


@rpc("authority", "call_remote", "reliable")
func _net_hq_burned(f: int) -> void:
	_announce_hq_burned(f)
	hq_to_business(f)


## Once family f's HQ has burned down its lot is just another business on the
## block: the same shop rivals saw out front while they didn't know it was an
## HQ, free for anyone to take over (its old family included). It counts for
## the block's middle lot like the other buildings, so that block now needs
## all eight again. The new business goes at the end of `businesses`.
func hq_to_business(f: int) -> void:
	var h = hqs[f]
	if h == null or h.retired or h._disguise == null:
		return
	var d: Business = h._disguise
	var b := Business.new()
	b.setup(businesses.size(), d.district, d.type_id, d.owner_name, Rect2(h.position - h.size / 2.0, h.size), districts[d.district].wealth, h.facing)
	b.block = d.block
	b.main = self
	b.owner_changed.connect(_on_business_owner_changed)
	world.add_child(b)
	businesses.append(b)
	_index_business(b)
	districts[b.district].businesses.append(b)
	backlots[b.block].ring.append(b)
	hq_shops.append(f)
	if f == local_family and hq_selected:
		clear_selection()
	h.retire()
	# Recount the district and the block: whoever held the other seven no
	# longer holds the whole block.
	_on_business_owner_changed(b, GameData.NEUTRAL)
	if autoplay:
		print("AUTOPLAY: %s HQ lot is now %s (business %d, block %d has %d buildings)" % [GameData.FAMILY_SHORT[f], b.business_name, b.index, b.block, backlots[b.block].ring.size()])
	elif _city_ready:
		hud.notify("The ruins of the %s headquarters reopened as %s, free for the taking" % [GameData.FAMILY_SHORT[f], b.business_name])


func _end_match(team: int, reason: String) -> void:
	var t := score.table(self)
	if online and is_authority and multiplayer.get_peers().size() > 0:
		_send_snapshot(true)
		_net_end_match.rpc(team, reason, t)
	_show_end(team, reason, t)


func _show_end(team: int, reason: String, table: Array = []) -> void:
	if game_over:
		return
	end_score = table
	game_over = true
	winning_team = team
	get_tree().paused = true
	if autoplay:
		var owned := active_families().map(func(f): return "%s %d (%d businesses, %d owned, %d whole blocks, %d operations, $%d/hour)" % [
			GameData.FAMILY_SHORT[f], districts_owned(f), businesses_held(f), businesses_held(f, true), blocks_held(f), operations_of(f), income_of(f)])
		print("AUTOPLAY RESULT: winner=%s after %.0fs (%s) districts: %s" % [
			team_name(team) if team >= 0 else "none", match_time, reason, ", ".join(owned)])
		print("AUTOPLAY POLICE: %d arrests, %d bribes, %d raids, %d cops on the street" % [arrests, bribes, raids, police.cops().size()])
		print("AUTOPLAY SCORE:\n" + Score.table_text(table))
		if _score_shot:
			hud.show_end(team, reason, table)
			RenderingServer.render_loop_enabled = true
			for i in 5:
				await get_tree().process_frame
			var img := get_viewport().get_texture().get_image()
			if img != null:
				img.save_png("user://score_screen.png")
			print("AUTOPLAY: score screen saved to %s" % ProjectSettings.globalize_path("user://score_screen.png"))
		if online and is_authority:
			print("NET: host applied %d orders from joined players" % _orders_received)
		# Give a reliable end-of-match message time to reach the others.
		await get_tree().create_timer(0.5).timeout
		get_tree().quit(0)
		return
	hud.show_end(team, reason, table)


# --- Pause ------------------------------------------------------------------

## Who paused the match (-1 = nobody). Online, any player can pause for everyone.
var paused_by := -1


func toggle_pause() -> void:
	request_pause(not get_tree().paused)


func request_pause(p: bool) -> void:
	if game_over:
		return
	if is_authority:
		do_pause(local_family, p)
	else:
		_net_pause_request.rpc_id(1, p)


@rpc("any_peer", "call_remote", "reliable")
func _net_pause_request(p: bool) -> void:
	if not is_authority:
		return
	var f := Net.family_of_peer(multiplayer.get_remote_sender_id())
	if f >= 0:
		do_pause(f, p)


## Authority side: freeze or resume the whole match for everybody.
func do_pause(f: int, p: bool) -> void:
	if game_over:
		return
	_apply_pause(p, f)
	if online and multiplayer.get_peers().size() > 0:
		if p:
			_send_snapshot(true)  # everyone freezes on the same picture
		_net_pause.rpc(p, f)


@rpc("authority", "call_remote", "reliable")
func _net_pause(p: bool, f: int) -> void:
	_apply_pause(p, f)


func _apply_pause(p: bool, f: int) -> void:
	if autoplay:
		print("AUTOPLAY: %s by %s at %.0fs" % ["paused" if p else "resumed", GameData.FAMILY_SHORT[f] if f >= 0 else "?", match_time])
	get_tree().paused = p
	paused_by = f if p else -1
	_left_down = false
	drag_active = false
	attack_move_armed = false
	hud.set_paused(p)
	if online and f >= 0 and f != local_family:
		hud.notify("The %s player %s the game." % [GameData.FAMILY_SHORT[f], "paused" if p else "resumed"])


## Test switch (--pause-test): 15 s in, pause for 2 real seconds and check
## that the match clock stood still.
func _run_pause_test() -> void:
	_pause_test = false
	request_pause(true)
	await get_tree().create_timer(0.3).timeout
	var t := match_time
	await get_tree().create_timer(2.0).timeout
	print("AUTOPLAY: pause test, paused=%s, clock moved %.2fs while paused" % [get_tree().paused, match_time - t])
	request_pause(false)


## Leave the match from the pause menu.
func quit_to_menu() -> void:
	get_tree().paused = false
	if online:
		Net.leave()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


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


## One byte for who a unit is: family in bits 4-6, type in bits 0-2 (cop =
## 15 in the low nibble), bit 3 = out of sight inside, bit 7 = add 7 to the
## type (UNIT_KINDS index 7 and up, so the racketeer inside isn't a cop).
func _kind_byte(u) -> int:
	if u.type_id == "cop":
		return u.family * 16 + 15
	var k := GameData.UNIT_KINDS.find(u.type_id)
	var ext := 0
	if k >= 7:
		k -= 7
		ext = 0x80
	return ext | (u.family * 16) | k | (8 if u.is_inside() else 0)


## Units and cops go as raw bytes, 16 each, so four full families and the
## police (150 or so) stay within a couple of network packets.
func _pack_units() -> PackedByteArray:
	var buf := StreamPeerBuffer.new()
	for u in get_units() + police.cops():
		buf.put_u16(u.net_id & 0xFFFF)
		buf.put_u8(_kind_byte(u))
		buf.put_u16(clampi(int(u.position.x), 0, 65535))
		buf.put_u16(clampi(int(u.position.y), 0, 65535))
		buf.put_u8(clampi(int(ceil(u.hp / u.stats["hp"] * 255.0)), 1, 255))
		buf.put_u8(u.shots & 0xFF)
		var shot: Vector2 = (u.shot_to - u.position) / 4.0
		buf.put_8(clampi(int(shot.x), -127, 127))
		buf.put_8(clampi(int(shot.y), -127, 127))
		# Cops have no heat; their byte says what they're doing instead.
		# A gangster's byte: heat in fifths (6 bits), attack mode in the top 2.
		buf.put_u8(u.current_task() if u.type_id == "cop" else (u.mode << 6) | clampi(int(u.heat * 5.0), 0, 63))
		# Cops have no skills to send; that slot carries their precinct.
		buf.put_u16(u.home if u.type_id == "cop" else u.pack_skills())
		buf.put_u16(u.name_id & 0xFFFF)
	return buf.data_array


func _make_state() -> Array:
	var ds := StreamPeerBuffer.new()
	for b in businesses:
		b.pack(ds)
	var hs := []
	for h in hqs:
		hs.append([] if h == null else [h.hp, Array(h.queue), h.build_progress, h.rally_point, h.shots, h.shot_to, h.board, h.hitman, h.repairing, h.racketeer])
	var ls := PackedInt32Array()
	for l in backlots:
		ls.append(l.pack())
	var ks := PackedInt32Array()
	for k in banks:
		ks.append(k.launderer)
	return [match_time, money.duplicate(), ds.data_array, hs, jail_counts.duplicate(), police.pack(), payday_in, ls, known_hqs.duplicate(), dirty.duplicate(), savings.duplicate(), ks, game_hours, clock_speed, city_hall.pack(), state_security.pack() if state_security != null else []]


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
		var heat_byte := buf.get_u8()
		var heat := (heat_byte & 63) / 5.0
		var skill_bits := buf.get_u16()
		var name_id := buf.get_u16()
		var is_cop := kind & 0x8F == 15
		var type_id: String = "cop" if is_cop else GameData.UNIT_KINDS[(kind & 7) + (7 if kind & 0x80 else 0)]
		var is_in := not is_cop and kind & 8 != 0
		kind &= 0x7F  # the family is in bits 4-6
		seen[id] = true
		var u = _units_by_id.get(id)
		if u == null or not is_instance_valid(u):
			u = spawn_unit(kind / 16, type_id, pos, id)
		if type_id != "cop":
			u.unpack_skills(skill_bits, name_id)
			u.mode = heat_byte >> 6
		else:
			u.task_code = heat_byte
			u.home = clampi(skill_bits, 0, police.agent_index())
			heat = 0.0
		u.apply_net(pos, hp_frac * u.max_hp, shots, shot_to, heat, is_in)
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
	payday_in = s[6]
	for i in backlots.size():
		backlots[i].unpack(s[7][i])
	for f in known_hqs.size():
		for h in GameData.MAX_FAMILIES:
			if (s[8][f] >> h) & 1 == 1 and (known_hqs[f] >> h) & 1 == 0:
				discover_hq(f, h)
	dirty = s[9]
	savings = s[10]
	for i in banks.size():
		banks[i].set_launderer(s[11][i])
	game_hours = s[12]
	if not is_equal_approx(clock_speed, s[13]):
		_apply_clock_speed(s[13])  # normally already told by _net_clock_speed
	payday_in = s[6]
	if s.size() > 14:
		city_hall.unpack(s[14])
	if s.size() > 15 and state_security != null:
		state_security.unpack(s[15])


@rpc("authority", "call_remote", "reliable")
func _net_end_match(team: int, reason: String, table: Array = []) -> void:
	_show_end(team, reason, table)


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


# --- Co-op between allies ---------------------------------------------------

## Families still in the game on f's team, f itself left out.
func allies_of(f: int) -> Array:
	return active_families().filter(func(g): return g != f and teams[g] == teams[f] and not eliminated[g])


## Drop a ping at p for our allies to see.
func request_ping(p: Vector2) -> void:
	if game_over or eliminated[local_family]:
		return
	if allies_of(local_family).is_empty():
		hud.notify("You have no allies to call. Put families on one team in the match setup.")
		return
	if is_authority:
		do_ping(local_family, p)
	else:
		_net_ping_request.rpc_id(1, p)


@rpc("any_peer", "call_remote", "reliable")
func _net_ping_request(p: Vector2) -> void:
	var f := _sender_family()
	if f >= 0:
		do_ping(f, p)


## Authority side: family f calls its allies to p.
func do_ping(f: int, p: Vector2) -> void:
	if _ping_cooldown[f] > 0.0 or eliminated[f]:
		return
	_ping_cooldown[f] = GameData.PING_COOLDOWN
	p = p.clamp(Vector2.ZERO, GameData.WORLD_SIZE)
	_show_ping(f, p)
	if online:
		_net_ping.rpc(f, p)
	if autoplay:
		print("AUTOPLAY: %s pings allies at (%d, %d) at %.0fs" % [GameData.FAMILY_SHORT[f], p.x, p.y, match_time])
	ally_ping.emit(f, p)


@rpc("authority", "call_remote", "reliable")
func _net_ping(f: int, p: Vector2) -> void:
	_show_ping(f, p)


func _show_ping(f: int, p: Vector2) -> void:
	if teams[f] != teams[local_family]:
		return  # rivals never see our calls
	pings.append({"pos": p, "family": f, "age": 0.0})
	if f != local_family:
		var d = district_at(p)
		hud.notify("The %ss need help%s (V to answer with a ping)" % [GameData.FAMILY_SHORT[f], "" if d == null else " in " + d.district_name])


## Hand GIFT_AMOUNT to the ally who needs it most.
func request_gift() -> void:
	if game_over or eliminated[local_family]:
		return
	if allies_of(local_family).is_empty():
		hud.notify("You have no allies to send money to.")
		return
	if cash(local_family) <= 0:
		hud.notify("We have no money to give.")
		return
	if is_authority:
		do_gift(local_family)
	else:
		_net_gift_request.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _net_gift_request() -> void:
	var f := _sender_family()
	if f >= 0:
		do_gift(f)


## Authority side: family f gives up to `amount` to an ally (the poorest one
## unless `to` names one). Returns what was sent.
func do_gift(f: int, to := -1, amount := GameData.GIFT_AMOUNT) -> int:
	var allies := allies_of(f)
	if allies.is_empty():
		return 0
	if to < 0 or not allies.has(to):
		to = allies[0]
		for g in allies:
			if cash(g) < cash(to):
				to = g
	amount = mini(amount, cash(f))
	if amount <= 0:
		return 0
	_give(f, to, amount)
	_gift_note(f, to, amount)
	if online:
		_net_gift_note.rpc(f, to, amount)
	if autoplay:
		print("AUTOPLAY: %s gives $%d to %s at %.0fs" % [GameData.FAMILY_SHORT[f], amount, GameData.FAMILY_SHORT[to], match_time])
	return amount


@rpc("authority", "call_remote", "reliable")
func _net_gift_note(f: int, to: int, amount: int) -> void:
	_gift_note(f, to, amount)


func _gift_note(f: int, to: int, amount: int) -> void:
	if f == local_family:
		hud.notify("Sent $%d to the %ss" % [amount, GameData.FAMILY_SHORT[to]])
	elif to == local_family:
		hud.notify("The %ss sent us $%d" % [GameData.FAMILY_SHORT[f], amount])


# --- Orders (applied directly on the host, sent to it from a client) ------

func request_recruit(slot: int) -> void:
	if is_authority:
		_do_recruit(local_family, slot)
	else:
		_net_recruit.rpc_id(1, slot)


func request_promote(u, spec: String) -> void:
	if is_authority:
		_do_promote(local_family, u.net_id, spec)
	else:
		_net_promote.rpc_id(1, u.net_id, spec)


## "" if the family can turn this gangster into that specialist now.
func promote_error(family: int, u, spec: String) -> String:
	if u == null or not is_instance_valid(u) or u.hp <= 0.0 or u.family != family:
		return "Select one of our gangsters"
	if not GameData.SPECIALTIES.has(spec):
		return "No such specialty"
	if u.type_id == "boss":
		return "The boss answers to nobody"
	if u.specialty != "":
		return "%s is already a specialist" % u.display_name()
	if GameData.skill_total(u.skills) < GameData.VETERAN_TOTAL:
		return "Needs skills adding up to %d (now %d)" % [GameData.VETERAN_TOTAL, GameData.skill_total(u.skills)]
	if specialists(family) >= GameData.MAX_SPECIALISTS:
		return "We already have %d specialists" % GameData.MAX_SPECIALISTS
	if cash(family) < GameData.PROMOTE_COST:
		return "Promotion costs $%d" % GameData.PROMOTE_COST
	return ""


func _do_promote(family: int, id: int, spec: String) -> String:
	var u = _units_by_id.get(id)
	var err := promote_error(family, u, spec)
	if err == "":
		pay(family, GameData.PROMOTE_COST)
		u.promote(spec)
		if autoplay:
			print("AUTOPLAY: %s promoted %s at %.0fs" % [GameData.FAMILY_SHORT[family], u.display_name(), match_time])
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_promote(id: int, spec: String) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_promote(f, id, spec)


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
		var code: int = target.net_id if target is Unit else (-1000 - (target.ward + 1) if target is Official else (-100 - target.precinct if target is Chief else -1 - target.family))
		_net_attack.rpc_id(1, _ids(units), code)


## Set the attack mode (GameData.MODE_*) of our selected crew.
func request_mode(units: Array, m: int) -> void:
	units = units.filter(func(u): return is_instance_valid(u) and u.takes_mode() and u.family == local_family)
	if units.is_empty():
		return
	for u in units:
		u.set_mode(m)  # shown at once; the host has the last word
	if not is_authority:
		_net_mode.rpc_id(1, _ids(units), m)
	hud.notify("%s: %s" % ["%d crew" % units.size() if units.size() > 1 else units[0].display_name(), GameData.ATTACK_MODES[m]["name"]])


func request_stop(units: Array) -> void:
	if is_authority:
		for u in units:
			u.command_stop()
	else:
		_net_stop.rpc_id(1, _ids(units))


func request_rally(p: Vector2) -> void:
	hqs[local_family].rally_point = Nav.nearest_walkable(p)
	if not is_authority:
		_net_rally.rpc_id(1, p)


func request_bribe(i: int) -> void:
	if is_authority:
		_do_bribe(local_family, i)
	else:
		_net_bribe.rpc_id(1, i)


func _do_bribe(family: int, i: int) -> String:
	var err: String = police.bribe_error(i, family, cash(family))
	if err == "":
		bribes += 1
		week["bribes"] += 1
		score.add(family, "bribes")
		score.add(family, "bribe_spent", police.bribe_cost(i, family))
		police.bribe(i, family)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_bribe(i: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_bribe(f, i)


# --- City Hall: mayors, the governor, permits, campaigns, tip-offs ----------------

## Host side: family f asks for a City Hall action. `action` is "bribe"
## (arg = ward, -1 = the governor), "permit" (arg = index in PERMIT_ORDER),
## "campaign" (arg = ward) or "tip" (arg = back lot index).
func _do_city(f: int, action: String, arg: int) -> String:
	if f < 0 or eliminated[f] or game_over:
		return "No"
	match action:
		"bribe":
			return city_hall.bribe(arg, f)
		"permit":
			if arg < 0 or arg >= GameData.PERMIT_ORDER.size():
				return "No such permit"
			return city_hall.buy_permit(f, GameData.PERMIT_ORDER[arg])
		"campaign":
			return city_hall.campaign(f, arg)
		"tip":
			if arg < 0 or arg >= backlots.size():
				return "No such racket"
			return city_hall.tip_off(f, backlots[arg])
		"renew_on", "renew_off":
			var err: String = city_hall.renew_error(arg, f)
			if err == "":
				city_hall.set_renew(arg, f, action == "renew_on")
			return err
	return "Unknown"


## The local player pressed a City Hall button: check here, act on the host.
func request_city(action: String, arg: int) -> void:
	if game_over:
		return
	var err := city_error(local_family, action, arg)
	if err != "":
		hud.notify(err)
		return
	match action:
		"bribe":
			hud.notify("We slipped %s an envelope" % city_hall.official_name(arg))
		"permit":
			hud.notify("We bought a %s" % GameData.PERMITS[GameData.PERMIT_ORDER[arg]]["name"].to_lower())
		"campaign":
			hud.notify("We gave $%d to our man's campaign in %s" % [GameData.CAMPAIGN_STEP, city_hall.wards[arg]["name"]])
		"tip":
			hud.notify("We paid an informer to tip off the police about the %s %s" % [GameData.FAMILY_SHORT[backlots[arg].owner_family], backlots[arg].type_name()])
		"renew_on", "renew_off":
			hud.notify(("%s gets an envelope every time the deal runs out" if action == "renew_on" else "No more standing envelopes for %s") % city_hall.official_name(arg))
			if not is_authority:
				city_hall.set_renew(arg, local_family, action == "renew_on")  # shown at once; the host confirms
	if is_authority:
		_do_city(local_family, action, arg)
	else:
		_net_city.rpc_id(1, action, arg)


func city_error(f: int, action: String, arg: int) -> String:
	match action:
		"bribe":
			return city_hall.bribe_error(arg, f)
		"permit":
			return city_hall.permit_error(f, GameData.PERMIT_ORDER[arg]) if arg >= 0 and arg < GameData.PERMIT_ORDER.size() else "No such permit"
		"campaign":
			return city_hall.campaign_error(f, arg)
		"tip":
			return city_hall.tip_error(f, backlots[arg]) if arg >= 0 and arg < backlots.size() else "No such racket"
		"renew_on", "renew_off":
			return city_hall.renew_error(arg, f)
	return "Unknown"


@rpc("any_peer", "call_remote", "reliable")
func _net_city(action: String, arg: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_city(f, action, arg)


## Host side: tell family f something about its City Hall dealings.
func city_note(f: int, text: String) -> void:
	if f >= 0:
		_money_note(f, text)


## Host side: news for the whole city (election results).
func city_news(text: String) -> void:
	if autoplay:
		return
	if online:
		_net_city_news.rpc(text)
	hud.notify(text)


@rpc("authority", "call_remote", "reliable")
func _net_city_news(text: String) -> void:
	hud.notify(text)


## Host side: a tip-off sent a raid squad after a rival racket.
func on_tip_raid(l, by: int) -> void:
	_announce_lot(l, "Acting on a tip, the police raid the %s %s in %s. Stop the squad or it shuts for %d hours" % [
		GameData.FAMILY_SHORT[l.owner_family], l.type_name(), districts[l.district].district_name, GameData.RAID_CLOSED_HOURS])
	_ping_family(l.owner_family, l.center())
	city_note(by, "Our tip worked: a police squad is on its way to the %s %s" % [GameData.FAMILY_SHORT[l.owner_family], l.type_name()])
	if autoplay:
		print("AUTOPLAY: %s tipped off a raid on the %s %s at %.0fs" % [GameData.FAMILY_SHORT[by], GameData.FAMILY_SHORT[l.owner_family], l.type_name(), match_time])


# --- Banks ---------------------------------------------------------------------

## "" if family f can do `action` ("deal", "deposit" or "withdraw") at bank
## i now. Every action needs one of our crew at the bank door.
func bank_error(f: int, i: int, action: String) -> String:
	if i < 0 or i >= banks.size() or f < 0 or eliminated[f]:
		return "No such bank"
	var k = banks[i]
	match action:
		"deal":
			if k.launderer == f:
				return "The manager already washes our money"
			if k.launderer >= 0 and not is_enemy(f, k.launderer):
				return "The manager washes money for our allies"
			if cash(f) < k.deal_cost(f):
				return "Buying the manager costs $%d" % k.deal_cost(f)
		"deposit":
			if money[f] <= 0:
				return "No clean cash to deposit. The bank won't take dirty money"
		"withdraw":
			if savings[f] <= 0:
				return "Nothing in our account here"
		_:
			return "Unknown"
	var at: Vector2 = k.door()
	if get_units(f).filter(func(u): return not u.is_inside() and u.position.distance_to(at) <= GameData.BANK_REACH).is_empty():
		return "Send one of our crew to the bank door first"
	return ""


## Host side: carry out a bank action for family f.
func _do_bank(f: int, i: int, action: String) -> String:
	var err := bank_error(f, i, action)
	if err != "":
		return err
	var k = banks[i]
	match action:
		"deal":
			var was: int = k.launderer
			pay(f, k.deal_cost(f))
			k.set_launderer(f)
			if was >= 0:
				_money_note(was, "The %ss bought away the manager of %s. He no longer washes our money." % [GameData.FAMILY_SHORT[f], k.bank_name])
			if autoplay:
				print("AUTOPLAY: %s bought the manager of %s at %.0fs" % [GameData.FAMILY_SHORT[f], k.bank_name, match_time])
		"deposit":
			var n := mini(money[f], GameData.BANK_MOVE)
			money[f] -= n
			savings[f] += n
		"withdraw":
			var n := mini(savings[f], GameData.BANK_MOVE)
			savings[f] -= n
			money[f] += n
	return ""


func request_bank(i: int, action: String) -> void:
	if is_authority:
		_do_bank(local_family, i, action)
	else:
		_net_bank.rpc_id(1, i, action)


@rpc("any_peer", "call_remote", "reliable")
func _net_bank(i: int, action: String) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_bank(f, i, action)


## The local player pressed a bank button (or its key) for the selected bank.
func bank_selected(action: String) -> void:
	bank_action(selected_bank, action)


## The local player asked for `action` at bank k.
func bank_action(k, action: String) -> void:
	if game_over:
		return
	if k == null:
		hud.notify("Send one of our crew to a bank door first (%s finds the next bank)" % Keys.hint("find_bank"))
		return
	var err := bank_error(local_family, k.index, action)
	if err != "":
		hud.notify(err)
		return
	match action:
		"deal":
			hud.notify("The manager of %s now washes our dirty money" % k.bank_name)
		"deposit":
			hud.notify("We put $%d in %s" % [mini(money[local_family], GameData.BANK_MOVE), k.bank_name])
		"withdraw":
			hud.notify("We took $%d out of %s" % [mini(savings[local_family], GameData.BANK_MOVE), k.bank_name])
	request_bank(k.index, action)


## The bank where one of family f's crew stands at the door, or null.
func bank_with_crew(f: int):
	for k in banks:
		var at: Vector2 = k.door()
		for u in get_units(f):
			if not u.is_inside() and u.position.distance_to(at) <= GameData.BANK_REACH:
				return k
	return null


## The bank a bank key acts on: the selected one, else one our crew is at.
func _action_bank():
	return selected_bank if selected_bank != null else bank_with_crew(local_family)


var _bank_cycle := -1


## Camera to the next bank (nearest to our HQ first) and show its panel.
func find_next_bank() -> void:
	if banks.is_empty():
		return
	var home: Vector2 = hqs[local_family].position if hqs[local_family] != null else camera.position
	var order := banks.duplicate()
	order.sort_custom(func(a, b): return a.center().distance_to(home) < b.center().distance_to(home))
	_bank_cycle = (_bank_cycle + 1) % order.size()
	var k = order[_bank_cycle]
	set_selection([])
	select_bank(k)
	center_camera(k.center())


func bank_at(p: Vector2):
	for k in banks:
		if k.rect.grow(6.0).has_point(p):
			return k
	return null


func select_bank(k) -> void:
	if selected_bank != null and is_instance_valid(selected_bank):
		selected_bank.highlighted = false
	selected_bank = k
	if k != null:
		selected_cop = null
		k.highlighted = true
		select_business(null)
		select_precinct(-1)
		select_lot(null)


func request_renew(i: int, on: bool) -> void:
	if is_authority:
		police.set_renew(i, local_family, on)
	else:
		police.deal(i)["renew"] = on  # shown at once; the host confirms
		_net_renew.rpc_id(1, i, on)


@rpc("any_peer", "call_remote", "reliable")
func _net_renew(i: int, on: bool) -> void:
	var f := _sender_family()
	if f >= 0 and police.has_deal(i) and not police.is_agency(i):
		police.set_renew(i, f, on)


## Host side: a standing arrangement paid the chief again on its own.
func on_bribe_renewed(i: int, family: int, cost: int) -> void:
	bribes += 1
	score.add(family, "bribes")
	score.add(family, "bribe_spent", cost)
	var p: Dictionary = police.deal(i)
	if autoplay:
		print("AUTOPLAY: %s renewed %s for $%d at %.0fs" % [GameData.FAMILY_SHORT[family], p["name"], cost, match_time])
	elif family == local_family:
		hud.notify("Our envelope reached %s again: $%d for another %d hours" % [p["chief"], cost, int(p["time_left"])])


## Send a racketeer to run racket `l`.
func request_work(units: Array, l) -> void:
	if is_authority:
		issue_work(units, l)
	else:
		_net_work.rpc_id(1, _ids(units), l.index)


func issue_work(units: Array, l) -> void:
	for u in units:
		u.command_work(l)


@rpc("any_peer", "call_remote", "reliable")
func _net_work(ids: PackedInt32Array, index: int) -> void:
	var f := _sender_family()
	if f >= 0 and index >= 0 and index < backlots.size():
		issue_work(_own_units(f, ids), backlots[index])


## Our racketeers that aren't running a racket or already on their way to one.
func free_racketeers(f: int) -> Array:
	return get_units(f).filter(func(u): return u.type_id == "racketeer" and u.works_at == null and u.work_target == null and (u.visible or u.in_hq))


## "" if family f could send a racketeer to racket `l` now.
func send_racketeer_error(f: int, l) -> String:
	var err: String = l.work_error(f)
	if err != "":
		return err
	if get_units(f).any(func(u): return u.type_id == "racketeer" and u.work_target == l):
		return "A racketeer is already on his way"
	if free_racketeers(f).is_empty():
		return "No free racketeer: hire one at the headquarters [%s]" % Keys.hint("hire_racketeer")
	return ""


## Lot panel button: the nearest free racketeer heads to the selected racket.
func send_racketeer_selected() -> void:
	var l = selected_lot
	if l == null or game_over:
		return
	var err := send_racketeer_error(local_family, l)
	if err != "":
		hud.notify(err)
		return
	var free := free_racketeers(local_family)
	var u = free[0]
	for r in free:
		if r.position.distance_to(l.center()) < u.position.distance_to(l.center()):
			u = r
	request_work([u], l)
	hud.notify("%s is on his way to run the %s. Keep him safe: he can't fight." % [u.display_name(), l.type_name()])


func _run_mode_test() -> void:
	if _mode_cases.is_empty():
		for n in world.get_children():
			if n is RivalAI and (n.family == 0 or n.family == 1):
				n.set_physics_process(false)  # nobody else gives our test pieces orders
		var corners := [Vector2(0.12, 0.12), Vector2(0.88, 0.12), Vector2(0.12, 0.88), Vector2(0.88, 0.88), Vector2(0.5, 0.06), Vector2(0.5, 0.94), Vector2(0.06, 0.5)]
		# [name, our mode, how far the rival stands (share of the usual reach), rival shoots first, we walk past]
		var plan := [
			["cautious, rival out of usual reach", GameData.MODE_CAUTIOUS, 1.3, false, false],
			["aggressive, rival out of usual reach", GameData.MODE_AGGRESSIVE, 1.3, false, false],
			["evasive, rival close", GameData.MODE_EVASIVE, 0.5, false, false],
			["evasive, rival shoots him", GameData.MODE_EVASIVE, 0.5, true, false],
			["cautious, rival shoots him", GameData.MODE_CAUTIOUS, 0.5, true, false],
			["cautious, walks past a rival", GameData.MODE_CAUTIOUS, 0.6, false, true],
			["aggressive, walks past a rival", GameData.MODE_AGGRESSIVE, 0.6, false, true],
		]
		for i in plan.size():
			var c: Array = plan[i]
			var at := Nav.nearest_walkable(GameData.WORLD_SIZE * corners[i])
			var me = spawn_unit(0, "gunman", at)
			me.set_mode(c[1])
			var reach: float = me.attack_range() + GameData.aggro_range(me.skill(GameData.EYES))
			var spot := Nav.nearest_walkable(at + Vector2(reach * c[2], 0.0))
			if spot.distance_to(at) < reach * c[2] * 0.7:
				spot = Nav.nearest_walkable(at + Vector2(0.0, reach * c[2]))
			var rival = spawn_unit(1, "thug", spot)
			me.spotted = 0xFF
			rival.spotted = 0xFF
			if c[3]:
				rival.command_attack(me)
			if c[4]:
				me.command_move(spot + (spot - at).normalized() * 300.0)
			_mode_cases.append({"name": c[0], "me": me, "rival": rival, "start": at, "spot": spot, "fought": false, "fled": 0.0, "shoots": c[3]})
		return
	if not _mode_cases[0].has("checked"):
		_mode_cases[0]["checked"] = true
		# Saves and the network both carry the mode.
		var saved: Array = make_save()["units"].filter(func(e): return e["type"] == "gunman" and int(e["family"]) == 0)
		print("AUTOPLAY: mode test saved modes %s" % str(saved.map(func(e): return int(e["gangster"].get("mode", -1))).slice(-7)))
		var buf := StreamPeerBuffer.new()
		buf.data_array = _pack_units()
		var sent := {}
		while buf.get_position() < buf.get_size():
			var id := buf.get_u16()
			buf.seek(buf.get_position() + 9)
			var hb := buf.get_u8()
			buf.seek(buf.get_position() + 4)
			sent[id] = hb >> 6
		print("AUTOPLAY: mode test sent modes %s" % str(_mode_cases.map(func(c): return sent.get(c["me"].net_id, -1))))
	for c in _mode_cases:
		var me = c["me"]
		var rival = c["rival"]
		if not is_instance_valid(me) or not is_instance_valid(rival):
			continue
		if not c["shoots"]:
			rival.command_stop()
			rival.position = c["spot"]  # hold still: the test is about our man
		if me.attack_target == rival:
			c["fought"] = true
		c["fled"] = maxf(c["fled"], me.position.distance_to(c["start"]) if not c["shoots"] or me.attack_target == null else 0.0)
	if match_time >= 9.0:
		for c in _mode_cases:
			var me = c["me"]
			var alive: bool = is_instance_valid(me) and me.hp > 0.0
			var gap: float = me.position.distance_to(c["rival"].position) if alive and is_instance_valid(c["rival"]) else -1.0
			print("AUTOPLAY: mode test [%s]: picked a fight %s, moved %.0f from start, now %.0f from rival%s" % [
				c["name"], c["fought"], c["fled"], gap, "" if alive else " (dead)"])
		get_tree().quit()


func _run_racketeer_test() -> void:
	var f := 0
	if _racketeer_lot == null:
		var home: Vector2 = hqs[f].position
		var best = null
		for l in backlots:
			if l.ring.size() == 8 and l.ring.all(func(b): return b is Business) and (best == null or l.center().distance_to(home) < best.center().distance_to(home)):
				best = l
		_racketeer_lot = best
		for b in best.ring:
			b.set_owner_family(f, Business.Status.OWNED)
		best.recompute()
		dirty[f] += 5000
		var err := _do_build(f, best.index, "gambling")
		print("AUTOPLAY: racketeer test: gambling den on lot %d, %.0f from the HQ: %s" % [best.index, best.center().distance_to(home), err if err != "" else "ok"])
		return
	var l = _racketeer_lot
	if _racketeer_lost_test:
		if _racketeer_broke_at < 0.0 and l.staffed and l.startup >= 0.2:
			_racketeer_broke_at = match_time
			_racketeer_worker = l.worker
			l.ring[3].set_owner_family(1, Business.Status.OWNED)
			print("AUTOPLAY: racketeer test: the %ss took one building of the block at startup 20%%+" % GameData.FAMILY_SHORT[1])
		elif _racketeer_broke_at >= 0.0 and match_time >= _racketeer_broke_at + 40.0:
			var w = _racketeer_worker
			var alive: bool = w != null and is_instance_valid(w)
			print("AUTOPLAY: racketeer test (lost) done: lot staffed %s, running %s, income %d, holder %d; racketeer %s, on the street %s, in HQ %s, works_at %s" % [
				l.staffed, l.is_running(), l.income_for(f), l.holder(), "alive" if alive else "gone",
				alive and w.visible, alive and w.in_hq, alive and w.works_at != null])
			get_tree().quit()
		return
	if not _racketeer_raided and l.staffed and l.startup >= 0.5:
		_racketeer_raided = true
		print("AUTOPLAY: racketeer test: sending a raid at startup %d%%: %s" % [roundi(l.startup * 100.0), police.start_raid(l)])
	if match_time >= 200.0:
		print("AUTOPLAY: racketeer test done: staffed %s, startup %d%%, closed %d, income %d, jailed racketeers %d" % [
			l.staffed, roundi(l.startup * 100.0), l.closed_hours, l.income_for(f), jail.filter(func(j): return j["type"] == "racketeer").size()])
		get_tree().quit()


## Host side: a racketeer went in and took over the running of a racket.
func on_work_started(u, l) -> void:
	if autoplay:
		print("AUTOPLAY: %s racketeer %s starts running the %s at lot %d at %.0fs (startup %d%%)" % [
			GameData.FAMILY_SHORT[u.family], u.display_name(), l.type_name(), l.index, match_time, roundi(l.startup * 100.0)])
	_tally.clear()
	_tell_family(u.family, "%s is running the %s in %s now" % [u.display_name(), l.type_name(), districts[l.district].district_name])


## Host side: a racketeer walked out because his family lost the block.
func on_work_lost(u, l) -> void:
	_tally.clear()
	if autoplay:
		print("AUTOPLAY: %s racketeer %s is back on the street: the block round lot %d was broken at %.0fs (racket %s, startup now %d%%)" % [
			GameData.FAMILY_SHORT[u.family], u.display_name(), l.index, match_time, "running" if l.is_running() else "stopped", roundi(l.startup * 100.0)])
	_tell_family(u.family, "We lost part of the block: the %s has stopped and %s is out on the street. Select him and right-click the HQ to get him to safety" % [
		l.type_name(), u.display_name()])
	_ping_family(u.family, u.position)


func on_work_refused(u, _l, err: String) -> void:
	_tell_family(u.family, "%s: %s" % [u.display_name(), err])


## Host side: a message for one family's player, wherever they sit.
func _tell_family(f: int, text: String) -> void:
	if f == local_family and not autoplay:
		hud.notify(text)
	elif online:
		var seat: Dictionary = Net.slots[f] if f >= 0 and f < Net.slots.size() else {}
		var peer := int(seat.get("peer", -1)) if seat.get("kind", "") == "human" else -1
		if peer > 1:
			_net_notify_family.rpc_id(peer, text)


@rpc("authority", "call_remote", "reliable")
func _net_notify_family(text: String) -> void:
	hud.notify(text)


func request_enter(units: Array, b) -> void:
	if is_authority:
		issue_enter(units, b)
	else:
		_net_enter.rpc_id(1, _ids(units), b.index)


@rpc("any_peer", "call_remote", "reliable")
func _net_enter(ids: PackedInt32Array, index: int) -> void:
	var f := _sender_family()
	if f >= 0 and index >= 0 and index < businesses.size():
		issue_enter(_own_units(f, ids), businesses[index])


## "" if family f could hire one more guard for business b right now.
func guard_error(f: int, b) -> String:
	if b.owner_family != f:
		return "Only a building we own can have guards"
	if b.contested or b.control < 99.9:
		return "Not while rivals are leaning on it"
	for r in b.inside.size():
		if b.inside[r] > 0 and is_enemy(f, r):
			return "Not while rivals are inside"
	if b.guards >= GameData.MAX_GUARDS:
		return "%s already has %d guards, the most it can take" % [b.business_name, GameData.MAX_GUARDS]
	if cash(f) < GameData.guard_price():
		return "A guard costs $%d" % GameData.guard_price()
	return ""


## Hire a guard for the selected building (or dismiss one).
func hire_guard_selected() -> void:
	var b = selected_business
	if b == null:
		return
	var err := guard_error(local_family, b)
	if err != "":
		hud.notify(err)
		return
	if is_authority:
		_do_hire_guard(local_family, b.index)
	else:
		_net_hire_guard.rpc_id(1, b.index)


func dismiss_guard_selected() -> void:
	var b = selected_business
	if b == null or b.owner_family != local_family or b.guards <= 0:
		return
	if is_authority:
		_do_dismiss_guard(local_family, b.index)
	else:
		_net_dismiss_guard.rpc_id(1, b.index)


func _do_hire_guard(f: int, index: int) -> bool:
	if index < 0 or index >= businesses.size():
		return false
	var b = businesses[index]
	if guard_error(f, b) != "":
		return false
	pay(f, GameData.guard_price())
	var g = spawn_unit(f, "guard", b.center())
	g.skills = GameData.GUARD_SKILLS.duplicate()
	g._go_inside(b, true)
	b.guards += 1
	score.add_type(f, "hired", "guard")
	if f == local_family and hud != null and not autoplay:
		hud.notify("Hired a guard for %s: $%d, then $%d a day" % [b.business_name, GameData.guard_price(), g.wage()])
	return true


func _do_dismiss_guard(f: int, index: int) -> void:
	if index < 0 or index >= businesses.size():
		return
	for u in units_inside(businesses[index]):
		if u.family == f and u.type_id == "guard":
			u.arrested = true  # not a death: he just goes home
			u.net_remove()
			businesses[index].guards -= 1
			return


@rpc("any_peer", "call_remote", "reliable")
func _net_hire_guard(index: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_hire_guard(f, index)


@rpc("any_peer", "call_remote", "reliable")
func _net_dismiss_guard(index: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_dismiss_guard(f, index)


## Our crew posted in the selected building step out and are selected.
func guards_out_selected() -> void:
	var b = selected_business
	if b == null:
		return
	if is_authority:
		_do_guards_out(local_family, b.index)
	else:
		_net_guards_out.rpc_id(1, b.index)


func _do_guards_out(f: int, index: int) -> void:
	if index < 0 or index >= businesses.size():
		return
	var out := []
	for u in units_inside(businesses[index]):
		if u.family == f and u.type_id != "guard":
			u.leave_building()
			u.command_stop()
			out.append(u)
	if f == local_family and not out.is_empty():
		set_selection(out)


@rpc("any_peer", "call_remote", "reliable")
func _net_guards_out(index: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_guards_out(f, index)


func request_build(l, k: String) -> void:
	if is_authority:
		_do_build(local_family, l.index, k)
	else:
		_net_build.rpc_id(1, l.index, k)


func _do_build(family: int, i: int, k: String) -> String:
	if i < 0 or i >= backlots.size():
		return "No such lot"
	var l = backlots[i]
	var err: String = l.build_error(family, k, cash(family))
	if err == "":
		pay(family, GameData.ILLEGAL_TYPES[k]["cost"])
		l.build(family, k)
		if autoplay:
			print("AUTOPLAY: %s opened a %s in %s at %.0fs" % [GameData.FAMILY_SHORT[family], l.type_name(), districts[l.district].district_name, match_time])
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_build(i: int, k: String) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_build(f, i, k)


func request_takeover(b) -> void:
	if is_authority:
		_do_takeover(local_family, b.index)
	else:
		_net_takeover.rpc_id(1, b.index)


func _do_takeover(family: int, index: int) -> String:
	if index < 0 or index >= businesses.size():
		return "No such business"
	var b = businesses[index]
	if b.is_allys(family):
		return b.hand_over(family)
	var err: String = b.takeover_error(family, legal_cash(family))
	if err == "":
		pay_legal(family, b.takeover_cost(family))
		b.take_over(family)
		_tally = {}
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_takeover(index: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_takeover(f, index)


func _do_recruit(family: int, slot: int) -> String:
	var err: String = hqs[family].enqueue_error(slot)
	if err == "":
		hqs[family].enqueue(slot)
	return err


@rpc("any_peer", "call_remote", "reliable")
func _net_recruit(slot: int) -> void:
	var f := _sender_family()
	if f >= 0:
		_do_recruit(f, slot)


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
	if code <= -1000 and -1000 - code - 1 < city_hall.wards.size():
		target = city_hall.official(-1000 - code - 1)
	elif code <= -100 and police.chief_of(-100 - code) != null:
		target = police.chief_of(-100 - code)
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
func _net_mode(ids: PackedInt32Array, m: int) -> void:
	var f := _sender_family()
	if f >= 0:
		for u in _own_units(f, ids):
			u.set_mode(m)


@rpc("any_peer", "call_remote", "reliable")
func _net_rally(p: Vector2) -> void:
	var f := _sender_family()
	if f >= 0:
		hqs[f].rally_point = Nav.nearest_walkable(p)


## Test stand-in for a joined player under --autoplay: exercises every order
## type over the network without needing the AI's view of unit state.
func _client_bot(delta: float) -> void:
	_bot_timer -= delta
	if _bot_timer > 0.0 or eliminated[local_family]:
		return
	_bot_timer = 2.0
	request_recruit(randi() % GameData.BOARD_SIZE)
	if not allies_of(local_family).is_empty() and randi() % 4 == 0:
		request_ping(hqs[local_family].position if hqs[local_family] != null else GameData.WORLD_SIZE / 2.0)
		if cash(local_family) > 1500:
			request_gift()
	for u in get_units(local_family):
		for spec in GameData.SPECIALTY_ORDER:
			if promote_error(local_family, u, spec) == "" and cash(local_family) > 1500:
				request_promote(u, spec)
				break
	if cash(local_family) > 1500 and randf() < 0.1:
		request_bribe(police.precinct_at(hqs[local_family].position))
	for b in businesses:
		if b.takeover_error(local_family, legal_cash(local_family)) == "" and legal_cash(local_family) > 300:
			request_takeover(b)
			break
	var mine := get_units(local_family).filter(func(u): return u.type_id != "boss")
	if mine.is_empty():
		return
	var hq_pos: Vector2 = hqs[local_family].position
	for l in backlots:
		if l.build_error(local_family, "distillery", cash(local_family)) == "":
			request_build(l, "distillery")
			break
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
		if mine[i].is_idle():
			request_enter([mine[i]], targets[(i / 2) % targets.size()])


# --- Saving and loading --------------------------------------------------------

## "" if this match can be saved now, otherwise why not.
func save_error() -> String:
	if not is_authority:
		return "Only the host can save an online match"
	if game_over:
		return "The match is over"
	return ""


## "" if a saved match can be loaded now, otherwise why not.
func load_error(slot: String) -> String:
	if online:
		return "Leave the online match to load a saved game"
	if not SaveGame.exists(slot):
		return "%s is empty" % SaveGame.slot_label(slot)
	if SaveGame.read(slot).is_empty():
		return "%s can't be read by this version" % SaveGame.slot_label(slot)
	return ""


func save_to(slot: String) -> String:
	var err := save_error()
	if err != "":
		return err
	err = SaveGame.write(slot, make_save())
	if err == "" and online and multiplayer.get_peers().size() > 0:
		_net_saved.rpc(SaveGame.slot_label(slot).to_lower(), local_family)
	return err


## Tells every joined player that the host saved the match.
@rpc("authority", "call_remote", "reliable")
func _net_saved(label: String, f: int) -> void:
	hud.notify("The host (%s) saved the game to %s." % [GameData.FAMILY_SHORT[f], label])
	if autoplay:
		print("AUTOPLAY: told the host saved to %s" % label)


func load_from(slot: String) -> void:
	var err := load_error(slot)
	if err != "":
		hud.notify(err)
		return
	SaveGame.start(get_tree(), SaveGame.read(slot))


## Everything the simulation needs to carry on later from this moment.
func make_save() -> Dictionary:
	var units := []
	for u in get_units() + police.cops():
		units.append({
			"family": u.family, "type": u.type_id, "pos": SaveGame.vec(u.position), "hp": u.hp,
			"heat": u.heat, "seen": SaveGame.vec(u.last_seen), "moving": u.has_move_order,
			"attack_move": u.attack_move, "goal": SaveGame.vec(u.move_target),
			"home": u.home if u is Cop else 0,
			"gangster": u.skill_state() if not u is Cop else {},
			"inside": u.inside.index if u.inside != null else -1,
			"enter": u.enter_target.index if u.enter_target != null else -1,
			"in_hq": u.in_hq, "hq_bound": u.hq_bound, "stationed": u.stationed,
			"works_at": u.works_at.index if u.get("works_at") != null else -1,
			"work_target": u.work_target.index if u.get("work_target") != null else -1,
		})
	var biz := []
	for b in businesses:
		biz.append([b.owner_family, b.status, b.control_family, snappedf(b.control, 0.01)])
	var hq_data := []
	for h in hqs:
		hq_data.append(null if h == null else {
			"hp": h.hp, "queue": Array(h.queue), "board": Array(h.board), "hitman": Array(h.hitman), "racketeer": Array(h.racketeer), "build": h.build_progress, "rally": SaveGame.vec(h.rally_point), "repair": h.repairing})
	var precincts := []
	for p in police.all_deals():
		precincts.append([p["payroll"], p["time_left"], p["grudge"], p["grudge_left"], p["renew"]])
	return {
		"local_family": local_family,
		"kill_marks": kill_marks.map(func(m): return [m["pos"].x, m["pos"].y, m["at"]]),
		"seed": Net.match_seed,
		"kinds": Net.slots.map(func(s): return s["kind"]),
		"slot_teams": Net.slots.map(func(s): return s["team"]),
		"styles": Net.slots.map(func(s): return {"name": s.get("name", ""), "color": s.get("color", 0), "boss": s.get("boss", "")}),
		"teams": teams.duplicate(),
		"eliminated": eliminated.duplicate(),
		"win_rules": Net.win_rules.duplicate(true),
		"difficulty": Net.difficulty,
		"ai_level": Net.ai_level,
		"earnings_view": Net.earnings_view,
		"earnings_known": range(businesses.size()).filter(func(i): return businesses[i].earnings_known),
		"map_size": Net.map_size,
		"business_count": businesses.size(),
		"match_time": match_time,
		"money": money.duplicate(),
		"dirty": dirty.duplicate(),
		"savings": savings.duplicate(),
		"banks": banks.map(func(k): return k.launderer),
		"seizures": seizures,
		"arrests": arrests,
		"bribes": bribes,
		"raids": raids,
		"score": score.pack(),
		"payday_in": payday_in,
		"game_hours": game_hours,
		"clock_speed": clock_speed,
		"paydays": paydays,
		"boss_dead": boss_dead.duplicate(),
		"known_hqs": known_hqs.duplicate(),
		"hq_burned": _hq_burned.duplicate(),
		"hq_shops": hq_shops.duplicate(),
		"lots": Array(backlots.map(func(l): return l.pack())),
		"lot_startup": Array(backlots.map(func(l): return snappedf(l.startup, 0.001))),
		"jail": jail.duplicate(true),
		"businesses": biz,
		"hqs": hq_data,
		"units": units,
		"precincts": precincts,
		"police_timers": [police._spawn, police._tip],
		"city_hall": city_hall.save_state(),
		"state_police": Net.state_police,
		"state_security": Net.state_security,
		"security_files": state_security.save_state() if state_security != null else [],
		"chief_homes": police.chiefs.map(func(c): return c.home_known),
		"camera": SaveGame.vec(camera.position),
		"camera_zoom": camera.zoom.x,
	}


## Puts a saved match back on top of the freshly built city.
func _apply_save(s: Dictionary) -> void:
	match_time = float(s["match_time"])
	# Saves from before the clock could change speed ran at 1 game minute per
	# real second by default.
	game_hours = float(s.get("game_hours", match_time / 60.0))
	Net.win_rules = Net.clean_win_rules(s.get("win_rules"))
	for f in GameData.MAX_FAMILIES:
		money[f] = int(s["money"][f])
		dirty[f] = int(s.get("dirty", GameData.per_family(0))[f])
		savings[f] = int(s.get("savings", GameData.per_family(0))[f])
		eliminated[f] = bool(s["eliminated"][f])
	arrests = int(s["arrests"])
	bribes = int(s["bribes"])
	raids = int(s.get("raids", 0))
	score.unpack(s.get("score", []))
	seizures = int(s.get("seizures", 0))
	var bank_owners: Array = s.get("banks", [])
	if bank_owners.size() == banks.size():
		for i in banks.size():
			banks[i].set_launderer(int(bank_owners[i]))
	if s.has("clock_speed"):
		_apply_clock_speed(float(s["clock_speed"]))
	payday_in = minf(float(s.get("payday_in", day_seconds)), day_seconds)
	kill_marks.clear()
	for m in s.get("kill_marks", []):
		kill_marks.append({"pos": Vector2(float(m[0]), float(m[1])), "at": float(m[2])})
	paydays = int(s.get("paydays", 0))
	var known: Array = s.get("known_hqs", known_hqs)
	for f in GameData.MAX_FAMILIES:
		known_hqs[f] = int(known[f])
	for f in GameData.MAX_FAMILIES:
		boss_dead[f] = bool(s.get("boss_dead", boss_dead)[f])
		_hq_burned[f] = bool(s.get("hq_burned", _hq_burned)[f])
	# Burned HQs became businesses, in the order the save lists them (older
	# saves don't list them: family order, and their shops start free).
	var shops: Array = []
	for f in s.get("hq_shops", []):
		shops.append(int(f))
	for f in GameData.MAX_FAMILIES:
		if _hq_burned[f] and not shops.has(f):
			shops.append(f)
	for f in shops:
		hq_to_business(f)
	var saved_count := int(s["business_count"])
	if saved_count <= businesses.size() and saved_count >= businesses.size() - hq_shops.size():
		for i in saved_count:
			var b = businesses[i]
			var e: Array = s["businesses"][i]
			b.owner_family = int(e[0])
			b.status = int(e[1])
			b.control_family = int(e[2])
			b.control = float(e[3])
			b.queue_redraw()
	if autoplay:
		for k in hq_shops.size():
			var b = businesses[businesses.size() - hq_shops.size() + k]
			print("AUTOPLAY: loaded %s HQ lot as %s, owner %d status %d" % [GameData.FAMILY_SHORT[hq_shops[k]], b.business_name, b.owner_family, b.status])
	for i in s.get("earnings_known", []):
		if int(i) < businesses.size():
			businesses[int(i)].earnings_known = true
	for d in districts:
		d.recompute()
	var lots: Array = s.get("lots", [])
	if lots.size() == backlots.size():
		var starts: Array = s.get("lot_startup", [])
		for i in backlots.size():
			backlots[i].unpack(int(lots[i]))
			# Saves from before racketeers: their rackets were already up and running.
			backlots[i].startup = float(starts[i]) if starts.size() == backlots.size() else 1.0
			backlots[i].clear_worker(false)  # the racketeers below take their places again
	else:
		for l in backlots:
			l.recompute()
	for f in hqs.size():
		var h = hqs[f]
		var e = s["hqs"][f]
		if h == null or e == null:
			continue
		h.hp = float(e["hp"])
		h.queue.assign(e["queue"].map(_candidate_from_save))
		h.board.assign(e.get("board", []).map(_candidate_from_save))
		var hm: Array = e.get("hitman", [])
		h.hitman = _candidate_from_save(hm) if hm.size() == 4 else []
		var rk: Array = e.get("racketeer", [])
		h.racketeer = _candidate_from_save(rk) if rk.size() == 4 else []
		h.build_progress = float(e["build"])
		h.rally_point = SaveGame.to_vec(e["rally"])
		h.repairing = bool(e.get("repair", false))
		h.queue_redraw()
	jail = []
	jail_counts = GameData.per_family(0)
	for j in s["jail"]:
		var f := int(j["family"])
		jail.append({"family": f, "type": str(j["type"]), "time": float(j["time"]), "gangster": j.get("gangster", {})})
		jail_counts[f] += 1
	var deal_idx: Array = police.deal_indices()
	for k in mini(s["precincts"].size(), deal_idx.size()):
		var i: int = deal_idx[k]
		var e: Array = s["precincts"][k]
		var p: Dictionary = police.deal(i)
		p["payroll"] = int(e[0])
		p["time_left"] = minf(float(e[1]), GameData.BRIBE_HOURS_MAX)
		p["renew"] = bool(e[4]) if e.size() > 4 else false
		p["grudge"] = int(e[2])
		p["grudge_left"] = float(e[3])
	city_hall.load_state(s.get("city_hall"))
	if state_security != null:
		state_security.load_state(s.get("security_files"))
	var homes: Array = s.get("chief_homes", [])
	for k in mini(homes.size(), police.chiefs.size()):
		police.chiefs[k].home_known = int(homes[k])
	police._spawn = float(s["police_timers"][0])
	police._tip = float(s["police_timers"][1])
	police.queue_redraw()
	for e in s["units"]:
		var f := int(e["family"])
		var t := str(e["type"])
		if not (GameData.UNIT_TYPES.has(t) or t == "cop"):
			continue
		if t == "cop" and int(e.get("home", 0)) >= police.agent_index():
			continue  # State Security agents on a raid aren't saved: they left
		var u = spawn_unit(f, t, SaveGame.to_vec(e["pos"]))
		if t != "cop":
			u.apply_skill_state(e.get("gangster", {}))
		u.hp = float(e["hp"])
		u.heat = float(e["heat"])
		u.last_seen = SaveGame.to_vec(e["seen"])
		if bool(e["moving"]):
			if bool(e["attack_move"]):
				u.command_attack_move(SaveGame.to_vec(e["goal"]))
			else:
				u.command_move(SaveGame.to_vec(e["goal"]))
		if u is Cop:
			u.home = int(e["home"])
		var inside_i := int(e.get("inside", -1))
		var enter_i := int(e.get("enter", -1))
		if inside_i >= 0 and inside_i < businesses.size():
			u.command_stop()
			u._go_inside(businesses[inside_i], bool(e.get("stationed", false)))
		elif enter_i >= 0 and enter_i < businesses.size():
			u.command_enter(businesses[enter_i])
		elif bool(e.get("in_hq", false)) and hqs[f] != null and hqs[f].hp > 0.0:
			u.command_stop()
			u._go_into_hq(hqs[f])
		elif bool(e.get("hq_bound", false)):
			u.command_enter_hq()
		var work_i := int(e.get("works_at", -1))
		var walk_i := int(e.get("work_target", -1))
		if t == "racketeer" and work_i >= 0 and work_i < backlots.size() and backlots[work_i].work_error(f) == "":
			u.command_stop()
			u._work_door = backlots[work_i].door_near(u.position)
			u._start_work(backlots[work_i])
		elif t == "racketeer" and walk_i >= 0 and walk_i < backlots.size():
			u.command_work(backlots[walk_i])


## JSON turns every number into a float: put a hiring candidate
## [type_id, name_id, skills, price] back into ints.
static func _candidate_from_save(c) -> Array:
	return [str(c[0]), int(c[1]), Array(c[2]).map(func(v): return int(v)), int(c[3])]


## One line for test logs: who holds what.
func save_summary() -> String:
	var parts := []
	for f in active_families():
		parts.append("%s $%d clean $%d dirty $%d bank %d crew %d biz %d dist" % [GameData.FAMILY_SHORT[f], money[f], dirty[f], savings[f], get_units(f).size(), businesses_held(f), districts_owned(f)])
	return "t=%.0fs %s, %d cops, %d jailed" % [match_time, ", ".join(parts), police.cops().size(), jail.size()]


# --- Player commands ----------------------------------------------------------

func recruit(slot: int) -> void:
	if game_over or get_tree().paused:
		return
	var err: String = hqs[local_family].enqueue_error(slot)
	if err != "":
		hud.notify(err)
		return
	var c: Array = hqs[local_family].candidate(slot)
	request_recruit(slot)
	if c[0] == "hitman":
		hud.notify("Hired the hitman %s. Right-click a police chief or a rival boss to put out a contract." % GameData.gangster_name(c[1]))
	elif c[0] == "racketeer":
		hud.notify("Hired the racketeer %s. Right-click one of our rackets to send him there to run it." % GameData.gangster_name(c[1]))
	else:
		hud.notify("Hired %s" % GameData.gangster_name(c[1]))


## Promote the one selected gangster into a specialist.
func promote_selected(spec: String) -> void:
	if game_over or selected.size() != 1:
		return
	var err := promote_error(local_family, selected[0], spec)
	if err != "":
		hud.notify(err)
		return
	request_promote(selected[0], spec)
	hud.notify("%s is now our %s" % [GameData.gangster_name(selected[0].name_id), GameData.SPECIALTIES[spec]["name"]])


func save_group(n: int) -> void:
	var units := selected.filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
	if units.is_empty():
		groups.erase(n)
		hud.notify("Group %d cleared" % n)
		return
	groups[n] = units
	hud.notify("Group %d: %d crew. Press %d to select them, twice to jump to them." % [n, units.size(), n])


## Select control group n; pressing it twice quickly centres the camera on it.
func select_group(n: int) -> void:
	var units: Array = groups.get(n, []).filter(func(u): return is_instance_valid(u) and u.hp > 0.0 and u.family == local_family)
	groups[n] = units
	if units.is_empty():
		hud.notify("Group %d is empty. Select crew and press %s to make it." % [n, Keys.hint("group_save_%d" % n)])
		return
	var out := units.filter(func(u): return u.visible)
	set_selection(out)
	if not out.is_empty():
		Sfx.unit_selected(out[0])
	for u in units:
		if not u.visible:
			u.reselect = true  # inside a building: joins when he comes out
	var now := Time.get_ticks_msec()
	if n == _last_group and now - _last_group_time < 400 and not out.is_empty():
		var c := Vector2.ZERO
		for u in out:
			c += u.position
		center_camera(c / out.size())
	_last_group = n
	_last_group_time = now


func set_selection(units: Array, select_hq := false) -> void:
	for u in selected:
		if is_instance_valid(u):
			u.selected = false
	for u in get_units(local_family):
		u.reselect = false  # a new selection: crew still inside stay out of it
	selected = units.duplicate()
	selected_hall = ""
	selected_ward = -1
	if not selected.is_empty() or select_hq:
		selected_cop = null
	if not selected.is_empty():
		# Picking crew swaps the info panel from the building to them.
		select_business(null)
		select_precinct(-1)
		select_lot(null)
		select_bank(null)
		prison_selected = false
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
	refresh_supply()
	if autoplay and _pause_test and match_time >= 15.0 and not get_tree().paused:
		_run_pause_test()
	selected = selected.filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
	var dir := Vector2.ZERO
	if Keys.is_held("camera_left"):
		dir.x -= 1
	if Keys.is_held("camera_right"):
		dir.x += 1
	if Keys.is_held("camera_up"):
		dir.y -= 1
	if Keys.is_held("camera_down"):
		dir.y += 1
	if not autoplay and DisplayServer.window_is_focused() and not _pan_drag and not hud.covers_map():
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


func quick_save() -> void:
	var err := save_to("quick")
	hud.notify(err if err != "" else "Game saved (quick save). %s loads it." % Keys.hint("quick_load"))


func select_boss() -> void:
	var boss = boss_of(local_family)
	if boss != null:
		set_selection([boss])
		Sfx.unit_selected(boss)
		center_camera(boss.position)


func _handle_key(event: InputEventKey) -> void:
	var action: String = "" if event.keycode == KEY_ESCAPE else Keys.action_for(event)
	if action == "quick_load":
		load_from("quick")
		return
	if game_over:
		if action == "restart":
			restart()
		return
	if event.keycode == KEY_ESCAPE:
		action = "escape"  # fixed, can't be rebound
	match action:
		"quick_save":
			quick_save()
		"help":
			hud.toggle_help()
		"mute":
			Sfx.toggle_mute()
			hud.notify("Sound off" if Sfx.muted else "Sound on")
		"clock_faster":
			step_clock_speed(1)
		"clock_slower":
			step_clock_speed(-1)
		"saves":
			hud.toggle_save_panel()
		"pause":
			toggle_pause()
		"hire_1":
			recruit(0)
		"hire_2":
			recruit(1)
		"hire_3":
			recruit(2)
		"hire_4":
			recruit(3)
		"hire_hitman":
			recruit(GameData.HITMAN_SLOT)
		"hire_racketeer":
			recruit(GameData.RACKETEER_SLOT)
		"send_racketeer":
			send_racketeer_selected()
		"boss":
			select_boss()
		"boss_hq":
			request_boss_hq()
		"all_out":
			request_leave_hq()
		"picked_out":
			request_leave_hq_picked()
		"repair_hq":
			request_repair_hq()
		"attack_move":
			if not selected.is_empty():
				attack_move_armed = true
		"stop":
			request_stop(selected)
		"mode_evasive":
			request_mode(selected, GameData.MODE_EVASIVE)
		"mode_cautious":
			request_mode(selected, GameData.MODE_CAUTIOUS)
		"mode_aggressive":
			request_mode(selected, GameData.MODE_AGGRESSIVE)
		"select_all":
			set_selection(get_units(local_family))
			if not selected.is_empty():
				Sfx.unit_selected(selected[0])
		"home":
			center_camera(hqs[local_family].position)
		"takeover":
			takeover_selected()
		"guards_out":
			guards_out_selected()
		"hire_guard":
			hire_guard_selected()
		"dismiss_guard":
			dismiss_guard_selected()
		"renew":
			toggle_renew_selected()
		"bribe":
			if prison_selected:
				bail_selected()
			elif selected_bank != null:
				bank_action(selected_bank, "deal")
			elif selected_hall == "state":
				request_city("bribe", -1)
			elif selected_hall == "hall" and selected_ward >= 0:
				request_city("bribe", selected_ward)
			elif selected_lot != null and selected_lot.kind != "":
				request_city("tip", selected_lot.index)
			else:
				bribe_selected()
		"bank_deposit":
			bank_action(_action_bank(), "deposit")
		"bank_withdraw":
			bank_action(_action_bank(), "withdraw")
		"find_bank":
			find_next_bank()
		"ping":
			request_ping(get_global_mouse_position())
		"gift":
			request_gift()
		"territory":
			hud.toggle_territory()
		"hire_menu":
			hud.toggle_hire_menu()
		_ when action.begins_with("group_save_"):
			save_group(int(action.trim_prefix("group_save_")))
		_ when action.begins_with("group_"):
			select_group(int(action.trim_prefix("group_")))
		"escape":
			if attack_move_armed:
				attack_move_armed = false
			elif hud.help_visible():
				hud.close_help()
			elif hud.save_panel_visible():
				hud.toggle_save_panel()
			elif hud.newspaper_visible():
				hud.close_newspaper()
			elif hud.territory_visible():
				hud.toggle_territory()
			elif get_tree().paused or (selected.is_empty() and selected_business == null and selected_cop == null
					and selected_precinct < 0 and selected_lot == null and not prison_selected and selected_bank == null):
				toggle_pause()  # Esc with nothing to close opens (or closes) the pause menu
			else:
				clear_selection()


## Drop every selection: crew, HQ, building, lot, bank, station, prison, cop.
func clear_selection() -> void:
	set_selection([])
	select_business(null)
	select_precinct(-1)
	select_lot(null)
	select_bank(null)
	prison_selected = false
	selected_cop = null
	selected_hall = ""
	selected_ward = -1


## True while the mouse is over a menu, panel or button of the HUD (any
## control that takes the mouse), so the map leaves wheel turns there alone.
func mouse_over_menu() -> bool:
	return get_viewport().gui_get_hovered_control() != null


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var wp := get_global_mouse_position()
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			# The wheel scrolls the open screen or the menu under the mouse, never the map,
			# even when that menu has already scrolled to its end.
			if event.pressed and not hud.covers_map() and not mouse_over_menu():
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
			if not u.is_inside() and box.has_point(u.position):
				picked.append(u)
	else:
		var best = null
		var best_d := INF
		for u in get_units(local_family):
			if u.is_inside():
				continue
			var dist: float = wp.distance_to(u.position)
			if dist < u.radius + 6.0 and dist < best_d:
				best = u
				best_d = dist
		if best != null:
			picked.append(best)
		elif not additive and hqs[local_family].covers(wp):
			if hq_selected:
				clear_selection()  # second click on the HQ: deselect it
				return
			set_selection([], true)
			select_business(null)
			select_precinct(-1)
			Sfx.building_selected("hq")
			return
		elif not additive:
			for o in city_hall.officials:
				if o.shown() and wp.distance_to(o.position) < o.radius + 6.0:
					select_hall("state" if o.ward < 0 else "hall", o.ward)
					Sfx.chief_selected()
					return
			for o in city_hall.officials:
				if o.home_known_by(local_family) and o.house_rect().has_point(wp):
					if selected_hall != "" and selected_ward == o.ward:
						clear_selection()
						return
					select_hall("state" if o.ward < 0 else "hall", o.ward)
					Sfx.building_selected("station")
					return
			if state_security != null and state_security.office_at(wp):
				if selected_hall == "security":
					clear_selection()
					return
				select_hall("security", -1)
				Sfx.building_selected("station")
				return
			if city_hall.hall_at(wp) or city_hall.state_house_at(wp):
				var kind := "hall" if city_hall.hall_at(wp) else "state"
				if selected_hall == kind:
					clear_selection()
					return
				select_hall(kind, -1)
				Sfx.building_selected("bank")
				return
			for c in police.chiefs:
				if c.shown() and wp.distance_to(c.position) < c.radius + 6.0:
					set_selection([])
					if police.is_agency(c.precinct):
						select_hall("security", -1)
						Sfx.chief_selected()
						return
					select_precinct(c.precinct)
					Sfx.chief_selected()
					return
			for c in police.cops():
				if wp.distance_to(c.position) < c.radius + 6.0:
					set_selection([])
					select_business(null)
					select_precinct(-1)
					select_lot(null)
					select_bank(null)
					selected_cop = c
					Sfx.cop_selected()
					return
			if police.prison_at(wp):
				if prison_selected:
					clear_selection()
					return
				set_selection([])
				select_precinct(-1)
				select_business(null)
				select_bank(null)
				prison_selected = true
				Sfx.building_selected("prison")
				return
			var bank = bank_at(wp)
			if bank != null:
				if bank == selected_bank:
					clear_selection()
					return
				set_selection([])
				select_bank(bank)
				Sfx.building_selected("bank")
				return
			var station := police.station_at(wp)
			if station >= 0:
				if station == selected_precinct:
					clear_selection()
					return
				set_selection([])
				select_precinct(station)
				Sfx.building_selected("station")
				return
			var b = business_at(wp, 0.0)
			if b == null:
				b = disguise_at(wp)
			if b != null:
				if b == selected_business:
					clear_selection()
					return
				set_selection([])
				select_business(b)
				Sfx.building_selected("shop")
				return
			var l = lot_at(wp)
			if l != null:
				if l == selected_lot:
					clear_selection()
					return
				set_selection([])
				select_lot(l)
				Sfx.building_selected("lot")
				return
	if picked.is_empty() and not additive:
		clear_selection()  # a click on the street or empty ground drops whatever was selected
		return
	if additive:
		for u in selected:
			if not picked.has(u):
				picked.append(u)
	set_selection(picked)
	if not picked.is_empty():
		Sfx.unit_selected(picked[0])


func _order_at(wp: Vector2, attack_move: bool) -> void:
	if selected.is_empty():
		if hq_selected:
			request_rally(wp)
		return
	var target = find_enemy_near(wp, local_family, 14.0)
	if target == null:
		for c in police.cops() + police.chiefs + city_hall.officials:
			if c.hp > 0.0 and c.get("inside") == null and (not c is Chief or c.shown()) and wp.distance_to(c.position) < c.radius + 6.0:
				target = c
	if target != null:
		request_attack(selected, target)
		Sfx.unit_ordered(selected, "attack")
		markers.append({"pos": target.position, "age": 0.0, "attack": true})
		return
	var own_hq = hqs[local_family]
	if own_hq != null and own_hq.hp > 0.0 and own_hq.covers(wp):
		# Into our own headquarters, out of harm's way.
		request_enter_hq(selected)
		Sfx.unit_ordered(selected, "home")
		markers.append({"pos": own_hq.door(), "age": 0.0, "attack": false})
		return
	var b = business_at(wp, 0.0)
	if b != null:
		# Send the crew in through the front door: to take it over, or to
		# guard it if it's already ours.
		if b.owner_family >= 0 and teams[b.owner_family] == teams[local_family]:
			hud.notify("Posting guards in %s: they stay inside until you call them out [%s]" % [b.business_name, Keys.hint("guards_out")])
		request_enter(selected, b)
		Sfx.unit_ordered(selected, "enter")
		select_business(b)
		markers.append({"pos": b.door(), "age": 0.0, "attack": false})
		return
	var lot = lot_at(wp)
	if lot != null:
		var racketeers := selected.filter(func(u): return u.is_unarmed())
		if not racketeers.is_empty():
			# Racketeers go in to run the place; the rest of the crew walk them to the door.
			var err: String = lot.work_error(local_family)
			if err != "":
				hud.notify(err)
			else:
				request_work(racketeers.slice(0, 1), lot)
				var door: Vector2 = lot.door_near(racketeers[0].position)
				var escort := selected.filter(func(u): return u != racketeers[0])
				if not escort.is_empty():
					request_move(escort, door, true)
				Sfx.unit_ordered(selected, "enter")
				select_lot(lot)
				markers.append({"pos": door, "age": 0.0, "attack": false})
				return
	var fake = disguise_at(wp)
	if fake != null:
		# A rival HQ posing as a shop: the crew head for its door like any
		# other, and find out what it is once they get close.
		request_move(selected, fake.door() + fake.get_parent().position, false)
		Sfx.unit_ordered(selected, "enter")
		select_business(fake)
		markers.append({"pos": fake.door() + fake.get_parent().position, "age": 0.0, "attack": false})
		return
	request_move(selected, wp, attack_move)
	Sfx.unit_ordered(selected, "attack" if attack_move else "move")
	markers.append({"pos": wp, "age": 0.0, "attack": attack_move})


## Show the City Hall panel ("hall", with mayor w picked if w >= 0) or the
## State House panel ("state").
func select_hall(kind: String, w := -1) -> void:
	clear_selection()
	selected_hall = kind
	selected_ward = w if kind == "hall" else -1


func select_business(b) -> void:
	prison_selected = false
	if b != null:
		select_bank(null)
	if selected_business != null and is_instance_valid(selected_business):
		selected_business.highlighted = false
	selected_business = b
	if b != null:
		selected_cop = null
		b.highlighted = true
		select_precinct(-1)
		select_lot(null)


func district_at(p: Vector2):
	for d in districts:
		if d.rect.grow(GameData.STREET / 2.0).has_point(p):
			return d
	return null


func lot_at(p: Vector2):
	for l in backlots:
		if l.rect.has_point(p):
			return l
	return null


func select_lot(l) -> void:
	if selected_lot != null:
		selected_lot.highlighted = false
	selected_lot = l
	if l != null:
		selected_cop = null
		select_bank(null)
		l.highlighted = true
		select_business(null)
		select_precinct(-1)


## Start an illegal operation on the selected lot.
func build_selected(k: String) -> void:
	var l = selected_lot
	if l == null or game_over:
		return
	var err: String = l.build_error(local_family, k, cash(local_family))
	if err != "":
		hud.notify(err)
		return
	request_build(l, k)
	hud.notify("We opened a %s in %s. It needs a racketeer inside to run: hire one at the HQ [%s] and send him here [%s]" % [
		GameData.ILLEGAL_TYPES[k]["name"], districts[l.district].district_name, Keys.hint("hire_racketeer"), Keys.hint("send_racketeer")])


func select_precinct(i: int) -> void:
	if i >= 0:
		selected_cop = null
	selected_precinct = i
	prison_selected = false
	police.queue_redraw()
	if i >= 0:
		select_bank(null)
		select_business(null)
		select_lot(null)


func bribe_selected() -> void:
	var i := selected_precinct
	if i < 0 or game_over:
		return
	var err: String = police.bribe_error(i, local_family, cash(local_family))
	if err != "":
		hud.notify(err)
		return
	request_bribe(i)
	hud.notify("We slipped %s an envelope" % police.deal(i)["chief"])


## Turn the standing arrangement with the selected chief on or off.
func toggle_renew_selected() -> void:
	if selected_hall == "state" or (selected_hall == "hall" and selected_ward >= 0):
		var w: int = -1 if selected_hall == "state" else selected_ward
		request_city("renew_off" if city_hall._deal(w).get("renew", false) else "renew_on", w)
		return
	var i := selected_precinct
	if i < 0 or game_over:
		return
	var p: Dictionary = police.deal(i)
	if p["payroll"] != local_family:
		hud.notify("Pay %s first, then we can keep him on the payroll" % p["chief"])
		return
	request_renew(i, not p["renew"])
	hud.notify(("%s gets an envelope every time the deal runs out" if not p["renew"] else "No more standing envelopes for %s") % p["chief"])


func takeover_selected() -> void:
	var b = selected_business
	if b == null or game_over:
		return
	if b.is_allys(local_family):
		var ally_err: String = b.ally_takeover_error(local_family)
		if ally_err != "":
			hud.notify(ally_err)
			return
		request_takeover(b)
		return
	var err: String = b.takeover_error(local_family, legal_cash(local_family))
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
	# Zebra crossings at every corner: the only place people cross the road.
	var zebra := Color(0.85, 0.85, 0.8, 0.55)
	var sw := GameData.SIDEWALK
	var half := GameData.STREET / 2.0
	for r in GameData.ROWS + 1:
		for c in GameData.COLS + 1:
			var at := Nav.crossing(Vector2i(c, r))
			for k in range(int(-half) + 6, int(half) - 4, 12):
				if c < GameData.COLS:
					draw_rect(Rect2(at.x + half + 3.0, at.y + k, sw - 6.0, 6.0), zebra)
				if c > 0:
					draw_rect(Rect2(at.x - half - sw + 3.0, at.y + k, sw - 6.0, 6.0), zebra)
				if r < GameData.ROWS:
					draw_rect(Rect2(at.x + k, at.y + half + 3.0, 6.0, sw - 6.0), zebra)
				if r > 0:
					draw_rect(Rect2(at.x + k, at.y - half - sw + 3.0, 6.0, sw - 6.0), zebra)
	draw_rect(Rect2(Vector2.ZERO, GameData.WORLD_SIZE), Color(0.3, 0.3, 0.32), false, 6.0)

