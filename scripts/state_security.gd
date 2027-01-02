class_name StateSecurity
extends Node2D
## State Security (a lobby option): federal-style agents with an office on
## the City Hall block. They open a file on any family holding more than
## GameData.SECURITY_DIRTY of dirty cash. Every game hour over the line the
## file grows; after SECURITY_HOURS the case is complete, and sometimes
## (SECURITY_RAID_CHANCE) agents walk out to the family's HQ (seize
## SECURITY_SEIZE of its dirty cash) and its best racket (shut down for
## good). Shooting every agent of a squad stops it. Get under the line
## before the case is complete and it is dropped.
## Nobody can bribe them: launder the money, spend it, or lose it.
##
## The host decides; every player gets the files with the city snapshot.

var main: Node
var rect := Rect2()
## Per family: how far along the file is, 0 (none) to 1 (they strike).
var files: Array = []
## Per family: the last warning step sent (0 none, 1 opened, 2 halfway).
var _warned: Array = []


func setup(m: Node) -> void:
	main = m
	name = "StateSecurity"
	z_index = 2
	files = GameData.per_family(0.0)
	_warned = GameData.per_family(0)
	for s in GameData.special_lots():
		if s["kind"] == "state_security":
			rect = District.lot_rect(m.block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y)


func office_at(p: Vector2) -> bool:
	return rect.has_point(p)


func door() -> Vector2:
	return Vector2(rect.end.x + 14.0, rect.get_center().y)


## Whether State Security has a director. Without one it does nothing:
## no cases move, no agents go out.
func active() -> bool:
	var d = main.police.director()
	return d != null and d.hp > 0.0


## Host side, on the hour.
func on_hour() -> void:
	if not active():
		return
	for f in main.active_families():
		if main.eliminated[f]:
			continue
		var was: float = files[f]
		if main.dirty[f] > GameData.SECURITY_DIRTY:
			files[f] = minf(1.0, was + 1.0 / GameData.SECURITY_HOURS)
			if was == 0.0:
				_warned[f] = 1
				main._money_note(f, "State Security opened a file on us: we hold over $%s of dirty cash. In %d hours they may send agents to seize half of it and shut down a racket. They can't be bribed: launder or spend it." % [
					GameData.money_text(GameData.SECURITY_DIRTY), int(GameData.SECURITY_HOURS)])
				if main.autoplay:
					print("AUTOPLAY: State Security opened a file on %s ($%d dirty) at %.0fs" % [GameData.FAMILY_SHORT[f], main.dirty[f], main.match_time])
			elif files[f] >= 0.5 and _warned[f] < 2:
				_warned[f] = 2
				main._money_note(f, "State Security's file on us is half done. Get our dirty cash under $%s." % GameData.money_text(GameData.SECURITY_DIRTY))
			if files[f] >= 1.0:
				_strike(f)
		elif was > 0.0:
			files[f] = 0.0
			_warned[f] = 0
			main._money_note(f, "Our dirty cash is under $%s again: State Security dropped the case." % GameData.money_text(GameData.SECURITY_DIRTY))
			if main.autoplay:
				print("AUTOPLAY: State Security dropped the case on %s at %.0fs" % [GameData.FAMILY_SHORT[f], main.match_time])


