class_name Unit
extends Node2D
## A family soldier. Walks where it's told, fights anything hostile nearby
## when idle or attack-moving, and takes over a business by walking in its
## door and staying inside until it's ours. Gangsters inside can't be seen or
## shot from the street, but rival crews inside the same building shoot it
## out. Crew sent into a building we already hold stay inside as guards:
## a rival can only take it once every guard inside is dead.
## Kills build up heat; a gangster with enough heat is wanted by the police.
## Each gangster has a name and four skills (see GameData) that grow with use.

const LEASH := 320.0  # how far an auto-acquired chase may drag a unit
const SHOT_TIME := 0.08

var main: Node
var net_id := 0
var family := 0
var type_id := "thug"
var stats: Dictionary
var hp := 1.0
var radius := 10.0
var selected := false:
	set(v):
		selected = v
		queue_redraw()

var has_move_order := false
var attack_move := false
var move_target := Vector2.ZERO
var attack_target: Node2D = null
## The business this gangster is walking to, to go inside.
var enter_target = null
## The business this gangster is inside, or null out on the street.
var inside = null
## Posted inside one of our own buildings to guard it: stays in, and fights
## rivals who come in, until ordered out.
var stationed := false
## Sent to enter_target to guard it (it was ours when the order was given).
var guard_order := false
## A racketeer's racket (a BackLot) he is working in, out of sight, or null.
var works_at = null
## The racket a racketeer is walking to, to start work there.
var work_target = null
var _work_door := Vector2.ZERO
## Hiding inside the family's own headquarters, out of harm's way.
var in_hq := false
## Was selected when it went inside: rejoins the selection on the way out.
var reselect := false
var _guard_timer := 0.0
## The building this crew stepped out of to fight; they go back in after.
var _guard_home = null
## Walking home to hide in the headquarters.
var hq_bound := false
## Street route to the current goal (see Nav.find_path) and when to re-plan.
var _path := PackedVector2Array()
var _repath := 0.0
## Took a step of its own this frame, and which way.
var walking := false
var heading := Vector2.ZERO
## Going round people standing in the way: which side (+1/-1) and for how
## much longer; _detour keeps the road kerb open to it meanwhile.
var _dodge_side := 0.0
var _dodge_time := 0.0
var _detour := 0.0

var _auto_target := false
var _auto_anchor := Vector2.ZERO
var _cooldown := 0.0
const SCAN_EVERY := 0.2  # seconds between looks round for an enemy
var _scan := 0.0
var _flash := 0.0
var _shot_time := 0.0
var _shot_to := Vector2.ZERO
## Attack counter and last target, streamed so a client can draw shots.
var shots := 0
var shot_to: Vector2:
	get:
		return _shot_to
var _net_pos := Vector2.ZERO
## Police attention from recent kills; cools off over time.
var heat := 0.0
## Where the police last saw this gangster (its last kill, or a cop's sighting).
var last_seen := Vector2.ZERO
var leash := LEASH
## Attack mode, GameData.MODE_*: how readily he fights on his own.
var mode := GameData.MODE_CAUTIOUS
var max_hp := 1.0

## Who this gangster is: see GameData.gangster_name().
var name_id := 0
## Eyes, shooting, stealth, talk; 1 to 5 (see GameData.SKILLS).
var skills: Array = [1, 1, 1, 1]
## Progress toward the next level of each skill.
var xp: Array = [0.0, 0.0, 0.0, 0.0]
## "" or a key of GameData.SPECIALTIES once promoted.
var specialty := ""
var kills := 0
## Set when the police take it away, so losing a boss to jail isn't a death.
var arrested := false
## Bit t is set while team t can tell this is a gangster (see Main._update_sight).
var spotted := 0
## Seconds left during which recent gunfire gives this gangster away.
var exposed := 0.0


func setup(m: Node, f: int, t: String, pos: Vector2) -> void:
	main = m
	family = f
	type_id = t
	stats = GameData.stats_of(t)
	if f == GameData.POLICE:
		skills = GameData.COP_SKILLS.duplicate()
	elif t == "boss":
		skills = GameData.BOSS_SKILLS.duplicate()
	max_hp = stats["hp"]
	hp = max_hp
	radius = stats["radius"]
	position = pos
	last_seen = pos
	z_index = 2
	add_to_group("cops" if f == GameData.POLICE else "units")


# --- Skills ------------------------------------------------------------------

## Effective level of a skill: a specialist's signature skill goes to 7.
func skill(k: int) -> int:
	if specialty != "" and GameData.SPECIALTIES[specialty]["skill"] == k:
		return GameData.SPECIAL_LEVEL
	return skills[k]


