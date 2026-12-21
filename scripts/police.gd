class_name Police
extends Node2D
## The city police: one station and chief per precinct, cops on the beat,
## and the manhunt for wanted gangsters. Thinks only where the match is
## simulated; everywhere it draws the stations and keeps the payroll.

## Stations and the prison each fill one building lot of a block.
const STATION_SIZE := District.LOT_SIZE
const THINK_INTERVAL := 0.5

var main: Node
## {name, chief, station: Vector2, payroll: family or -1, time_left: float,
##  grudge, grudge_left, generation (chiefs killed so far), vacant_left}
var precincts: Array = []
## One Chief node per precinct.
var chiefs: Array = []

var _think := 0.0
var _spawn := 0.0
var _tip := 0.0
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "Police"
	z_index = 1
	_rng.randomize()
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	for r in GameData.PRECINCT_ROWS:
		for c in GameData.PRECINCT_COLS:
			var i := r * GameData.PRECINCT_COLS + c
			precincts.append({
				"name": _ordinal(i + 1) + " Precinct",
				"chief": GameData.CHIEFS[i % GameData.CHIEFS.size()],
				"station": Vector2.ZERO,  # set below from its lot
				"payroll": GameData.NEUTRAL,
				"time_left": 0.0,
				"grudge": GameData.NEUTRAL,  # family whose money he refuses
				"grudge_left": 0.0,
				"generation": 0,
				"vacant_left": 0.0,  # seconds until a dead chief is replaced
			})
	# Each station takes a building lot by the crossing in the middle of its
	# precinct, with its door on that crossing.
	for s in GameData.special_lots():
		var lot := District.lot_rect(m.block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y)
		if s["kind"] == "station":
			precincts[s["precinct"]]["station"] = lot.get_center()
		elif s["kind"] == "prison":
			_prison = lot.get_center()
	# Each chief lives at a street corner of his own precinct.
	var homes := RandomNumberGenerator.new()
	homes.seed = 1932
	for i in precincts.size():
		var c: int = (i % GameData.PRECINCT_COLS) * span.x + [0, 1, 3, 4][homes.randi() % 4]
		var r: int = (i / GameData.PRECINCT_COLS) * span.y + [0, 1, 3, 4][homes.randi() % 4]
		var chief := Chief.new()
		chief.setup(m, self, i, Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c, r) * step + Vector2(18, 18))
		add_child(chief)
		chiefs.append(chief)


var _prison := Vector2.ZERO


## The middle of the city prison, on its lot by PRISON_CROSSING.
func prison_pos() -> Vector2:
	return _prison


const PRISON_SIZE := District.LOT_SIZE


func prison_at(p: Vector2) -> bool:
	return Rect2(prison_pos() - PRISON_SIZE / 2.0, PRISON_SIZE).has_point(p)


## Whose payroll the chief is on, as this screen can tell: always for our
## own team's deal, otherwise only while one of our crew is close enough to
## watch him (its spot range). -1 if nobody, or we can't tell.
func shown_payroll(i: int) -> int:
	var payer: int = precincts[i]["payroll"]
	if payer < 0:
		return payer
	var lf: int = main.local_family
	if main.teams[payer] == main.teams[lf]:
		return payer
	var chief = chiefs[i]
	if chief.hp <= 0.0:
		return GameData.NEUTRAL
	var sight: float = main.sight_factor()
	for u in main.get_units():
		if main.teams[u.family] == main.teams[lf] and u.position.distance_to(chief.position) <= maxf(u.spot_range() * sight, GameData.BRIBE_REACH):
			return payer
	return GameData.NEUTRAL


## Whether this screen can see who pays the chief right now.
func payroll_visible(i: int) -> bool:
	return precincts[i]["payroll"] < 0 or shown_payroll(i) >= 0


## A gangster of the family close enough to the chief to hand him money.
func courier(i: int, family: int):
	var chief = chiefs[i]
	if chief.hp <= 0.0:
		return null
	for u in main.get_units(family):
		if u.position.distance_to(chief.position) <= GameData.BRIBE_REACH:
			return u
	return null


## Host side: the chief of precinct i was shot dead.
func on_chief_killed(i: int, killer: int) -> void:
	var p: Dictionary = precincts[i]
	p["time_left"] = 0.0
	_set_payroll(i, GameData.NEUTRAL)
	p["vacant_left"] = GameData.CHIEF_REPLACE_TIME
	main.on_chief_killed(i, killer)


