class_name Business
extends Node2D
## One shop, bar or casino on a city block. Crew sent to it walk to its door
## and go inside to take it over: a free business starts paying its family
## protection once the meter is full, a rival's has to be drained first. A
## family can then buy out a business it protects to take over its full
## takings.

signal owner_changed(business: Business, previous_owner: int)

enum Status { FREE, PROTECTED, OWNED }

## Partial pressure leaks away (or a family's hold recovers) at this rate
## once nobody is leaning on the business.
const RECOVER_RATE := 3.0

var index := 0
var district := 0
var type_id := "bar"
var business_name := ""
var takings := 0
var rect := Rect2()
var facing := Vector2.UP  # the street side, where the door and awning are
var owner_family := GameData.NEUTRAL
var status := Status.FREE
var control_family := GameData.NEUTRAL
var control := 0.0  # 0..100
var contested := false
var presence := GameData.per_family(0)
## Set by the match. Used to show this screen's view of the business.
var main: Node
## What this screen's family last saw: rival turf stays as last seen until
## one of our crew comes by again.
var seen_owner := GameData.NEUTRAL
var seen_status := Status.FREE
## One of our crew is close enough to see what's going on here right now.
var in_view := false
## With "Building income: Hidden until scouted", whether this screen's team
## has had a gangster close enough to find out what the building earns.
var earnings_known := false
var highlighted := false:
	set(v):
		if v != highlighted:
			highlighted = v
			queue_redraw()


## The block this building stands on (index into Main.backlots).
var block := 0
## Gangsters inside right now, per family (host side; streamed to clients).
var inside := GameData.per_family(0)
## Hired guards inside (the owner's), host side; streamed to clients.
var guards := 0
var owner_name := ""


func setup(i: int, d: int, t: String, who: String, r: Rect2, wealth: float, face: Vector2) -> void:
	index = i
	district = d
	type_id = t
	rect = r
	facing = face
	owner_name = who
	var info: Dictionary = GameData.BUSINESS_TYPES[t]
	business_name = "%s %s" % [who, info["name"]]
	takings = maxi(1, roundi(info["takings"] * wealth))
	name = "Business_%d" % i
	z_index = 0


func center() -> Vector2:
	return rect.get_center()


## The spot on the sidewalk in front of the door.
func door() -> Vector2:
	return center() + facing * (absf(facing.x) * rect.size.x + absf(facing.y) * rect.size.y) / 2.0 + facing * 12.0


func type_name() -> String:
	return GameData.BUSINESS_TYPES[type_id]["name"]


## The owner as this screen's family knows it.
func shown_owner() -> int:
	if main == null or _ours(owner_family):
		return owner_family
	return seen_owner if not _ours(seen_owner) else GameData.NEUTRAL


func shown_status() -> int:
	if main == null or _ours(owner_family):
		return status
	return seen_status if shown_owner() != GameData.NEUTRAL else Status.FREE


## Whether family f is on this screen's team.
func _ours(f: int) -> bool:
	return f >= 0 and main.teams[f] == main.teams[main.local_family]


## Whether this screen sees the extortion meter and any fight over it.
func meter_visible() -> bool:
	return main == null or in_view or _ours(owner_family) or _ours(control_family)


## Called when our crew looks at the business: refresh what we know.
func observe(visible: bool) -> bool:
	var changed := visible != in_view
	in_view = visible
	if visible and (seen_owner != owner_family or seen_status != status):
		seen_owner = owner_family
		seen_status = status
		changed = true
	if changed:
		queue_redraw()
	return changed


## Whether this screen may see what the building earns: always, unless the
## lobby hid earnings and none of our crew has scouted it (our team's own
## buildings and the ones we're leaning on always show).
func earnings_shown() -> bool:
	return main == null or not Net.earnings_hidden() or earnings_known \
		or _ours(owner_family) or _ours(control_family)


## Our crew found out what it earns. Returns true the first time.
func learn_earnings() -> bool:
	if earnings_known:
		return false
	earnings_known = true
	queue_redraw()
	return true


## What it pays a protecting family per hour (at the current money pace).
func protection() -> int:
	return GameData.hourly(takings * GameData.PROTECTION_SHARE)


## What it pays its owner per hour (at the current money pace). `takings`
## itself is the base value, which also sets the buy-out price.
func hourly_takings() -> int:
	return GameData.hourly(takings)