func display_name() -> String:
	if family == GameData.POLICE:
		return "Cop"
	var n := GameData.gangster_name(name_id)
	if type_id == "boss":
		var chosen := Net.boss_name(family)
		return "Boss " + (chosen if chosen != "" else n)
	if specialty != "":
		return "%s %s" % [GameData.SPECIALTIES[specialty]["name"], n]
	return n


func is_veteran() -> bool:
	return type_id != "boss" and type_id != "hitman" and family != GameData.POLICE and specialty == "" \
		and GameData.skill_total(skills) >= GameData.VETERAN_TOTAL


## Pay per in-game day; rises as skills grow.
func wage() -> int:
	if family == GameData.POLICE:
		return 0
	return GameData.wage_of(type_id, skills, specialty)


## How far it picks rival gangsters out of the crowd, before night falls.
func spot_range() -> float:
	return stats.get("spot", 150.0) * GameData.spot_mult(skill(GameData.EYES))


## How long a shot's tracer stays up: a hitman's long shot lingers.
func shot_length() -> float:
	return GameData.SNIPER_SHOT_TIME if stats.get("sniper", false) else SHOT_TIME


func attack_range() -> float:
	return stats["range"] * (1.33 if specialty == "sharpshooter" else 1.0)


## Everything that makes this gangster who it is, as plain values. Used for
## jail, hiring and save games; apply_skill_state() puts it back.
func skill_state() -> Dictionary:
	return {"name_id": name_id, "skills": skills.duplicate(), "xp": xp.duplicate(), "specialty": specialty, "kills": kills, "mode": mode}


func apply_skill_state(d: Dictionary) -> void:
	name_id = int(d.get("name_id", name_id))
	skills = Array(d.get("skills", skills)).map(func(v): return int(v))
	xp = Array(d.get("xp", xp)).map(func(v): return float(v))
	specialty = str(d.get("specialty", specialty))
	kills = int(d.get("kills", kills))
	mode = clampi(int(d.get("mode", mode)), 0, GameData.ATTACK_MODES.size() - 1)
	_refresh_max_hp(true)


func promote(spec: String) -> void:
	specialty = spec
	_refresh_max_hp(false)


func _refresh_max_hp(full: bool) -> void:
	var frac := hp / max_hp if max_hp > 0.0 else 1.0
	max_hp = stats["hp"] * (GameData.SPECIALIST_HP if specialty != "" else 1.0)
	hp = max_hp if full else frac * max_hp


## Host side: practice makes perfect, slowly.
func gain_xp(k: int, amount: float) -> void:
	if family == GameData.POLICE or skills[k] >= GameData.SKILL_MAX:
		return
	if specialty != "" and GameData.SPECIALTIES[specialty]["skill"] == k:
		return
	xp[k] += amount
	var need := GameData.xp_to_next(skills[k])
	if xp[k] >= need:
		xp[k] -= need
		skills[k] += 1
		if skills[k] >= GameData.SKILL_MAX:
			xp[k] = 0.0
		main.on_skill_up(self, k)


## Client side: skills arrive packed in 16 bits with the specialty.
func unpack_skills(bits: int, new_name_id: int) -> void:
	name_id = new_name_id
	for k in 4:
		skills[k] = (bits >> (k * 3)) & 7
	var spec_i := (bits >> 12) & 7
	var spec: String = GameData.SPECIALTY_ORDER[spec_i - 1] if spec_i > 0 else ""
	if spec != specialty:
		promote(spec)


func pack_skills() -> int:
	var bits := 0
	for k in 4:
		bits |= clampi(skills[k], 0, 7) << (k * 3)
	if specialty != "":
		bits |= (GameData.SPECIALTY_ORDER.find(specialty) + 1) << 12
	return bits


func is_alive() -> bool:
	return hp > 0.0


## What this gangster is doing right now, in words, for the info panel.
func activity_text() -> String:
	if works_at != null:
		return "Running the %s" % works_at.type_name()
	if work_target != null:
		return "Walking to the %s to run it" % work_target.type_name()
	if in_hq:
		return "Hiding in our headquarters"
	if inside != null:
		var where = inside.get("business_name")
		if stationed and where != null:
			return "Guarding %s" % where
		return "Inside %s" % where if where != null else "Inside a building"
	if hq_bound:
		return "Heading home to the headquarters"
	if enter_target != null:
		var where = enter_target.get("business_name")
		if where != null and guard_order:
			return "Walking to %s to guard it" % where
		return "Walking to %s to go in" % where if where != null else "Walking to a door"
	if has_attack_target():
		var t = attack_target
		var who: String = t.display_name() if t.has_method("display_name") else "a target"
		return "Shooting at %s" % who
	if has_move_order:
		return "On the move, ready to fight" if attack_move else "On the move"
	return "Standing by"


