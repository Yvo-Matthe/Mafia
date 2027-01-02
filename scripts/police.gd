class_name Police
extends Node2D
## The city police: one station and chief per precinct, cops on the beat,
## and the manhunt for wanted gangsters. Thinks only where the match is
## simulated; everywhere it draws the stations and keeps the payroll.

## Stations and the prison each fill one building lot of a block.
const STATION_SIZE := District.LOT_SIZE
const THINK_INTERVAL := 0.5

var main: Node
## {name, chief, station: Vector2, payroll: family or -1, time_left: float,
##  grudge, grudge_left, generation (chiefs killed so far), vacant_left}
var precincts: Array = []
## One Chief node per precinct.
var chiefs: Array = []

## Raids under way: {lot, squad: Array of Cop, spot: Vector2, progress, age}
var raids: Array = []
var _think := 0.0
var _spawn := 0.0
var _tip := 0.0
var _rng := RandomNumberGenerator.new()


func setup(m: Node) -> void:
	main = m
	name = "Police"
	z_index = 1
	_rng.randomize()
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	for r in GameData.PRECINCT_ROWS:
		for c in GameData.PRECINCT_COLS:
			var i := r * GameData.PRECINCT_COLS + c
			precincts.append({
				"name": _ordinal(i + 1) + " Precinct",
				"chief": GameData.CHIEFS[i % GameData.CHIEFS.size()],
				"station": Vector2.ZERO,  # set below from its lot
				"payroll": GameData.NEUTRAL,
				"time_left": 0.0,  # game hours left on the deal
				"renew": false,  # the payer keeps paying when the deal runs out
				"grudge": GameData.NEUTRAL,  # family whose money he refuses
				"grudge_left": 0.0,
				"generation": 0,
				"vacant_left": 0.0,  # seconds until a dead chief is replaced
			})
	# Each station takes a building lot by the crossing in the middle of its
	# precinct, with its door on that crossing.
	for s in GameData.special_lots():
		var lot := District.lot_rect(m.block_rect(s["block"].x, s["block"].y), s["lot"].x, s["lot"].y)
		if s["kind"] == "station":
			precincts[s["precinct"]]["station"] = lot.get_center()
		elif s["kind"] == "prison":
			_prison = lot.get_center()
		elif s["kind"] == "state_security":
			agency_on = true
			agency["station"] = lot.get_center()
		elif s["kind"] == "state_police":
			state_on = true
			state = {
				"name": "State Police",
				"chief": GameData.STATE_CHIEFS[0],
				"station": lot.get_center(),
				"payroll": GameData.NEUTRAL, "time_left": 0.0, "renew": false,
				"grudge": GameData.NEUTRAL, "grudge_left": 0.0,
				"generation": 0, "vacant_left": 0.0,
			}
	# Each chief lives above one of the shops in his own precinct, picked the
	# same way on every player's machine.
	var homes := RandomNumberGenerator.new()
	homes.seed = 1932
	for i in precincts.size():
		var zone := precinct_rect(i)
		var choices: Array = m.businesses.filter(func(b): return zone.has_point(b.center()))
		var chief := Chief.new()
		chief.setup(m, self, i, choices[homes.randi() % choices.size()])
		add_child(chief)
		chiefs.append(chief)
	if state_on:
		# The commissioner lives well away from his office, in any part of town.
		var taken := {}
		for ch in chiefs:
			taken[ch.home_business] = true
		var far: Array = m.businesses.filter(func(b): return not taken.has(b) and b.center().distance_to(state["station"]) > 700.0)
		var chief := Chief.new()
		chief.setup(m, self, precincts.size(), far[homes.randi() % far.size()])
		add_child(chief)
		chiefs.append(chief)
	if agency_on:
		# The State Security director: office on the City Hall block, a flat
		# somewhere well away from it.
		var taken := {}
		for ch in chiefs:
			taken[ch.home_business] = true
		var far: Array = m.businesses.filter(func(b): return not taken.has(b) and b.center().distance_to(agency["station"]) > 700.0)
		var chief := Chief.new()
		chief.setup(m, self, agent_index(), far[homes.randi() % far.size()])
		add_child(chief)
		chiefs.append(chief)


# --- State Police ------------------------------------------------------------------
# With the lobby option on, the State Police is one more "precinct" index,
# precincts.size(), that has no zone: its deal sits in `state`, its chief is
# the last of `chiefs` and its troopers are cops whose home is that index.

var state_on := false
var state := {}


## Index of the State Police deal and chief (only valid when state_on).
func state_index() -> int:
	return precincts.size()


func is_state(i: int) -> bool:
	return state_on and i == precincts.size()


## The deal of precinct i, or the State Police's for state_index().
func deal(i: int) -> Dictionary:
	if i == agent_index():
		return agency
	return state if i >= precincts.size() else precincts[i]


## State Security: its agents are cops with home agent_index(), and its
## director is the chief with that index. Nobody can pay them; the "deal"
## only keeps the director's name and the wait for a new one.
var agency_on := false
var agency := {"name": "State Security", "chief": GameData.SECURITY_DIRECTORS[0], "payroll": -1, "time_left": 0.0,
	"renew": false, "grudge": -1, "grudge_left": 0.0, "generation": 0, "vacant_left": 0.0, "station": Vector2.ZERO}