func _set_generation(i: int, g: int) -> void:
	var p: Dictionary = precincts[i]
	p["generation"] = g
	p["chief"] = GameData.CHIEFS[(i + g * 5) % GameData.CHIEFS.size()]


func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suffix]


func precinct_at(p: Vector2) -> int:
	var size := GameData.WORLD_SIZE / Vector2(GameData.PRECINCT_COLS, GameData.PRECINCT_ROWS)
	var c := clampi(int(p.x / size.x), 0, GameData.PRECINCT_COLS - 1)
	var r := clampi(int(p.y / size.y), 0, GameData.PRECINCT_ROWS - 1)
	return r * GameData.PRECINCT_COLS + c


func precinct_rect(i: int) -> Rect2:
	var size := GameData.WORLD_SIZE / Vector2(GameData.PRECINCT_COLS, GameData.PRECINCT_ROWS)
	return Rect2(Vector2(i % GameData.PRECINCT_COLS, i / GameData.PRECINCT_COLS) * size, size)


## The station under `p`, or -1.
func station_at(p: Vector2) -> int:
	for i in precincts.size():
		if Rect2(precincts[i]["station"] - STATION_SIZE / 2.0, STATION_SIZE).has_point(p):
			return i
	return -1


## True when the chief where this gangster stands is on its family's payroll.
func is_covered(u) -> bool:
	return precincts[precinct_at(u.position)]["payroll"] == u.family


## The price goes down with the best talker the family has inside the precinct.
func bribe_cost(i: int, family: int) -> int:
	var p: int = precincts[i]["payroll"]
	var base: int = GameData.BRIBE_COST
	if p >= 0 and p != family:
		base *= GameData.OUTBID_FACTOR
	return int(round(base * GameData.bribe_mult(main.best_talk_in_precinct(family, i)) / 10.0)) * 10


## "" if the family can pay this chief now, otherwise why not.
func bribe_error(i: int, family: int, cash: int) -> String:
	if i < 0 or i >= precincts.size():
		return "No such precinct"
	if chiefs[i].hp <= 0.0:
		return "The %s has no chief until a new one takes office" % precincts[i]["name"]
	if precincts[i]["grudge"] == family:
		return "%s won't take our money after we shot his men" % precincts[i]["chief"]
	if cash < bribe_cost(i, family):
		return "Not enough money"
	if courier(i, family) == null:
		return "Send one of our crew to meet %s first (he's %s)" % [precincts[i]["chief"], chiefs[i].activity()]
	return ""


## Host side: the family pays the chief (renewing restarts the clock).
func bribe(i: int, family: int) -> void:
	main.money[family] -= bribe_cost(i, family)
	precincts[i]["time_left"] = GameData.BRIBE_TIME
	_set_payroll(i, family)


func _set_payroll(i: int, family: int) -> void:
	var previous: int = precincts[i]["payroll"]
	if previous == family:
		return
	precincts[i]["payroll"] = family
	queue_redraw()
	main.on_payroll_changed(i, previous)


## A gangster shot at a cop: no chief covers his family there any more.
func on_cop_attacked(u, i := -1) -> void:
	if i < 0:
		i = precinct_at(u.position)
	precincts[i]["grudge"] = u.family
	precincts[i]["grudge_left"] = GameData.GRUDGE_TIME
	if precincts[i]["payroll"] == u.family:
		precincts[i]["time_left"] = 0.0
		_set_payroll(i, GameData.NEUTRAL)


func pack() -> Array:
	var out := []
	for p in precincts:
		out.append([p["payroll"], p["time_left"], p["grudge"], p["generation"], chiefs[out.size()].hp])
	return out


func unpack(data: Array) -> void:
	for i in mini(data.size(), precincts.size()):
		precincts[i]["time_left"] = data[i][1]
		precincts[i]["grudge"] = data[i][2]
		if data[i][3] != precincts[i]["generation"]:
			_set_generation(i, data[i][3])
		if data[i][4] < chiefs[i].hp:
			chiefs[i]._flash = 0.12
		chiefs[i].hp = data[i][4]
		_set_payroll(i, data[i][0])


func cops() -> Array:
	return get_tree().get_nodes_in_group("cops").filter(func(c): return c.hp > 0.0)


var _redraw := 0.0


