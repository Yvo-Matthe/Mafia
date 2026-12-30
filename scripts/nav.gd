class_name Nav
extends RefCounted
## Where people can walk: the sidewalks round each block, and across the
## road only at the crossings at street corners. The road itself stays free
## (for traffic later), and nobody walks through the buildings.
##
## The city is a regular grid, so this needs no navmesh. Everything that
## can't be walked on is a rectangle: each block's buildings, and each
## stretch of road between two crossings. Walkers route over a lattice of
## sidewalk corners, where every neighbour can be reached in a straight line.
##
## Everything here is pure arithmetic on GameData constants, so every
## player's game gets the same answers (the chiefs' walks depend on it).

## How far a walker's centre keeps from the road edge and from the
## buildings: the usable part of the sidewalk lies between the two.
const ROAD_EDGE := 6.0
const WALL_EDGE := 4.0
## Distance in from the block edge of the sidewalk lattice's lines.
const LANE := (ROAD_EDGE + GameData.SIDEWALK - WALL_EDGE) / 2.0
## How far a path's last waypoint must be from a moving goal before re-routing.
const REPATH := 40.0


static func step() -> Vector2:
	return GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)


static func block_rect(col: int, row: int) -> Rect2:
	return Rect2(Vector2(GameData.STREET, GameData.STREET) + Vector2(col, row) * step(), GameData.BLOCK)


static func crossing(c: Vector2i) -> Vector2:
	return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c) * step()


## The walk-over area of crossing c: the junction plus a sidewalk's width of
## road on each side of it, where the zebra stripes are painted.
static func crosswalk_rect(c: Vector2i) -> Rect2:
	var half := GameData.STREET / 2.0 + GameData.SIDEWALK
	return Rect2(crossing(c) - Vector2(half, half), Vector2(half, half) * 2.0)


## Every solid rectangle in the grid cells from c0 to c1 (inclusive): block
## buildings, and the stretches of road between crosswalks.
static func _solids(c0: Vector2i, c1: Vector2i) -> Array:
	var out := []
	var s := step()
	var sw := GameData.SIDEWALK
	for r in range(maxi(c0.y, 0), mini(c1.y, GameData.ROWS) + 1):
		for c in range(maxi(c0.x, 0), mini(c1.x, GameData.COLS) + 1):
			var cross := crossing(Vector2i(c, r))
			if c < GameData.COLS and r < GameData.ROWS:
				out.append(block_rect(c, r).grow(-(sw - WALL_EDGE)))
			if c < GameData.COLS:  # road east of this crossing
				out.append(Rect2(cross.x + GameData.STREET / 2.0 + sw, cross.y - GameData.STREET / 2.0 - ROAD_EDGE,
					GameData.BLOCK.x - 2.0 * sw, GameData.STREET + 2.0 * ROAD_EDGE))
			if r < GameData.ROWS:  # road south of this crossing
				out.append(Rect2(cross.x - GameData.STREET / 2.0 - ROAD_EDGE, cross.y + GameData.STREET / 2.0 + sw,
					GameData.STREET + 2.0 * ROAD_EDGE, GameData.BLOCK.y - 2.0 * sw))
	return out


## _solids() of one cell, kept once worked out (cleared if the map changes).
static var _solid_cache := {}
static var _solid_map := Vector2i(-1, -1)


static func _cell_solids(k: Vector2i) -> Array:
	var map := Vector2i(GameData.COLS, GameData.ROWS)
	if map != _solid_map:
		_solid_map = map
		_solid_cache.clear()
	var hit = _solid_cache.get(k)
	if hit == null:
		hit = _solids(k, k)
		_solid_cache[k] = hit
	return hit


## The grid cell (crossing index) whose block or roads hold `p`.
static func _cell(p: Vector2) -> Vector2i:
	var s := step()
	return Vector2i(int(floor((p.x - GameData.STREET / 2.0) / s.x)), int(floor((p.y - GameData.STREET / 2.0) / s.y)))


static func _solids_near(p: Vector2) -> Array:
	var c := _cell(p)
	return _solids(c - Vector2i(1, 1), c + Vector2i(1, 1))


static func _inside(p: Vector2, r: Rect2) -> bool:
	return p.x > r.position.x and p.x < r.end.x and p.y > r.position.y and p.y < r.end.y


