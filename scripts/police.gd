class_name Police
extends Node2D
## The city police: one station and chief per precinct, cops on the beat,
## and the manhunt for wanted gangsters. Thinks only where the match is
## simulated; everywhere it draws the stations and keeps the payroll.

const STATION_SIZE := Vector2(92, 64)
const THINK_INTERVAL := 0.5

var main: Node
## {name, chief, station: Vector2, payroll: family or -1, time_left: float}
var precincts: Array = []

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
			# The station stands on the crossing in the middle of the precinct.
			var cross := Vector2(c * span.x + span.x / 2, r * span.y + span.y / 2)
			precincts.append({
				"name": _ordinal(i + 1) + " Precinct",
				"chief": GameData.CHIEFS[i % GameData.CHIEFS.size()],
				"station": Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + cross * step,
				"payroll": GameData.NEUTRAL,
				"time_left": 0.0,
				"grudge": GameData.NEUTRAL,  # family whose money he refuses
				"grudge_left": 0.0,
			})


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
	if precincts[i]["grudge"] == family:
		return "%s won't take our money after we shot his men" % precincts[i]["chief"]
	if cash < bribe_cost(i, family):
		return "Not enough money"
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
func on_cop_attacked(u) -> void:
	var i := precinct_at(u.position)
	precincts[i]["grudge"] = u.family
	precincts[i]["grudge_left"] = GameData.GRUDGE_TIME
	if precincts[i]["payroll"] == u.family:
		precincts[i]["time_left"] = 0.0
		_set_payroll(i, GameData.NEUTRAL)


func pack() -> Array:
	var out := []
	for p in precincts:
		out.append([p["payroll"], p["time_left"], p["grudge"]])
	return out


func unpack(data: Array) -> void:
	for i in mini(data.size(), precincts.size()):
		precincts[i]["time_left"] = data[i][1]
		precincts[i]["grudge"] = data[i][2]
		_set_payroll(i, data[i][0])


func cops() -> Array:
	return get_tree().get_nodes_in_group("cops").filter(func(c): return c.hp > 0.0)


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
		_tip = GameData.TIP_INTERVAL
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

	for c in force:
		if c.is_idle():
			if c.quarry != null:
				_send_search(c, c.quarry)
			else:
				c.command_attack_move(_patrol_spot(c.home))

	var desired := mini(GameData.PATROL_COPS + needed, GameData.COP_MAX)
	if force.size() < desired and _spawn <= 0.0:
		_spawn = GameData.COP_SPAWN_TIME
		var from := _quietest_precinct(force)
		if not wanted.is_empty() and force.size() >= GameData.PATROL_COPS:
			from = _nearest_station(wanted[0].last_seen)
		var c = main.spawn_unit(GameData.POLICE, "cop", precincts[from]["station"] + Vector2(_rng.randf_range(-30, 30), STATION_SIZE.y / 2.0 + 14.0))
		c.home = from
		c.command_attack_move(_patrol_spot(from))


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
		if p["payroll"] >= 0:
			# A stripe in the colours of the family that pays the chief.
			draw_rect(Rect2(body.position + Vector2(0, body.size.y - 8), Vector2(body.size.x, 8)), GameData.FAMILY_COLORS[p["payroll"]])