func is_idle() -> bool:
	return not has_move_order and not has_attack_target() and enter_target == null and inside == null and not in_hq and not hq_bound \
		and works_at == null and work_target == null


## Carries no gun: never shoots, never picks a fight (the racketeer).
## The settings of this gangster's attack mode. Cops always act as before.
func mode_rules() -> Dictionary:
	if family == GameData.POLICE:
		return {"aggro": 1.0, "leash": leash, "on_the_move": false, "flee": false}
	return GameData.ATTACK_MODES[clampi(mode, 0, GameData.ATTACK_MODES.size() - 1)]


func mode_name() -> String:
	return GameData.ATTACK_MODES[clampi(mode, 0, GameData.ATTACK_MODES.size() - 1)]["name"]


## Whether the player can set this one's mode (hired guards take no orders).
func takes_mode() -> bool:
	return family != GameData.POLICE and type_id != "guard"


func set_mode(m: int) -> void:
	if takes_mode():
		mode = clampi(m, 0, GameData.ATTACK_MODES.size() - 1)


## Run from `danger` along the streets, dropping whatever he picked himself.
func _flee_from(danger: Vector2) -> void:
	var away := position - danger
	if away.length() < 1.0:
		away = Vector2.from_angle(randf() * TAU)
	_set_move(position + away.normalized() * GameData.FLEE_DISTANCE, false)


func is_unarmed() -> bool:
	return stats.get("unarmed", false)


## Out of sight and out of reach: in a business, or the boss in his HQ.
func is_inside() -> bool:
	return inside != null or in_hq or works_at != null


func _own_hq():
	return main.hqs[family] if family >= 0 and family < main.hqs.size() else null


## Send this gangster home to hide inside the HQ.
func command_enter_hq() -> void:
	if type_id == "guard":
		return  # hired guards never leave their building
	var hq = _own_hq()
	if in_hq or hq == null or hq.hp <= 0.0:
		return
	_set_move(hq.door(), false)
	hq_bound = true


## Walk to the business's door and go in to take it over.
func command_enter(b) -> void:
	if type_id == "guard":
		return
	if is_unarmed():
		_set_move(b.door(), false)  # a racketeer takes nothing over
		return
	_set_move(b.door(), false)
	enter_target = b
	guard_order = _ours(b)


## Whether our side holds this building.
func _ours(b) -> bool:
	return b.owner_family >= 0 and main.teams[b.owner_family] == main.teams[family]


func has_attack_target() -> bool:
	return _is_valid_target(attack_target)


func command_move(p: Vector2) -> void:
	_set_move(p, false)


func command_attack_move(p: Vector2) -> void:
	_set_move(p, not is_unarmed())


## A racketeer: walk to the racket in middle lot `l` and run it from inside.
func command_work(l) -> void:
	if not is_unarmed():
		return
	if works_at == l:
		return
	var door: Vector2 = l.door_near(position)
	_set_move(door, false)
	work_target = l
	_work_door = door


func command_attack(t: Node2D) -> void:
	if type_id == "guard" or is_unarmed():
		return
	leave_building()
	enter_target = null
	hq_bound = false
	_guard_home = null
	attack_target = t
	_auto_target = false
	has_move_order = false


func command_stop() -> void:
	enter_target = null
	work_target = null
	hq_bound = false
	_guard_home = null
	has_move_order = false
	attack_target = null


func is_wanted() -> bool:
	return heat >= GameData.WANTED_HEAT


func is_hunted() -> bool:
	return heat >= GameData.HUNT_HEAT


func add_heat(amount: float) -> void:
	var was_wanted := is_wanted()
	var was_hunted := is_hunted()
	heat = minf(heat + amount, 12.0)
	last_seen = position
	if is_wanted() != was_wanted or is_hunted() != was_hunted:
		main.on_unit_heat_changed(self)


func take_damage(amount: float, from: Node2D) -> void:
	if hp <= 0.0:
		return
	if hp - amount <= 0.0 and from != null and is_instance_valid(from) and from.get("family") == GameData.POLICE and family != GameData.POLICE:
		main.arrest(self)
		return
	if stationed and inside != null:
		amount *= GameData.GUARD_COVER  # dug in behind the counter
	hp -= amount
	_flash = 0.12
	if hp <= 0.0:
		main.add_kill_mark(position)
		main.on_unit_killed(self, from)
		_die()
		return
	if not _is_valid_target(from) or is_inside() or in_hq or works_at != null:
		return
	var rules := mode_rules()
	if rules["flee"] or (is_unarmed() and mode != GameData.MODE_AGGRESSIVE):
		# Evasive (and any racketeer who isn't told to stand firm) runs for it,
		# unless he is on his way somewhere: then he keeps going.
		if not has_move_order and enter_target == null and work_target == null and not hq_bound:
			_flee_from(from.position)
		return
	if is_unarmed():
		return
	if is_idle() or (rules["on_the_move"] and attack_target == null and not stationed):
		_acquire(from)  # Aggressive turns on whoever shoots him, even mid-walk


