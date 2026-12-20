class_name Civilians
extends Node2D
## The ordinary people of the city: passers-by walking from corner to corner
## along the sidewalks, stopping now and then. They are only scenery, so each
## player's game makes up its own crowd and nothing is sent over the network
## or saved. Rival gangsters nobody has spotted yet are drawn the same way
## (see draw_person), which is what lets them hide in plain sight.
## Fewer people are out at night.

const NIGHT_OWLS := 0.3  # share of the crowd still out in the dead of night
const LANE := 30.0  # distance from the middle of the street to the walkway

const COATS := [
	Color(0.36, 0.30, 0.24), Color(0.30, 0.30, 0.32), Color(0.42, 0.38, 0.30),
	Color(0.22, 0.24, 0.30), Color(0.46, 0.34, 0.28), Color(0.34, 0.36, 0.28),
	Color(0.50, 0.46, 0.40), Color(0.26, 0.22, 0.20), Color(0.40, 0.28, 0.30),
	Color(0.55, 0.52, 0.48),
]
const HATS := [
	Color(0.10, 0.09, 0.08), Color(0.28, 0.22, 0.16), Color(0.36, 0.34, 0.32), Color(0.48, 0.42, 0.30),
]

var main: Node
var _people: Array = []  # {pos, from, to, lane, speed, wait, look, owl}
var _rng := RandomNumberGenerator.new()


## One passer-by, drawn at `pos` on `ci`. `look` picks coat and hat.
static func draw_person(ci: CanvasItem, pos: Vector2, r: float, look: int, flash := false, alpha := 1.0) -> void:
	var h := absi(look)
	var coat: Color = COATS[h % COATS.size()]
	var hat: Color = HATS[(h / 11) % HATS.size()]
	if flash:
		coat = Color.WHITE
	coat.a = alpha
	hat.a = alpha * 0.9
	ci.draw_circle(pos + Vector2(2, 3), r, Color(0, 0, 0, 0.3 * alpha))
	ci.draw_circle(pos, r, coat.darkened(0.35))
	ci.draw_circle(pos, r - 2.0, coat)
	if (h / 7) % 3 != 0:  # most wear a hat
		ci.draw_circle(pos + Vector2(0, -1), r * 0.55, hat)
	else:
		ci.draw_circle(pos + Vector2(0, -1), r * 0.45, Color(0.78, 0.62, 0.5, alpha))


func setup(m: Node) -> void:
	main = m
	name = "Civilians"
	z_index = 2
	_rng.randomize()
	for i in GameData.CIVILIANS:
		var from := Vector2i(_rng.randi_range(0, GameData.COLS), _rng.randi_range(0, GameData.ROWS))
		var to := _neighbour(from)
		var p := {
			"from": from, "to": to,
			"lane": LANE if _rng.randf() < 0.5 else -LANE,
			"speed": _rng.randf_range(45.0, 120.0),
			"wait": 0.0,
			"look": _rng.randi(),
			"r": _rng.randf_range(8.5, 11.0),
			"owl": _rng.randf() < NIGHT_OWLS,
		}
		p["pos"] = _crossing(from).lerp(_crossing(to), _rng.randf()) + _lane_offset(from, to, p["lane"])
		_people.append(p)


func _crossing(c: Vector2i) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c) * step


func _neighbour(c: Vector2i) -> Vector2i:
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while true:
		var n: Vector2i = c + dirs[_rng.randi() % 4]
		if n.x >= 0 and n.y >= 0 and n.x <= GameData.COLS and n.y <= GameData.ROWS:
			return n
	return c


## Which side of the street a walker keeps to.
func _lane_offset(from: Vector2i, to: Vector2i, lane: float) -> Vector2:
	var d := Vector2(to - from)
	return Vector2(-d.y, d.x) * lane


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	for p in _people:
		if p["wait"] > 0.0:
			p["wait"] -= delta
			continue
		var goal: Vector2 = _crossing(p["to"]) + _lane_offset(p["from"], p["to"], p["lane"])
		var to_goal: Vector2 = goal - p["pos"]
		var stride: float = p["speed"] * delta
		if to_goal.length() <= stride:
			p["pos"] = goal
			var next := _neighbour(p["to"])
			if next == p["from"] and _rng.randf() < 0.7:
				next = _neighbour(p["to"])  # rather not turn straight back
			p["from"] = p["to"]
			p["to"] = next
			if _rng.randf() < 0.15:
				p["wait"] = _rng.randf_range(1.0, 6.0)  # a chat on the corner
		else:
			p["pos"] += to_goal / to_goal.length() * stride
	queue_redraw()


func _draw() -> void:
	var cam: Camera2D = main.camera
	if cam == null:
		return
	var view := Rect2(cam.position - get_viewport_rect().size / cam.zoom / 2.0, get_viewport_rect().size / cam.zoom).grow(30.0)
	var dark: float = main.darkness()
	for p in _people:
		var alpha := 1.0 if p["owl"] else 1.0 - dark
		if alpha <= 0.02 or not view.has_point(p["pos"]):
			continue
		draw_person(self, p["pos"], p["r"], p["look"], false, alpha)