## What buying it out costs family f (a building permit makes it cheaper).
func takeover_cost(f := -1) -> int:
	var c: int = takings * GameData.TAKEOVER_PRICE
	if f >= 0 and main != null and main.city_hall != null:
		c = roundi(c * main.city_hall.buyout_mult(f))
	return c


## What the business pays its family every income interval.
func income() -> int:
	match status:
		Status.PROTECTED:
			return protection()
		Status.OWNED:
			return hourly_takings()
	return 0


func status_text() -> String:
	var who := shown_owner()
	var text := "independent"
	if who != GameData.NEUTRAL:
		text = ("owned by the %ss" if shown_status() == Status.OWNED else "pays protection to the %ss") % GameData.FAMILY_SHORT[who]
	if main != null and not in_view and not _ours(owner_family):
		text += " (last we saw)"
	return text


## Distance from a point to the walls, 0 inside.
func distance_to(p: Vector2) -> float:
	var dx := maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.0)
	var dy := maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.0)
	return Vector2(dx, dy).length()


func is_secured_by(f: int) -> bool:
	return owner_family == f and control >= 99.9


func set_owner_family(f: int, new_status := Status.PROTECTED) -> void:
	var previous := owner_family
	owner_family = f
	control_family = f
	status = Status.FREE if f == GameData.NEUTRAL else new_status
	control = 0.0 if f == GameData.NEUTRAL else 100.0
	queue_redraw()
	if previous != f:
		owner_changed.emit(self, previous)


## Host side: the family buys out a business it protects.
func take_over(f: int) -> String:
	var err := takeover_error(f, INF)
	if err != "":
		return err
	status = Status.OWNED
	control = 100.0
	queue_redraw()
	return ""


## Whether the business belongs to another family on f's team.
func is_allys(f: int) -> bool:
	return owner_family >= 0 and owner_family != f and f >= 0 and main.teams[owner_family] == main.teams[f]


## "" if family f could take this business over from its ally now: it is
## free, but our own crew must be inside and nobody may be fighting over it.
func ally_takeover_error(f: int) -> String:
	if not is_allys(f):
		return "%s doesn't belong to an ally" % business_name
	if contested:
		return "Rival crews are fighting over %s" % business_name
	if inside.size() <= f or inside[f] <= 0:
		return "Send our crew inside %s first, then take it over" % business_name
	return ""


## Host side: the business changes hands between allies as it is, bought
## out or not, with the meter full.
func hand_over(f: int) -> String:
	var err := ally_takeover_error(f)
	if err != "":
		return err
	set_owner_family(f, status)
	return ""


## "" if `f` with `money` (clean cash plus the bank) could buy this business out now.
func takeover_error(f: int, money: float) -> String:
	if owner_family != f:
		return "Take %s over first: send crew inside" % business_name
	if status == Status.OWNED:
		return "We already own %s" % business_name
	if contested or control < 99.9:
		return "%s isn't safely ours yet" % business_name
	if money < takeover_cost(f):
		return "Buying out %s costs $%d of clean money (cash or bank)" % [business_name, takeover_cost(f)]
	return ""


## Host side: `counts[f]` is how many of family f's crew are inside this
## business, and `power[f]` their Talk multipliers added up. Crew of exactly
## one team move the meter.
## Nobody inside and the meter at rest: update_extortion would change nothing.
func is_settled() -> bool:
	if contested or inside.max() > 0:
		return false
	if owner_family != GameData.NEUTRAL:
		return control >= 100.0
	return control <= 0.0 and control_family == GameData.NEUTRAL