func _set_move(p: Vector2, attacking: bool) -> void:
	if type_id == "guard":
		return
	leave_building()
	enter_target = null
	work_target = null
	hq_bound = false
	_guard_home = null
	move_target = Nav.nearest_walkable(p)
	_path = PackedVector2Array()
	has_move_order = true
	attack_move = attacking
	attack_target = null
	_auto_target = false


func _go_inside(b, guard := false) -> void:
	inside = b
	stationed = guard
	guard_order = false
	enter_target = null
	has_move_order = false
	attack_target = null
	position = b.center()
	visible = false
	main.on_unit_entered(self)


## A racketeer goes in through a ring door and starts running racket `l`.
func _start_work(l) -> void:
	works_at = l
	work_target = null
	has_move_order = false
	attack_target = null
	position = l.center()
	visible = false
	l.set_worker(self)
	main.on_unit_entered(self)
	main.on_work_started(self, l)


func _go_into_hq(hq) -> void:
	in_hq = true
	hq_bound = false
	enter_target = null
	has_move_order = false
	attack_target = null
	position = hq.position
	visible = false
	main.on_hid_in_hq(self)


## Step back out onto the sidewalk in front of the door (or out of the HQ,
## or out of the racket a racketeer runs).
func leave_building() -> void:
	if works_at != null:
		var l = works_at
		works_at = null
		if main.is_authority and l.worker == self:
			l.clear_worker()
		position = Nav.nearest_walkable(_work_door if _work_door != Vector2.ZERO else l.door_near(position))
		visible = true
		main.on_unit_left(self)
		return
	if in_hq:
		in_hq = false
		visible = true
		main.on_unit_left(self)
		var hq = _own_hq()
		if hq != null:
			position = Nav.nearest_walkable(hq.door() + Vector2(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0)) * Vector2(absf(hq.facing.y), absf(hq.facing.x)))
		return
	if inside == null:
		return
	position = inside.door() + Vector2(randf_range(-14.0, 14.0), randf_range(-14.0, 14.0)) * Vector2(absf(inside.facing.y), absf(inside.facing.x))
	inside = null
	stationed = false
	visible = true
	main.on_unit_left(self)


func _acquire(t: Node2D) -> void:
	attack_target = t
	_auto_target = true
	_auto_anchor = position


func _is_valid_target(t) -> bool:
	return t != null and is_instance_valid(t) and t.hp > 0.0 and main.is_enemy(family, t.family) and t.get("inside") == null and not t.get("in_hq")


func _die() -> void:
	if works_at != null and main.is_authority and works_at.worker == self:
		works_at.clear_worker()  # the racket loses its racketeer
	remove_from_group("units")
	main.on_unit_died(self)
	queue_free()


## Client side: take the host's latest state for this unit.
func apply_net(pos: Vector2, new_hp: float, new_shots: int, target: Vector2, new_heat := 0.0, is_in := false) -> void:
	if visible == is_in and _net_pos != Vector2.ZERO:
		if is_in:
			main.on_unit_entered(self)
		else:
			main.on_unit_left(self)
	visible = not is_in
	var was_wanted := is_wanted()
	var was_hunted := is_hunted()
	heat = new_heat
	if is_wanted() != was_wanted or is_hunted() != was_hunted:
		main.on_unit_heat_changed(self)
	if _net_pos == Vector2.ZERO:
		position = pos
	_net_pos = pos
	if new_hp < hp:
		_flash = 0.12
	hp = new_hp
	if new_shots != shots:
		exposed = GameData.EXPOSE_TIME
		shots = new_shots
		_shot_to = target
		_shot_time = shot_length()


## Client side: the host no longer reports this unit, so it died.
func net_remove() -> void:
	hp = 0.0
	_die()


