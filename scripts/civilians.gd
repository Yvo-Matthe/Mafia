class_name Civilians
extends Node2D
## The ordinary people of the city: passers-by walking from corner to corner
## along the sidewalks, stopping now and then. They are only scenery, so each
## player's game makes up its own crowd and nothing is sent over the network
## or saved. Rival gangsters nobody has spotted yet are drawn the same way
## (see draw_person), which is what lets them hide in plain sight.
## How many are out follows the hour: the streets fill up for the morning
## and evening rush, stay busy all day, thin out in the evening and are
## almost empty in the dead of night.

## Share of the crowd out on the streets, by hour of the day (0..23).
const BUSY := [
	0.04, 0.03, 0.02, 0.02, 0.03, 0.08, 0.30, 0.75, 1.00, 0.90, 0.85, 0.85,
	0.95, 0.90, 0.85, 0.85, 0.90, 1.00, 0.95, 0.65, 0.40, 0.22, 0.12, 0.07,
]
const FADE := 1.5  # seconds for someone to step out of or into a doorway
const LANE := GameData.STREET / 2.0 + GameData.SIDEWALK / 2.0  # middle of the street to the sidewalk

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
var _people: Array = []  # {pos, from, to, lane, speed, wait, look, r, rank, alpha}
var _rng := RandomNumberGenerator.new()
const OFFSCREEN_TURNS := 8
var _turn := 0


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


## Share of the crowd out at `hours` (0..24), blended between whole hours.
static func busy_share(hours: float) -> float:
	var h := int(hours) % 24
	return lerpf(BUSY[h], BUSY[(h + 1) % 24], hours - floorf(hours))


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
			"rank": float(i) / GameData.CIVILIANS,  # who stays home first
			"alpha": 0.0,
		}
		p["pos"] = _crossing(from).lerp(_crossing(to), _rng.randf()) + _lane_offset(from, to, p["lane"])
		p["alpha"] = 1.0 if p["rank"] < busy_share(main.clock_hours()) else 0.0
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
	var off := Vector2(-d.y, d.x) * lane
	var at := _crossing(from) + off
	if at.x < 0.0 or at.y < 0.0 or at.x > GameData.WORLD_SIZE.x or at.y > GameData.WORLD_SIZE.y:
		off = -off  # the city's edge: there is only the inner sidewalk
	return off


func _process(delta: float) -> void:
	if get_tree().paused:
		return
	var out := busy_share(main.clock_hours())
	# Passers-by off screen are moved in turns, an eighth of them each frame
	# with eight frames' worth of walking: nobody sees them, and on the big
	# map there are a lot of them.
	_turn = (_turn + 1) % OFFSCREEN_TURNS
	var view := _view_rect().grow(60.0)
	var i := -1
	var full_delta := delta
	for p in _people:
		i += 1
		delta = full_delta
		if not view.has_point(p["pos"]):
			if i % OFFSCREEN_TURNS != _turn:
				continue
			delta = full_delta * OFFSCREEN_TURNS
		var want := 1.0 if p["rank"] < out else 0.0
		p["alpha"] = move_toward(p["alpha"], want, delta / FADE)
		if p["alpha"] <= 0.0:
			continue  # at home
		if p["wait"] > 0.0:
			p["wait"] -= delta
			continue
		var goal: Vector2 = p["corner"] if p.has("corner") else _crossing(p["to"]) + _lane_offset(p["from"], p["to"], p["lane"])
		var to_goal: Vector2 = goal - p["pos"]
		var stride: float = p["speed"] * GameData.MOVE_SPEED * delta
		if to_goal.length() <= stride:
			p["pos"] = goal
			if p.has("corner"):
				p.erase("corner")  # round the corner: on along the new street
				continue
			var next := _neighbour(p["to"])
			if next == p["from"] and _rng.randf() < 0.7:
				next = _neighbour(p["to"])  # rather not turn straight back
			p["from"] = p["to"]
			p["to"] = next
			# Cross at the corner to this street's sidewalk before walking on.
			p["corner"] = _crossing(p["from"]) + _lane_offset(p["from"], p["to"], p["lane"])
			if _rng.randf() < 0.15:
				p["wait"] = _rng.randf_range(1.0, 6.0)  # a chat on the corner
		else:
			p["pos"] += to_goal / to_goal.length() * stride
	queue_redraw()


## The part of the city on screen (everything when there is no camera yet).
func _view_rect() -> Rect2:
	var cam: Camera2D = main.camera
	if cam == null:
		return Rect2(Vector2.ZERO, GameData.WORLD_SIZE)
	return Rect2(cam.position - get_viewport_rect().size / cam.zoom / 2.0, get_viewport_rect().size / cam.zoom)


func _draw() -> void:
	if main.camera == null:
		return
	var view := _view_rect().grow(30.0)
	for p in _people:
		var alpha: float = p["alpha"]
		if alpha <= 0.02 or not view.has_point(p["pos"]):
			continue
		draw_person(self, p["pos"], p["r"], p["look"], false, alpha)
