class_name CityHall
extends Node2D
## City politics: a mayor for every ward of about four precincts, one
## governor over the whole city, permits for legal businesses, tip-offs that
## send the police after a rival's racket, and mayoral elections.
##
## Only the host decides deals and elections; every player gets the state
## with the city snapshot. Where the mayors and the governor walk follows
## from the clock, like the chiefs.

var main: Node
## {name, precincts: Array[int], payroll, time_left (game hours), elected,
##  votes: per family, generation}
var wards: Array = []
## precinct index -> ward index
var ward_of: Array = []
var governor := {"name": GameData.GOVERNORS[0], "payroll": GameData.NEUTRAL, "time_left": 0.0, "generation": 0, "vacant_left": 0.0, "renew": false}
## One Official per ward, then the governor last.
var officials: Array = []
## Per family: {"trade": hours left, "build": hours left}
var permits: Array = []
## Per family: game hours before the next tip-off is possible.
var tip_wait: Array = []
var hall_rect := Rect2()
var state_rect := Rect2()


func setup(m: Node) -> void:
	main = m
	name = "CityHall"
	z_index = 2
	for f in GameData.MAX_FAMILIES:
		permits.append({"trade": 0.0, "build": 0.0})
		tip_wait.append(0.0)
	for s in GameData.special_lots():
		var r := District.lot_rect(m.block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y)
		if s["kind"] == "city_hall":
			hall_rect = r
		elif s["kind"] == "state_house":
			state_rect = r
	_make_wards()
	var homes := RandomNumberGenerator.new()
	homes.seed = 1933  # the same homes on every machine
	var taken := {}
	for ch in m.police.chiefs:
		taken[ch.home_business] = true
	for w in wards.size():
		var zone: Array = wards[w]["precincts"].map(func(i): return m.police.precinct_rect(i))
		var choices: Array = m.businesses.filter(func(b): return not taken.has(b) and zone.any(func(z): return z.has_point(b.center())))
		var home = choices[homes.randi() % choices.size()]
		taken[home] = true
		var o := Official.new()
		o.setup_official(m, self, w, hall_rect.get_center(), hall_door(), "City Hall", home)
		add_child(o)
		officials.append(o)
	var far: Array = m.businesses.filter(func(b): return not taken.has(b) and b.center().distance_to(state_rect.get_center()) > 900.0)
	var g := Official.new()
	g.setup_official(m, self, -1, state_rect.get_center(), state_door(), "the State House", far[homes.randi() % far.size()])
	add_child(g)
	officials.append(g)


## Wards: the precincts taken in a snake (left to right, then right to left
## on the next row) and cut into about WARD_SIZE each, so every ward is one
## piece of the map. Small 1 ward of 4, Medium 2 of 3, Large 3 of 4, Extra
## large 5 of 4.
func _make_wards() -> void:
	var cols := GameData.PRECINCT_COLS
	var order := []
	for r in GameData.PRECINCT_ROWS:
		var row := range(r * cols, r * cols + cols)
		if r % 2 == 1:
			row.reverse()
		order.append_array(row)
	var n := maxi(1, roundi(order.size() / float(GameData.WARD_SIZE)))
	ward_of.resize(order.size())
	for w in n:
		var lo := w * order.size() / n
		var hi := (w + 1) * order.size() / n
		var ps: Array = order.slice(lo, hi)
		ps.sort()
		for i in ps:
			ward_of[i] = w
		wards.append({
			"name": "Ward %d" % (w + 1), "precincts": ps, "payroll": GameData.NEUTRAL, "time_left": 0.0,
			"elected": false, "votes": GameData.per_family(0), "generation": 0, "vacant_left": 0.0, "renew": false,
		})


func hall_door() -> Vector2:
	return Vector2(hall_rect.get_center().x, hall_rect.position.y - 12.0)


func state_door() -> Vector2:
	return Vector2(state_rect.get_center().x, state_rect.end.y + 12.0)


func hall_at(p: Vector2) -> bool:
	return hall_rect.has_point(p)


func state_house_at(p: Vector2) -> bool:
	return state_rect.has_point(p)


func official_name(w: int) -> String:
	if w < 0:
		return GameData.GOVERNORS[int(governor.get("generation", 0)) % GameData.GOVERNORS.size()]
	return GameData.MAYORS[(w + wards[w]["generation"] * wards.size()) % GameData.MAYORS.size()]


