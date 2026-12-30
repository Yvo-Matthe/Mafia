class_name HQ
extends Node2D
## A family's headquarters: hires gangsters, pays a base income and defends
## itself. Every new face walks out of here, so a family whose HQ burns can't
## hire any more, but it is only finished once its boss is dead.
##
## Hiring works from a board with one fixed slot per gangster type (see
## GameData.UNIT_ORDER) plus the hitman. Each slot holds a candidate of its
## type with a name and random skills; hire him and another of the same type
## takes his place; better skills cost more, and a family with a bigger
## reputation draws better candidates. A candidate is an Array:
## [type_id, name_id, skills, price], plain values that save and sync as is.

const MAX_HP := 2500.0
const GUN_DAMAGE := 9.0
const GUN_RANGE := 170.0
const GUN_COOLDOWN := 1.0
const SHOT_TIME := 0.1

var main: Node
var family := 0
var hp := MAX_HP
var radius := 42.0
## The building's footprint (centred on position) and its street side.
var size := Vector2(84, 84)
var facing := Vector2.DOWN
## Hired candidates waiting to walk out, in order.
var queue: Array = []
## Candidates on offer right now.
var board: Array = []
## The hitman offering his services, a candidate like those on the board,
## hired as slot GameData.HITMAN_SLOT. Empty until rolled.
var hitman: Array = []
var _hitman_timer := GameData.HITMAN_REFRESH
## The racketeer looking for work, hired as slot GameData.RACKETEER_SLOT:
## he runs one of our rackets from the inside. Empty until rolled.
var racketeer: Array = []
var _board_tier := -1
var _best_tier := 0
var _rng := RandomNumberGenerator.new()
var build_progress := 0.0
## Repair mode: while on, the HQ mends itself for money (see GameData.HQ_REPAIR_*).
var repairing := false
var _since_hit := 99.0
var _repair_owed := 0.0
var rally_point := Vector2.ZERO
var selected := false:
	set(v):
		selected = v
		queue_redraw()

var _cooldown := 0.0
var _flash := 0.0
var _shot_time := 0.0
var _shot_to := Vector2.ZERO
var shots := 0
var shot_to: Vector2:
	get:
		return _shot_to


## Takes over building spot `spot` (world rect) in a block, its door on
## the `face` side, out on the sidewalk like every other building's.
func setup(m: Node, f: int, spot: Rect2, face: Vector2) -> void:
	main = m
	family = f
	position = spot.get_center()
	size = spot.size
	facing = face
	radius = minf(size.x, size.y) / 2.0
	z_index = 1
	name = "HQ_%d" % f
	var toward_center := (GameData.WORLD_SIZE / 2.0 - position).normalized()
	rally_point = Nav.nearest_walkable(door() + facing * 40.0 + toward_center * 90.0)
	_rng.randomize()


## What rivals who haven't found us see: an ordinary shop like every other
## building on the block, so an empty lot or a coloured roof can't give the
## HQ away. It is only drawn, never added to the city's businesses.
var _disguise: Business


