class_name Official
extends Chief
## A mayor or the governor. Like a police chief he works in his office by
## day (mayors at City Hall, the governor at the State House), walks home
## along the streets at nightfall and sleeps in a flat above one of the
## shops. Families pay him off by sending one of their crew to meet him.
## He can be shot like a chief; City Hall puts a new man in a while later.
##
## He is only drawn while one of our crew sees him out on the street, and
## his home looks like any other shop until one of our Lookouts finds it.

var hall: Node
## Ward index for a mayor, -1 for the governor.
var ward := -1
var title := "Mayor"


func setup_official(m: Node, h: Node, w: int, office_at: Vector2, door: Vector2, where_text: String, home) -> void:
	main = m
	hall = h
	police = m.police
	ward = w
	title = "Governor" if w < 0 else "Mayor"
	precinct = -1
	name = "Governor" if w < 0 else "Mayor_%d" % w
	z_index = 3
	office = office_at
	office_text = where_text
	_set_route(door, home)
	add_to_group("officials")


## Like a chief: shooting at him makes the shooter wanted at once, and
## killing him ends his deal (City Hall replaces him a while later).
func take_damage(amount: float, from: Node2D) -> void:
	if hp <= 0.0:
		return
	if from is Unit and is_instance_valid(from) and from.family != GameData.POLICE and from.heat < GameData.WANTED_HEAT:
		from.add_heat(GameData.WANTED_HEAT - from.heat)
	hp = maxf(hp - amount, 0.0)
	_flash = 0.12
	if hp <= 0.0:
		main.add_kill_mark(global_position)
		if from is Unit and is_instance_valid(from):
			from.add_heat(GameData.HEAT_PER_CHIEF_KILL)
		hall.on_official_killed(ward, from.family if from is Unit and is_instance_valid(from) else GameData.NEUTRAL)


func official_name() -> String:
	return hall.official_name(ward)


func _draw() -> void:
	_draw_home()
	if not shown():
		return
	var col := Color.WHITE if _flash > 0.0 else (Color(0.25, 0.22, 0.2) if ward >= 0 else Color(0.35, 0.12, 0.14))
	if hall.selected_official() == self:
		draw_arc(Vector2.ZERO, radius + 5.0, 0.0, TAU, 24, Color(0.45, 1.0, 0.45), 2.0)
	var payer: int = hall.shown_payer(ward)
	if payer >= 0:
		draw_arc(Vector2.ZERO, radius + 4.0, 0.0, TAU, 24, GameData.FAMILY_COLORS[payer], 3.0)
	draw_circle(Vector2(2, 3), radius, Color(0, 0, 0, 0.35))
	draw_circle(Vector2.ZERO, radius, col.darkened(0.4))
	draw_circle(Vector2.ZERO, radius - 2.0, col)
	# A black top hat; the governor's has a gold band.
	draw_rect(Rect2(-radius * 0.95, -radius * 0.45, radius * 1.9, radius * 0.25), Color(0.08, 0.08, 0.08))
	draw_rect(Rect2(-radius * 0.55, -radius * 1.2, radius * 1.1, radius * 0.8), Color(0.08, 0.08, 0.08))
	if ward < 0:
		draw_rect(Rect2(-radius * 0.55, -radius * 0.62, radius * 1.1, 2.5), Color(0.95, 0.8, 0.3))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-50, radius + 14.0), title, HORIZONTAL_ALIGNMENT_CENTER, 100, 11, Color(1.0, 0.92, 0.75))
	# Like the chiefs, they show their health.
	var w := radius * 2.4
	var bar := Rect2(Vector2(-w / 2.0, -radius - 9.0), Vector2(w, 4.0))
	draw_rect(bar, Color(0, 0, 0, 0.7))
	draw_rect(Rect2(bar.position, Vector2(w * hp / GameData.CHIEF_HP, 4.0)), Color(0.95, 0.4, 0.3))


## A small sign on the building he lives in (once we know it), lit while he's home.
func _draw_home() -> void:
	if not home_known_by(main.local_family):
		return
	var r: Rect2 = house_rect()
	r.position -= position
	var lit: bool = inside == "home"
	var sign := Rect2(r.position + Vector2(r.size.x - 30.0, 4.0), Vector2(26.0, 16.0))
	if lit:
		draw_circle(sign.get_center(), 16.0, Color(1.6, 1.4, 0.6, 0.2))
	var base := Color(0.55, 0.12, 0.14) if ward < 0 else Color(0.3, 0.26, 0.22)
	draw_rect(sign, base if not lit else base.lightened(0.5) * Color(1.6, 1.4, 1.2))
	draw_rect(sign, Color(0.95, 0.8, 0.3), false, 1.5)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(sign.position.x, sign.end.y - 4.0), "G" if ward < 0 else "M", HORIZONTAL_ALIGNMENT_CENTER, sign.size.x, 11, Color(1.8, 1.5, 0.6) if lit else Color(0.95, 0.8, 0.3))
	if hall.selected_official() == self:
		draw_rect(r.grow(4.0), Color(0.45, 1.0, 0.45), false, 2.0)