static func walkable(p: Vector2) -> bool:
	if p.x < 0.0 or p.y < 0.0 or p.x > GameData.WORLD_SIZE.x or p.y > GameData.WORLD_SIZE.y:
		return false
	# Arithmetic version of "inside none of _solids()", as this runs for
	# every walker every frame.
	var ox := _along(p.x, GameData.BLOCK.x)
	var oy := _along(p.y, GameData.BLOCK.y)
	if ox < 0.0 and oy < 0.0:
		return true  # the junction itself
	var sw := GameData.SIDEWALK
	if ox < 0.0:
		return oy <= sw or oy >= GameData.BLOCK.y - sw  # on a crosswalk
	if oy < 0.0:
		return ox <= sw or ox >= GameData.BLOCK.x - sw
	var wall := sw - WALL_EDGE
	if ox > wall and ox < GameData.BLOCK.x - wall and oy > wall and oy < GameData.BLOCK.y - wall:
		return false  # in the buildings
	if (oy < ROAD_EDGE or oy > GameData.BLOCK.y - ROAD_EDGE) and ox > sw and ox < GameData.BLOCK.x - sw:
		return false  # right at the kerb
	if (ox < ROAD_EDGE or ox > GameData.BLOCK.x - ROAD_EDGE) and oy > sw and oy < GameData.BLOCK.y - sw:
		return false
	return true


## How far into its block `v` lies along one axis, or -1 on the road.
static func _along(v: float, block: float) -> float:
	var s := block + GameData.STREET
	var d := fposmod(v - GameData.STREET / 2.0, s)
	var o := d - GameData.STREET / 2.0
	return o if o >= 0.0 and o <= block else -1.0


## How far `v` lies out in the road from the nearest block edge along one
## axis, 0 when it is level with a block (on its sidewalk or in it).
static func _road_depth(v: float, block: float) -> float:
	var s := block + GameData.STREET
	var o := fposmod(v - GameData.STREET / 2.0, s) - GameData.STREET / 2.0
	if o < 0.0:
		return -o
	if o > block:
		return o - block
	return 0.0


## Like walkable, but also allows the strip of road up to `margin` out from
## the kerb: where someone steps off the sidewalk for a moment to get round
## a crowd standing on it. Buildings stay solid.
static func walkable_loose(p: Vector2, margin: float) -> bool:
	if walkable(p):
		return true
	if p.x < 0.0 or p.y < 0.0 or p.x > GameData.WORLD_SIZE.x or p.y > GameData.WORLD_SIZE.y:
		return false
	var dx := _road_depth(p.x, GameData.BLOCK.x)
	var dy := _road_depth(p.y, GameData.BLOCK.y)
	if dx == 0.0 and dy == 0.0:
		# Level with a block: fine at the kerb, not in the buildings.
		var wall := GameData.SIDEWALK - WALL_EDGE
		var ox := _along(p.x, GameData.BLOCK.x)
		var oy := _along(p.y, GameData.BLOCK.y)
		return not (ox > wall and ox < GameData.BLOCK.x - wall and oy > wall and oy < GameData.BLOCK.y - wall)
	return maxf(dx, dy) <= margin


## `p` if walkable_loose allows it; otherwise pulled back toward the kerb
## until it does, or onto the sidewalk if it ended up in a building.
static func clamp_loose(p: Vector2, margin: float) -> Vector2:
	p = p.clamp(Vector2.ZERO, GameData.WORLD_SIZE)
	if walkable_loose(p, margin):
		return p
	var q := p
	q.x = _toward_kerb(q.x, GameData.BLOCK.x, margin)
	q.y = _toward_kerb(q.y, GameData.BLOCK.y, margin)
	if walkable_loose(q, margin):
		return q
	return nearest_walkable(p)


## `v` moved toward the nearest block edge so it is at most `margin` out
## in the road along this axis.
static func _toward_kerb(v: float, block: float, margin: float) -> float:
	var s := block + GameData.STREET
	var o := fposmod(v - GameData.STREET / 2.0, s) - GameData.STREET / 2.0
	if o < -margin:
		return v + (-margin - o)
	if o > block + margin:
		return v - (o - block - margin)
	return v


## `p` if it is walkable, otherwise the nearest sidewalk or crosswalk spot.
static func nearest_walkable(p: Vector2) -> Vector2:
	p = p.clamp(Vector2.ZERO, GameData.WORLD_SIZE)
	if walkable(p):
		return p
	var solids := _solids_near(p)
	var holding := solids.filter(func(r): return _inside(p, r))
	if holding.is_empty():
		return p
	# Step out of each wall that holds us; if that lands in another one, step
	# out of that too. The nearest spot that is clear wins.
	var best := p
	var best_d := INF
	var frontier := [p]
	for depth in 3:
		var next := []
		for q in frontier:
			for r in solids:
				if not _inside(q, r):
					continue
				for c in [Vector2(r.position.x - 0.5, q.y), Vector2(r.end.x + 0.5, q.y), Vector2(q.x, r.position.y - 0.5), Vector2(q.x, r.end.y + 0.5)]:
					var d: float = p.distance_to(c)
					if d >= best_d:
						continue
					if walkable(c):
						best = c
						best_d = d
					else:
						next.append(c)
		if best_d < INF:
			return best
		frontier = next
	return best