## The case is complete. Only sometimes do they act on it
## (GameData.SECURITY_RAID_CHANCE); then their agents walk out of the office:
## one squad to the family's HQ, one to its best running racket.
func _strike(f: int) -> void:
	files[f] = 0.0
	_warned[f] = 0
	if randf() >= GameData.SECURITY_RAID_CHANCE and not main._state_test:
		if main.autoplay:
			print("AUTOPLAY: State Security shelved its case on %s at %.0fs" % [GameData.FAMILY_SHORT[f], main.match_time])
		main._money_note(f, "State Security's case on us is complete, but they let it sit for now. Keep the dirty cash down.")
		return
	var hq = main.hqs[f]
	if hq != null and hq.hp > 0.0:
		_send_squad(f, "hq", hq, hq.door())
	var best = null
	for l in main.backlots:
		if l.owner_family == f and l.is_running() and (best == null or l.income_for(f) > best.income_for(f)):
			best = l
	if best != null:
		_send_squad(f, "racket", best, best.center() + Vector2(0, GameData.BLOCK.y / 2.0 + GameData.STREET / 2.0))
	if missions.is_empty():
		return
	if main.autoplay:
		print("AUTOPLAY: State Security agents set out against %s (%d squads) at %.0fs" % [GameData.FAMILY_SHORT[f], missions.filter(func(m): return m["family"] == f).size(), main.match_time])
	main._money_note(f, "State Security agents are on their way to our HQ%s! Shoot them all before they get in, or they seize half our dirty cash%s." % [
		" and our %s" % best.type_name() if best != null else "", " and shut the %s down for good" % best.type_name() if best != null else ""])
	if hq != null:
		main.ping_family(f, hq.position)
	if best != null:
		main.ping_family(f, best.center())
	main.announce_security_strike(f, -1)


## Agents on their way: {family, kind "hq"/"racket", target, spot, squad, progress, age}
var missions: Array = []


func _send_squad(f: int, kind: String, target, spot: Vector2) -> void:
	var squad := []
	var pol = main.police
	for k in GameData.SECURITY_SQUAD:
		var c = main.spawn_unit(GameData.POLICE, "cop", door() + Vector2(0, (k - 1.0) * 22.0))
		c.home = pol.agent_index()
		c.agent_family = f
		c.raid = target
		c.command_attack_move(spot + Vector2((k - 1.0) * 26.0, 0))
		squad.append(c)
	missions.append({"family": f, "kind": kind, "target": target, "spot": spot, "squad": squad, "progress": 0.0, "age": 0.0})


func _physics_process(delta: float) -> void:
	if not main.is_authority or main.game_over or missions.is_empty():
		return
	if not active():
		# The director is dead: every squad out there is called back.
		for m in missions:
			m["done"] = true
			main._money_note(m["family"], "With their director dead, the State Security agents turned back.")
	for m in missions:
		if m.get("done", false):
			continue
		var squad: Array = m["squad"].filter(func(c): return is_instance_valid(c) and c.hp > 0.0)
		m["squad"] = squad
		m["age"] += delta
		var f: int = m["family"]
		var t = m["target"]
		var gone: bool = not is_instance_valid(t) or main.eliminated[f] or (m["kind"] == "hq" and t.hp <= 0.0) or (m["kind"] == "racket" and (t.owner_family != f or t.kind == ""))
		if squad.is_empty():
			m["done"] = true
			main._money_note(f, "We stopped the State Security agents heading for our %s." % ("HQ" if m["kind"] == "hq" else t.type_name()))
			if main.autoplay:
				print("AUTOPLAY: State Security squad (%s) against %s was shot down at %.0fs" % [m["kind"], GameData.FAMILY_SHORT[f], main.match_time])
			continue
		if gone or m["age"] > GameData.SECURITY_GIVE_UP:
			m["done"] = true
			continue
		var near := squad.filter(func(c): return c.position.distance_to(m["spot"]) < GameData.RAID_REACH)
		if near.size() >= mini(2, squad.size()):
			m["progress"] += delta
		if m["kind"] == "racket":
			t.set_raid_progress(m["progress"] / GameData.SECURITY_WORK_TIME)
		for c in squad:
			if c.is_idle() and not near.has(c):
				c.command_attack_move(m["spot"])
		if m["progress"] >= GameData.SECURITY_WORK_TIME:
			m["done"] = true
			_do_job(m)
	for m in missions:
		if m.get("done", false):
			if m["kind"] == "racket" and is_instance_valid(m["target"]):
				m["target"].set_raid_progress(-1.0)
			for c in m["squad"]:
				if is_instance_valid(c) and c.hp > 0.0:
					c.net_remove()  # they drive off (no walk back to keep track of)
	missions = missions.filter(func(m): return not m.get("done", false))


