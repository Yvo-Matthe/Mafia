class_name Bank
extends Node2D
## A bank on a corner lot. Nobody can take it over, but a family can keep
## its clean money here, safe and earning interest, and pay for businesses
## from it by cheque. A family that buys the manager gets its dirty money
## laundered here every hour, straight into its account. A rival can buy
## the manager away at a higher price.

var index := 0
var bank_name := ""
var rect := Rect2()
## The family whose dirty money the manager washes, or NEUTRAL.
var launderer := GameData.NEUTRAL
var highlighted := false:
	set(v):
		if v != highlighted:
			highlighted = v
			queue_redraw()


func setup(i: int, r: Rect2) -> void:
	index = i
	bank_name = GameData.BANKS[i]["name"]
	rect = r
	name = "Bank_%d" % i
	z_index = 2


## The front door, on the street side (banks take the top-right lot).
func door() -> Vector2:
	return Vector2(rect.get_center().x, rect.position.y - 12.0)


func center() -> Vector2:
	return rect.get_center()


## What it costs family f to get the manager working for it.
func deal_cost(f: int) -> int:
	if launderer >= 0 and launderer != f:
		return int(GameData.BANK_DEAL_COST * GameData.BANK_STEAL_FACTOR)
	return GameData.BANK_DEAL_COST


func set_launderer(f: int) -> void:
	if f != launderer:
		launderer = f
		queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	var r := rect
	draw_rect(r.grow(4.0), Color(0, 0, 0, 0.45))
	draw_rect(r, Color(0.74, 0.72, 0.66))
	draw_rect(r.grow(-5.0), Color(0.6, 0.58, 0.52))
	# Pediment over a row of columns on the street side.
	var top := r.position.y + 6.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(r.position.x + 8, top + 12), Vector2(r.get_center().x, top), Vector2(r.end.x - 8, top + 12)]), Color(0.82, 0.8, 0.74))
	for k in 5:
		draw_rect(Rect2(Vector2(r.position.x + 14 + k * (r.size.x - 34) / 4.0, top + 14), Vector2(6, 18)), Color(0.88, 0.86, 0.8))
	draw_rect(Rect2(Vector2(r.get_center().x - 7, r.position.y), Vector2(14, 5)), Color(0.25, 0.2, 0.14))
	# A big dollar sign, in the launderer's colour once a family runs it.
	var col := Color(0.15, 0.5, 0.2)
	if launderer >= 0:
		col = GameData.FAMILY_COLORS[launderer]
	draw_string(font, Vector2(r.position.x, r.get_center().y + 18), "$", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 34, col)
	draw_string(font, Vector2(r.position.x, r.end.y - 6.0), "BANK", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 13, Color(0.12, 0.12, 0.1))
	# A green sign over the door with the bank's name, readable from afar.
	var label := "$ " + bank_name
	var w := maxf(r.size.x + 20.0, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 16.0)
	var sign := Rect2(Vector2(r.get_center().x - w / 2.0, r.position.y - 30), Vector2(w, 20))
	draw_rect(sign, Color(0.12, 0.38, 0.18))
	draw_rect(sign, Color(1.0, 0.85, 0.35), false, 2.0)
	draw_string(font, Vector2(sign.position.x, sign.end.y - 5), label, HORIZONTAL_ALIGNMENT_CENTER, sign.size.x, 12, Color(1.0, 0.92, 0.55))
	if highlighted:
		draw_rect(r.grow(6.0), Color(1, 0.95, 0.5), false, 3.0)