func agent_index() -> int:
	return precincts.size() + 1


func is_agency(i: int) -> bool:
	return agency_on and i == precincts.size() + 1


func is_agent(c) -> bool:
	return c.home == precincts.size() + 1


## Every deal index in use: the precincts, then the State Police and State
## Security when they are on.
func deal_indices() -> Array:
	var out: Array = range(precincts.size())
	if state_on:
		out.append(state_index())
	if agency_on:
		out.append(agent_index())
	return out


func has_deal(i: int) -> bool:
	return (i >= 0 and i < precincts.size()) or is_state(i) or is_agency(i)


func all_deals() -> Array:
	return deal_indices().map(func(i): return deal(i))


## The chief of deal i (precinct, State Police or the State Security director).
func chief_of(i: int):
	if i >= 0 and i < precincts.size():
		return chiefs[i]
	for k in range(precincts.size(), chiefs.size()):
		if chiefs[k].precinct == i:
			return chiefs[k]
	return null


## The State Security director, or null when State Security is off.
func director():
	return chief_of(agent_index()) if agency_on else null


func is_trooper(c) -> bool:
	return state_on and c.home == precincts.size()


## Where cops come out of station i (or the State Police office). The state
## office sits on the west side of the City Hall block, its door on that street.
func door_of(i: int) -> Vector2:
	if is_state(i):
		return state["station"] + Vector2(-STATION_SIZE.x / 2.0 - 14.0, 0)
	if is_agency(i):
		return agency["station"] + Vector2(STATION_SIZE.x / 2.0 + 14.0, 0)
	return deal(i)["station"] + Vector2(0, STATION_SIZE.y / 2.0 + 14.0)


## Whether this cop leaves the gangster alone: a trooper only for the family
## paying the State Police chief; a city cop for whoever pays where the
## gangster stands (chief, mayor or governor).
func cop_covers(c, u) -> bool:
	if is_agent(c):
		return false
	if is_trooper(c):
		return state_covers(u.family)
	return is_covered(u)


## True when family f has the State Police chief on its payroll, or the
## governor (who also keeps the troopers off his friends).
func state_covers(f: int) -> bool:
	if f < 0 or not state_on:
		return false
	return state["payroll"] == f or (main.city_hall != null and main.city_hall.governor["payroll"] == f)


var _prison := Vector2.ZERO


## The middle of the city prison, on its lot by PRISON_CROSSING.
func prison_pos() -> Vector2:
	return _prison


const PRISON_SIZE := District.LOT_SIZE


func prison_at(p: Vector2) -> bool:
	return Rect2(prison_pos() - PRISON_SIZE / 2.0, PRISON_SIZE).has_point(p)


## Whose payroll the chief is on, as this screen can tell: always for our
## own team's deal, otherwise only while one of our crew is close enough to
## watch him (its spot range). -1 if nobody, or we can't tell.
func shown_payroll(i: int) -> int:
	var payer: int = deal(i)["payroll"]
	if payer < 0:
		return payer
	var lf: int = main.local_family
	if main.teams[payer] == main.teams[lf]:
		return payer
	var chief = chief_of(i)
	if chief.hp <= 0.0:
		return GameData.NEUTRAL
	var sight: float = main.sight_factor()
	for u in main.get_units():
		if main.teams[u.family] == main.teams[lf] and u.position.distance_to(chief.position) <= maxf(u.spot_range() * sight, GameData.BRIBE_REACH):
			return payer
	return GameData.NEUTRAL


## What this screen's lookouts last saw of each precinct's cops: the family
## whose deal they were working under, or -1. Only used so the "our lookout
## spotted..." notice comes once, not every frame.
var cop_intel: Array = []
## Cops one of our Lookouts is near right now (instance id -> true).
var _cops_in_view := {}


## A gangster that can tell a bought cop from an honest one: a Lookout, or
## anyone promoted to the Lookout specialty.
static func is_lookout(u) -> bool:
	return u.type_id == "lookout" or u.specialty == "lookout"


## Which family's payroll this cop is on, as this screen can tell. Our own
## family's deal always shows. Anyone else's (allies too) only while one of
## our Lookouts is in the neighbourhood (GameData.LOOKOUT_NEAR); once he walks
## off, the cop looks like any other again.
func cop_owner_shown(c) -> int:
	var payer: int = deal(c.home)["payroll"]
	if payer < 0:
		return GameData.NEUTRAL
	if payer == main.local_family:
		return payer
	return payer if _cops_in_view.has(c.get_instance_id()) else GameData.NEUTRAL


## Whether one of our Lookouts is in this cop's neighbourhood right now.
func lookout_near(c) -> bool:
	return _cops_in_view.has(c.get_instance_id())