func _process(delta: float) -> void:
	if main.is_authority:
		return
	_flash = maxf(_flash - delta, 0.0)
	_shot_time = maxf(_shot_time - delta, 0.0)
	exposed = maxf(exposed - delta, 0.0)
	position = position.lerp(_net_pos, 1.0 - exp(-15.0 * delta))
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not main.is_authority:
		return
	walking = false  # set again below if it takes a step
	_cooldown -= delta
	_flash = maxf(_flash - delta, 0.0)
	_shot_time = maxf(_shot_time - delta, 0.0)
	var was_wanted := is_wanted()
	exposed = maxf(exposed - delta, 0.0)
	heat = maxf(heat - GameData.HEAT_DECAY * delta, 0.0)
	if was_wanted and not is_wanted():
		gain_xp(GameData.STEALTH, GameData.XP_SHOOK_OFF)
	if type_id == "guard":
		if inside == null:
			arrested = true  # not a death: his building is gone, he goes home
			net_remove()
			return
		_shoot_from_windows()
		_fight_indoors()
		return
	if works_at != null:
		var l = works_at
		position = l.center()
		if l.kind == "" or l.owner_family != family or l.holder() != family:
			leave_building()  # the block is lost: nothing left to run
			main.on_work_lost(self, l)
			return
		# Running the place makes him a smoother talker, slowly.
		gain_xp(GameData.TALK, GameData.XP_EXTORT * 0.2 * delta)
		l.worker_talk = skill(GameData.TALK)
		return
	if work_target != null and position.distance_to(_work_door) <= GameData.DOOR_REACH:
		var err: String = work_target.work_error(family)
		var l = work_target
		if err == "":
			_start_work(l)
			return
		command_stop()
		main.on_work_refused(self, l, err)
	if inside != null:
		_guard_timer -= delta
		if not stationed and _guard_timer <= 0.0 and not mode_rules()["flee"]:
			_guard_timer = 0.3
			var rival = _rival_at_door()
			if rival != null:
				# Rivals come for our building: step outside and meet them.
				var b = inside
				leave_building()
				_acquire(rival)
				_guard_home = b  # back in to finish the job once they're dealt with
				return
		_fight_indoors()
		return
	if in_hq:
		var home = _own_hq()
		if home == null or home.hp <= 0.0:
			leave_building()  # the place is burning: run for it
		else:
			position = home.position
			# Wounded crew patch up while they rest at home.
			hp = minf(hp + max_hp / GameData.HQ_HEAL_TIME * delta, max_hp)
			return
	if hq_bound:
		var hq = _own_hq()
		if hq == null or hq.hp <= 0.0:
			hq_bound = false
		elif position.distance_to(hq.door()) <= GameData.DOOR_REACH:
			_go_into_hq(hq)
			return
	if enter_target != null and position.distance_to(enter_target.door()) <= GameData.DOOR_REACH:
		if guard_order:
			_go_inside(enter_target, true)  # posted here: stay in and guard it
			return
		if enter_target.is_secured_by(family) and not enter_target.contested:
			command_stop()  # nothing to do in there, it's already ours
		else:
			_go_inside(enter_target)
			return

	if attack_target != null and not _is_valid_target(attack_target):
		attack_target = null
	var rules := mode_rules()
	if attack_target != null and _auto_target and position.distance_to(_auto_anchor) > float(rules["leash"]):
		attack_target = null
	_scan -= delta
	var aggro: float = rules["aggro"]
	# Evasive crew still fight on an attack-move; they just don't start it.
	if attack_move and aggro <= 0.0:
		aggro = 1.0
	var looking: bool = not has_move_order or attack_move or (rules["on_the_move"] and work_target == null and not hq_bound)
	if attack_target == null and looking and _scan <= 0.0 and not is_unarmed() and aggro > 0.0:
		# Looking round for trouble a few times a second is plenty, and with
		# everyone doing it every tick the big map slowed right down.
		_scan = SCAN_EVERY * randf_range(0.8, 1.2)
		var enemy = _find_target((attack_range() + GameData.aggro_range(skill(GameData.EYES))) * aggro)
		if enemy != null:
			_acquire(enemy)
			gain_xp(GameData.EYES, GameData.XP_SPOT)
	elif is_unarmed() and mode == GameData.MODE_EVASIVE and not has_move_order and work_target == null and _scan <= 0.0:
		# An evasive racketeer standing about walks off when rivals come near.
		_scan = SCAN_EVERY * randf_range(0.8, 1.2)
		var near = main.find_enemy_unit_near(position, family, GameData.aggro_range(skill(GameData.EYES)))
		if near != null and not near.is_unarmed():
			_flee_from(near.position)

	if _guard_home != null and attack_target == null and not has_move_order and enter_target == null:
		var home = _guard_home
		_guard_home = null
		if not home.is_secured_by(family) or home.contested:
			command_enter(home)
	var step := Vector2.ZERO
	var speed: float = stats["speed"] * GameData.MOVE_SPEED * pace()
	if attack_target != null:
		var to_target := attack_target.position - position
		var reach: float = attack_range() + radius + attack_target.radius
		if to_target.length() > reach:
			step = _walk_toward(attack_target.position, speed * delta, delta)
		elif _cooldown <= 0.0:
			_cooldown = stats["cooldown"]
			_shot_to = attack_target.position
			_shot_time = shot_length()
			shots += 1
			exposed = GameData.EXPOSE_TIME
			var victim := attack_target
			if stats.get("sniper", false) and randf() >= GameData.hit_chance(skill(GameData.SHOOTING), to_target.length(), attack_range()):
				# A long shot that goes wide: the tracer ends next to the target.
				_shot_to = victim.position + Vector2.from_angle(randf() * TAU) * randf_range(victim.radius + 10.0, victim.radius + 40.0)
				main.on_sniper_shot(self, victim, false)
			else:
				var dmg: float = stats["damage"] * GameData.damage_mult(skill(GameData.SHOOTING))
				if stats.get("sniper", false) and (victim is Chief or victim.get("type_id") == "boss"):
					dmg *= GameData.CONTRACT_DAMAGE
				victim.take_damage(dmg, self)
				if stats.get("sniper", false):
					main.on_sniper_shot(self, victim, true)
				gain_xp(GameData.SHOOTING, GameData.XP_HIT)
				if victim is Unit and victim.hp <= 0.0:
					_on_kill(victim)
	elif has_move_order:
		var to_goal := move_target - position
		if to_goal.length() <= maxf(4.0, speed * delta):
			position = move_target
			has_move_order = false
			attack_move = false
		else:
			step = _walk_toward(move_target, speed * delta, delta)
			gain_xp(GameData.EYES, GameData.XP_PATROL * delta)

	_after_step()
	var off_path := not Nav.walkable(position)
	if step == Vector2.ZERO and off_path:
		step = _back_to_sidewalk(speed * delta)
	walking = step.length() > 0.001
	if walking:
		heading = step.normalized()
	_detour = maxf(_detour - delta, 0.0)
	position += step + main.separation(self) * delta
	position = position.clamp(Vector2(radius, radius), GameData.WORLD_SIZE - Vector2(radius, radius))
	if _detour > 0.0 or off_path:
		# Stepped into the road to get past a crowd: allowed near the kerb.
		position = Nav.clamp_loose(position, GameData.DETOUR_ROAD)
	else:
		position = Nav.nearest_walkable(position)  # nobody walks through walls
	queue_redraw()