func disguise_as_shop(spot: Rect2, home: District, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mix: Array = GameData.MIXES[GameData.DISTRICTS[home.index]["mix"]]
	var t: String = mix[rng.randi() % mix.size()]
	var who: String = GameData.BUSINESS_OWNERS[rng.randi() % GameData.BUSINESS_OWNERS.size()]
	_disguise = Business.new()
	_disguise.setup(-1, home.index, t, who, Rect2(spot.position - position, spot.size), home.wealth, facing)
	_disguise.main = main
	_disguise.name = "Disguise"
	# The block it stands on, for the panel's "we hold x of y" line.
	var best := INF
	for l in main.backlots:
		var d: float = l.rect.get_center().distance_to(position)
		if d < best:
			best = d
			_disguise.block = l.index
	_disguise.z_index = -1
	_disguise.visible = false
	add_child(_disguise)


## Whether this screen sees the HQ for what it is.
func shown_as_hq() -> bool:
	return main.knows_hq(main.local_family, family)


## Set once the burned HQ's lot has become an ordinary business (see
## Main.hq_to_business): the HQ is gone from the map, nothing is drawn or
## clicked here any more, and the family keeps the node only as a record.
var retired := false


func retire() -> void:
	retired = true
	repairing = false
	selected = false
	visible = false
	if _disguise != null:
		if main.selected_business == _disguise:
			main.select_business(null)
		_disguise.visible = false


func _show_disguise() -> void:
	if _disguise == null or retired:
		return
	_disguise.visible = not shown_as_hq()
	if not _disguise.visible and main.selected_business == _disguise:
		main.select_business(null)  # found it: the shop front was a cover


## The front door on the sidewalk, where crew walk in and out.
func door() -> Vector2:
	return position + facing * ((absf(facing.x) * size.x + absf(facing.y) * size.y) / 2.0 + 12.0)


## Whether world point p is on the building.
func covers(p: Vector2) -> bool:
	return not retired and Rect2(position - size / 2.0, size).has_point(p)


## Host side: a fresh candidate of type `t` for its slot on the board, as
## good as our name allows.
func roll_candidate(t: String) -> Array:
	var cap := GameData.skill_cap_for_reputation(main.reputation(family))
	var skills := GameData.roll_skills(t, cap, _rng)
	return [t, GameData.random_name_id(_rng), skills, GameData.hire_price(t, skills)]


func roll_hitman() -> Array:
	var skills := GameData.roll_hitman_skills(_rng)
	return ["hitman", GameData.random_name_id(_rng), skills, GameData.hire_price("hitman", skills)]


## Every slot always holds one candidate of its own type, in UNIT_ORDER.
func _refill_board() -> void:
	board.resize(GameData.BOARD_SIZE)
	for i in GameData.BOARD_SIZE:
		var c = board[i]
		if not (c is Array and c.size() == 4 and c[0] == GameData.UNIT_ORDER[i]):
			board[i] = roll_candidate(GameData.UNIT_ORDER[i])
	if hitman.is_empty():
		hitman = roll_hitman()
	if racketeer.is_empty():
		racketeer = roll_candidate("racketeer")


## The candidate behind a recruit slot: the board, or the hitman.
func candidate(slot: int) -> Array:
	if slot == GameData.HITMAN_SLOT:
		return hitman
	if slot == GameData.RACKETEER_SLOT:
		return racketeer
	if slot >= 0 and slot < board.size():
		return board[slot]
	return []


## Crew against the POP_CAP limit: on the street, in jail or on the way.
## Racketeers don't count; they only run rackets.
func crew_count() -> int:
	var n: int = main.get_units(family).filter(func(u): return u.type_id != "racketeer").size()
	n += queue.filter(func(c): return c[0] != "racketeer").size()
	n += main.jail.filter(func(j): return j["family"] == family and j["type"] != "racketeer").size()
	return n


## Racketeers the family has on the street, in jail or on the way.
func racketeers_hired() -> int:
	var n: int = main.get_units(family).filter(func(u): return u.type_id == "racketeer").size()
	n += queue.filter(func(c): return c[0] == "racketeer").size()
	n += main.jail.filter(func(j): return j["family"] == family and j["type"] == "racketeer").size()
	return n


## Hitmen the family has on the street, in jail or on the way.
func hitmen_hired() -> int:
	var n: int = main.get_units(family).filter(func(u): return u.type_id == "hitman").size()
	n += queue.filter(func(c): return c[0] == "hitman").size()
	n += main.jail.filter(func(j): return j["family"] == family and j["type"] == "hitman").size()
	return n


func _update_board(delta: float) -> void:
	var tier := GameData.reputation_tier(main.reputation(family))
	if tier != _board_tier:
		# Word gets around: a whole new crowd comes asking for work.
		if _board_tier >= 0 and tier > _best_tier:
			main.on_reputation_tier(family, tier)
		_board_tier = tier
		_best_tier = maxi(_best_tier, tier)
		board.clear()  # every slot keeps its type, with a new face in it
		racketeer = []
	_hitman_timer -= delta
	if _hitman_timer <= 0.0:
		_hitman_timer = GameData.HITMAN_REFRESH
		hitman = []  # took a job elsewhere; another one turns up
	_refill_board()

## Returns "" if the candidate in board slot `slot` can be hired, otherwise
## the reason it can't.
func enqueue_error(slot: int) -> String:
	if hp <= 0.0:
		return "Headquarters destroyed: nobody can be hired"
	var c := candidate(slot)
	if c.is_empty():
		return "Nobody waiting there"
	if c[0] == "hitman" and hitmen_hired() >= GameData.MAX_HITMEN:
		return "We already have a hitman"
	if queue.size() >= GameData.QUEUE_MAX:
		return "Recruitment queue full"
	if c[0] == "racketeer":
		# Racketeers don't count as crew; we keep one per racket, plus one spare.
		var limit: int = main.operations_of(family) + GameData.SPARE_RACKETEERS
		if racketeers_hired() >= limit:
			return "We have enough racketeers: one per racket plus %d spare (%d)" % [GameData.SPARE_RACKETEERS, limit]
	elif crew_count() >= GameData.POP_CAP:
		return "Family is at full strength (%d)" % GameData.POP_CAP
	if main.cash(family) < c[3]:
		return "Not enough money"
	return ""


## Host side: hire the candidate in `slot`; a new face takes his place.
func enqueue(slot: int) -> bool:
	if enqueue_error(slot) != "":
		return false
	var c := candidate(slot)
	main.pay(family, c[3])
	queue.append(c)
	if slot == GameData.HITMAN_SLOT:
		hitman = roll_hitman()
		_hitman_timer = GameData.HITMAN_REFRESH
	elif slot == GameData.RACKETEER_SLOT:
		racketeer = roll_candidate("racketeer")
	else:
		board[slot] = roll_candidate(GameData.UNIT_ORDER[slot])
	return true


func current_build_fraction() -> float:
	if queue.is_empty():
		return 0.0
	return build_progress / GameData.UNIT_TYPES[queue[0][0]]["build_time"]


func take_damage(amount: float, _from: Node2D) -> void:
	if hp <= 0.0:
		return
	hp = maxf(hp - amount, 0.0)
	_since_hit = 0.0
	if hp <= 0.0:
		repairing = false  # nothing left to repair
	_flash = 0.1
	queue_redraw()


## Client side: take the host's latest state for this HQ.
func apply_net(s: Array) -> void:
	if s[0] < hp:
		_flash = 0.1
	hp = s[0]
	queue = s[1]
	build_progress = s[2]
	board = s[6]
	hitman = s[7]
	repairing = s.size() > 8 and s[8]
	racketeer = s[9] if s.size() > 9 else []
	if family != main.local_family:
		rally_point = s[3]
	if s[4] != shots:
		shots = s[4]
		_shot_to = s[5]
		_shot_time = SHOT_TIME


func _process(delta: float) -> void:
	_show_disguise()
	if main.is_authority:
		return
	_flash = maxf(_flash - delta, 0.0)
	_shot_time = maxf(_shot_time - delta, 0.0)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not main.is_authority or hp <= 0.0:
		return
	_flash = maxf(_flash - delta, 0.0)
	_shot_time = maxf(_shot_time - delta, 0.0)
	_cooldown -= delta

	_update_board(delta)
	_update_repair(delta)
	if not queue.is_empty():
		build_progress += delta
		if build_progress >= GameData.UNIT_TYPES[queue[0][0]]["build_time"]:
			build_progress = 0.0
			var c: Array = queue.pop_front()
			var spawn_at := door() + Vector2(randf_range(-12, 12), randf_range(-12, 12)) * Vector2(absf(facing.y), absf(facing.x))
			var u = main.spawn_unit(family, c[0], Nav.nearest_walkable(spawn_at))
			main.score.add_type(family, "hired", c[0])
			u.apply_skill_state({"name_id": c[1], "skills": c[2]})
			u.command_move(rally_point + Vector2(randf_range(-30, 30), randf_range(-30, 30)))

	if _cooldown <= 0.0:
		var enemy = main.find_enemy_unit_near(position, family, GUN_RANGE + radius)
		if enemy != null:
			_cooldown = GUN_COOLDOWN
			_shot_to = enemy.position
			_shot_time = SHOT_TIME
			shots += 1
			main.discover_hq(enemy.family, family)  # the guards gave it away
			enemy.take_damage(GUN_DAMAGE, self)
	queue_redraw()


## Whether repairs are paused because the HQ was shot at a moment ago.
func repair_paused() -> bool:
	return _since_hit < GameData.HQ_REPAIR_DELAY


## Repair mode: put health back while nobody is shooting at us, and pay for
## every point. Stops by itself when the HQ is whole or the money runs out.
func _update_repair(delta: float) -> void:
	_since_hit += delta
	if not repairing:
		return
	if hp >= MAX_HP:
		repairing = false
		main.on_hq_repair_done(family, true)
		return
	if repair_paused():
		return
	var amount := minf(GameData.HQ_REPAIR_RATE * delta, MAX_HP - hp)
	_repair_owed += amount * GameData.HQ_REPAIR_COST
	var bill := int(_repair_owed)
	if bill > 0:
		if main.cash(family) < bill:
			repairing = false
			main.on_hq_repair_done(family, false)
			return
		main.pay(family, bill)
		_repair_owed -= bill
	hp = minf(hp + amount, MAX_HP)


func _draw() -> void:
	if retired:
		return
	if not main.knows_hq(main.local_family, family):
		return  # somewhere out there, but we don't know where
	var col: Color = GameData.FAMILY_COLORS[family]
	var font := ThemeDB.fallback_font
	var body := Rect2(-size / 2.0, size)
	if hp <= 0.0:
		draw_rect(body, Color(0.12, 0.11, 0.1))
		for i in 6:
			var p := Vector2(-radius + 10 + (i % 3) * 26, -radius + 14 + (i / 3) * 40)
			draw_rect(Rect2(p, Vector2(18, 12)), Color(0.25, 0.22, 0.2))
		draw_string(font, Vector2(-radius, 6), "RUBBLE", HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 14, Color(0.6, 0.6, 0.6))
		return

	if selected:
		draw_arc(Vector2.ZERO, radius * 1.5, 0.0, TAU, 48, Color(0.45, 1.0, 0.45), 2.0)
		draw_line(Vector2.ZERO, rally_point - position, Color(0.45, 1.0, 0.45, 0.6), 1.5)
		draw_circle(rally_point - position, 5.0, Color(0.45, 1.0, 0.45))
	draw_rect(body.grow(4.0), Color(0, 0, 0, 0.4))
	draw_rect(body, Color.WHITE if _flash > 0.0 else Color(0.28, 0.24, 0.2))
	draw_rect(body.grow(-8.0), col.darkened(0.35))
	draw_rect(body.grow(-16.0), col)
	var door_at := facing * ((absf(facing.x) * size.x + absf(facing.y) * size.y) / 2.0 - 3.0)
	var door_size := Vector2(22.0, 6.0) if facing.y != 0.0 else Vector2(6.0, 22.0)
	draw_rect(Rect2(door_at - door_size / 2.0, door_size), Color(0.1, 0.07, 0.05))
	draw_string(font, Vector2(-radius, 6), "HQ", HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 20, Color(0.05, 0.05, 0.05))
	if not main.is_enemy(main.local_family, family):
		var hiding: Array = main.units_in_hq(family)
		if not hiding.is_empty():
			var tag := "BOSS IN" if hiding.size() == 1 and hiding[0].type_id == "boss" else ("%d IN" % hiding.size())
			if hiding.size() > 1 and hiding.any(func(u): return u.type_id == "boss"):
				tag = "BOSS +%d" % (hiding.size() - 1)
			draw_string(font, Vector2(-radius, 24), tag, HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 11, Color(0.98, 0.9, 0.55))

	var w := radius * 2.4
	var frac := hp / MAX_HP
	var bar := Rect2(Vector2(-w / 2.0, -radius - 14.0), Vector2(w, 6.0))
	draw_rect(bar, Color(0, 0, 0, 0.7))
	draw_rect(Rect2(bar.position, Vector2(w * frac, 6.0)), Color(0.3, 0.9, 0.3).lerp(Color(0.95, 0.25, 0.2), 1.0 - frac))
	if not queue.is_empty():
		draw_rect(Rect2(bar.position + Vector2(0, 9), Vector2(w * current_build_fraction(), 3.0)), Color(0.95, 0.85, 0.4))
	if repairing and hp > 0.0:
		draw_string(font, Vector2(-radius, radius - 5.0), "REPAIRING", HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, 10, Color(0.75, 0.9, 1.0))

	if _shot_time > 0.0:
		draw_line(Vector2.ZERO, _shot_to - position, Color(1.0, 0.9, 0.5, _shot_time / SHOT_TIME), 3.0)
