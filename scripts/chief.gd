class_name Chief
extends Node2D
## A precinct's police chief. Works inside the station by day, walks home
## along the streets at nightfall, spends the night inside his house and
## walks back to the office in the morning. Indoors he can't be seen or shot,
## but a gangster at the door can still hand him an envelope. Families
## send a gangster to meet him to pay him off. He can also be shot, which
## ends whatever deal he had and brings down the whole police force on the
## shooter; a new chief takes the office a while later.
##
## Where he is follows from the city clock alone, so every player's game
## works it out for itself and only his health travels over the network.

const RADIUS := 11.0
const HOUSE_SIZE := Vector2(50, 40)

var main: Node
var police: Node
var precinct := 0
var family := GameData.POLICE
var hp := GameData.CHIEF_HP
var radius := RADIUS
## Station door, the street corners where he turns, and his front door.
var route: Array[Vector2] = []
## Where his house stands (its middle).
var house := Vector2.ZERO
## "station" or "home" while he's indoors, null while out on the street.
## Like a gangster inside a business, nobody can target him in there.
var inside = null
var _flash := 0.0


func setup(m: Node, p: Node, i: int, home: Vector2) -> void:
	main = m
	police = p
	precinct = i
	name = "Chief_%d" % i
	z_index = 3
	var door: Vector2 = police.precincts[i]["station"] + Vector2(0, police.STATION_SIZE.y / 2.0 + 16.0)
	house = home
	var front := home + Vector2(0, HOUSE_SIZE.y / 2.0 + 10.0)
	route = [door]
	for w in Nav.find_path(door, front):  # along the streets, round the corners
		route.append(w)
	position = door
	add_to_group("chiefs")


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
	var walk_hours := _route_length() / GameData.CHIEF_SPEED / per_hour
	if hours >= on.x and hours < on.x + walk_hours:
		var d := (hours - on.x) * per_hour * GameData.CHIEF_SPEED
		return [_along(_route_length() - d), "walking to the station"]
	if hours >= on.x and hours < on.y:
		return [police.precincts[precinct]["station"], "in his office at the station"]
	if hours >= on.y and hours < on.y + walk_hours:
		var d := (hours - on.y) * per_hour * GameData.CHIEF_SPEED
		return [_along(d), "walking home"]
	return [house, "at home"]


func house_rect() -> Rect2:
	return Rect2(house - HOUSE_SIZE / 2.0, HOUSE_SIZE)


func activity() -> String:
	return where(main.clock_hours())[1]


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
	_draw_house()
	if hp <= 0.0 or inside != null:
		return  # indoors: the station and the house show a lit window instead
	var col := Color.WHITE if _flash > 0.0 else Color(0.16, 0.2, 0.42)
	if main.selected_precinct == precinct:
		draw_arc(Vector2.ZERO, radius + 5.0, 0.0, TAU, 24, Color(0.45, 1.0, 0.45), 2.0)
	var payer: int = police.shown_payroll(precinct)
	if payer >= 0:
		# Only when one of ours is close enough to see whose envelope he takes.
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 24, GameData.FAMILY_COLORS[payer], 3.0)
	draw_circle(Vector2(2, 3), radius, Color(0, 0, 0, 0.35))
	draw_circle(Vector2.ZERO, radius, col.darkened(0.4))
	draw_circle(Vector2.ZERO, radius - 2.0, col)
	# White peaked cap with gold braid.
	draw_rect(Rect2(-radius * 0.9, -radius * 0.75, radius * 1.8, radius * 0.4), Color(0.92, 0.92, 0.95))
	draw_rect(Rect2(-radius * 0.9, -radius * 0.38, radius * 1.8, 2.0), Color(0.95, 0.8, 0.3))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-40, radius + 14.0), "Chief", HORIZONTAL_ALIGNMENT_CENTER, 80, 11, Color(0.85, 0.88, 1.0))
	if hp < GameData.CHIEF_HP:
		var w := radius * 2.4
		var bar := Rect2(Vector2(-w / 2.0, -radius - 9.0), Vector2(w, 4.0))
		draw_rect(bar, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bar.position, Vector2(w * hp / GameData.CHIEF_HP, 4.0)), Color(0.95, 0.4, 0.3))


## His house on the street corner, drawn relative to wherever he stands.
func _draw_house() -> void:
	var r := house_rect()
	r.position -= position
	draw_rect(r.grow(3.0), Color(0, 0, 0, 0.4))
	draw_rect(r, Color(0.55, 0.46, 0.38))
	# Roof, door and a window that is lit while he's home.
	draw_colored_polygon(PackedVector2Array([r.position + Vector2(-4, 0), r.position + Vector2(r.size.x / 2.0, -14), r.position + Vector2(r.size.x + 4, 0)]), Color(0.32, 0.2, 0.18))
	draw_rect(Rect2(r.position + Vector2(r.size.x / 2.0 - 5, r.size.y - 14), Vector2(10, 14)), Color(0.22, 0.16, 0.12))
	var lit: bool = inside == "home" and hp > 0.0
	for x in [7.0, r.size.x - 19.0]:
		var win := Rect2(r.position + Vector2(x, 7), Vector2(12, 11))
		if lit:
			# Brighter than white so the window still glows under the night tint.
			draw_circle(win.get_center(), 13.0, Color(2.0, 1.6, 0.6, 0.18))
			draw_rect(win, Color(2.4, 2.0, 1.0))
		else:
			draw_rect(win, Color(0.15, 0.17, 0.22))
	var font := ThemeDB.fallback_font
	draw_string(font, r.position + Vector2(-30, r.size.y + 14), "Chief's house" + (" · home" if lit else ""), HORIZONTAL_ALIGNMENT_CENTER, r.size.x + 60, 11, Color(1.6, 1.4, 0.8) if lit else Color(0.8, 0.82, 0.9))
	if main.selected_precinct == precinct:
		draw_rect(r.grow(6.0), Color(0.45, 1.0, 0.45), false, 2.0)
