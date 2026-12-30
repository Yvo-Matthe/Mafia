class_name BackLot
extends Node2D
## The empty lot in the middle of a city block. It opens up to a family that
## holds every business around it (eight, or seven where a police station,
## the prison or City Hall takes a spot), which can then set up an illegal
## operation there: a distillery, a numbers den or a gambling den. The
## operation pays every hour while its family still holds the whole block
## and the police haven't shut it down. Whoever takes the whole block takes
## the operation with it.
##
## An operation only runs with a racketeer working inside (a unit hired at the
## HQ that walks here and goes in through one of the ring's doors). A new
## operation starts out at a loss and works up to its full income over
## GameData.STARTUP_HOURS (see `startup`).

var index := 0
var district := 0
var rect := Rect2()
## The businesses around the lot: eight, or seven next to a public building
## or a standing HQ (a burned HQ's lot joins the ring, see Main.hq_to_business).
var ring: Array = []
## The family running the operation, or NEUTRAL while the lot is vacant.
var owner_family := GameData.NEUTRAL
## "" while vacant, else a key of GameData.ILLEGAL_TYPES.
var kind := ""
## Hours the operation stays shut after a police raid.
var closed_hours := 0
var wealth := 1.0
## How far a police raid squad has got searching the place, 0..1, or -1
## when no raid is on its way (worked out on the host, streamed to others).
var raid_progress := -1.0
var highlighted := false:
	set(v):
		if v != highlighted:
			highlighted = v
			queue_redraw()

## For a Numbers or Gambling den: 1 while one of its family's Distilleries
## supplies it, -1 while none does. 0 for anything else. Set by
## Main.refresh_supply().
var supply := 0

## The racketeer working here (host side; a Unit), or null.
var worker = null
## Whether a racketeer is working here (host and clients alike).
var staffed := false
## The racketeer's Talk, which brings in more customers.
var worker_talk := 1
## How far the operation has got past its startup, 0 (just opened, losing
## money) to 1 (full income). Climbs every hour it runs.
var startup := 0.0
## For a Numbers Den: businesses its family holds in the district outside
## this block, each adding GameData.RUNNER_BONUS to its income. Set by
## Main.refresh_supply().
var runners := 0
## For a Gambling Den: tonight's luck, 0 ordinary, 1 lucky, 2 unlucky (a big
## winner). Drawn on the host each evening, see Main.roll_luck().
var luck := 0

var _holder := GameData.NEUTRAL


func setup(i: int, d: int, r: Rect2, w: float) -> void:
	index = i
	district = d
	rect = r
	wealth = w
	name = "BackLot_%d" % i
	z_index = 0


func center() -> Vector2:
	return rect.get_center()


func type_name() -> String:
	return GameData.ILLEGAL_TYPES[kind]["name"] if kind != "" else "Vacant lot"


## The family holding every business around the lot, or NEUTRAL.
func holder() -> int:
	return _holder


func held_count(f: int) -> int:
	return ring.filter(func(b): return b.owner_family == f).size()


## Called when one of the buildings around the lot changes hands. Returns
## true when a family that completed the block took over a running operation.
func recompute() -> bool:
	var first: int = ring[0].owner_family
	var all_same := ring.all(func(b): return b.owner_family == first)
	var now := first if all_same else GameData.NEUTRAL
	var seized := false
	if now != _holder:
		_holder = now
		if kind != "" and now != GameData.NEUTRAL and now != owner_family:
			owner_family = now
			seized = true
		queue_redraw()
	return seized


func income_per_hour() -> int:
	if kind == "":
		return 0
	var base := GameData.hourly(GameData.ILLEGAL_TYPES[kind]["income"] * wealth * supply_mult() * kind_mult())
	var staff := staff_mult()
	if staff < 0.0:
		return roundi(base * staff)  # startup costs are the same, lucky night or not
	# Luck goes on last: hourly() never goes below 0, an unlucky night does.
	return roundi(base * luck_mult() * staff)


## How the racketeer changes the income: his Talk, and how far the racket has
## got past its startup losses (below zero at first). Kept last in
## income_per_hour() so it applies on top of everything else.
func staff_mult() -> float:
	return GameData.startup_mult(startup) * GameData.racketeer_mult(worker_talk)


