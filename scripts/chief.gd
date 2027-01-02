class_name Chief
extends Node2D
## A precinct's police chief. Works inside the station by day, walks home
## along the streets at nightfall, spends the night at home and
## walks back to the office in the morning. Home is a flat above one of
## the shops in his precinct, an ordinary building that families can lean on
## and take over like any other. Indoors he can't be seen or shot,
## but a gangster at the door can still hand him an envelope. Families
## send a gangster to meet him to pay him off. He can also be shot, which
## ends whatever deal he had and brings down the whole police force on the
## shooter; a new chief takes the office a while later.
##
## Where he is follows from the city clock alone, so every player's game
## works it out for itself and only his health travels over the network.

const RADIUS := 11.0

var main: Node
var police: Node
var precinct := 0
var family := GameData.POLICE
var hp := GameData.CHIEF_HP
var radius := RADIUS
## Station door, the street corners where he turns, and his front door.
var route: Array[Vector2] = []
## The building he lives in (a Business), and its middle.
var home_business = null
var house := Vector2.ZERO
## "station" or "home" while he's indoors, null while out on the street.
## Like a gangster inside a business, nobody can target him in there.
var inside = null
var _flash := 0.0
## Where his office is (the station for a chief) and how the panel says it.
var office := Vector2.ZERO
var office_text := "the station"
## Whether the local player can see him right now: on the street, only while
## one of our team's crew is close enough (Main._update_sight). Indoors he is
## never seen.
var seen := false
## Families (bitmask) that know which building he lives in: a Lookout of
## theirs got close to it (Main._update_sight). Until then his home looks
## like any other shop.
var home_known := 0


func setup(m: Node, p: Node, i: int, home) -> void:
	main = m
	police = p
	precinct = i
	name = "Chief_%d" % i
	z_index = 3
	office = police.deal(i)["station"]
	if police.is_state(i):
		office_text = "the State Police office"
	elif police.is_agency(i):
		office_text = "the State Security office"
	_set_route(police.door_of(i), home)
	add_to_group("chiefs")


func _set_route(door: Vector2, home) -> void:
	home_business = home
	house = home.center()
	var front: Vector2 = home.door()
	route = [door]
	for w in Nav.find_path(door, front):  # along the streets, round the corners
		route.append(w)
	position = door


func is_alive() -> bool:
	return hp > 0.0


func _route_length() -> float:
	var total := 0.0
	for k in range(1, route.size()):
		total += route[k - 1].distance_to(route[k])
	return total


## Point `d` pixels along the way from the station to his home.
func _along(d: float) -> Vector2:
	for k in range(1, route.size()):
		var leg := route[k - 1].distance_to(route[k])
		if d <= leg:
			return route[k - 1].move_toward(route[k], d)
		d -= leg
	return route[route.size() - 1]


## Where the chief is at this hour, and what he's doing.
func where(hours: float) -> Array:
	var on := GameData.CHIEF_OFFICE_HOURS
	var per_hour: float = main.seconds_per_hour()
	var walk_hours := minf(_route_length() / GameData.CHIEF_SPEED / per_hour, GameData.CHIEF_WALK_HOURS_MAX)
	var pace := _route_length() / maxf(walk_hours * per_hour, 0.001)  # px per real second
	if hours >= on.x and hours < on.x + walk_hours:
		var d := (hours - on.x) * per_hour * pace
		return [_along(_route_length() - d), "walking to " + office_text]
	if hours >= on.x and hours < on.y:
		return [office, "in his office at " + office_text]
	if hours >= on.y and hours < on.y + walk_hours:
		var d := (hours - on.y) * per_hour * pace
		return [_along(d), "walking home"]
	return [house, "at home"]


func house_rect() -> Rect2:
	return home_business.rect


func activity() -> String:
	return where(main.clock_hours())[1]


## Whether the local player's family knows where he lives.
func home_known_by(f: int) -> bool:
	return f >= 0 and (home_known >> f) & 1 == 1


## Drawn and clickable for the local player: out on the street and seen.
func shown() -> bool:
	return hp > 0.0 and inside == null and seen


func take_damage(amount: float, from: Node2D) -> void:
	if hp <= 0.0:
		return
	if from is Unit and is_instance_valid(from) and from.family != GameData.POLICE:
		police.on_cop_attacked(from, precinct)
		if from.heat < GameData.WANTED_HEAT:
			from.add_heat(GameData.WANTED_HEAT - from.heat)
	hp = maxf(hp - amount, 0.0)
	_flash = 0.12
	if hp <= 0.0:
		main.add_kill_mark(global_position)
		if from is Unit and is_instance_valid(from):
			from.add_heat(GameData.HEAT_PER_CHIEF_KILL)
		police.on_chief_killed(precinct, from.family if from is Unit and is_instance_valid(from) else GameData.NEUTRAL)


