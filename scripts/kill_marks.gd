extends Node2D
## Draws a white circle on the ground where someone was killed. Older marks
## fade out and vanish after GameData.KILL_MARK_HOURS on the city clock.

var main: Node
var _redraw_in := 0.0


func _process(delta: float) -> void:
	_redraw_in -= delta
	if _redraw_in <= 0.0:
		_redraw_in = 1.0
		queue_redraw()


func _draw() -> void:
	var now: float = main.total_hours()
	var r := GameData.KILL_MARK_RADIUS
	for m in main.kill_marks:
		var left: float = 1.0 - (now - float(m["at"])) / GameData.KILL_MARK_HOURS
		if left <= 0.0:
			continue
		# Fresh marks are bright; older ones fade towards faint.
		var a := 0.3 + 0.7 * left
		draw_circle(m["pos"], r, Color(1.0, 1.0, 1.0, a * 0.35))
		draw_arc(m["pos"], r, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, a), 3.0)