## Host side: a racketeer starts work here.
func set_worker(u) -> void:
	worker = u
	staffed = true
	worker_talk = u.skill(GameData.TALK)
	queue_redraw()


## Host side: the racketeer is gone (killed, jailed, walked out). The next one
## has to learn the ropes, so the racket slides back towards its startup.
func clear_worker(setback := true) -> void:
	if not staffed and worker == null:
		return
	worker = null
	staffed = false
	if setback:
		startup *= 1.0 - GameData.STARTUP_SETBACK
	queue_redraw()


## "" if family f's racketeer can start work here now.
func work_error(f: int) -> String:
	if kind == "":
		return "Nothing runs here yet: open a racket first"
	if owner_family != f or _holder != f:
		return "This isn't our racket"
	if staffed:
		return "A racketeer already runs the %s" % type_name()
	return ""


## Income per hour before liquor and luck, with runners and high rollers
## counted: what the den is worth, for ranking which dens a Distillery supplies.
func base_income() -> float:
	return value_of(kind, runners) if kind != "" else 0.0


## What racket k would earn here per hour (before liquor, luck and the clock)
## with r runners: compare a Numbers Den with a Gambling Den on this lot.
func value_of(k: String, r: int) -> float:
	return GameData.ILLEGAL_TYPES[k]["income"] * wealth * GameData.racket_mult(k, wealth, r)


## Runners for a Numbers Den, high rollers for a Gambling Den.
func kind_mult() -> float:
	return GameData.racket_mult(kind, wealth, runners)


func has_high_rollers() -> bool:
	return kind in GameData.HIGH_ROLLER_TYPES


func high_roller_mult() -> float:
	return GameData.racket_mult(kind, wealth, 0) if has_high_rollers() else 1.0


func luck_mult() -> float:
	match luck:
		1: return GameData.LUCKY_MULT
		2: return GameData.UNLUCKY_MULT
	return 1.0


func set_luck(v: int) -> void:
	if v != luck:
		luck = v
		queue_redraw()


func has_runners() -> bool:
	return kind in GameData.RUNNER_TYPES


## How the runners selling tickets round the district raise the income.
func runner_mult() -> float:
	return GameData.racket_mult(kind, wealth, runners) if has_runners() else 1.0


func set_runners(v: int) -> void:
	if v != runners:
		runners = v
		queue_redraw()


## How a Distillery behind this den (or the lack of one) changes its income.
func supply_mult() -> float:
	if supply > 0:
		return GameData.SUPPLIED_MULT
	if supply < 0:
		return GameData.UNSUPPLIED_MULT
	return 1.0


func needs_supply() -> bool:
	return kind in GameData.SUPPLIED_TYPES


func set_supply(v: int) -> void:
	if v != supply:
		supply = v
		queue_redraw()


## What the operation pays family f this hour.
func income_for(f: int) -> int:
	if kind == "" or owner_family != f or _holder != f or closed_hours > 0 or not staffed:
		return 0
	return income_per_hour()


static func money_text(v: int) -> String:
	return "$%d" % v if v >= 0 else "-$%d" % -v


func is_running() -> bool:
	return kind != "" and _holder == owner_family and closed_hours <= 0 and staffed


## Open, with its whole block, waiting only for a racketeer.
func needs_worker() -> bool:
	return kind != "" and _holder == owner_family and not staffed


## "" if family f with `money` could set up `k` here now.
func build_error(f: int, k: String, money: float) -> String:
	if not GameData.ILLEGAL_TYPES.has(k):
		return "No such operation"
	if _holder != f:
		return "Hold all %d businesses around this lot first (we hold %d)" % [ring.size(), held_count(f)]
	if kind != "":
		return "There's already a %s here" % type_name()
	var cost: int = GameData.ILLEGAL_TYPES[k]["cost"]
	if money < cost:
		return "A %s costs $%d" % [GameData.ILLEGAL_TYPES[k]["name"], cost]
	return ""


func build(f: int, k: String) -> void:
	owner_family = f
	kind = k
	closed_hours = 0
	startup = 0.0
	luck = 0
	queue_redraw()


func set_raid_progress(p: float) -> void:
	if absf(p - raid_progress) > 0.001:
		raid_progress = p
		queue_redraw()