func official(w: int):
	return officials[officials.size() - 1] if w < 0 else officials[w]


func _deal(w: int) -> Dictionary:
	return governor if w < 0 else wards[w]


## The official the local player has selected (for the green ring), or null.
func selected_official():
	if main.selected_hall == "state":
		return official(-1)
	if main.selected_hall == "hall" and main.selected_ward >= 0:
		return official(main.selected_ward)
	return null


## "Precincts 1, 2, 3 and 4"
func ward_precincts_text(w: int) -> String:
	var ns: Array = wards[w]["precincts"].map(func(i): return str(i + 1))
	if ns.size() == 1:
		return "Precinct " + ns[0]
	return "Precincts %s and %s" % [", ".join(ns.slice(0, ns.size() - 1)), ns[ns.size() - 1]]


# --- Who the police leave alone -------------------------------------------------

## True when family f has the chief, the mayor or the governor over precinct i.
func covers(i: int, f: int) -> bool:
	if f < 0:
		return false
	if governor["payroll"] == f:
		return true
	return i >= 0 and i < ward_of.size() and wards[ward_of[i]]["payroll"] == f


## Who an official works for as the local player sees it: his own family
## always; others only once an election made it public or one of our
## Lookouts is near him (like a chief's payroll).
func shown_payer(w: int) -> int:
	var d := _deal(w)
	var p: int = d["payroll"]
	if p < 0:
		return GameData.NEUTRAL
	if p == main.local_family or main.local_family < 0 or d.get("elected", false):
		return p
	return p if _lookout_near(official(w)) else GameData.NEUTRAL


func _lookout_near(o) -> bool:
	for u in main.get_units(main.local_family):
		if Police.is_lookout(u) and u.position.distance_to(o.position) <= GameData.LOOKOUT_NEAR:
			return true
	return false


# --- Bribes -------------------------------------------------------------------------

func _talk_of(f: int, w: int) -> int:
	var best := 0
	var o = official(w)
	for u in main.get_units(f):
		if u.position.distance_to(o.position) <= GameData.LOOKOUT_NEAR:
			best = maxi(best, u.skill(GameData.TALK))
	return best


func bribe_cost(w: int, f: int) -> int:
	var base: float = GameData.MAYOR_BRIBE_COST
	if w < 0:
		base *= GameData.GOVERNOR_FACTOR * wards.size()
	var p: int = _deal(w)["payroll"]
	if p >= 0 and p != f:
		base *= GameData.OUTBID_FACTOR
	# Scaled by the money pace like a chief's bribe: it buys game hours.
	return maxi(10, int(round(base * GameData.econ * GameData.bribe_mult(_talk_of(f, w)) / 10.0)) * 10)


func bribe_hours(w: int, f: int) -> float:
	var talk := _talk_of(f, w)
	if w < 0:
		return minf(GameData.GOVERNOR_HOURS + GameData.BRIBE_HOURS_PER_TALK * talk, GameData.GOVERNOR_HOURS_MAX)
	return minf(GameData.MAYOR_HOURS + GameData.BRIBE_HOURS_PER_TALK * talk, GameData.MAYOR_HOURS_MAX)


## One of family f's crew close enough to hand the official an envelope.
func courier(w: int, f: int):
	var o = official(w)
	for u in main.get_units(f):
		if u.position.distance_to(o.position) <= GameData.BRIBE_REACH:
			return u
	return null


func bribe_error(w: int, f: int) -> String:
	if w >= wards.size() or f < 0 or main.eliminated[f]:
		return "No such office"
	var d := _deal(w)
	var who := official_name(w)
	if d["payroll"] >= 0 and d["payroll"] != f:
		if d.get("elected", false):
			return "%s was elected on the %s ticket. Nobody can buy him until the next election" % [who, GameData.FAMILY_SHORT[d["payroll"]]]
		if not main.is_enemy(f, d["payroll"]):
			return "%s already works for our allies" % who
	if official(w).hp <= 0.0:
		return "There is no %s until a new one takes office" % ("governor" if w < 0 else "mayor in %s" % d["name"])
	if d.get("elected", false) and d["payroll"] == f:
		return "%s is our own man until the next election" % who
	if main.cash(f) < bribe_cost(w, f):
		return "Not enough money: %s costs $%d" % [who, bribe_cost(w, f)]
	if courier(w, f) == null:
		return "Send one of our crew to meet %s first (he's %s)" % [who, official(w).activity()]
	return ""