## Whether a straight walk from a to b stays on sidewalks and crosswalks.
## Only the grid cells along the segment (and their neighbours, as roads
## reach a little into the next cell) are checked, nearest to `a` first, so a
## long blocked walk is found out at once instead of building every wall in
## the city: that made route planning slow on the big map.
static func segment_clear(a: Vector2, b: Vector2) -> bool:
	var s := step()
	var n := int(ceil(a.distance_to(b) / (minf(s.x, s.y) * 0.5))) + 1
	var seen := {}
	for i in n + 1:
		var c := _cell(a.lerp(b, float(i) / n))
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var k := c + Vector2i(dx, dy)
				if seen.has(k):
					continue
				seen[k] = true
				for r in _cell_solids(k):
					if _segment_hits(a, b, r):
						return false
	return true


## Liang-Barsky: does the segment a-b pass through the inside of `rect`?
static func _segment_hits(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	# Unrolled (no temporary arrays): this runs hundreds of times per route.
	var lo := rect.position
	var hi := rect.end
	if maxf(a.x, b.x) <= lo.x or minf(a.x, b.x) >= hi.x or maxf(a.y, b.y) <= lo.y or minf(a.y, b.y) >= hi.y:
		return false  # the segment's box misses the rect
	var d := b - a
	var t0 := 0.0
	var t1 := 1.0
	if absf(d.x) < 0.0001:
		if a.x - lo.x <= 0.0 or hi.x - a.x <= 0.0:
			return false
	else:
		var ta := (lo.x - a.x) / d.x
		var tb := (hi.x - a.x) / d.x
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 >= t1:
			return false
	if absf(d.y) < 0.0001:
		if a.y - lo.y <= 0.0 or hi.y - a.y <= 0.0:
			return false
	else:
		var ta := (lo.y - a.y) / d.y
		var tb := (hi.y - a.y) / d.y
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 >= t1:
			return false
	return true


## Lattice line k across (0 .. 2*COLS-1): the sidewalk just inside the left
## or right edge of a block column. Lines down work the same way.
static func _line_x(k: int) -> float:
	return GameData.STREET + (k / 2) * step().x + (LANE if k % 2 == 0 else GameData.BLOCK.x - LANE)


static func _line_y(k: int) -> float:
	return GameData.STREET + (k / 2) * step().y + (LANE if k % 2 == 0 else GameData.BLOCK.y - LANE)


## The two lattice lines closest to v.
static func _near_lines(v: float, count: int, line: Callable, pitch: float) -> Array:
	# Two lines per block column: only the ones around v's column can be closest.
	var col := int(floor((v - GameData.STREET) / pitch))
	var best := []
	for k in range(maxi(2 * col - 2, 0), mini(2 * col + 4, count)):
		best.append([absf(line.call(k) - v), k])
	if best.size() < 2:
		best.clear()
		for k in count:
			best.append([absf(line.call(k) - v), k])
	best.sort()
	return [best[0][1], best[1][1]]


static func _node(i: int, j: int) -> Vector2:
	return Vector2(_line_x(i), _line_y(j))


## Lattice corners next to `p` that a straight walk from `p` reaches.
static func _entries(p: Vector2) -> Array:
	var all := []
	for i in _near_lines(p.x, 2 * GameData.COLS, _line_x, step().x):
		for j in _near_lines(p.y, 2 * GameData.ROWS, _line_y, step().y):
			all.append(Vector2i(i, j))
	var out := all.filter(func(n): return segment_clear(p, _node(n.x, n.y)))
	return out if not out.is_empty() else all


## Waypoints from `a` to `b` over sidewalks and crosswalks, ending with `b`
## (moved onto the sidewalk if it was in a building or on the road). Goes
## straight when nothing is in the way, otherwise to a nearby sidewalk
## corner, along one line of sidewalks, round one corner, along the other
## and on to `b`; corners that can be cut are cut.
static func find_path(a: Vector2, b: Vector2) -> PackedVector2Array:
	b = nearest_walkable(b)
	if segment_clear(a, b):
		return PackedVector2Array([b])
	var best := []
	var best_len := INF
	for ns in _entries(a):
		for ng in _entries(b):
			var ps := _node(ns.x, ns.y)
			var pg := _node(ng.x, ng.y)
			var length := a.distance_to(ps) + absf(ps.x - pg.x) + absf(ps.y - pg.y) + pg.distance_to(b)
			if length < best_len:
				best_len = length
				best = [ps, pg]
	var ps: Vector2 = best[0]
	var pg: Vector2 = best[1]
	# Turn the corner so the first leg runs along the sidewalk we're on.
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
