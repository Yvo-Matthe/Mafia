extends Control
## Whole-city overview. Click or drag on it to move the camera.

var main: Node
## The city (800 or so shops) is only redrawn a few times a second; people,
## pings and the camera box sit on a layer of their own drawn every frame.
const CITY_REDRAW := 0.25
var _dots: Control
var _city_timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_dots = Control.new()
	_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dots.draw.connect(_draw_dots)
	add_child(_dots)


## Called by the HUD every frame.
func refresh(delta: float) -> void:
	_city_timer -= delta
	if _city_timer <= 0.0:
		_city_timer = CITY_REDRAW
		queue_redraw()
	_dots.queue_redraw()


func _to_map(p: Vector2) -> Vector2:
	return p * size / GameData.WORLD_SIZE


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.05, 0.9))
	for d in main.districts:
		for blk in d.blocks:
			var col := Color(0.2, 0.2, 0.22)
			if d.shown_controller != GameData.NEUTRAL:
				col = col.lerp(GameData.FAMILY_COLORS[d.shown_controller], 0.3)
			draw_rect(Rect2(_to_map(blk.position), _to_map(blk.size)), col)
	for b in main.businesses:
		var r := Rect2(_to_map(b.rect.position), _to_map(b.rect.size)).grow(-1.0)
		var who: int = b.shown_owner()
		if who != GameData.NEUTRAL:
			var fc: Color = GameData.FAMILY_COLORS[who]
			draw_rect(r, fc if b.shown_status() == Business.Status.OWNED else fc.darkened(0.4))
		else:
			draw_rect(r, Color(0.36, 0.35, 0.33))
		if b.contested and b.meter_visible():
			draw_rect(r, Color(1, 0.85, 0.3), false, 1.0)
	for hq in main.hqs:
		if hq != null and hq.retired:
			continue  # burned down and rebuilt as a shop: drawn with the businesses
		if hq != null and not main.knows_hq(main.local_family, hq.family):
			# A rival HQ we haven't found looks like any other shop.
			draw_rect(Rect2(_to_map(hq.position - hq.size / 2.0), _to_map(hq.size)).grow(-1.0), Color(0.36, 0.35, 0.33))
			continue
		if hq != null and hq.hp > 0.0:
			var c := _to_map(hq.position)
			draw_rect(Rect2(c - Vector2(5, 5), Vector2(10, 10)), GameData.FAMILY_COLORS[hq.family].lightened(0.4))
	# Precinct zones: borders and numbers, in the paying family's colour.
	var font := ThemeDB.fallback_font
	for i in main.police.precincts.size():
		var zone := Rect2(_to_map(main.police.precinct_rect(i).position), _to_map(main.police.precinct_rect(i).size))
		var payer: int = main.police.shown_payroll(i)
		var line: Color = Color(0.5, 0.7, 1.0, 0.7) if payer < 0 else GameData.FAMILY_COLORS[payer].lightened(0.3)
		if i == main.police.hovered or i == main.selected_precinct:
			draw_rect(zone, Color(0.6, 0.75, 1.0, 0.12))
		draw_rect(zone.grow(-1.0), line, false, 1.0)
		draw_string(font, zone.position + Vector2(3, 11), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, line.lightened(0.3))
	for i in main.police.precincts.size():
		var p: Dictionary = main.police.precincts[i]
		var payer: int = main.police.shown_payroll(i)
		var c := _to_map(p["station"])
		draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), GameData.FAMILY_COLORS[payer] if payer >= 0 else Color(0.5, 0.65, 1.0))
		draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), Color(0.9, 0.9, 1.0), false, 1.0)
	var jail := _to_map(main.police.prison_pos())
	draw_rect(Rect2(jail - Vector2(4, 3), Vector2(8, 6)), Color(0.6, 0.6, 0.62))
	draw_rect(Rect2(jail - Vector2(4, 3), Vector2(8, 6)), Color(0.95, 0.95, 0.95), false, 1.0)
	for l in main.backlots:
		if l.raid_progress >= 0.0 and l.closed_hours == 0:
			draw_rect(Rect2(_to_map(l.rect.position), _to_map(l.rect.size)).grow(2.0), Color(0.95, 0.25, 0.2), false, 2.0)
	# Banks: green squares with a dollar sign, in the colour of the family
	# whose money the manager washes.
	for k in main.banks:
		var bc := _to_map(k.center())
		var box := Rect2(bc - Vector2(5, 5), Vector2(10, 10))
		draw_rect(box, GameData.FAMILY_COLORS[k.launderer] if k.launderer >= 0 else Color(0.2, 0.55, 0.25))
		draw_rect(box, Color(1.0, 0.9, 0.4), false, 1.0)
		draw_string(font, bc + Vector2(-3, 4), "$", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 0.95, 0.6))
	# City Hall (the mayors) and the State House (the governor): known to
	# everyone from the start, like the stations, the prison and the banks.
	var ch = main.city_hall
	if ch != null:
		if ch.hall_rect.size != Vector2.ZERO:
			_draw_hall_icon(_to_map(ch.hall_rect.get_center()), Color(0.85, 0.82, 0.74))
		if ch.state_rect.size != Vector2.ZERO:
			var gp: int = ch.shown_payer(-1)
			_draw_state_icon(_to_map(ch.state_rect.get_center()), GameData.FAMILY_COLORS[gp] if gp >= 0 else Color(0.62, 0.42, 0.34))
	# State Police office (khaki square, the payer's colour when we know it)
	# and State Security (dark grey with a gold rim), on the City Hall block.
	var pol = main.police
	if pol.state_on:
		var sc := _to_map(pol.state["station"])
		var sp: int = pol.shown_payroll(pol.state_index())
		draw_rect(Rect2(sc - Vector2(3, 3), Vector2(6, 6)), GameData.FAMILY_COLORS[sp] if sp >= 0 else GameData.STATE_COP_COLOR.lightened(0.2))
		draw_rect(Rect2(sc - Vector2(3, 3), Vector2(6, 6)), Color(0.95, 0.8, 0.3), false, 1.0)
	if main.state_security != null:
		var ssc := _to_map(main.state_security.rect.get_center())
		draw_rect(Rect2(ssc - Vector2(3, 3), Vector2(6, 6)), Color(0.2, 0.22, 0.26))
		draw_rect(Rect2(ssc - Vector2(3, 3), Vector2(6, 6)), Color(0.95, 0.8, 0.3), false, 1.0)


