class_name District
extends Node2D
## A named neighbourhood of 2 x 2 city blocks, each a ring of eight
## businesses around an empty lot. Whoever holds more than half of its businesses runs the
## district and collects its bonus on top of the rackets themselves.

signal controller_changed(district: District, previous: int)

const LOT_COLS := 3
const LOT_ROWS := 3
const LOT_GAP := 8.0
const SIDEWALK := GameData.SIDEWALK

var index := 0
var district_name := ""
var bonus := 0
var wealth := 1.0
var rect := Rect2()
var blocks: Array[Rect2] = []
var businesses: Array = []
## The family that runs the district, or NEUTRAL.
var controller := GameData.NEUTRAL
## Who runs it as far as this screen's family knows (see Business.shown_owner).
var shown_controller := GameData.NEUTRAL



func setup(i: int, block_rects: Array[Rect2], data: Dictionary) -> void:
	index = i
	district_name = data["name"]
	bonus = data["bonus"]
	wealth = data["wealth"]
	blocks = block_rects
	rect = blocks[0]
	for b in blocks:
		rect = rect.merge(b)
	name = "District_%d" % i


## Lays out every block as 3 x 3 lots: eight businesses facing the streets
## around an empty lot in the middle. Returns {businesses, lots}, not yet in
## the tree; `next_index` and `next_lot` are the first numbers to use.
func generate(rng: RandomNumberGenerator, next_index: int, next_lot: int, mix: Array) -> Dictionary:
	var out := []
	var lots := []
	for block in blocks:
		var inner := block.grow(-SIDEWALK)
		var lot := Vector2(inner.size.x / LOT_COLS, inner.size.y / LOT_ROWS)
		var ring := []
		for gy in LOT_ROWS:
			for gx in LOT_COLS:
				var r := Rect2(inner.position + Vector2(gx, gy) * lot, lot).grow(-LOT_GAP / 2.0)
				if gx == 1 and gy == 1:
					continue
				var face := Vector2.UP if gy == 0 else (Vector2.DOWN if gy == 2 else (Vector2.LEFT if gx == 0 else Vector2.RIGHT))
				var b := Business.new()
				var t: String = mix[rng.randi() % mix.size()]
				var who: String = GameData.BUSINESS_OWNERS[rng.randi() % GameData.BUSINESS_OWNERS.size()]
				b.setup(next_index + out.size(), index, t, who, r, wealth, face)
				b.block = next_lot + lots.size()
				out.append(b)
				ring.append(b)
		var middle := BackLot.new()
		middle.setup(next_lot + lots.size(), index, Rect2(inner.position + lot, lot).grow(-LOT_GAP / 2.0), wealth)
		middle.ring = ring
		lots.append(middle)
	businesses = out
	return {"businesses": out, "lots": lots}


func center() -> Vector2:
	return rect.get_center()


## Businesses held (protected or owned) by family f.
func held_by(f: int) -> int:
	return businesses.filter(func(b): return b.owner_family == f).size()


func owned_by(f: int) -> int:
	return businesses.filter(func(b): return b.owner_family == f and b.status == Business.Status.OWNED).size()


## What family f collects from this district each interval.
func income_for(f: int) -> int:
	var total := 0
	for b in businesses:
		if b.owner_family == f:
			total += b.income()
	if controller == f:
		total += bonus
	return total


func total_takings() -> int:
	var total := 0
	for b in businesses:
		total += b.takings
	return total


## Works out who runs the district after a business changed hands.
func recompute() -> void:
	var counts := [0, 0, 0, 0]
	for b in businesses:
		if b.owner_family >= 0:
			counts[b.owner_family] += 1
	var best := GameData.NEUTRAL
	for f in counts.size():
		if counts[f] > businesses.size() * GameData.DISTRICT_MAJORITY:
			best = f
	if best != controller:
		var previous := controller
		controller = best
		queue_redraw()
		controller_changed.emit(self, previous)


## Works out who runs the district by what this screen has seen.
func recompute_view() -> void:
	var counts := [0, 0, 0, 0]
	for b in businesses:
		var f: int = b.shown_owner()
		if f >= 0:
			counts[f] += 1
	var best := GameData.NEUTRAL
	for f in counts.size():
		if counts[f] > businesses.size() * GameData.DISTRICT_MAJORITY:
			best = f
	if best != shown_controller:
		shown_controller = best
		queue_redraw()


## Businesses family f holds as far as this screen knows.
func shown_held_by(f: int) -> int:
	return businesses.filter(func(b): return b.shown_owner() == f).size()


func _draw() -> void:
	var who := shown_controller
	var tint := Color(0.2, 0.2, 0.21)
	if who != GameData.NEUTRAL:
		tint = tint.lerp(GameData.FAMILY_COLORS[who], 0.22)
	var pavement := Color(0.36, 0.35, 0.33)
	if who != GameData.NEUTRAL:
		pavement = pavement.lerp(GameData.FAMILY_COLORS[who], 0.15)
	for b in blocks:
		draw_rect(b, pavement)  # sidewalk
		draw_rect(b, Color(0.55, 0.54, 0.5), false, 2.0)  # kerb
		draw_rect(b.grow(-SIDEWALK + 2.0), tint.darkened(0.2))
	if who != GameData.NEUTRAL:
		draw_rect(rect.grow(GameData.STREET / 2.0 - 6.0), GameData.FAMILY_COLORS[who], false, 3.0)

	var font := ThemeDB.fallback_font
	var title_pos := Vector2(rect.position.x, rect.position.y - GameData.STREET / 2.0 + 9.0)
	var title := district_name.to_upper()
	if who != GameData.NEUTRAL:
		title += "  ·  %s turf" % GameData.FAMILY_SHORT[who]
	draw_string(font, title_pos + Vector2(2, 2), title, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 22, Color(0, 0, 0, 0.7))
	var col: Color = Color(0.95, 0.92, 0.85) if who == GameData.NEUTRAL else GameData.FAMILY_COLORS[who].lightened(0.45)
	draw_string(font, title_pos, title, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 22, col)
