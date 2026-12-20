class_name Nav
extends RefCounted
## Where people can walk: the streets and the sidewalks around each block,
## never through the buildings. The city is a regular grid, so this needs no
## navmesh: a block's buildings are one rectangle, and the street crossings
## between blocks make a lattice to route along.
##
## Everything here is pure arithmetic on GameData constants, so every
## player's game gets the same answers (the chiefs' walks depend on it).

## How far into a block a walker's centre may go: the outer part of the
## sidewalk. Doors sit 2 px in, so they stay reachable.
const INSET := 4.0
## How far a path's waypoint must be from a moving goal before re-routing.
const REPATH := 40.0


static func step() -> Vector2:
	return GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)


## The solid part of block (col, row): its buildings and back lot.
static func obstacle(col: int, row: int) -> Rect2:
	var r := Rect2(Vector2(GameData.STREET, GameData.STREET) + Vector2(col, row) * step(), GameData.BLOCK)
	return r.grow(-INSET)


## The block whose solid part holds `p`, or (-1, -1) on a street or sidewalk.
static func block_at(p: Vector2) -> Vector2i:
	var s := step()
	var local := p - Vector2(GameData.STREET, GameData.STREET)
	var c := int(floor(local.x / s.x))
	var r := int(floor(local.y / s.y))
	if c < 0 or r < 0 or c >= GameData.COLS or r >= GameData.ROWS:
		return Vector2i(-1, -1)
	var o := obstacle(c, r)
	if p.x > o.position.x and p.x < o.end.x and p.y > o.position.y and p.y < o.end.y:
		return Vector2i(c, r)
	return Vector2i(-1, -1)


static func walkable(p: Vector2) -> bool:
	return block_at(p).x < 0


## `p` if it is walkable, otherwise the nearest point on the sidewalk.
static func nearest_walkable(p: Vector2) -> Vector2:
	p = p.clamp(Vector2.ZERO, GameData.WORLD_SIZE)
	var b := block_at(p)
	if b.x < 0:
		return p
	var o := obstacle(b.x, b.y)
	var left := p.x - o.position.x
	var right := o.end.x - p.x
	var top := p.y - o.position.y
	var bottom := o.end.y - p.y
	var m := minf(minf(left, right), minf(top, bottom))
	if m == left:
		return Vector2(o.position.x - 0.5, p.y)
	if m == right:
		return Vector2(o.end.x + 0.5, p.y)
	if m == top:
		return Vector2(p.x, o.position.y - 0.5)
	return Vector2(p.x, o.end.y + 0.5)


## Whether a straight walk from a to b stays out of every building.
static func segment_clear(a: Vector2, b: Vector2) -> bool:
	var s := step()
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(GameData.STREET, GameData.STREET)
	var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) - Vector2(GameData.STREET, GameData.STREET)
	var c0 := maxi(int(floor(lo.x / s.x)), 0)
	var c1 := mini(int(floor(hi.x / s.x)), GameData.COLS - 1)
	var r0 := maxi(int(floor(lo.y / s.y)), 0)
	var r1 := mini(int(floor(hi.y / s.y)), GameData.ROWS - 1)
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			if _segment_hits(a, b, obstacle(c, r)):
				return false
	return true


## Liang-Barsky: does the segment a-b pass through the inside of `rect`?
static func _segment_hits(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	var p := [-d.x, d.x, -d.y, d.y]
	var q := [a.x - rect.position.x, rect.end.x - a.x, a.y - rect.position.y, rect.end.y - a.y]
	for i in 4:
		if absf(p[i]) < 0.0001:
			if q[i] <= 0.0:
				return false  # parallel to this edge and outside it
			continue
		var t: float = q[i] / p[i]
		if p[i] < 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 >= t1:
			return false
	return true


static func crossing(c: Vector2i) -> Vector2:
	return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c) * step()


## The street crossings at the corners of the grid cell around `p` that a
## straight walk from `p` reaches.
static func _corners(p: Vector2) -> Array:
	var s := step()
	var i := clampi(int(floor((p.x - GameData.STREET / 2.0) / s.x)), 0, GameData.COLS - 1)
	var j := clampi(int(floor((p.y - GameData.STREET / 2.0) / s.y)), 0, GameData.ROWS - 1)
	var all := [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)]
	var out := all.filter(func(c): return segment_clear(p, crossing(c)))
	return out if not out.is_empty() else all


## Waypoints from `a` to `b` along streets and sidewalks, ending with `b`
## (moved out of any building). Goes straight when nothing is in the way,
## otherwise to a nearby crossing, along one street, round one corner, along
## the other and on to `b`; corners that can be cut are cut.
static func find_path(a: Vector2, b: Vector2) -> PackedVector2Array:
	b = nearest_walkable(b)
	if segment_clear(a, b):
		return PackedVector2Array([b])
	var best := []
	var best_len := INF
	for cs in _corners(a):
		for cg in _corners(b):
			var ps := crossing(cs)
			var pg := crossing(cg)
			var length := a.distance_to(ps) + absf(ps.x - pg.x) + absf(ps.y - pg.y) + pg.distance_to(b)
			if length < best_len:
				best_len = length
				best = [cs, cg]
	var ps := crossing(best[0])
	var pg := crossing(best[1])
	# Turn the corner where the first leg runs along the street we're on.
	var turn := Vector2(pg.x, ps.y)
	if absf(a.x - ps.x) < absf(a.y - ps.y):
		turn = Vector2(ps.x, pg.y)
	var raw: Array = [ps, turn, pg, b]
	# String-pull: from where we are, head for the farthest waypoint in sight.
	var out := PackedVector2Array()
	var here := a
	var k := 0
	while k < raw.size():
		var far := k
		for m in range(raw.size() - 1, k, -1):
			if segment_clear(here, raw[m]):
				far = m
				break
		if out.is_empty() or out[out.size() - 1].distance_to(raw[far]) > 1.0:
			out.append(raw[far])
		here = raw[far]
		k = far + 1
	return out


## Total length of a walk through `points`, starting at `from`.
static func path_length(from: Vector2, points: PackedVector2Array) -> float:
	var total := 0.0
	var here := from
	for p in points:
		total += here.distance_to(p)
		here = p
	return total