## The police shut the operation down for a few hours.
func raid() -> void:
	closed_hours = GameData.RAID_CLOSED_HOURS
	queue_redraw()


## Once an hour: a shut operation gets closer to opening again.
func tick_hour() -> void:
	if closed_hours > 0:
		closed_hours -= 1
		queue_redraw()
	elif is_running() and startup < 1.0:
		startup = minf(startup + 1.0 / GameData.STARTUP_HOURS, 1.0)
		queue_redraw()


## Where a racketeer goes in: the door of the ring building nearest to `from`.
func door_near(from: Vector2) -> Vector2:
	var best := center()
	var best_d := INF
	for b in ring:
		if b.has_method("door"):
			var d: float = b.door().distance_to(from)
			if d < best_d:
				best_d = d
				best = b.door()
	return best


func pack() -> int:
	var raid_bits := 0 if raid_progress < 0.0 else 1 + clampi(int(raid_progress * 14.0), 0, 14)
	var staff_bits := (1 if staffed else 0) | (clampi(int(round(startup * 15.0)), 0, 15) << 1) | (clampi(worker_talk, 0, 7) << 5)
	return (owner_family + 1) | ((GameData.ILLEGAL_ORDER.find(kind) + 1) << 3) | (closed_hours << 5) | ((_holder + 1) << 9) | (raid_bits << 12) | (luck << 16) | (staff_bits << 18)