## Host side.
func bribe(w: int, f: int) -> String:
	var err := bribe_error(w, f)
	if err != "":
		return err
	var d := _deal(w)
	var was: int = d["payroll"]
	main.pay(f, bribe_cost(w, f))
	d["time_left"] = bribe_hours(w, f)
	if was != f:
		d["renew"] = false
	d["payroll"] = f
	main.bribes += 1
	main.week["bribes"] += 1
	var what := ("every police precinct in the city" + (" and the State Police" if main.police.state_on else "")) if w < 0 else ward_precincts_text(w)
	main.city_note(f, "%s is on our payroll for %d hours: the cops of %s leave our crew alone" % [official_name(w), int(d["time_left"]), what])
	if was >= 0 and was != f:
		main.city_note(was, "The %ss bought %s away from us" % [GameData.FAMILY_SHORT[f], official_name(w)])
	if main.autoplay:
		print("AUTOPLAY: %s bribed %s at %.0fs" % [GameData.FAMILY_SHORT[f], official_name(w), main.match_time])
	queue_redraw()
	return ""


## Host side: an official was shot dead, like a chief: his deal ends (an
## elected mayor's too), and a new one takes office CHIEF_REPLACE_TIME later.
func on_official_killed(w: int, killer: int) -> void:
	var d := _deal(w)
	var who := official_name(w)
	var was: int = d["payroll"]
	d["payroll"] = GameData.NEUTRAL
	d["time_left"] = 0.0
	d["renew"] = false
	if w >= 0:
		d["elected"] = false
	d["vacant_left"] = GameData.CHIEF_REPLACE_TIME
	main.score.add_type(killer, "kills", "chief")
	main.week["chiefs"].append(who)
	main.city_news("Somebody shot %s. A new %s takes office soon" % [who, "governor" if w < 0 else "mayor"])
	if was >= 0:
		main.city_note(was, "%s was shot: our deal with him died with him" % who)
	if main.autoplay:
		print("AUTOPLAY: %s shot %s at %.0fs" % [GameData.FAMILY_SHORT[killer] if killer >= 0 else "someone", who, main.match_time])
	queue_redraw()


## Host side: one of family f's crew shot at a cop in precinct i. The mayor
## there drops the family (an elected one stands by his family).
func on_cop_attacked(f: int, i: int) -> void:
	if i < 0 or i >= ward_of.size():
		return
	var d: Dictionary = wards[ward_of[i]]
	if d["payroll"] == f and not d["elected"]:
		d["payroll"] = GameData.NEUTRAL
		d["time_left"] = 0.0
		d["renew"] = false
		main.city_note(f, "%s dropped us after we shot at his police" % official_name(ward_of[i]))


# --- Permits ---------------------------------------------------------------------

func has_permit(f: int, kind: String) -> bool:
	return f >= 0 and f < permits.size() and permits[f][kind] > 0.0


func crew_at_hall(f: int) -> bool:
	var at := hall_door()
	for u in main.get_units(f):
		if not u.is_inside() and u.position.distance_to(at) <= GameData.HALL_REACH:
			return true
	return false


func permit_error(f: int, kind: String) -> String:
	if f < 0 or main.eliminated[f]:
		return "No family"
	var info: Dictionary = GameData.PERMITS[kind]
	if main.legal_cash(f) < permit_cost(kind):
		return "A %s costs $%d of clean money (cash or bank)" % [info["name"].to_lower(), permit_cost(kind)]
	if not crew_at_hall(f):
		return "Send one of our crew to the City Hall door first"
	return ""


func buy_permit(f: int, kind: String) -> String:
	var err := permit_error(f, kind)
	if err != "":
		return err
	var info: Dictionary = GameData.PERMITS[kind]
	main.pay_legal(f, permit_cost(kind))
	permits[f][kind] += info["hours"]
	if main.autoplay:
		print("AUTOPLAY: %s bought a %s at %.0fs" % [GameData.FAMILY_SHORT[f], info["name"], main.match_time])
	return ""


## A week's permit, at the money pace of the clock (GameData.econ), like a
## chief's bribe: it buys game hours.
func permit_cost(kind: String) -> int:
	return maxi(10, roundi(GameData.PERMITS[kind]["cost"] * GameData.econ / 10.0) * 10)