func update_extortion(delta: float, counts: Array, teams: Array, power: Array = []) -> void:
	var was := [owner_family, status, control_family, int(control), contested, inside]
	presence = counts
	inside = counts
	var team_counts := {}
	for f in counts.size():
		if counts[f] > 0:
			team_counts[teams[f]] = team_counts.get(teams[f], 0) + counts[f]
	contested = team_counts.size() > 1
	var previous := owner_family
	if team_counts.is_empty():
		if owner_family != GameData.NEUTRAL:
			control = minf(control + RECOVER_RATE * delta, 100.0)
		elif control > 0.0:
			control = maxf(control - RECOVER_RATE * delta, 0.0)
			if control <= 0.0:
				control_family = GameData.NEUTRAL
	elif team_counts.size() == 1:
		var team: int = team_counts.keys()[0]
		var leader := -1  # the team's family with most crew here takes it
		for f in counts.size():
			if teams[f] == team and counts[f] > 0 and (leader < 0 or counts[f] > counts[leader]):
				leader = f
		var team_power := 0.0
		for f in counts.size():
			if teams[f] == team and counts[f] > 0:
				team_power += power[f] if f < power.size() else float(counts[f])
		var avg_talk: float = team_power / team_counts[team]
		var amount: float = GameData.EXTORT_RATE * mini(team_counts[team], GameData.MAX_EXTORTERS) * avg_talk * delta
		if owner_family != GameData.NEUTRAL:
			if teams[owner_family] == team:
				control = minf(control + amount, 100.0)
			else:
				if status == Status.OWNED:
					amount *= GameData.OWNED_DRAIN_FACTOR
				control -= amount
				if control <= 0.0:
					owner_family = GameData.NEUTRAL
					status = Status.FREE
					control_family = GameData.NEUTRAL
					control = 0.0
		elif control_family != GameData.NEUTRAL and control_family != leader and teams[control_family] != team:
			control -= amount
			if control <= 0.0:
				control_family = GameData.NEUTRAL
				control = 0.0
		else:
			control_family = leader
			control = minf(control + amount, 100.0)
			if control >= 100.0:
				owner_family = leader
				status = Status.PROTECTED
	if was != [owner_family, status, control_family, int(control), contested, inside]:
		queue_redraw()
	if previous != owner_family:
		owner_changed.emit(self, previous)


## Bytes for the network: owner + status + contested, meter family,
## meter, and how many of each family's crew are inside (4 bits each, two
## families per byte).
func pack(buf: StreamPeerBuffer) -> void:
	buf.put_u8((owner_family + 1) | (status << 3) | (int(contested) << 5))
	buf.put_u8(control_family + 1)
	buf.put_u8(clampi(roundi(control * 2.55), 0, 255))
	for f in range(0, GameData.MAX_FAMILIES, 2):
		buf.put_u8(mini(inside[f], 15) | (mini(inside[f + 1], 15) << 4))
	buf.put_u8(guards)


## Client side: take the host's latest state.
func unpack(buf: StreamPeerBuffer) -> void:
	var a := buf.get_u8()
	var new_control_family := buf.get_u8() - 1
	var new_control := buf.get_u8() / 2.55
	var new_owner := (a & 7) - 1
	var new_status: int = (a >> 3) & 3
	var new_contested := (a >> 5) & 1 == 1
	var new_inside := []
	for f in range(0, GameData.MAX_FAMILIES, 2):
		var pair := buf.get_u8()
		new_inside.append(pair & 15)
		new_inside.append(pair >> 4)
	var new_guards := buf.get_u8()
	if new_guards != guards:
		guards = new_guards
		queue_redraw()
	if new_inside != inside:
		inside = new_inside
		queue_redraw()
	if new_status != status or new_control_family != control_family or new_contested != contested or absf(new_control - control) > 0.5:
		queue_redraw()
	status = new_status
	control_family = new_control_family
	control = new_control
	contested = new_contested
	if new_owner != owner_family:
		var previous := owner_family
		owner_family = new_owner
		queue_redraw()
		owner_changed.emit(self, previous)