func _process(delta: float) -> void:
	_flash = maxf(_flash - delta, 0.0)
	if hp > 0.0:
		var spot: Array = where(main.clock_hours())
		position = spot[0]
		inside = null
		if spot[1] == "at home":
			inside = "home"
		elif spot[1].begins_with("in his office"):
			inside = "station"
	visible = true
	queue_redraw()


func _draw() -> void:
	_draw_home()
	if not shown():
		return  # indoors: the station and the house show a lit window instead
	var col := Color.WHITE if _flash > 0.0 else (GameData.STATE_COP_COLOR if police.is_state(precinct) else (GameData.AGENT_COLOR if police.is_agency(precinct) else Color(0.16, 0.2, 0.42)))
	if main.selected_precinct == precinct:
		draw_arc(Vector2.ZERO, radius + 5.0, 0.0, TAU, 24, Color(0.45, 1.0, 0.45), 2.0)
	var payer: int = police.shown_payroll(precinct)
	if payer >= 0:
		# Only when one of ours is close enough to see whose envelope he takes.
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 24, GameData.FAMILY_COLORS[payer], 3.0)
	draw_circle(Vector2(2, 3), radius, Color(0, 0, 0, 0.35))
	draw_circle(Vector2.ZERO, radius, col.darkened(0.4))
	draw_circle(Vector2.ZERO, radius - 2.0, col)
	if police.is_agency(precinct):
		# Like his agents: black suit, white shirt, dark glasses, no hat, gold tie pin.
		draw_colored_polygon(PackedVector2Array([Vector2(-radius * 0.35, -radius * 0.1), Vector2(radius * 0.35, -radius * 0.1), Vector2(0, radius * 0.75)]), Color(0.95, 0.95, 0.95))
		draw_colored_polygon(PackedVector2Array([Vector2(-radius * 0.1, -radius * 0.05), Vector2(radius * 0.1, -radius * 0.05), Vector2(0, radius * 0.6)]), Color(0.05, 0.05, 0.05))
		draw_circle(Vector2(0, radius * 0.2), 1.8, Color(0.95, 0.8, 0.3))
		draw_rect(Rect2(-radius * 0.75, -radius * 0.85, radius * 1.5, radius * 0.25), Color(0.6, 0.6, 0.62))  # grey hair
		draw_rect(Rect2(-radius * 0.7, -radius * 0.5, radius * 0.6, radius * 0.22), Color(0, 0, 0))
		draw_rect(Rect2(radius * 0.1, -radius * 0.5, radius * 0.6, radius * 0.22), Color(0, 0, 0))
	else:
		# White peaked cap with gold braid.
		draw_rect(Rect2(-radius * 0.9, -radius * 0.75, radius * 1.8, radius * 0.4), Color(0.92, 0.92, 0.95))
		draw_rect(Rect2(-radius * 0.9, -radius * 0.38, radius * 1.8, 2.0), Color(0.95, 0.8, 0.3))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-50, radius + 14.0), "State chief" if police.is_state(precinct) else ("SE Director" if police.is_agency(precinct) else "Chief"), HORIZONTAL_ALIGNMENT_CENTER, 100, 11, Color(0.85, 0.88, 1.0))
	# Like cops, chiefs always show their health.
	var w := radius * 2.4
	var bar := Rect2(Vector2(-w / 2.0, -radius - 9.0), Vector2(w, 4.0))
	draw_rect(bar, Color(0, 0, 0, 0.7))
	draw_rect(Rect2(bar.position, Vector2(w * hp / GameData.CHIEF_HP, 4.0)), Color(0.95, 0.4, 0.3))


## A small police sign on the building he lives in, lit while he's home.
func _draw_home() -> void:
	if not home_known_by(main.local_family):
		return  # an ordinary shop until one of our Lookouts finds him out
	var r: Rect2 = house_rect()
	r.position -= position
	var lit: bool = inside == "home" and hp > 0.0
	var sign := Rect2(r.position + Vector2(r.size.x - 30.0, 4.0), Vector2(26.0, 16.0))
	if lit:
		# Brighter than white so it still glows under the night tint.
		draw_circle(sign.get_center(), 16.0, Color(1.6, 1.4, 0.6, 0.2))
	draw_rect(sign, GameData.COP_COLOR if not lit else Color(0.5, 0.7, 2.0))
	draw_rect(sign, Color(0.95, 0.8, 0.3), false, 1.5)
	draw_circle(sign.get_center(), 3.0, Color(1.8, 1.5, 0.6) if lit else Color(0.95, 0.8, 0.3))
	if main.selected_precinct == precinct:
		draw_rect(r.grow(4.0), Color(0.45, 1.0, 0.45), false, 2.0)
