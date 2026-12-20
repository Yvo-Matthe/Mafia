extends Node2D
## Draws input feedback above the world: the drag box, order markers and
## allies' calls for help.

var main: Node


func _draw() -> void:
	if main.drag_active:
		var box := Rect2(main.drag_start, get_global_mouse_position() - main.drag_start).abs()
		draw_rect(box, Color(0.45, 1.0, 0.45, 0.12))
		draw_rect(box, Color(0.45, 1.0, 0.45, 0.8), false, 1.5)
	for m in main.markers:
		var a: float = 1.0 - m["age"] / 0.6
		var col := Color(1.0, 0.35, 0.3, a) if m["attack"] else Color(0.45, 1.0, 0.45, a)
		var s: float = 10.0 + m["age"] * 20.0
		draw_line(m["pos"] + Vector2(-s, -s), m["pos"] + Vector2(s, s), col, 2.0)
		draw_line(m["pos"] + Vector2(-s, s), m["pos"] + Vector2(s, -s), col, 2.0)
	for pg in main.pings:
		var col: Color = GameData.FAMILY_COLORS[pg["family"]].lightened(0.35)
		var t: float = fmod(pg["age"], 1.0)
		col.a = 1.0 - pg["age"] / GameData.PING_TIME
		draw_arc(pg["pos"], 18.0 + t * 60.0, 0.0, TAU, 32, Color(col, col.a * (1.0 - t)), 3.0)
		draw_circle(pg["pos"], 7.0, col)
		draw_line(pg["pos"], pg["pos"] + Vector2(0, -46), col, 2.5)
		draw_colored_polygon(PackedVector2Array([pg["pos"] + Vector2(0, -46), pg["pos"] + Vector2(24, -38), pg["pos"] + Vector2(0, -30)]), col)
	if main.attack_move_armed:
		var p := get_global_mouse_position()
		draw_arc(p, 14.0, 0.0, TAU, 24, Color(1.0, 0.35, 0.3), 2.0)