## One step of `dist` along the streets toward `goal`, re-planning the route
## when the goal has moved off it or every second (crowds push people about).
func _walk_toward(goal: Vector2, dist: float, delta: float) -> Vector2:
	_repath -= delta
	if _path.is_empty() or _repath <= 0.0 or _path[_path.size() - 1].distance_to(goal) > Nav.REPATH:
		# Plan from the sidewalk beside us if we stepped into the road.
		_path = Nav.find_path(Nav.nearest_walkable(position), goal)
		_repath = 1.0
	while _path.size() > 1 and position.distance_to(_path[0]) <= maxf(6.0, dist):
		_path.remove_at(0)
	var to := _path[0] - position
	if to.length() > dist:
		to = to.normalized() * dist
	return _steer(to, dist, delta, goal)


## The step `want`, bent round anyone standing in the way. A walker that
## finds the sidewalk blocked steps out into the road beside the crowd,
## walks past it and goes back onto the sidewalk as soon as there is room.
## Standing people are only nudged, not shoved along (see Main.separation).
func _steer(want: Vector2, dist: float, delta: float, goal: Vector2) -> Vector2:
	if want.length() < 0.001:
		return want
	var dir := want.normalized()
	_dodge_time = maxf(_dodge_time - delta, 0.0)
	var kerb := Nav.nearest_walkable(position)
	if kerb.distance_to(position) > 0.5:
		# Out in the road: keep along the kerb rather than cutting back
		# across the crowd, and step up onto the sidewalk ahead once there
		# is room there.
		_detour = 1.0
		var out := (position - kerb).normalized()
		var along := dir - out * dir.dot(out)
		if along.length() > 0.3:
			dir = along.normalized()
			want = dir * dist
		var spot := Nav.nearest_walkable(position + dir * radius * 2.0)
		if main.crowd_count(spot, radius + 2.0, self, dir) == 0:
			_dodge_time = 0.0
			return (spot - position).limit_length(dist) if spot.distance_to(position) < radius * 3.0 else (dir - out).normalized() * dist
	if _blocked_ahead(dir, goal):
		if _dodge_time <= 0.0:
			_dodge_side = _pick_side(dir)
		_dodge_time = GameData.DODGE_TIME
	if _dodge_time > 0.0 and _dodge_side != 0.0:
		_detour = 1.0
		return (dir + dir.orthogonal() * _dodge_side * 1.2).normalized() * dist
	return want