## Share of a buy-out family f pays with its permits.
func buyout_mult(f: int) -> float:
	return 1.0 - GameData.PERMITS["build"]["bonus"] if has_permit(f, "build") else 1.0


func trade_mult(f: int) -> float:
	return 1.0 + GameData.PERMITS["trade"]["bonus"] if has_permit(f, "trade") else 1.0


# --- Tip-offs ----------------------------------------------------------------------

func tip_error(f: int, l) -> String:
	if f < 0 or l == null or main.eliminated[f]:
		return "No racket"
	if l.kind == "" or l.owner_family < 0:
		return "Nothing runs on this lot"
	if l.owner_family == f:
		return "That's our own racket"
	if not main.is_enemy(f, l.owner_family):
		return "That racket belongs to our allies"
	if l.closed_hours > 0:
		return "The police shut it already"
	for r in main.police.raids:
		if r["lot"] == l:
			return "A raid is already on its way there"
	if tip_wait[f] > 0.0:
		return "Our informer lies low for %d more hours" % ceili(tip_wait[f])
	if main.cash(f) < GameData.TIP_COST:
		return "A tip-off costs $%d" % GameData.TIP_COST
	return ""


## Host side. Returns "" when the tip went in (whether or not it worked).
func tip_off(f: int, l) -> String:
	var err := tip_error(f, l)
	if err != "":
		return err
	main.pay(f, GameData.TIP_COST)
	tip_wait[f] = GameData.TIP_COOLDOWN_HOURS
	var where: String = main.districts[l.district].district_name
	var owner: int = l.owner_family
	if covers(main.police.precinct_at(l.center()), owner) or not main.police.start_raid(l):
		main.city_note(f, "Our tip about the %s %s went nowhere: somebody there pays the police" % [GameData.FAMILY_SHORT[owner], l.type_name()])
		if main.autoplay:
			print("AUTOPLAY: %s tip-off on %s %s went nowhere" % [GameData.FAMILY_SHORT[f], GameData.FAMILY_SHORT[owner], l.type_name()])
		return ""
	main.on_tip_raid(l, f)
	return ""


# --- Campaigns and elections --------------------------------------------------

func campaign_error(f: int, w: int) -> String:
	if f < 0 or w < 0 or w >= wards.size() or main.eliminated[f]:
		return "No such ward"
	if main.cash(f) < GameData.CAMPAIGN_STEP:
		return "A campaign gift is $%d" % GameData.CAMPAIGN_STEP
	if not crew_at_hall(f):
		return "Send one of our crew to the City Hall door first"
	return ""


func campaign(f: int, w: int) -> String:
	var err := campaign_error(f, w)
	if err != "":
		return err
	main.pay(f, GameData.CAMPAIGN_STEP)
	wards[w]["votes"][f] += GameData.CAMPAIGN_STEP
	if main.autoplay:
		print("AUTOPLAY: %s gave $%d to the campaign in %s at %.0fs" % [GameData.FAMILY_SHORT[f], GameData.CAMPAIGN_STEP, wards[w]["name"], main.match_time])
	return ""


## Votes family f would get in ward w if the election were now.
func votes(w: int, f: int) -> int:
	var n: int = wards[w]["votes"][f]
	for d in main.districts:
		if d.controller == f and ward_of[main.police.precinct_at(d.rect.get_center())] == w:
			n += GameData.DISTRICT_VOTES
	return n


## Game hours (total) of the next election.
func next_election_hour() -> int:
	var every := GameData.ELECTION_DAYS * 24
	var first := (GameData.ELECTION_DAYS - 1) * 24 + GameData.ELECTION_HOUR
	var now := int(main.total_hours())
	if now < first:
		return first
	return first + ((now - first) / every + 1) * every


func hours_to_election() -> float:
	return next_election_hour() - main.total_hours()


## Host side, every hour on the clock.
func on_hour(h: int) -> void:
	for f in permits.size():
		tip_wait[f] = maxf(tip_wait[f] - 1.0, 0.0)
	var first := (GameData.ELECTION_DAYS - 1) * 24 + GameData.ELECTION_HOUR
	if h >= first and (h - first) % (GameData.ELECTION_DAYS * 24) == 0:
		_hold_elections()