func _do_job(m: Dictionary) -> void:
	var f: int = m["family"]
	if m["kind"] == "hq":
		var n := int(main.dirty[f] * GameData.SECURITY_SEIZE)
		main.dirty[f] -= n
		main.seizures += 1
		main.score.add(f, "security_seized", n)
		if main.autoplay:
			print("AUTOPLAY: State Security seized $%d of %s dirty money at %.0fs" % [n, GameData.FAMILY_SHORT[f], main.match_time])
		main._money_note(f, "State Security agents raided our HQ's books and seized $%s of dirty money." % GameData.money_text(n))
		main.announce_security_strike(f, n)
	else:
		var l = m["target"]
		var what: String = l.type_name()
		var w = l.worker
		if w != null and is_instance_valid(w) and w.hp > 0.0:
			main.arrest(w)
		l.clear_worker()
		l.kind = ""
		l.closed_hours = 0
		l.queue_redraw()
		if main.autoplay:
			print("AUTOPLAY: State Security shut down the %s %s at %.0fs" % [GameData.FAMILY_SHORT[f], what, main.match_time])
		main.announce_lot_news(l, "State Security shut down the %s %s in %s for good" % [GameData.FAMILY_SHORT[f], what, main.districts[l.district].district_name])


## How far the local family's file is, as a percentage line, or "".
func file_text(f: int) -> String:
	if f < 0 or f >= files.size() or files[f] <= 0.0:
		return ""
	if not active():
		return "State Security's case on us is on hold: they have no director"
	var left := ceili((1.0 - files[f]) * GameData.SECURITY_HOURS)
	if main.dirty[f] > GameData.SECURITY_DIRTY:
		return "State Security is investigating us: agents may come in about %d hours unless our dirty cash drops under $%s" % [left, GameData.money_text(GameData.SECURITY_DIRTY)]
	return ""


func pack() -> Array:
	return files.duplicate()


func unpack(data) -> void:
	if not data is Array:
		return
	for f in mini(data.size(), files.size()):
		files[f] = float(data[f])


func save_state() -> Array:
	return [files.duplicate(), _warned.duplicate()]


func load_state(data) -> void:
	if not data is Array or data.size() < 2:
		return
	unpack(data[0])
	for f in mini(data[1].size(), _warned.size()):
		_warned[f] = int(data[1][f])


func _process(_delta: float) -> void:
	queue_redraw()


## A dark grey office with an eagle-ish seal and no windows to speak of.
func _draw() -> void:
	if rect.size == Vector2.ZERO:
		return
	var font := ThemeDB.fallback_font
	var r := rect
	if main.selected_hall == "security":
		draw_rect(r.grow(6.0), Color(1, 0.95, 0.5), false, 3.0)
	draw_rect(r.grow(4.0), Color(0, 0, 0, 0.45))
	draw_rect(r, Color(0.36, 0.38, 0.42))
	draw_rect(r.grow(-6.0), Color(0.18, 0.2, 0.24))
	var seal := r.get_center() + Vector2(0, -10)
	draw_circle(seal, 17.0, Color(0.85, 0.72, 0.35))
	draw_circle(seal, 13.0, Color(0.12, 0.16, 0.3))
	draw_string(font, seal + Vector2(-13, 5), "SE", HORIZONTAL_ALIGNMENT_CENTER, 26, 13, Color(0.95, 0.85, 0.5))
	# Door on the east side.
	draw_rect(Rect2(Vector2(r.end.x - 6, r.get_center().y - 10), Vector2(6, 20)), Color(0.6, 0.55, 0.4))
	draw_string(font, Vector2(r.position.x, r.end.y - 26.0), "STATE", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color(0.9, 0.9, 0.95))
	draw_string(font, Vector2(r.position.x, r.end.y - 12.0), "SECURITY", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color(0.9, 0.9, 0.95))
	var lf: int = main.local_family
	if lf >= 0 and lf < files.size() and files[lf] > 0.0:
		# Our own file: a red bar along the top.
		draw_rect(Rect2(r.position + Vector2(6, 6), Vector2((r.size.x - 12) * files[lf], 6)), Color(0.95, 0.3, 0.25))