## Called with the sight pass on every machine: which cops have one of our
## Lookouts in the neighbourhood, and a notice the first time they give away
## a payroll.
func update_cop_intel(sight: float) -> void:
	if cop_intel.size() != agent_index() + 1:
		cop_intel.resize(agent_index() + 1)
		cop_intel.fill(GameData.NEUTRAL)
	_cops_in_view.clear()
	var lf: int = main.local_family
	if lf < 0 or lf >= main.teams.size():
		return
	var eyes := []
	for u in main.get_units(lf):
		if is_lookout(u) and not u.is_inside():
			eyes.append(u)
	if eyes.is_empty():
		return
	for c in cops():
		for u in eyes:
			var reach: float = maxf(GameData.LOOKOUT_NEAR, u.spot_range() * sight)
			if u.position.distance_squared_to(c.position) <= reach * reach:
				_cops_in_view[c.get_instance_id()] = true
				var payer: int = deal(c.home)["payroll"]
				if cop_intel[c.home] != payer and payer >= 0 and payer != lf and main._city_ready:
					if main.autoplay:
						print("AUTOPLAY: lookout saw %s cops on the %s payroll at %.0fs" % [deal(c.home)["name"], GameData.FAMILY_SHORT[payer], main.match_time])
					else:
						main.hud.notify("Our lookout spotted that the %s cops are on the %s payroll" % [deal(c.home)["name"], GameData.FAMILY_SHORT[payer]])
				cop_intel[c.home] = payer
				break


## Whether this screen can see who pays the chief right now.
func payroll_visible(i: int) -> bool:
	return deal(i)["payroll"] < 0 or shown_payroll(i) >= 0


## A gangster of the family close enough to the chief to hand him money.
func courier(i: int, family: int):
	var chief = chief_of(i)
	if chief.hp <= 0.0:
		return null
	for u in main.get_units(family):
		if u.position.distance_to(chief.position) <= GameData.BRIBE_REACH:
			return u
	return null


## Host side: the chief of precinct i was shot dead.
func on_chief_killed(i: int, killer: int) -> void:
	var p: Dictionary = deal(i)
	p["time_left"] = 0.0
	_set_payroll(i, GameData.NEUTRAL)
	p["vacant_left"] = GameData.SECURITY_VACANT_HOURS * main.seconds_per_hour() if is_agency(i) else GameData.CHIEF_REPLACE_TIME
	main.on_chief_killed(i, killer)


func _set_generation(i: int, g: int) -> void:
	var p: Dictionary = deal(i)
	p["generation"] = g
	if is_agency(i):
		p["chief"] = GameData.SECURITY_DIRECTORS[g % GameData.SECURITY_DIRECTORS.size()]
		return
	p["chief"] = GameData.STATE_CHIEFS[g % GameData.STATE_CHIEFS.size()] if is_state(i) else GameData.CHIEFS[(i + g * 5) % GameData.CHIEFS.size()]


func _ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		suffix = ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
	return "%d%s" % [n, suffix]


## Precinct borders run down the middle of the streets between blocks, so a
## gangster standing on a border street is in whichever half he stands in.
func _border_x(c: int) -> float:
	if c <= 0:
		return 0.0
	if c >= GameData.PRECINCT_COLS:
		return GameData.WORLD_SIZE.x
	var step := GameData.BLOCK.x + GameData.STREET
	return GameData.STREET / 2.0 + c * (GameData.COLS / GameData.PRECINCT_COLS) * step


func _border_y(r: int) -> float:
	if r <= 0:
		return 0.0
	if r >= GameData.PRECINCT_ROWS:
		return GameData.WORLD_SIZE.y
	var step := GameData.BLOCK.y + GameData.STREET
	return GameData.STREET / 2.0 + r * (GameData.ROWS / GameData.PRECINCT_ROWS) * step


func precinct_at(p: Vector2) -> int:
	var c := 0
	while c < GameData.PRECINCT_COLS - 1 and p.x >= _border_x(c + 1):
		c += 1
	var r := 0
	while r < GameData.PRECINCT_ROWS - 1 and p.y >= _border_y(r + 1):
		r += 1
	return r * GameData.PRECINCT_COLS + c


func precinct_rect(i: int) -> Rect2:
	var c := i % GameData.PRECINCT_COLS
	var r := i / GameData.PRECINCT_COLS
	var lo := Vector2(_border_x(c), _border_y(r))
	return Rect2(lo, Vector2(_border_x(c + 1), _border_y(r + 1)) - lo)


## One line about who the precinct's chief works for, as this screen knows it.
func status_text(i: int) -> String:
	var p: Dictionary = deal(i)
	if chief_of(i) != null and chief_of(i).hp <= 0.0:
		return "no chief right now"
	var payer := shown_payroll(i)
	if payer == main.local_family:
		return "on our payroll"
	if payer >= 0:
		return "on the %s payroll" % GameData.FAMILY_SHORT[payer]
	if not payroll_visible(i):
		return "nobody we know of pays him"
	return "nobody pays him"


## The station under `p`, or -1.
func station_at(p: Vector2) -> int:
	if state_on and Rect2(state["station"] - STATION_SIZE / 2.0, STATION_SIZE).has_point(p):
		return state_index()
	for i in precincts.size():
		if Rect2(precincts[i]["station"] - STATION_SIZE / 2.0, STATION_SIZE).has_point(p):
			return i
	return -1