func _hold_elections() -> void:
	var term := float(GameData.ELECTION_DAYS * 24)
	for w in wards.size():
		var d: Dictionary = wards[w]
		var best := GameData.NEUTRAL
		var best_v := 0
		var tie := false
		for f in main.active_families():
			if main.eliminated[f]:
				continue
			var v := votes(w, f)
			if v > best_v:
				best = f
				best_v = v
				tie = false
			elif v == best_v and v > 0:
				tie = true
		if tie:
			best = GameData.NEUTRAL
		d["generation"] += 1
		d["votes"] = GameData.per_family(0)
		d["elected"] = best >= 0
		d["payroll"] = best
		d["renew"] = false
		d["time_left"] = term if best >= 0 else 0.0
		var who := official_name(w)
		var text := ("%s wins %s for the %ss with %d votes: their own man until the next election" % [who, d["name"], GameData.FAMILY_SHORT[best], best_v]) if best >= 0 \
			else "%s wins %s as an independent. Nobody owns him yet" % [who, d["name"]]
		main.city_news(text)
		if main.autoplay:
			print("AUTOPLAY: election %s: %s" % [d["name"], text])
	main.week["elections"] = main.week.get("elections", 0) + 1
	queue_redraw()


# --- Keep him on the payroll ------------------------------------------------------
# Like a police chief, a mayor or the governor can be kept on the payroll:
# when the deal runs out the envelope goes again on its own (no crew needed),
# at RENEW_PRICE_FACTOR of the price, if the family has the money. An
# elected mayor is ours until the next election anyway, so not for him.

func renew_error(w: int, f: int) -> String:
	if w >= wards.size() or f < 0:
		return "No such office"
	var d := _deal(w)
	if d["payroll"] != f:
		return "Pay %s first, then we can keep him on the payroll" % official_name(w)
	if d.get("elected", false):
		return "%s is our own man until the next election" % official_name(w)
	return ""


## Host side (and the asking client, to show it at once).
func set_renew(w: int, f: int, on: bool) -> void:
	if renew_error(w, f) == "":
		_deal(w)["renew"] = on


## Host side: a deal ran out with a standing arrangement. True if paid again.
func _renew_deal(w: int) -> bool:
	var d := _deal(w)
	var f: int = d["payroll"]
	if not d.get("renew", false) or d.get("elected", false) or official(w).hp <= 0.0:
		return false
	var cost := int(bribe_cost(w, f) * GameData.RENEW_PRICE_FACTOR)
	if main.cash(f) < cost:
		main.city_note(f, "We couldn't afford to keep %s on the payroll ($%d): the deal ran out" % [official_name(w), cost])
		return false
	main.pay(f, cost)
	d["time_left"] = bribe_hours(w, f)
	main.bribes += 1
	main.score.add(f, "bribes")
	main.score.add(f, "bribe_spent", cost)
	main.city_note(f, "Our envelope reached %s again: $%d for another %d hours" % [official_name(w), cost, int(d["time_left"])])
	if main.autoplay:
		print("AUTOPLAY: %s renewed %s for $%d at %.0fs" % [GameData.FAMILY_SHORT[f], official_name(w), cost, main.match_time])
	return true


# --- Time ----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not main.is_authority or main.game_over:
		return
	var hours: float = delta / main.seconds_per_hour()
	for w in range(-1, wards.size()):
		var d := _deal(w)
		var o = official(w)
		if o.hp <= 0.0:
			d["vacant_left"] = d.get("vacant_left", 0.0) - delta
			if d["vacant_left"] <= 0.0:
				d["generation"] = int(d.get("generation", 0)) + 1
				o.hp = GameData.CHIEF_HP
				main.city_news("%s takes office as the new %s" % [official_name(w), "governor" if w < 0 else "mayor of %s" % d["name"]])
		if d["payroll"] >= 0:
			d["time_left"] -= hours
			if d["time_left"] <= 0.0 and _renew_deal(w):
				continue
			if d["time_left"] <= 0.0:
				var was: int = d["payroll"]
				d["renew"] = false
				d["payroll"] = GameData.NEUTRAL
				d["elected"] = false if w >= 0 else d.get("elected", false)
				d["time_left"] = 0.0
				main.city_note(was, "Our deal with %s ran out" % official_name(w))
	for f in permits.size():
		for k in GameData.PERMIT_ORDER:
			if permits[f][k] > 0.0:
				permits[f][k] = maxf(permits[f][k] - hours, 0.0)
				if permits[f][k] <= 0.0:
					main.city_note(f, "Our %s ran out" % GameData.PERMITS[k]["name"].to_lower())