func _process(delta: float) -> void:
	_redraw -= delta
	if _redraw <= 0.0:
		_redraw = 0.25  # payroll stripes depend on who's watching, prison count
		queue_redraw()


func _physics_process(delta: float) -> void:
	if not main.is_authority or main.game_over:
		return
	for i in precincts.size():
		var p: Dictionary = precincts[i]
		if p["payroll"] >= 0:
			p["time_left"] -= delta
			if p["time_left"] <= 0.0:
				_set_payroll(i, GameData.NEUTRAL)
		if p["grudge"] >= 0:
			p["grudge_left"] -= delta
			if p["grudge_left"] <= 0.0:
				p["grudge"] = GameData.NEUTRAL
		if chiefs[i].hp <= 0.0:
			p["vacant_left"] -= delta
			if p["vacant_left"] <= 0.0:
				_set_generation(i, p["generation"] + 1)
				chiefs[i].hp = GameData.CHIEF_HP
				main.on_new_chief(i)
	_spawn -= delta
	_tip -= delta
	_think -= delta
	if _think > 0.0:
		return
	_think = THINK_INTERVAL
	_run_manhunt()


func _run_manhunt() -> void:
	var force := cops()
	var wanted: Array = main.get_units().filter(func(u): return u.is_wanted() and not is_covered(u))
	wanted.sort_custom(func(a, b): return a.heat > b.heat)

	# Call off hunts for gangsters who are gone, cooled off or covered.
	for c in force:
		if c.quarry != null and (not is_instance_valid(c.quarry) or not wanted.has(c.quarry)):
			c.quarry = null
			c.command_stop()

	var retip := _tip <= 0.0
	if retip:
		_tip = GameData.DIFFICULTIES[Net.difficulty]["tip"]
	var needed := 0
	for w in wanted:
		var want: int = GameData.HUNTERS_HUNTED if w.is_hunted() else GameData.HUNTERS_WANTED
		needed += want
		var hunters := force.filter(func(c): return c.quarry == w)
		if hunters.size() < want:
			var free := force.filter(func(c): return c.quarry == null)
			free.sort_custom(func(a, b): return a.position.distance_to(w.last_seen) < b.position.distance_to(w.last_seen))
			while hunters.size() < want and not free.is_empty():
				var c = free.pop_front()
				c.quarry = w
				hunters.append(c)
				_send_search(c, w)
		if retip:
			for c in hunters:
				if not c.has_attack_target():
					_send_search(c, w)

	var patrol_size: int = GameData.DIFFICULTIES[Net.difficulty]["patrol"]
	var groups := {}
	for c in force:
		if c.quarry != null:
			if c.is_idle():
				_send_search(c, c.quarry)
		else:
			if not groups.has(c.home):
				groups[c.home] = []
			groups[c.home].append(c)
	# Each precinct's patrol walks its streets together, corner to corner.
	for i in groups:
		var group: Array = groups[i]
		if group[0].is_idle():
			var spot := _patrol_step(i, group[0].position)
			for k in group.size():
				group[k].command_attack_move(spot + Vector2((k % 2) * 24.0 - 12.0, (k / 2) * 24.0 - 12.0) * (0.0 if group.size() == 1 else 1.0))

	# Keep every patrol at full strength, plus enough cops for the manhunts.
	var patrol_total := GameData.PATROLS * patrol_size
	var desired := mini(patrol_total + needed, patrol_total + GameData.COP_MAX_HUNTERS)
	if force.size() < patrol_total:
		var from := _quietest_precinct(force)
		_spawn_cop(from)
	elif force.size() < desired and _spawn <= 0.0:
		_spawn = GameData.COP_SPAWN_TIME
		_spawn_cop(_nearest_station(wanted[0].last_seen) if not wanted.is_empty() else _quietest_precinct(force))


func _spawn_cop(from: int) -> void:
	var c = main.spawn_unit(GameData.POLICE, "cop", precincts[from]["station"] + Vector2(_rng.randf_range(-30, 30), STATION_SIZE.y / 2.0 + 14.0))
	c.home = from


## The next street corner a patrol in precinct i walks to from `p`: one
## crossing along the street, staying inside the precinct.
func _patrol_step(i: int, p: Vector2) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	var lo := Vector2i((i % GameData.PRECINCT_COLS) * span.x, (i / GameData.PRECINCT_COLS) * span.y)
	var hi := lo + span
	var at := Vector2i(((p - Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0)) / step).round())
	at = at.clamp(lo, hi)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	dirs.shuffle()
	for d in dirs:
		var n: Vector2i = at + d
		if n.x >= lo.x and n.y >= lo.y and n.x <= hi.x and n.y <= hi.y:
			return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(n) * step
	return _patrol_spot(i)