## True when the chief where this gangster stands is on its family's payroll.
func is_covered(u) -> bool:
	return covers(precinct_at(u.position), u.family)


## True when family f has the chief of precinct i on its payroll, or the
## mayor of its ward, or the governor (see CityHall).
func covers(i: int, f: int) -> bool:
	if f < 0 or i < 0 or i >= precincts.size():
		return false
	if precincts[i]["payroll"] == f:
		return true
	return main.city_hall != null and main.city_hall.covers(i, f)


## The price goes down with the best talker the family has inside the precinct.
func bribe_cost(i: int, family: int) -> int:
	var p: int = deal(i)["payroll"]
	var base: int = GameData.STATE_BRIBE_COST if is_state(i) else GameData.BRIBE_COST
	if p >= 0 and p != family:
		base *= GameData.OUTBID_FACTOR
	return maxi(10, int(round(base * GameData.econ * GameData.bribe_mult(main.best_talk_in_precinct(family, i)) / 10.0)) * 10)


## "" if the family can pay this chief now, otherwise why not.
func bribe_error(i: int, family: int, cash: int) -> String:
	if not has_deal(i):
		return "No such precinct"
	if is_agency(i):
		return "Nobody can bribe State Security"
	if chief_of(i).hp <= 0.0:
		return "The %s has no chief until a new one takes office" % deal(i)["name"]
	if deal(i)["grudge"] == family:
		return "%s won't take our money after we shot his men" % deal(i)["chief"]
	if cash < bribe_cost(i, family):
		return "Not enough money"
	if courier(i, family) == null:
		return "Send one of our crew to meet %s first (he's %s)" % [deal(i)["chief"], chief_of(i).activity()]
	return ""


## Host side: the family pays the chief (renewing restarts the clock).
## Game hours a deal with this chief lasts when the family pays now: a day,
## longer for a smooth talker (a Fixer buys him for over two days).
func bribe_hours(i: int, family: int) -> float:
	var talk: int = main.best_talk_in_precinct(family, i)
	return minf(GameData.BRIBE_HOURS + GameData.BRIBE_HOURS_PER_TALK * talk, GameData.BRIBE_HOURS_MAX)


func bribe(i: int, family: int) -> void:
	main.pay(family, bribe_cost(i, family))
	deal(i)["time_left"] = bribe_hours(i, family)
	if deal(i)["payroll"] != family:
		deal(i)["renew"] = false
	_set_payroll(i, family)


## The payer asks for (or cancels) a standing arrangement with the chief.
func set_renew(i: int, family: int, on: bool) -> void:
	if deal(i)["payroll"] == family:
		deal(i)["renew"] = on


## Host side: a deal ran out. With a standing arrangement and the money, the
## family pays again on its own; otherwise the chief is free.
func _deal_ran_out(i: int) -> void:
	var p: Dictionary = deal(i)
	var f: int = p["payroll"]
	if p["renew"] and chief_of(i).hp > 0.0 and p["grudge"] != f:
		var cost := int(bribe_cost(i, f) * GameData.RENEW_PRICE_FACTOR)
		if main.cash(f) >= cost:
			main.pay(f, cost)
			p["time_left"] = bribe_hours(i, f)
			main.on_bribe_renewed(i, f, cost)
			return
	p["renew"] = false
	_set_payroll(i, GameData.NEUTRAL)


func _set_payroll(i: int, family: int) -> void:
	var previous: int = deal(i)["payroll"]
	if previous == family:
		return
	deal(i)["payroll"] = family
	queue_redraw()
	main.on_payroll_changed(i, previous)


## A gangster shot at a cop: no chief covers his family there any more.
func on_cop_attacked(u, i := -1) -> void:
	if i < 0:
		i = precinct_at(u.position)
	var d := deal(i)
	d["grudge"] = u.family
	d["grudge_left"] = GameData.GRUDGE_TIME
	if main.is_authority and main.city_hall != null and not is_state(i):
		main.city_hall.on_cop_attacked(u.family, i)
	if d["payroll"] == u.family:
		d["time_left"] = 0.0
		d["renew"] = false
		_set_payroll(i, GameData.NEUTRAL)


func pack() -> Array:
	var out := []
	for i in deal_indices():
		var p := deal(i)
		out.append([p["payroll"], p["time_left"], p["grudge"], p["generation"], chief_of(i).hp, p["renew"]])
	return out


func unpack(data: Array) -> void:
	var idx := deal_indices()
	for k in mini(data.size(), idx.size()):
		var i: int = idx[k]
		var e: Array = data[k]
		var chief = chief_of(i)
		deal(i)["time_left"] = e[1]
		deal(i)["grudge"] = e[2]
		deal(i)["renew"] = e[5]
		if e[3] != deal(i)["generation"]:
			_set_generation(i, e[3])
		if e[4] < chief.hp:
			chief._flash = 0.12
		chief.hp = e[4]
		_set_payroll(i, e[0])


func cops() -> Array:
	return get_tree().get_nodes_in_group("cops").filter(func(c): return c.hp > 0.0)


var _redraw := 0.0
## The precinct under the local player's mouse, highlighted on the map.
var hovered := -1