func _draw() -> void:
	var info: Dictionary = GameData.BUSINESS_TYPES[type_id]
	var col: Color = info["color"]
	var wall := Color(0.24, 0.23, 0.22).lerp(col, 0.18)
	var who := shown_owner()
	var how := shown_status()
	if who != GameData.NEUTRAL and how == Status.OWNED:
		wall = wall.lerp(GameData.FAMILY_COLORS[who], 0.45)
	draw_rect(rect, wall)
	draw_rect(rect.grow(-6.0), wall.lightened(0.06))
	# Striped awning over the door, on the street side.
	var depth := 13.0
	var awning: Rect2
	if facing.y != 0.0:
		awning = Rect2(rect.position.x + 6.0, rect.end.y - depth if facing.y > 0.0 else rect.position.y, rect.size.x - 12.0, depth)
	else:
		awning = Rect2(rect.end.x - depth if facing.x > 0.0 else rect.position.x, rect.position.y + 6.0, depth, rect.size.y - 12.0)
	draw_rect(awning, col)
	var along := awning.size.x if facing.y != 0.0 else awning.size.y
	for s in int(along / 12.0):
		if s % 2 == 0:
			var off := Vector2(s * 12.0, 0) if facing.y != 0.0 else Vector2(0, s * 12.0)
			var size := Vector2(6.0, depth) if facing.y != 0.0 else Vector2(depth, 6.0)
			draw_rect(Rect2(awning.position + off, size), col.lightened(0.35))
	# The door itself, in the middle of the awning.
	var door_at := center() + facing * ((absf(facing.x) * rect.size.x + absf(facing.y) * rect.size.y) / 2.0 - 2.0)
	var door_size := Vector2(18.0, 5.0) if facing.y != 0.0 else Vector2(5.0, 18.0)
	draw_rect(Rect2(door_at - door_size / 2.0, door_size), Color(0.1, 0.07, 0.05))

	# Text sits in the part of the roof away from the awning.
	var font := ThemeDB.fallback_font
	var body := rect.grow(-6.0)
	if facing == Vector2.UP:
		body = Rect2(body.position + Vector2(0, depth), body.size - Vector2(0, depth))
	elif facing == Vector2.DOWN:
		body.size.y -= depth
	elif facing == Vector2.LEFT:
		body = Rect2(body.position + Vector2(depth, 0), body.size - Vector2(depth, 0))
	else:
		body.size.x -= depth
	var top := body.get_center().y - 30.0
	var text := Color(0.92, 0.9, 0.84)
	draw_string(font, Vector2(body.position.x, top + 14.0), info["letter"], HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 20, col.lightened(0.4))
	draw_string(font, Vector2(body.position.x, top + 30.0), owner_name, HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 11, text)
	draw_string(font, Vector2(body.position.x, top + 43.0), info["name"], HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 11, text.darkened(0.15))
	var tag := "$%d/h" % hourly_takings()
	if not earnings_shown():
		tag = "$?/h"
	elif who != GameData.NEUTRAL:
		tag = "$%d / %d" % [protection() if how != Status.OWNED else hourly_takings(), hourly_takings()]
	draw_string(font, Vector2(body.position.x, top + 58.0), tag, HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 12, Color(0.95, 0.85, 0.4))

	if who != GameData.NEUTRAL:
		var fc: Color = GameData.FAMILY_COLORS[who]
		if not in_view and not _ours(owner_family):
			fc = fc.darkened(0.35)  # last seen, may have changed since
		draw_rect(rect, fc, false, 4.0 if how == Status.OWNED else 2.5)
		# A small flag: hollow for protection, filled for owned.
		var flag := Rect2(body.end.x - 16.0, body.position.y + 2.0, 12.0, 9.0)
		if how == Status.OWNED:
			draw_rect(flag, fc)
		else:
			draw_rect(flag, fc, false, 2.0)
	if not meter_visible():
		if highlighted:
			draw_rect(rect.grow(6.0), Color(0.45, 1.0, 0.45), false, 2.0)
		return
	if control_family != GameData.NEUTRAL and control > 0.5 and control < 99.5:
		var bar := Rect2(body.position.x + 4.0, body.end.y - 9.0, body.size.x - 8.0, 6.0)
		draw_rect(bar, Color(0, 0, 0, 0.75))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * control / 100.0, bar.size.y)), GameData.FAMILY_COLORS[control_family])
	# A hat for every gangster inside, in its family's colour.
	var k := 0
	for f in inside.size():
		var crew: int = inside[f] - (guards if f == owner_family else 0)
		for n in mini(crew, 4):
			var p := Vector2(body.position.x + 9.0 + k * 13.0, body.position.y + 7.0)
			draw_circle(p, 5.0, GameData.FAMILY_COLORS[f])
			draw_rect(Rect2(p + Vector2(-5, -2), Vector2(10, 2.5)), Color(0.05, 0.05, 0.05))
			k += 1
	# A small shield for every hired guard, down the right-hand side.
	if owner_family >= 0:
		for n in guards:
			var c := Vector2(body.end.x - 9.0, body.position.y + 20.0 + n * 11.0)
			var shield := PackedVector2Array([c + Vector2(-4, -4), c + Vector2(4, -4), c + Vector2(4, 0), c + Vector2(0, 5), c + Vector2(-4, 0)])
			draw_colored_polygon(shield, GameData.FAMILY_COLORS[owner_family])
			draw_polyline(shield + PackedVector2Array([shield[0]]), Color(0.05, 0.05, 0.05), 1.0)
	if contested:
		draw_rect(rect.grow(3.0), Color(1.0, 0.85, 0.3), false, 2.0)
	if highlighted:
		draw_rect(rect.grow(6.0), Color(0.45, 1.0, 0.45), false, 2.0)
