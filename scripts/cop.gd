class_name Cop
extends Unit
## A beat cop. Walks the streets of its precinct and only goes after wanted
## gangsters (and anyone who shoots a cop). Gangsters it brings down are
## arrested rather than killed. The Police node tells it where to search.

## The wanted gangster this cop has been sent after, or null on patrol.
var quarry = null
## The precinct whose streets it patrols (Police.state_index() for a State trooper).
var home := 0
## The back-room racket this cop's squad was sent to raid, or null.
var raid = null
## Walking back to the station after a raid, to go off duty there.
var returning := false
## What the cop is doing, as sent to joined players: see TASKS.
var task_code := 0
const TASKS := ["walking the beat", "hunting a wanted gangster", "on a raid", "heading back to the station", "a State Security agent on a raid"]
## State Security agents: the family whose HQ or racket they are raiding.
## They shoot at that family's gangsters, wanted or not (host side).
var agent_family := -1


## Officer's name, made up from the cop's id so every player sees the same one.
func display_name() -> String:
	var name_id := ((net_id * 40503) & 0xFFFF) & ~(31 << 5)  # no nickname
	return ("Agent " if main.police.is_agent(self) else ("Trooper " if main.police.is_trooper(self) else "Officer ")) + GameData.gangster_name(name_id)


func current_task() -> int:
	if not main.is_authority:
		return task_code
	if main.police.is_agent(self):
		return 4
	if returning:
		return 3
	if raid != null:
		return 2
	return 1 if quarry != null else 0


func pace() -> float:
	if attack_target != null or quarry != null or raid != null:
		return 1.0
	return GameData.COP_BEAT_PACE


func setup(m: Node, _f: int, _t: String, pos: Vector2) -> void:
	super.setup(m, GameData.POLICE, "cop", pos)
	leash = 900.0  # cops keep chasing


func take_damage(amount: float, from: Node2D) -> void:
	if from is Unit and from.family != GameData.POLICE and is_instance_valid(from):
		# Shooting a cop makes you wanted at once, and no chief covers it.
		main.police.on_cop_attacked(from, home if main.police.is_trooper(self) else -1)
		if from.heat < GameData.WANTED_HEAT:
			from.add_heat(GameData.WANTED_HEAT - from.heat)
	super.take_damage(amount, from)


func _is_valid_target(t) -> bool:
	if agent_family >= 0:
		return t != null and is_instance_valid(t) and t is Unit and t.hp > 0.0 and t.family == agent_family and not t.is_inside()
	return t != null and is_instance_valid(t) and t is Unit and t.hp > 0.0 \
		and t.family != GameData.POLICE and t.is_wanted() and not t.is_inside() and not main.police.cop_covers(self, t)


func _find_target(reach: float):
	var best = null
	var best_d := INF
	# A stealthy gangster has to come closer before a cop spots him.
	if _is_valid_target(quarry) and position.distance_to(quarry.position) < maxf(reach, GameData.cop_sight_vs(quarry.skill(GameData.STEALTH))):
		return quarry
	var pool: Array = main.get_units(agent_family) if agent_family >= 0 else main.wanted_units()
	for u in pool:
		if not _is_valid_target(u):
			continue
		var dist: float = position.distance_to(u.position)
		if dist < best_d and dist < maxf(reach, GameData.cop_sight_vs(u.skill(GameData.STEALTH))):
			best_d = dist
			best = u
	return best


func _after_step() -> void:
	if is_instance_valid(attack_target) and attack_target is Unit:
		attack_target.last_seen = attack_target.position


func _body_color() -> Color:
	if main.police.is_agent(self):
		return GameData.AGENT_COLOR
	return GameData.STATE_COP_COLOR if main.police.is_trooper(self) else GameData.COP_COLOR


func _draw() -> void:
	if main.selected_cop == self:
		draw_arc(Vector2.ZERO, radius + 6.0, 0.0, TAU, 24, Color(0.6, 0.8, 1.0), 2.0)
	if current_task() == 2 or current_task() == 4:
		# Raid squads wear a red armband so you can tell them from the beat.
		draw_arc(Vector2.ZERO, radius + 2.5, 0.0, TAU, 20, Color(0.95, 0.3, 0.25), 2.5)
	var payer: int = main.police.cop_owner_shown(self)
	if payer >= 0:
		# On a family's payroll (as far as we can tell): a ring in its colour.
		draw_arc(Vector2.ZERO, radius + 4.5, 0.0, TAU, 20, GameData.FAMILY_COLORS[payer], 2.0)
	super._draw()
	if not main.can_see(main.local_family, self):
		return
	if main.police.is_agent(self):
		_draw_agent()
		return
	if main.police.is_trooper(self):
		# Wide-brimmed brown campaign hat with a gold star.
		draw_rect(Rect2(-radius * 1.1, -radius * 0.62, radius * 2.2, radius * 0.22), Color(0.3, 0.2, 0.1))
		draw_rect(Rect2(-radius * 0.55, -radius * 0.95, radius * 1.1, radius * 0.38), Color(0.36, 0.25, 0.12))
		draw_circle(Vector2(0, -radius * 0.76), 2.4, GameData.FAMILY_COLORS[payer] if payer >= 0 else Color(0.95, 0.8, 0.3))
		return
	# Peaked cap and a little badge: gold, or the paying family's colour.
	draw_rect(Rect2(-radius * 0.9, -radius * 0.75, radius * 1.8, radius * 0.35), Color(0.06, 0.08, 0.16))
	draw_circle(Vector2(0, -radius * 0.58), 2.6 if payer >= 0 else 2.2, GameData.FAMILY_COLORS[payer] if payer >= 0 else Color(0.95, 0.8, 0.3))


## State Security agent: black suit, white shirt and black tie, dark
## glasses, no hat, and "SE" on the chest.
func _draw_agent() -> void:
	var r := radius
	# Cover the "P" with the suit, then the shirt and tie.
	draw_circle(Vector2.ZERO, r - 2.0, GameData.AGENT_COLOR)
	draw_colored_polygon(PackedVector2Array([Vector2(-r * 0.35, -r * 0.1), Vector2(r * 0.35, -r * 0.1), Vector2(0, r * 0.75)]), Color(0.95, 0.95, 0.95))
	draw_colored_polygon(PackedVector2Array([Vector2(-r * 0.1, -r * 0.05), Vector2(r * 0.1, -r * 0.05), Vector2(0, r * 0.6)]), Color(0.05, 0.05, 0.05))
	# Slicked hair and dark glasses.
	draw_rect(Rect2(-r * 0.75, -r * 0.85, r * 1.5, r * 0.25), Color(0.02, 0.02, 0.02))
	draw_rect(Rect2(-r * 0.7, -r * 0.5, r * 0.6, r * 0.22), Color(0.0, 0.0, 0.0))
	draw_rect(Rect2(r * 0.1, -r * 0.5, r * 0.6, r * 0.22), Color(0.0, 0.0, 0.0))
	draw_line(Vector2(-r * 0.1, -r * 0.42), Vector2(r * 0.1, -r * 0.42), Color(0.5, 0.5, 0.5), 1.0)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-30, r + 13.0), "SE", HORIZONTAL_ALIGNMENT_CENTER, 60, 11, Color(0.95, 0.85, 0.5))