func _process(delta: float) -> void:
	_redraw -= delta
	var under := precinct_at(get_global_mouse_position()) if not main.autoplay else -1
	if under != hovered:
		hovered = under
		_redraw = 0.0
	if _redraw <= 0.0:
		_redraw = 0.25  # payroll stripes depend on who's watching, prison count
		queue_redraw()


func _physics_process(delta: float) -> void:
	if not main.is_authority or main.game_over:
		return
	_update_raids(delta)
	for i in deal_indices():
		var p: Dictionary = deal(i)
		var chief = chief_of(i)
		if p["payroll"] >= 0:
			p["time_left"] -= delta / main.seconds_per_hour()
			if p["time_left"] <= 0.0:
				_deal_ran_out(i)
		if p["grudge"] >= 0:
			p["grudge_left"] -= delta
			if p["grudge_left"] <= 0.0:
				p["grudge"] = GameData.NEUTRAL
		if chief.hp <= 0.0:
			p["vacant_left"] -= delta
			if p["vacant_left"] <= 0.0:
				_set_generation(i, p["generation"] + 1)
				chief.hp = GameData.CHIEF_HP
				main.on_new_chief(i)
	_spawn -= delta
	_state_spawn -= delta
	_tip -= delta
	_think -= delta
	if _think > 0.0:
		return
	_think = THINK_INTERVAL
	_run_manhunt()


## Host side: send a squad from the precinct station to raid back lot `l`.
## Returns false if one is already on its way there.
func start_raid(l, by_state := false) -> bool:
	for r in raids:
		if r["lot"] == l:
			return false
	var i := state_index() if by_state and state_on else precinct_at(l.center())
	# They line up on the street just below the block, outside its door.
	var spot: Vector2 = l.center() + Vector2(0, GameData.BLOCK.y / 2.0 + GameData.STREET / 2.0)
	var squad := []
	for k in GameData.RAID_SQUAD:
		var c = main.spawn_unit(GameData.POLICE, "cop", door_of(i) + Vector2((k - 1.5) * 22.0, 0) if not is_state(i) else door_of(i) + Vector2(0, (k - 1.5) * 22.0))
		c.home = i
		c.raid = l
		c.command_attack_move(spot + Vector2((k - 1.5) * 26.0, 0))
		squad.append(c)
	raids.append({"lot": l, "squad": squad, "spot": spot, "progress": 0.0, "age": 0.0, "home": i})
	return true


func _update_raids(delta: float) -> void:
	for r in raids:
		var l = r["lot"]
		var squad: Array = r["squad"].filter(func(c): return is_instance_valid(c) and c.hp > 0.0)
		r["squad"] = squad
		r["age"] += delta
		var home: int = r.get("home", precinct_at(l.center()))
		var covered: bool = state_covers(l.owner_family) if is_state(home) else deal(home)["payroll"] == l.owner_family
		if squad.is_empty():
			r["done"] = true
			main.on_raid_ended(l, "beaten")
			continue
		if not l.is_running() or covered or r["age"] > GameData.RAID_GIVE_UP:
			r["done"] = true
			_send_home(squad)
			main.on_raid_ended(l, "called off")
			continue
		var near := squad.filter(func(c): return c.position.distance_to(r["spot"]) < GameData.RAID_REACH)
		if near.size() >= mini(2, squad.size()):
			r["progress"] += delta
		l.set_raid_progress(r["progress"] / GameData.RAID_SEARCH_TIME)
		for c in squad:
			if c.is_idle() and not near.has(c):
				c.command_attack_move(r["spot"])
		if r["progress"] >= GameData.RAID_SEARCH_TIME:
			r["done"] = true
			_send_home(squad)
			main.on_raid_ended(l, "raided")
	for r in raids:
		if r.get("done", false):
			r["lot"].set_raid_progress(-1.0)
	raids = raids.filter(func(r): return not r.get("done", false))
	# Squads walk back and go off duty at their station.
	for c in cops():
		if c.returning and not is_agent(c):
			var door: Vector2 = door_of(c.home)
			if c.position.distance_to(door) < 40.0:
				c.net_remove()
			elif c.is_idle():
				c.command_move(door)


func _send_home(squad: Array) -> void:
	for c in squad:
		c.raid = null
		c.returning = true
		c.command_move(door_of(c.home))