## A wanted gangster is searched for around where it was last seen; a hunted
## one is tracked wherever it goes.
func _send_search(c, w) -> void:
	var center: Vector2 = w.position if w.is_hunted() else w.last_seen
	var spot := center + Vector2.RIGHT.rotated(_rng.randf() * TAU) * _rng.randf() * GameData.SEARCH_SPREAD
	c.command_attack_move(spot)


func _patrol_spot(i: int) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	var c := (i % GameData.PRECINCT_COLS) * span.x + _rng.randi_range(0, span.x)
	var r := (i / GameData.PRECINCT_COLS) * span.y + _rng.randi_range(0, span.y)
	return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c, r) * step


func _quietest_precinct(force: Array) -> int:
	var counts := []
	counts.resize(precincts.size())
	counts.fill(0)
	for c in force:
		counts[c.home] += 1
	return counts.find(counts.min())


func _nearest_station(p: Vector2) -> int:
	var best := 0
	for i in precincts.size():
		if precincts[i]["station"].distance_to(p) < precincts[best]["station"].distance_to(p):
			best = i
	return best


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for i in precincts.size():
		var p: Dictionary = precincts[i]
		var body := Rect2(p["station"] - STATION_SIZE / 2.0, STATION_SIZE)
		if main.selected_precinct == i:
			draw_rect(body.grow(8.0), Color(0.45, 1.0, 0.45), false, 2.0)
		draw_rect(body.grow(4.0), Color(0, 0, 0, 0.45))
		draw_rect(body, Color(0.82, 0.82, 0.86))
		draw_rect(body.grow(-5.0), GameData.COP_COLOR)
		# Blue lamp over the door.
		draw_circle(body.position + Vector2(body.size.x / 2.0, 0), 7.0, Color(0.35, 0.6, 1.0))
		draw_string(font, body.position + Vector2(0, 30), "POLICE", HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 16, Color(0.95, 0.95, 1.0))
		draw_string(font, body.position + Vector2(0, 50), _ordinal(i + 1), HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 13, Color(0.8, 0.85, 1.0))
		if shown_payroll(i) >= 0:
			# A stripe in the colours of the family that pays the chief.
			draw_rect(Rect2(body.position + Vector2(0, body.size.y - 8), Vector2(body.size.x, 8)), GameData.FAMILY_COLORS[p["payroll"]])
	# The city prison: grey walls, barred windows and a yard.
	var prison := Rect2(prison_pos() - PRISON_SIZE / 2.0, PRISON_SIZE)
	if main.prison_selected:
		draw_rect(prison.grow(8.0), Color(0.45, 1.0, 0.45), false, 2.0)
	draw_rect(prison.grow(5.0), Color(0, 0, 0, 0.45))
	draw_rect(prison, Color(0.5, 0.5, 0.52))
	draw_rect(prison.grow(-8.0), Color(0.32, 0.32, 0.34))
	for k in 4:
		var w := Rect2(prison.position + Vector2((prison.size.x - 67.0) / 2.0 + k * 19, 18), Vector2(10, 16))
		draw_rect(w, Color(0.12, 0.12, 0.14))
		for b in 3:
			draw_line(w.position + Vector2(2 + b * 3, 0), w.position + Vector2(2 + b * 3, 16), Color(0.6, 0.6, 0.62), 1.0)
	draw_string(font, prison.position + Vector2(0, 62), "PRISON", HORIZONTAL_ALIGNMENT_CENTER, prison.size.x, 18, Color(0.92, 0.92, 0.95))
	var inside: int = main.jail.size() if main.is_authority else main.jail_counts.reduce(func(a, b): return a + b, 0)
	draw_string(font, prison.position + Vector2(0, 84), "%d inside" % inside, HORIZONTAL_ALIGNMENT_CENTER, prison.size.x, 13, Color(0.85, 0.85, 0.9))
	draw_rect(Rect2(prison.position + Vector2(prison.size.x / 2.0 - 14, prison.size.y - 6), Vector2(28, 6)), Color(0.15, 0.15, 0.17))