## City Hall: a white front with a roof and three columns, in about one
## lot's height (the State House is the lot just south of it).
func _draw_hall_icon(c: Vector2, fill: Color) -> void:
	c += Vector2(0, -1)
	var box := Rect2(c + Vector2(-4, -1), Vector2(8, 4))
	draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -1), c + Vector2(5, -1), c + Vector2(0, -4)]), fill.lightened(0.2))
	draw_rect(box, fill)
	for k in 3:
		draw_line(c + Vector2(-2.5 + k * 2.5, -0.5), c + Vector2(-2.5 + k * 2.5, 3), Color(0.3, 0.28, 0.25), 1.0)
	draw_rect(box, Color(1, 1, 1), false, 1.0)


## State House: a red-brick front under a dome.
func _draw_state_icon(c: Vector2, fill: Color) -> void:
	c += Vector2(0, 1)
	var box := Rect2(c + Vector2(-4, 0), Vector2(8, 4))
	draw_circle(c + Vector2(0, 0), 2.6, fill.lightened(0.3))
	draw_rect(box, fill)
	draw_rect(box, Color(1, 1, 1), false, 1.0)


func _draw_dots() -> void:
	var d := _dots
	for c in main.police.cops():
		d.draw_rect(Rect2(_to_map(c.position) - Vector2(1, 1), Vector2(2, 2)), Color(0.6, 0.75, 1.0))
	for u in main.get_units():
		if u.is_inside() and main.is_enemy(main.local_family, u.family):
			continue  # rivals inside a building are out of sight
		if not main.can_see(main.local_family, u):
			continue
		d.draw_rect(Rect2(_to_map(u.position) - Vector2(1.5, 1.5), Vector2(3, 3)), GameData.FAMILY_COLORS[u.family].lightened(0.45))
		if u.is_wanted():
			d.draw_arc(_to_map(u.position), 4.0, 0.0, TAU, 10, Color(0.95, 0.25, 0.2), 1.0)
	for pg in main.pings:
		var col: Color = GameData.FAMILY_COLORS[pg["family"]].lightened(0.5)
		d.draw_arc(_to_map(pg["pos"]), 4.0 + fmod(pg["age"], 1.0) * 10.0, 0.0, TAU, 16, col, 2.0)
	var cam: Camera2D = main.camera
	var view := get_viewport_rect().size / cam.zoom
	d.draw_rect(Rect2(_to_map(cam.position - view / 2.0), _to_map(view)), Color.WHITE, false, 1.0)
	d.draw_rect(Rect2(Vector2.ZERO, size), Color(0.4, 0.4, 0.42), false, 2.0)


func _gui_input(event: InputEvent) -> void:
	var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if press or drag:
		main.center_camera(event.position / size * GameData.WORLD_SIZE)
		accept_event()