func _process(_delta: float) -> void:
	queue_redraw()


# --- Network and saves -------------------------------------------------------

func pack() -> Array:
	var ws := []
	for d in wards:
		ws.append([d["payroll"], d["time_left"], d["elected"], d["votes"].duplicate(), d["generation"], official(ws.size()).hp, d["renew"]])
	var ps := []
	for p in permits:
		ps.append([p["trade"], p["build"]])
	return [ws, [governor["payroll"], governor["time_left"], governor["generation"], official(-1).hp, governor["renew"]], ps, tip_wait.duplicate()]


func unpack(data: Array) -> void:
	for w in mini(data[0].size(), wards.size()):
		var e: Array = data[0][w]
		var d: Dictionary = wards[w]
		d["payroll"] = int(e[0])
		d["time_left"] = float(e[1])
		d["elected"] = bool(e[2])
		for f in mini(e[3].size(), GameData.MAX_FAMILIES):
			d["votes"][f] = int(e[3][f])
		d["generation"] = int(e[4])
		if e.size() > 5:
			_set_hp(official(w), float(e[5]))
		d["renew"] = bool(e[6]) if e.size() > 6 else false
	governor["payroll"] = int(data[1][0])
	governor["time_left"] = float(data[1][1])
	if data[1].size() > 3:
		governor["generation"] = int(data[1][2])
		_set_hp(official(-1), float(data[1][3]))
	governor["renew"] = bool(data[1][4]) if data[1].size() > 4 else false
	for f in mini(data[2].size(), permits.size()):
		permits[f]["trade"] = float(data[2][f][0])
		permits[f]["build"] = float(data[2][f][1])
	if data.size() > 3:
		for f in mini(data[3].size(), tip_wait.size()):
			tip_wait[f] = float(data[3][f])


func _set_hp(o, hp: float) -> void:
	if hp < o.hp:
		o._flash = 0.12
	o.hp = hp


## Saved with the match, plus which officials' homes each family knows.
func save_state() -> Array:
	var out := pack()
	out.append(officials.map(func(o): return o.home_known))
	return out


func load_state(data) -> void:
	if not data is Array or data.size() < 3:
		return
	unpack(data)
	if data.size() > 4:
		for k in mini(data[4].size(), officials.size()):
			officials[k].home_known = int(data[4][k])


# --- Drawing --------------------------------------------------------------------

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var r := state_rect
	if r.size != Vector2.ZERO:
		draw_rect(r.grow(4.0), Color(0, 0, 0, 0.45))
		draw_rect(r, Color(0.7, 0.62, 0.55))
		draw_rect(r.grow(-6.0), Color(0.6, 0.52, 0.46))
		# A red-brick front with a flag over the door, which faces south.
		draw_circle(r.get_center() + Vector2(0, -6), 20.0, Color(0.5, 0.36, 0.3))
		draw_circle(r.get_center() + Vector2(0, -6), 14.0, Color(0.6, 0.45, 0.38))
		for k in 5:
			draw_rect(Rect2(Vector2(r.position.x + 14 + k * (r.size.x - 34) / 4.0, r.end.y - 22.0), Vector2(6, 14)), Color(0.9, 0.86, 0.8))
		draw_line(Vector2(r.end.x - 14, r.position.y + 6), Vector2(r.end.x - 14, r.position.y + 30), Color(0.2, 0.2, 0.2), 2.0)
		draw_rect(Rect2(Vector2(r.end.x - 13, r.position.y + 6), Vector2(14, 9)), Color(0.75, 0.15, 0.15))
		draw_string(font, Vector2(r.position.x, r.position.y + 44.0), "STATE HOUSE", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color(0.15, 0.1, 0.08))
		var gp: int = shown_payer(-1)
		if gp >= 0:
			draw_rect(r.grow(2.0), GameData.FAMILY_COLORS[gp], false, 3.0)
		if main.selected_hall == "state":
			draw_rect(r.grow(6.0), Color(1, 0.95, 0.5), false, 3.0)
	if main.selected_hall == "hall" and hall_rect.size != Vector2.ZERO:
		draw_rect(hall_rect.grow(6.0), Color(1, 0.95, 0.5), false, 3.0)