## Someone standing (or coming the other way) right in front of us, who
## isn't where we are going anyway.
func _blocked_ahead(dir: Vector2, goal: Vector2) -> bool:
	var to_goal := position.distance_to(goal)
	for other in main.walkers_near(position, radius + 12.0 + GameData.DODGE_LOOK):
		if other == self or other == attack_target or other.is_inside():
			continue
		if other.walking and other.heading.dot(dir) > 0.5:
			continue  # walking the same way: just follow
		var rel: Vector2 = other.position - position
		var along := rel.dot(dir)
		var gap: float = radius + other.radius
		if along <= 0.0 or along > gap + GameData.DODGE_LOOK or along + gap > to_goal:
			continue
		if absf(rel.cross(dir)) < gap:
			return true
	return false


## Which side to go round on: +1 / -1 along dir.orthogonal(). A side has
## to be walkable (the kerb strip of road counts); the clear one wins, and
## if both have people in the way, the road side, where there is more room.
## Others walking the same way (a patrol in formation) don't count.
func _pick_side(dir: Vector2) -> float:
	var best := 0.0
	var best_score := INF
	for side in [1.0, -1.0]:
		var pt: Vector2 = position + dir.orthogonal() * side * radius * 2.2 + dir * radius
		if not Nav.walkable_loose(pt, GameData.DETOUR_ROAD):
			continue
		var score: float = main.crowd_count(pt, radius * 1.5, self, dir)
		if Nav.walkable(pt):
			score += 0.5  # the sidewalk side: only if it's clearer
		if score < best_score:
			best_score = score
			best = side
	return best


## Left standing out in the road: step back onto the sidewalk once there is
## room for us there.
func _back_to_sidewalk(dist: float) -> Vector2:
	var spot := Nav.nearest_walkable(position)
	if main.crowd_count(spot, radius + 2.0, self) > 0:
		return Vector2.ZERO
	var back := spot - position
	return back if back.length() <= dist else back.normalized() * dist


## A rival gangster on his way in to take our building, or one we can see
## hanging about its door; null if the street outside is clear.
func _rival_at_door():
	var door: Vector2 = inside.door()
	var best = null
	var best_d := INF
	for u in main.get_units():
		if u.is_inside() or not main.is_enemy(family, u.family):
			continue
		var d: float = u.position.distance_to(door)
		if (u.enter_target == inside and d < GameData.GUARD_RANGE * 2.0) or (d < GameData.GUARD_RANGE and main.can_see(family, u)):
			if d < best_d:
				best_d = d
				best = u
	return best


## A hired guard fires from the windows at rivals coming for the door.
func _shoot_from_windows() -> void:
	if _cooldown > 0.0:
		return
	var t = _rival_at_door()
	if t == null or not _is_valid_target(t) or t.position.distance_to(inside.door()) > GameData.GUARD_RANGE:
		return
	_cooldown = stats["cooldown"]
	shots += 1
	t.take_damage(stats["damage"] * GameData.damage_mult(skill(GameData.SHOOTING)), self)
	if t.hp <= 0.0:
		_on_kill(t)


## Rival crews inside the same building shoot it out.
func _fight_indoors() -> void:
	if _cooldown > 0.0 or not inside.contested:
		return
	var foes: Array = main.units_inside(inside).filter(func(u): return main.is_enemy(family, u.family))
	if foes.is_empty():
		return
	var foe = foes[randi() % foes.size()]
	_cooldown = stats["cooldown"]
	shots += 1
	foe.take_damage(stats["damage"], self)
	if foe.hp <= 0.0:
		_on_kill(foe)


## Who this unit picks a fight with on its own. Idle crew only go for
## gangsters; burning down an HQ takes an attack or attack-move order.
func _find_target(reach: float):
	if attack_move:
		return main.find_enemy_near(position, family, reach)
	return main.find_enemy_unit_near(position, family, reach)


func _after_step() -> void:
	pass


func _on_kill(victim) -> void:
	if family == GameData.POLICE:
		return
	kills += 1
	gain_xp(GameData.SHOOTING, GameData.XP_KILL)
	if main.police.is_covered(self):
		return  # the chief on our payroll looks the other way
	var base: float = GameData.HEAT_PER_COP_KILL if victim.family == GameData.POLICE else GameData.HEAT_PER_KILL
	add_heat(base * GameData.heat_mult(skill(GameData.STEALTH)))
	if not is_wanted():
		gain_xp(GameData.STEALTH, GameData.XP_QUIET_KILL)


func _body_color() -> Color:
	return GameData.FAMILY_COLORS[family]