func _run_manhunt() -> void:
	# Raid squads and cops going off duty keep to their own job.
	var all_force := cops().filter(func(c): return c.raid == null and not c.returning and not is_agent(c))
	var force := all_force.filter(func(c): return not is_trooper(c))
	if state_on:
		_run_state_force(all_force.filter(func(c): return is_trooper(c)))
	var wanted: Array = main.get_units().filter(func(u): return u.is_wanted() and not is_covered(u))
	wanted.sort_custom(func(a, b): return a.heat > b.heat)

	# Call off hunts for gangsters who are gone, cooled off or covered.
	for c in force:
		if c.quarry != null and (not is_instance_valid(c.quarry) or not wanted.has(c.quarry)):
			c.quarry = null
			c.command_stop()

	var retip := _tip <= 0.0
	if retip:
		_tip = GameData.DIFFICULTIES[Net.difficulty]["tip"]
	var needed := 0
	for w in wanted:
		var want: int = GameData.HUNTERS_HUNTED if w.is_hunted() else GameData.HUNTERS_WANTED
		needed += want
		var hunters := force.filter(func(c): return c.quarry == w)
		if hunters.size() < want:
			var free := force.filter(func(c): return c.quarry == null)
			free.sort_custom(func(a, b): return a.position.distance_to(w.last_seen) < b.position.distance_to(w.last_seen))
			while hunters.size() < want and not free.is_empty():
				var c = free.pop_front()
				c.quarry = w
				hunters.append(c)
				_send_search(c, w)
		if retip:
			for c in hunters:
				if not c.has_attack_target():
					_send_search(c, w)

	var patrol_size: int = GameData.DIFFICULTIES[Net.difficulty]["patrol"]
	var groups := {}
	for c in force:
		if c.quarry != null:
			if c.is_idle():
				_send_search(c, c.quarry)
		else:
			if not groups.has(c.home):
				groups[c.home] = []
			groups[c.home].append(c)
	# Each precinct's patrol walks its streets together, corner to corner.
	for i in groups:
		var group: Array = groups[i]
		if group[0].is_idle():
			var spot := _patrol_step(i, group[0].position)
			for k in group.size():
				group[k].command_attack_move(spot + Vector2((k % 2) * 24.0 - 12.0, (k / 2) * 24.0 - 12.0) * (0.0 if group.size() == 1 else 1.0))

	# Keep every patrol at full strength, plus enough cops for the manhunts.
	var patrol_total := GameData.patrols() * patrol_size
	var desired := mini(patrol_total + needed, patrol_total + GameData.COP_MAX_HUNTERS)
	if force.size() < patrol_total:
		var from := _quietest_precinct(force)
		_spawn_cop(from)
	elif force.size() < desired and _spawn <= 0.0:
		_spawn = GameData.COP_SPAWN_TIME
		_spawn_cop(_nearest_station(wanted[0].last_seen) if not wanted.is_empty() else _quietest_precinct(force))


## The State Police troopers: patrols that walk the whole city, across
## precinct borders, and a few troopers for every hunted gangster anywhere,
## unless his family pays the State Police chief. Local deals don't count.
func _run_state_force(force: Array) -> void:
	var hunted: Array = main.get_units().filter(func(u): return u.is_hunted() and not state_covers(u.family))
	for c in force:
		if c.quarry != null and (not is_instance_valid(c.quarry) or not hunted.has(c.quarry)):
			c.quarry = null
			c.command_stop()
	var needed := 0
	for w in hunted:
		if needed >= GameData.STATE_MAX_HUNTERS:
			break
		needed += GameData.STATE_HUNTERS
		var hunters := force.filter(func(c): return c.quarry == w)
		var free := force.filter(func(c): return c.quarry == null)
		free.sort_custom(func(a, b): return a.position.distance_to(w.position) < b.position.distance_to(w.position))
		while hunters.size() < GameData.STATE_HUNTERS and not free.is_empty():
			var c = free.pop_front()
			c.quarry = w
			hunters.append(c)
			_send_search(c, w)
	var patrol: Array = []
	for c in force:
		if c.quarry != null:
			if c.is_idle():
				_send_search(c, c.quarry)
		else:
			patrol.append(c)
	# Troopers walk in pairs, one crossing at a time, anywhere in the city.
	for k in range(0, patrol.size(), GameData.STATE_PATROL_SIZE):
		var group: Array = patrol.slice(k, k + GameData.STATE_PATROL_SIZE)
		if group[0].is_idle():
			var spot := _city_step(group[0].position)
			for n in group.size():
				group[n].command_attack_move(spot + Vector2((n % 2) * 24.0 - 12.0, 0.0) * (0.0 if group.size() == 1 else 1.0))
	var desired := GameData.STATE_PATROLS * GameData.STATE_PATROL_SIZE + mini(needed, GameData.STATE_MAX_HUNTERS)
	if force.size() < desired and _state_spawn <= 0.0:
		_state_spawn = GameData.COP_SPAWN_TIME
		_spawn_cop(state_index())


var _state_spawn := 0.0


## The next street corner from `p`, one crossing along the street, anywhere.
func _city_step(p: Vector2) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var hi := Vector2i(GameData.COLS, GameData.ROWS)
	var at := Vector2i(((p - Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0)) / step).round())
	at = at.clamp(Vector2i.ZERO, hi)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	dirs.shuffle()
	for d in dirs:
		var n: Vector2i = at + d
		if n.x >= 0 and n.y >= 0 and n.x <= hi.x and n.y <= hi.y:
			return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(n) * step
	return p


func _spawn_cop(from: int) -> void:
	var jitter := Vector2(0, _rng.randf_range(-30, 30)) if is_state(from) else Vector2(_rng.randf_range(-30, 30), 0)
	var c = main.spawn_unit(GameData.POLICE, "cop", door_of(from) + jitter)
	c.home = from