func unpack(v: int) -> void:
	var new_owner := (v & 7) - 1
	var k := ((v >> 3) & 3) - 1
	var new_kind: String = GameData.ILLEGAL_ORDER[k] if k >= 0 else ""
	var new_closed := (v >> 5) & 15
	var new_holder := ((v >> 9) & 7) - 1
	var raid_bits := (v >> 12) & 15
	set_luck((v >> 16) & 3)
	set_raid_progress(-1.0 if raid_bits == 0 else (raid_bits - 1) / 14.0)
	var staff_bits := (v >> 18) & 255
	var new_staffed := staff_bits & 1 == 1
	var new_startup := ((staff_bits >> 1) & 15) / 15.0
	var new_talk := maxi((staff_bits >> 5) & 7, 1)
	if new_staffed != staffed or absf(new_startup - startup) > 0.03 or new_talk != worker_talk:
		staffed = new_staffed
		startup = new_startup
		worker_talk = new_talk
		queue_redraw()
	if [new_owner, new_kind, new_closed, new_holder] != [owner_family, kind, closed_hours, _holder]:
		owner_family = new_owner
		kind = new_kind
		closed_hours = new_closed
		_holder = new_holder
		queue_redraw()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	if kind == "":
		# Packed dirt, weeds and a broken fence.
		draw_rect(rect, Color(0.25, 0.22, 0.17))
		for k in 7:
			var p := rect.position + Vector2(fmod(k * 37.0 + index * 13.0, rect.size.x - 16.0) + 8.0, fmod(k * 53.0 + index * 29.0, rect.size.y - 16.0) + 8.0)
			draw_circle(p, 4.0 + k % 3, Color(0.26, 0.33, 0.18))
		for x in range(int(rect.position.x) + 4, int(rect.end.x) - 4, 9):
			draw_line(Vector2(x, rect.position.y + 2), Vector2(x, rect.position.y + 8), Color(0.45, 0.38, 0.28), 2.0)
		var label := "VACANT LOT"
		var col := Color(0.75, 0.7, 0.6)
		if _holder != GameData.NEUTRAL:
			col = GameData.FAMILY_COLORS[_holder].lightened(0.35)
			label = "OPEN TO THE"
			draw_rect(rect.grow(-3.0), GameData.FAMILY_COLORS[_holder], false, 2.0)
			draw_string(font, Vector2(rect.position.x, rect.get_center().y + 14.0), "%sS" % GameData.FAMILY_SHORT[_holder].to_upper(), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, col)
		draw_string(font, Vector2(rect.position.x, rect.get_center().y), label, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, col)
	else:
		var info: Dictionary = GameData.ILLEGAL_TYPES[kind]
		var fc: Color = GameData.FAMILY_COLORS[owner_family]
		draw_rect(rect, Color(0.12, 0.1, 0.1))
		draw_rect(rect.grow(-6.0), Color(0.17, 0.14, 0.13))
		var lit: bool = is_running()
		var neon: Color = info["color"] if lit else Color(0.3, 0.3, 0.3)
		draw_rect(Rect2(rect.position + Vector2(10, 10), Vector2(rect.size.x - 20.0, 20.0)), neon.darkened(0.5))
		draw_rect(Rect2(rect.position + Vector2(10, 10), Vector2(rect.size.x - 20.0, 20.0)), neon, false, 2.0)
		draw_string(font, Vector2(rect.position.x, rect.position.y + 25.0), info["name"], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, neon.lightened(0.4))
		if (raid_progress < 0.0 or closed_hours > 0) and not (staffed and startup < 1.0 and closed_hours == 0):
			draw_string(font, Vector2(rect.position.x, rect.get_center().y + 12.0), info["letter"], HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 26, neon.lightened(0.2))
		draw_string(font, Vector2(rect.position.x, rect.end.y - 12.0), money_text(income_per_hour()) + "/h", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12,
			(Color(0.95, 0.85, 0.4) if income_per_hour() >= 0 and luck != 2 else Color(1.0, 0.45, 0.4)) if lit else Color(0.5, 0.5, 0.5))
		if not staffed and _holder == owner_family:
			draw_string(font, Vector2(rect.position.x, rect.get_center().y + 30.0), "NO RACKETEER", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, Color(0.95, 0.6, 0.35))
		elif startup < 1.0 and closed_hours == 0:
			var sbar := Rect2(rect.position + Vector2(14, 34.0), Vector2(rect.size.x - 28.0, 5.0))
			draw_rect(sbar, Color(0, 0, 0, 0.6))
			draw_rect(Rect2(sbar.position, Vector2(sbar.size.x * startup, sbar.size.y)), Color(0.95, 0.4, 0.3).lerp(Color(0.4, 0.85, 0.4), startup))
			draw_string(font, Vector2(rect.position.x, sbar.end.y + 10.0), "STARTING UP %d%%" % roundi(startup * 100.0), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 9, Color(0.85, 0.8, 0.7))
		if supply != 0:
			draw_string(font, Vector2(rect.position.x, rect.end.y - 26.0), "SUPPLIED" if supply > 0 else "NO LIQUOR", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 10,
				Color(0.62, 0.44, 0.22).lightened(0.35) if supply > 0 else Color(0.95, 0.5, 0.35))
		draw_rect(rect, fc, false, 4.0)
		if closed_hours > 0:
			# Police tape across the door.
			draw_line(rect.position + Vector2(4, rect.size.y * 0.35), rect.end - Vector2(4, rect.size.y * 0.35), Color(0.95, 0.85, 0.2), 6.0)
			draw_line(Vector2(rect.position.x + 4, rect.end.y - rect.size.y * 0.35), Vector2(rect.end.x - 4, rect.position.y + rect.size.y * 0.35), Color(0.95, 0.85, 0.2), 6.0)
			draw_string(font, Vector2(rect.position.x, rect.get_center().y + 4.0), "RAIDED", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 14, Color(0.1, 0.1, 0.1))
		elif _holder != owner_family:
			draw_string(font, Vector2(rect.position.x, rect.get_center().y + 30.0), "BLOCK LOST", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 11, Color(0.95, 0.4, 0.35))
		if raid_progress >= 0.0 and closed_hours == 0:
			# A raid squad is on its way, or already searching the place.
			var blink := int(Time.get_ticks_msec() / 300) % 2 == 0
			draw_rect(rect.grow(2.0), Color(0.95, 0.2, 0.2) if blink else Color(0.3, 0.5, 1.0), false, 4.0)
			var bar := Rect2(rect.position + Vector2(10, rect.size.y - 34.0), Vector2(rect.size.x - 20.0, 8.0))
			draw_rect(bar, Color(0, 0, 0, 0.7))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * raid_progress, bar.size.y)), Color(0.95, 0.3, 0.25))
			draw_string(font, Vector2(rect.position.x, bar.position.y - 4.0), "RAID COMING" if raid_progress <= 0.0 else "BEING RAIDED", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, Color(1.0, 0.5, 0.45))
	if highlighted:
		draw_rect(rect.grow(6.0), Color(0.45, 1.0, 0.45), false, 2.0)