func _draw() -> void:
	if not main.can_see(main.local_family, self):
		# To us it's just another face in the crowd.
		Civilians.draw_person(self, Vector2.ZERO, minf(radius, 11.0), net_id * 7919, _flash > 0.0)
		return
	var col: Color = _body_color()
	if _flash > 0.0:
		col = Color.WHITE
	if selected:
		draw_arc(Vector2.ZERO, radius + 5.0, 0.0, TAU, 24, Color(0.45, 1.0, 0.45), 2.0)
		# How far it can pick rival gangsters out of the crowd.
		draw_arc(Vector2.ZERO, spot_range() * main.sight_factor(), 0.0, TAU, 64, Color(0.45, 1.0, 0.45, 0.18), 1.5)
	elif family != GameData.POLICE and family != main.local_family and main.teams[family] != main.teams[main.local_family]:
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 24, Color(1.0, 0.35, 0.3, 0.8), 1.5)  # spotted rival
	if type_id == "boss":
		draw_arc(Vector2.ZERO, radius + 2.5, 0.0, TAU, 28, GameData.BOSS_COLOR, 2.5)
	draw_circle(Vector2(2, 3), radius, Color(0, 0, 0, 0.35))
	draw_circle(Vector2.ZERO, radius, col.darkened(0.45))
	draw_circle(Vector2.ZERO, radius - 2.0, col)
	# fedora brim
	draw_rect(Rect2(-radius * 0.8, -radius * 0.55, radius * 1.6, radius * 0.3), Color(0.08, 0.08, 0.08, 0.85))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-radius, radius * 0.75), stats["letter"], HORIZONTAL_ALIGNMENT_CENTER, radius * 2.0, int(radius * 1.1), Color(0.05, 0.05, 0.05))

	# Cops always show how hurt they are, so you can pick off a raid squad.
	if selected or hp < max_hp or family == GameData.POLICE:
		var w := radius * 2.4
		var frac: float = clampf(hp / max_hp, 0.0, 1.0)
		var bar := Rect2(Vector2(-w / 2.0, -radius - 9.0), Vector2(w, 4.0))
		draw_rect(bar, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bar.position, Vector2(w * frac, 4.0)), Color(0.3, 0.9, 0.3).lerp(Color(0.95, 0.25, 0.2), 1.0 - frac))

	if family != GameData.POLICE and heat >= 1.0:
		# One pip per kill the police still remember; flashing lights once wanted.
		var pips := int(heat)
		for i in mini(pips, 6):
			draw_circle(Vector2((i - (mini(pips, 6) - 1) / 2.0) * 6.0, -radius - 15.0), 2.2, Color(0.95, 0.3, 0.25) if is_wanted() else Color(0.9, 0.8, 0.4))
		if is_wanted():
			var blink := int(Time.get_ticks_msec() / 250) % 2 == 0
			var ring := Color(0.95, 0.2, 0.2) if blink else Color(0.3, 0.5, 1.0)
			draw_arc(Vector2.ZERO, radius + 8.0, 0.0, TAU, 24, ring, 3.0 if is_hunted() else 2.0)
			# A tag over his head, so you can tell who is wanted without clicking.
			var tag := "HUNTED" if is_hunted() else "WANTED"
			var tf := ThemeDB.fallback_font
			var tw := tf.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var box := Rect2(Vector2(-tw / 2.0 - 3.0, -radius - 32.0), Vector2(tw + 6.0, 13.0))
			draw_rect(box, Color(0.55, 0.05, 0.05, 0.9) if blink else Color(0.1, 0.15, 0.45, 0.9))
			draw_string(tf, Vector2(-tw / 2.0, -radius - 22.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	if specialty != "" or type_id == "boss":
		# A gold star marks the boss and the specialists.
		var c := Vector2(radius * 0.85, radius * 0.85)
		var pts := PackedVector2Array()
		for i in 10:
			var r := 4.5 if i % 2 == 0 else 2.0
			pts.append(c + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * r)
		draw_colored_polygon(pts, GameData.BOSS_COLOR)
	if selected and family != GameData.POLICE:
		var font_s := ThemeDB.fallback_font
		draw_string(font_s, Vector2(-80, radius + 16.0), display_name(), HORIZONTAL_ALIGNMENT_CENTER, 160.0, 11, Color(0.9, 0.95, 0.9))

	if _shot_time > 0.0:
		draw_line(Vector2.ZERO, _shot_to - position, Color(1.0, 0.9, 0.5, _shot_time / shot_length()), 2.5 if stats.get("sniper", false) else 2.0)


## Share of the full walking speed right now (cops stroll on the beat).
func pace() -> float:
	return 1.0