## The next street corner a patrol in precinct i walks to from `p`: one
## crossing along the street, staying inside the precinct.
func _patrol_step(i: int, p: Vector2) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	var lo := Vector2i((i % GameData.PRECINCT_COLS) * span.x, (i / GameData.PRECINCT_COLS) * span.y)
	var hi := lo + span
	var at := Vector2i(((p - Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0)) / step).round())
	at = at.clamp(lo, hi)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	dirs.shuffle()
	for d in dirs:
		var n: Vector2i = at + d
		if n.x >= lo.x and n.y >= lo.y and n.x <= hi.x and n.y <= hi.y:
			return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(n) * step
	return _patrol_spot(i)


## A wanted gangster is searched for around where it was last seen; a hunted
## one is tracked wherever it goes.
func _send_search(c, w) -> void:
	var center: Vector2 = w.position if w.is_hunted() else w.last_seen
	var spot := center + Vector2.RIGHT.rotated(_rng.randf() * TAU) * _rng.randf() * GameData.SEARCH_SPREAD
	c.command_attack_move(spot)


func _patrol_spot(i: int) -> Vector2:
	var step := GameData.BLOCK + Vector2(GameData.STREET, GameData.STREET)
	var span := Vector2i(GameData.COLS / GameData.PRECINCT_COLS, GameData.ROWS / GameData.PRECINCT_ROWS)
	var c := (i % GameData.PRECINCT_COLS) * span.x + _rng.randi_range(0, span.x)
	var r := (i / GameData.PRECINCT_COLS) * span.y + _rng.randi_range(0, span.y)
	return Vector2(GameData.STREET / 2.0, GameData.STREET / 2.0) + Vector2(c, r) * step


func _quietest_precinct(force: Array) -> int:
	var counts := []
	counts.resize(precincts.size())
	counts.fill(0)
	for c in force:
		counts[c.home] += 1
	return counts.find(counts.min())


func _nearest_station(p: Vector2) -> int:
	var best := 0
	for i in precincts.size():
		if precincts[i]["station"].distance_to(p) < precincts[best]["station"].distance_to(p):
			best = i
	return best


const ZONE_LINE := Color(0.5, 0.72, 1.0, 0.9)


## Precinct zones: a dashed blue border down the middle of the border streets,
## a name plate in each corner, and a wash of the paying family's colour.
func _draw_zones(font: Font) -> void:
	# Lines and name plates grow as the camera zooms out, so they stay readable.
	var k_zoom: float = clampf(0.8 / main.camera.zoom.x, 1.0, 3.0) if main.camera != null else 1.0
	for i in precincts.size():
		var rect := precinct_rect(i)
		var payer := shown_payroll(i)
		var line := ZONE_LINE
		if payer >= 0:
			line = GameData.FAMILY_COLORS[payer].lightened(0.2)
			draw_rect(rect, Color(GameData.FAMILY_COLORS[payer], 0.07))
		if i == hovered or i == main.selected_precinct:
			draw_rect(rect, Color(0.55, 0.7, 1.0, 0.06 if i == hovered else 0.1))
		var inner := rect.grow(-5.0 * k_zoom)
		var corners := [inner.position, Vector2(inner.end.x, inner.position.y), inner.end, Vector2(inner.position.x, inner.end.y)]
		for k in 4:
			var a: Vector2 = corners[k]
			var b: Vector2 = corners[(k + 1) % 4]
			var edge_a: Vector2 = [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)][k]
			# Only the sides that face another precinct; the city edge has its own wall.
			if (a.x == b.x and (a.x < 20.0 or a.x > GameData.WORLD_SIZE.x - 20.0)) or (a.y == b.y and (a.y < 20.0 or a.y > GameData.WORLD_SIZE.y - 20.0)):
				continue
			# A soft band down the border street, then this side's dashes.
			var edge_b: Vector2 = [Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y), rect.position][k]
			draw_line(edge_a, edge_b, Color(line, 0.16), 12.0 * k_zoom)
			draw_dashed_line(a, b, line, (5.0 if i == main.selected_precinct else 4.0) * k_zoom, 30.0 * k_zoom)
		# Name plates just inside the top-left and bottom-right corners.
		var title := "%s · %s" % [precincts[i]["name"].to_upper(), precincts[i]["chief"]]
		var sub := status_text(i)
		var big := int(20 * k_zoom)
		var small := int(15 * k_zoom)
		var w := maxf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x, font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x) + 26.0 * k_zoom
		var h := 50.0 * k_zoom
		var margin := Vector2(48, 46) * k_zoom
		for spot in [rect.position + margin, rect.end - margin - Vector2(w, h)]:
			var plate := Rect2(spot, Vector2(w, h))
			draw_rect(plate, Color(0.05, 0.07, 0.14, 0.85))
			draw_rect(plate, line, false, 2.0 * k_zoom)
			draw_rect(Rect2(plate.position, Vector2(7 * k_zoom, plate.size.y)), line)
			draw_string(font, plate.position + Vector2(16, 22) * k_zoom, title, HORIZONTAL_ALIGNMENT_LEFT, -1, big, Color(0.92, 0.95, 1.0))
			draw_string(font, plate.position + Vector2(16, 41) * k_zoom, sub, HORIZONTAL_ALIGNMENT_LEFT, -1, small, line.lightened(0.35))


func _draw() -> void:
	var font := ThemeDB.fallback_font
	_draw_zones(font)
	for i in precincts.size():
		var p: Dictionary = precincts[i]
		var body := Rect2(p["station"] - STATION_SIZE / 2.0, STATION_SIZE)
		if main.selected_precinct == i:
			draw_rect(body.grow(8.0), Color(0.45, 1.0, 0.45), false, 2.0)
		draw_rect(body.grow(4.0), Color(0, 0, 0, 0.45))
		draw_rect(body, Color(0.82, 0.82, 0.86))
		draw_rect(body.grow(-5.0), GameData.COP_COLOR)
		# Blue lamp over the door.
		draw_circle(body.position + Vector2(body.size.x / 2.0, 0), 7.0, Color(0.35, 0.6, 1.0))
		draw_string(font, body.position + Vector2(0, 30), "POLICE", HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 16, Color(0.95, 0.95, 1.0))
		var chief_in: bool = chiefs.size() > i and chiefs[i].hp > 0.0 and chiefs[i].inside == "station"
		draw_string(font, body.position + Vector2(0, 50), _ordinal(i + 1) + ("  · chief in" if chief_in else ""), HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 12, Color(1.8, 1.6, 0.9) if chief_in else Color(0.8, 0.85, 1.0))
		if shown_payroll(i) >= 0:
			# A stripe in the colours of the family that pays the chief.
			draw_rect(Rect2(body.position + Vector2(0, body.size.y - 8), Vector2(body.size.x, 8)), GameData.FAMILY_COLORS[p["payroll"]])
	if state_on:
		_draw_state_office(font)
	# The city prison: grey walls, barred windows and a yard.
	var prison := Rect2(prison_pos() - PRISON_SIZE / 2.0, PRISON_SIZE)
	if main.prison_selected:
		draw_rect(prison.grow(8.0), Color(0.45, 1.0, 0.45), false, 2.0)
	draw_rect(prison.grow(5.0), Color(0, 0, 0, 0.45))
	draw_rect(prison, Color(0.5, 0.5, 0.52))
	draw_rect(prison.grow(-8.0), Color(0.32, 0.32, 0.34))
	for k in 4:
		var w := Rect2(prison.position + Vector2((prison.size.x - 67.0) / 2.0 + k * 19, 18), Vector2(10, 16))
		draw_rect(w, Color(0.12, 0.12, 0.14))
		for b in 3:
			draw_line(w.position + Vector2(2 + b * 3, 0), w.position + Vector2(2 + b * 3, 16), Color(0.6, 0.6, 0.62), 1.0)
	draw_string(font, prison.position + Vector2(0, 62), "PRISON", HORIZONTAL_ALIGNMENT_CENTER, prison.size.x, 18, Color(0.92, 0.92, 0.95))
	var inside: int = main.jail.size() if main.is_authority else main.jail_counts.reduce(func(a, b): return a + b, 0)
	draw_string(font, prison.position + Vector2(0, 84), "%d inside" % inside, HORIZONTAL_ALIGNMENT_CENTER, prison.size.x, 13, Color(0.85, 0.85, 0.9))
	draw_rect(Rect2(prison.position + Vector2(prison.size.x / 2.0 - 14, prison.size.y - 6), Vector2(28, 6)), Color(0.15, 0.15, 0.17))


## The State Police office: khaki walls, a star over the door, which faces west.
func _draw_state_office(font: Font) -> void:
	var i := state_index()
	var body := Rect2(state["station"] - STATION_SIZE / 2.0, STATION_SIZE)
	if main.selected_precinct == i:
		draw_rect(body.grow(8.0), Color(0.45, 1.0, 0.45), false, 2.0)
	draw_rect(body.grow(4.0), Color(0, 0, 0, 0.45))
	draw_rect(body, Color(0.82, 0.78, 0.66))
	draw_rect(body.grow(-5.0), GameData.STATE_COP_COLOR)
	# A gold star by the door on the west wall.
	var star := Vector2(body.position.x + 14.0, body.get_center().y)
	var pts := PackedVector2Array()
	for k in 10:
		pts.append(star + Vector2.UP.rotated(k * TAU / 10.0) * (8.0 if k % 2 == 0 else 3.5))
	draw_colored_polygon(pts, Color(0.95, 0.8, 0.3))
	draw_string(font, body.position + Vector2(0, 30), "STATE", HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 15, Color(0.98, 0.95, 0.85))
	draw_string(font, body.position + Vector2(0, 48), "POLICE", HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 15, Color(0.98, 0.95, 0.85))
	var chief_in: bool = chiefs.size() > i and chiefs[i].hp > 0.0 and chiefs[i].inside == "station"
	if chief_in:
		draw_string(font, body.position + Vector2(0, 66), "chief in", HORIZONTAL_ALIGNMENT_CENTER, body.size.x, 12, Color(1.8, 1.6, 0.9))
	if shown_payroll(i) >= 0:
		draw_rect(Rect2(body.position + Vector2(0, body.size.y - 8), Vector2(body.size.x, 8)), GameData.FAMILY_COLORS[state["payroll"]])
