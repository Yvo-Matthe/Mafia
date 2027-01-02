class_name RivalAI
extends Node
## Computer-controlled family. Thinks once a second: recruits, defends its
## headquarters, sends small crews into the most profitable nearby businesses
## (finishing off blocks it nearly holds), opens illegal operations in the
## blocks it holds whole, buys out the rackets it runs when it has spare cash,
## and goes all-in on the nearest enemy HQ once its army is large. Runs only
## where the match is simulated (single player, or the host).
##
## It plays by the same sight rules as a person: it only fights rival
## gangsters its crew has spotted, keeps a lookout or two roaming the city
## to find hidden headquarters, and has to send a gangster to a police
## chief to pay him.
##
## Allies are on its side: it calls them when its HQ is attacked, answers
## their calls with part of its crew, helps defend their HQs, and sends
## money to an ally who has run dry.
##
## How hard it plays comes from the lobby's Computer setting
## (GameData.AI_LEVELS): Easy keeps to free businesses and only fights back,
## Medium raids rivals it runs into, Hard hires more and hunts.

const DEFEND_RADIUS := 500.0
const RECALL_RADIUS := 1600.0
const CASH_RESERVE := 500  # kept back for recruiting before buying businesses

var main: Node
var family := 1

var _timer := 0.0
var _gift_timer := 0.0
var _call_timer := 0.0
const CALL_EVERY := 30.0  # seconds between our own calls for help
var _rng := RandomNumberGenerator.new()
var level: Dictionary = GameData.AI_LEVELS[GameData.DEFAULT_AI_LEVEL]


func setup(m: Node, f: int) -> void:
	main = m
	family = f
	name = "AI_%d" % f
	level = GameData.AI_LEVELS[clampi(Net.ai_level, 0, GameData.AI_LEVELS.size() - 1)]
	_rng.randomize()
	main.ally_ping.connect(_on_ally_ping)


func _physics_process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	var think: float = level["think"]
	_timer = think
	_gift_timer -= think
	_call_timer -= think
	var hq = main.hqs[family]
	if hq == null or main.eliminated[family]:
		return  # a burned HQ can't hire, but the family fights on
	_held = _state_police_budget()  # kept back from hiring
	_recruit(hq)
	_promote()
	_set_modes()
	_guard_boss(hq)
	_repair(hq)
	_defend(hq)
	_defend_allies()
	_help_allies_with_money()
	_expand(hq)
	_pay_off_police()
	_open_operation()
	_staff_rackets(hq)
	_use_bank()
	_dodge_security()
	_politics()
	_buy_out()
	_hire_guards()
	_pay_state_police()  # last, so the runner's walk isn't overridden


## Attack modes for our own crew: runners and the wounded keep out of fights,
## crews on a job go in hard (Medium and Hard), the rest stay Cautious.
func _set_modes() -> void:
	var easy: bool = Net.ai_level <= 0
	for u in main.get_units(family):
		if not u.takes_mode():
			continue
		var m: int = level["crew_mode"]
		if u.type_id == "racketeer" or u.type_id == "lookout" or u.hp < u.max_hp * GameData.AI_WOUNDED:
			m = GameData.MODE_EVASIVE
		elif u.type_id == "boss":
			m = GameData.MODE_CAUTIOUS
		elif not easy and (u.attack_move or (u.attack_target != null and not u._auto_target) or (u.enter_target != null and not u.guard_order)):
			m = GameData.MODE_AGGRESSIVE  # on a job: take on whoever gets in the way
		u.set_mode(m)


## Everyone who fights or runs errands: racketeers stay out of it.
func _crew() -> Array:
	return main.get_units(family).filter(func(u): return u.type_id != "racketeer")


## Every racket of ours needs a racketeer inside: send a free one, or hire one.
func _staff_rackets(hq) -> void:
	var mine: Array = main.get_units(family).filter(func(u): return u.type_id == "racketeer")
	for l in main.backlots:
		if l.owner_family != family or not l.needs_worker():
			continue
		if mine.any(func(u): return u.work_target == l):
			continue  # one is on his way
		var free: Array = mine.filter(func(u): return u.works_at == null and u.work_target == null)
		if not free.is_empty():
			_nearest(l.center(), free).command_work(l)
			return
		var queued: int = hq.queue.filter(func(q): return q[0] == "racketeer").size()
		if queued == 0 and hq.enqueue_error(GameData.RACKETEER_SLOT) == "":
			hq.enqueue(GameData.RACKETEER_SLOT)
		return
	# Nothing to run (say the block was just broken): racketeers left standing
	# on the street go home to the HQ, where rivals can't get at them.
	for u in mine:
		if u.works_at == null and u.work_target == null and not u.in_hq and not u.hq_bound and u.visible:
			u.command_enter_hq()


## Medium and Hard families put hired guards in their best-earning buildings.
func _hire_guards() -> void:
	var spots: int = level["guard_spots"]
	var per: int = level["guards"]
	if spots <= 0 or main.cash(family) < GameData.guard_price() + CASH_RESERVE * 2:
		return
	if not _can_afford_wages(GameData.wage_of("guard", GameData.GUARD_SKILLS)):
		return
	var hired: int = main.get_units(family).filter(func(u): return u.type_id == "guard").size()
	if hired >= spots * per:
		return
	var mine: Array = main.businesses.filter(func(b): return b.owner_family == family and not b.contested)
	mine.sort_custom(func(a, b): return a.takings > b.takings)
	for b in mine.slice(0, spots):
		if b.guards < per:
			main._do_hire_guard(family, b.index)
			return


## Hire the best value on the board we can afford; early on, the cheapest.
func _recruit(hq) -> void:
	if hq.queue.size() >= int(level["queue"]):
		return
	var crew: Array = _crew().filter(func(u): return u.type_id != "guard")
	if crew.size() + hq.queue.filter(func(q): return q[0] != "racketeer").size() >= int(level["army"]):
		return
	var early: bool = crew.size() < 5
	var lookouts: int = crew.filter(func(u): return u.type_id == "lookout").size() \
		+ hq.queue.filter(func(q): return q[0] == "lookout").size()
	var want_lookout: bool = crew.size() >= 3 and lookouts < (2 if _unknown_hqs() > 0 else 1)
	var best := -1
	var best_score := -INF
	for i in hq.board.size():
		if hq.enqueue_error(i) != "":
			continue
		var c: Array = hq.board[i]
		if not early and not _can_afford_wages(GameData.wage_of(c[0], c[2])):
			continue
		# Never hire with the money the next payday needs.
		if main.cash(family) - c[3] < main.wages_of(family) + GameData.wage_of(c[0], c[2]) + _held:
			continue
		var score: float = -c[3] if early else float(GameData.skill_total(c[2]) + GameData.UNIT_ORDER.find(c[0]) * 2) * 100.0 / c[3]
		if want_lookout and c[0] == "lookout":
			score = INF  # someone has to find the rival headquarters
		if score > best_score:
			best_score = score
			best = i
	if best >= 0:
		hq.enqueue(best)


## Cash kept back: a cushion for recruiting plus the next payday's wages.
func _reserve() -> int:
	return CASH_RESERVE + main.wages_of(family)


## Keep the daily wage bill well under what a day brings in.
func _can_afford_wages(extra: int) -> bool:
	var per_day: float = main.income_of(family) * main.day_seconds / main.seconds_per_hour()
	var share: float = level["wages"]
	return main.wages_of(family) + extra <= per_day * share + main.cash(family) * share


## A veteran becomes a specialist in what he's best at.
func _promote() -> void:
	if main.cash(family) < GameData.PROMOTE_COST + _reserve():
		return
	for u in _crew():
		if not u.is_veteran():
			continue
		var best_k := 0
		for k in GameData.SKILLS.size():
			if u.skills[k] > u.skills[best_k]:
				best_k = k
		var spec: String = GameData.SPECIALTY_ORDER[best_k]
		if main.promote_error(family, u, spec) == "":
			main._do_promote(family, u.net_id, spec)
		return


## The boss stays home where the HQ guns cover him.
func _guard_boss(hq) -> void:
	var boss = main.boss_of(family)
	if boss != null and boss.is_idle() and boss.position.distance_to(hq.position) > 220.0:
		boss.command_move(hq.rally_point)


func _enemy_units() -> Array:
	return main.get_units().filter(func(u): return main.is_enemy(family, u.family) and main.can_see(family, u))


## Rival headquarters still standing that we haven't found yet.
func _unknown_hqs() -> int:
	return main.hqs.filter(func(h): return h != null and h.hp > 0.0 and main.is_enemy(family, h.family) and not main.knows_hq(family, h.family)).size()


## Somewhere we haven't looked: a random district centre.
func _scout_spot() -> Vector2:
	var d = main.districts[_rng.randi() % main.districts.size()]
	return d.center() + Vector2(_rng.randf_range(-150, 150), _rng.randf_range(-150, 150))


func _defend(hq) -> void:
	var threats := _enemy_units().filter(
		func(u): return u.position.distance_to(hq.position) < DEFEND_RADIUS)
	if threats.is_empty():
		return
	for u in _crew():
		if u.type_id == "boss" and u.position.distance_to(hq.position) > DEFEND_RADIUS:
			continue
		if u.position.distance_to(hq.position) < RECALL_RADIUS and not u.has_attack_target():
			u.command_attack(_nearest(u.position, threats))
	if _call_timer <= 0.0 and not main.allies_of(family).is_empty():
		_call_timer = CALL_EVERY
		main.do_ping(family, hq.position)


## Help hold off attacks on our allies' headquarters, human or computer.
func _defend_allies() -> void:
	var enemies := _enemy_units()
	for g in main.allies_of(family):
		var ally_hq = main.hqs[g]
		if ally_hq == null or ally_hq.hp <= 0.0:
			continue
		var threats := enemies.filter(func(u): return u.position.distance_to(ally_hq.position) < DEFEND_RADIUS)
		if threats.is_empty():
			continue
		var helpers: Array = _crew().filter(func(u): return _can_help(u, ally_hq.position))
		for u in helpers.slice(0, int(ceil(helpers.size() * GameData.AI_PING_ANSWER))):
			u.command_attack(_nearest(u.position, threats))


func _can_help(u, at: Vector2) -> bool:
	return u.type_id != "boss" and u.inside == null and not u.has_attack_target() \
		and u.position.distance_to(at) < GameData.ALLY_HELP_RADIUS


## An ally called for help: send part of our crew, the closest first.
func _on_ally_ping(f: int, p: Vector2) -> void:
	if f == family or main.eliminated[family] or main.teams[f] != main.teams[family]:
		return
	var crew: Array = _crew().filter(func(u): return u.type_id != "boss" and not u.has_attack_target())
	if crew.is_empty():
		return
	crew.sort_custom(func(a, b): return a.position.distance_to(p) < b.position.distance_to(p))
	var going: Array = crew.slice(0, maxi(1, int(ceil(crew.size() * GameData.AI_PING_ANSWER))))
	main.issue_attack_move(going, p)
	if main.autoplay:
		print("AUTOPLAY: %s answers the %s call with %d crew" % [GameData.FAMILY_SHORT[family], GameData.FAMILY_SHORT[f], going.size()])


## Bail out an ally who has run out of money, if we are flush.
func _help_allies_with_money() -> void:
	if _gift_timer > 0.0 or main.cash(family) < GameData.AI_GIFT_RICH:
		return
	for g in main.allies_of(family):
		if main.cash(g) <= GameData.AI_GIFT_POOR:
			_gift_timer = GameData.AI_GIFT_EVERY
			main.do_gift(family, g)
			return


func _expand(hq) -> void:
	var units: Array = _crew().filter(func(u): return u.type_id != "boss")
	# Lookouts roam the city looking for hidden headquarters.
	for u in units:
		if u.type_id == "lookout" and u.is_idle():
			u.command_move(_scout_spot())
	units = units.filter(func(u): return u.type_id != "lookout")
	var idle: Array = units.filter(func(u): return u.is_idle() and not _is_holding(u))
	# Rival families still in the game, burned HQ or not: their boss is the prize.
	var enemy_hq = _nearest(hq.position, main.hqs.filter(
		func(h): return h != null and not main.eliminated[h.family] and main.is_enemy(family, h.family) and main.knows_hq(family, h.family)))

	var all_in: int = level["all_in"]
	var going_all_in: bool = all_in > 0 and units.size() >= all_in and main.match_time > float(level["all_in_after"])
	if going_all_in and enemy_hq == null:
		for u in idle:
			u.command_attack_move(_scout_spot())  # comb the city for them
		return
	if enemy_hq != null and (going_all_in or (all_in > 0 and enemy_hq.hp <= 0.0 and units.size() >= all_in / 2)):
		# Go for the head of the family: his boss, guarded at home.
		var target: Vector2 = enemy_hq.position
		var enemy_boss = main.boss_of(enemy_hq.family)
		if enemy_boss != null and main.can_see(family, enemy_boss):
			target = enemy_boss.position
		for u in idle:
			u.command_attack_move(target + Vector2(_rng.randf_range(-40, 40), _rng.randf_range(-40, 40)))
		return

	idle = _hunt(idle)
	var crew_size: int = level["crew"]
	var min_crew := 1 if main.match_time < 120.0 else crew_size
	if idle.size() < min_crew:
		return

	var origin := Vector2.ZERO
	for u in idle:
		origin += u.position
	origin /= idle.size()

	# Leave businesses our allies hold alone.
	var targets: Array = main.businesses.filter(func(b): return _wants(b))
	if targets.is_empty():
		if all_in > 0:  # an easy family just waits for something to free up
			main.issue_attack_move(idle, enemy_hq.position if enemy_hq != null else _scout_spot())
		return
	# Score each business once: scoring inside the sort's compare ran it tens
	# of thousands of times on the big map and froze the game for a moment.
	var scored := []
	for b in targets:
		scored.append([_score(b, origin), b])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	targets = scored.map(func(e): return e[1])

	var crews := []
	for i in range(0, idle.size(), crew_size):
		crews.append(idle.slice(i, i + crew_size))
	if crews.size() > 1 and crews[-1].size() < min_crew:
		crews[0].append_array(crews.pop_back())  # leftovers reinforce
	for k in crews.size():
		var b = targets[k % targets.size()]
		main.issue_enter(crews[k], b)


## Send idle crew after rival gangsters we can see close to them. Returns
## the crew still free for business.
func _hunt(idle: Array) -> Array:
	var reach: float = level["hunt"]
	if reach <= 0.0 or idle.size() < 2:
		return idle
	var enemies: Array = _enemy_units().filter(func(e): return e.inside == null)
	if enemies.is_empty():
		return idle
	var free := []
	for u in idle:
		var e = _nearest(u.position, enemies)
		if e != null and u.position.distance_to(e.position) <= reach:
			u.command_attack(e)
		else:
			free.append(u)
	if main.autoplay and free.size() < idle.size():
		print("AUTOPLAY: %s sends %d crew after rival gangsters" % [GameData.FAMILY_SHORT[family], idle.size() - free.size()])
	return free


## Businesses worth leaning on: free ones, ours that are slipping and, unless
## we play easy, rivals'.
func _wants(b) -> bool:
	if b.is_secured_by(family):
		return false
	if b.owner_family == GameData.NEUTRAL or b.owner_family == family:
		return true
	return bool(level["rivals"]) and main.is_enemy(family, b.owner_family)


func _score(b, origin: Vector2) -> float:
	var s: float = b.takings * 4.0 - origin.distance_to(b.center()) / 8.0
	for f in b.presence.size():
		if main.is_enemy(family, f):
			s -= b.presence[f] * 25.0
		elif f == family:
			s -= b.presence[f] * 12.0  # someone's already on it
	if b.owner_family != GameData.NEUTRAL and main.is_enemy(family, b.owner_family):
		s += 10.0 if b.status == Business.Status.PROTECTED else -10.0
		s += float(level["rival_bonus"])
	var lot = main.backlots[b.block]
	if lot.holder() != family:
		var have: int = lot.held_count(family)
		var short: int = lot.ring.size() - have
		if short <= 3:
			s += 15.0 * (4 - short)  # close to a whole block: worth an operation
	var d = main.districts[b.district]
	if d.controller != family and d.held_by(family) >= d.businesses.size() * GameData.DISTRICT_MAJORITY - 1:
		s += 20.0  # one more and the district is ours
	return s


## Idle crew standing at a business we haven't secured keep leaning on it.
func _is_holding(u) -> bool:
	var b = main.business_at(u.position)
	return b != null and _wants(b)


## When the cops hunt one of ours down, pay the chief where it stands: send
## the nearest gangster who isn't wanted to meet him, wherever he is.
func _pay_off_police() -> void:
	for u in _crew():
		if u.is_hunted() and not main.police.is_covered(u):
			var i: int = main.police.precinct_at(u.position)
			var chief = main.police.chiefs[i]
			if chief.hp <= 0.0 or main.cash(family) - _reserve() < main.police.bribe_cost(i, family):
				return
			if main.police.courier(i, family) != null:
				if main.police.bribe_error(i, family, main.cash(family) - _reserve()) == "":
					main._do_bribe(family, i)
					main.police.set_renew(i, family, true)
				return
			var runners: Array = _crew().filter(func(r): return not r.is_wanted())
			if runners.is_empty():
				runners = _crew()  # nobody clean left: risk it
			var runner = _nearest(chief.position, runners)
			if runner != null:
				runner.command_move(chief.position)
			return


## A whole block of ours with an empty middle lot gets the best operation we
## can afford.
func _open_operation() -> void:
	var cash: float = main.cash(family) - _reserve()
	for l in main.backlots:
		if l.holder() != family or l.kind != "":
			continue
		# A den nobody supplies earns less, so open a Distillery for it first.
		# Pick whichever den pays more here: Gambling's high rollers in rich districts, Numbers' runners where we hold much of the district.
		var dens := ["gambling", "numbers"]
		if l.value_of("numbers", main.runners_if_opened(family, l)) > l.value_of("gambling", 0):
			dens = ["numbers", "gambling"]
		var order: Array = ["distillery"] + dens if main.unsupplied_dens(family) > 0 or main.operations_of(family) == 0 else dens + ["distillery"]
		for k in order:
			if l.build_error(family, k, cash) == "":
				main._do_build(family, l.index, k)
				return
		return  # save up for this one first


## With dirty money piling up and no bank of our own, buy a manager: send
## the nearest gangster to the door of the closest bank no ally runs.
## Get the HQ patched up once it has taken a real beating and we can spare the money.
func _repair(hq) -> void:
	if hq.hp <= 0.0 or hq.repairing:
		return
	if hq.hp < HQ.MAX_HP * 0.6 and main.cash(family) >= 1500:
		main.set_hq_repair(family, true)


func _use_bank(extra := false) -> void:
	if main.dirty[family] < GameData.AI_BANK_DIRTY:
		return
	if main.banks_of(family).size() >= (GameData.AI_MAX_BANKS if extra else 1):
		return
	var hq = main.hqs[family]
	var best = null
	for k in main.banks:
		if k.launderer >= 0 and not main.is_enemy(family, k.launderer):
			continue
		if main.cash(family) - _reserve() < k.deal_cost(family):
			continue
		if best == null or (k.launderer < 0 and best.launderer >= 0) or (
				(k.launderer < 0) == (best.launderer < 0) and k.door().distance_to(hq.position) < best.door().distance_to(hq.position)):
			best = k
	if best == null:
		return
	if main.bank_error(family, best.index, "deal") == "":
		main._do_bank(family, best.index, "deal")
		return
	var runners: Array = _crew().filter(func(r): return not r.is_wanted() and r.type_id != "boss" and not r.is_inside())
	var runner = _nearest(best.door(), runners)
	if runner != null:
		runner.command_move(best.door())


## State Security: with a case open on us, or the dirty pile getting close
## to their line, wash more of it: buy another bank manager (up to
## GameData.AI_MAX_BANKS). Bribes and hiring spend dirty cash first anyway.
func _dodge_security() -> void:
	var ss = main.state_security
	if ss == null:
		return
	if ss.files[family] > 0.0 or main.dirty[family] > GameData.SECURITY_DIRTY * GameData.AI_SECURITY_MARGIN:
		_use_bank(true)


## Money kept back from hiring for the State Police chief, 0 if we don't want him.
var _held := 0


## State Police: once we run a racket (or they hunt one of ours), we want
## their chief. Never outbid an ally, and nothing to do while the governor
## (or the chief already) is ours.
func _state_police_budget() -> int:
	var pol = main.police
	if not pol.state_on:
		return 0
	var payer: int = pol.state["payroll"]
	if pol.state_covers(family) or (payer >= 0 and not main.is_enemy(family, payer)):
		return 0
	var chief = pol.chief_of(pol.state_index())
	if chief == null or chief.hp <= 0.0 or pol.state["grudge"] == family:
		return 0
	if main.operations_of(family) == 0 and not _crew().any(func(u): return u.is_hunted()):
		return 0
	return pol.bribe_cost(pol.state_index(), family)


## Pay the State Police chief once someone of ours reaches him, and keep him paid.
func _pay_state_police() -> void:
	var pol = main.police
	var cost := _state_police_budget()
	if cost <= 0:
		return
	var i: int = pol.state_index()
	var spare: int = main.cash(family) - main.wages_of(family)
	if pol.courier(i, family) == null:
		_send_runner(pol.chief_of(i).position)  # on his way while the money comes in
	elif spare >= cost and pol.bribe_error(i, family, spare) == "":
		main._do_bribe(family, i)
		pol.set_renew(i, family, true)


## City Hall: with money to spare, pay the mayor of our home ward (to keep
## the police off our rackets), back our man in the coming election, buy a
## trade licence when we own enough businesses, and (Medium and Hard) tip
## off the police about a rival racket now and then. One errand at a time.
func _politics() -> void:
	var ch = main.city_hall
	var hq = main.hqs[family]
	if ch == null or hq == null:
		return
	var spare: int = main.cash(family) - CASH_RESERVE * 4
	var home: int = main.police.precinct_at(hq.position)
	var w: int = ch.ward_of[home]
	var d: Dictionary = ch.wards[w]
	# A tip-off needs nobody on the spot.
	if level["rivals"] and ch.tip_wait[family] <= 0.0 and spare > 3000 and _rng.randf() < 0.05:
		for l in main.backlots:
			if ch.tip_error(family, l) == "":
				main._do_city(family, "tip", l.index)
				break
	if main.operations_of(family) > 0 and not main.police.covers(home, family) and d["payroll"] != family \
			and not d["elected"] and spare > ch.bribe_cost(w, family) * 2:
		if ch.bribe_error(w, family) == "":
			main._do_city(family, "bribe", w)
			ch.set_renew(w, family, true)
		else:
			_send_runner(ch.official(w).position)
		return
	var votes_needed := 0
	for f in main.active_families():
		if f != family and main.is_enemy(family, f):
			votes_needed = maxi(votes_needed, ch.votes(w, f) + 1)
	var want_campaign: bool = ch.hours_to_election() < 24.0 and ch.votes(w, family) < votes_needed and spare > 4000
	var want_licence: bool = not ch.has_permit(family, "trade") and main.businesses_held(family, true) >= 4 \
			and main.legal_cash(family) - CASH_RESERVE > ch.permit_cost("trade") * 2
	if not (want_campaign or want_licence):
		return
	if not ch.crew_at_hall(family):
		_send_runner(ch.hall_door())
		return
	if want_campaign:
		main._do_city(family, "campaign", w)
	if want_licence:
		main._do_city(family, "permit", GameData.PERMIT_ORDER.find("trade"))


func _send_runner(at: Vector2) -> void:
	var runners: Array = _crew().filter(func(r): return not r.is_wanted() and r.type_id != "boss" and not r.is_inside() and not r.in_hq)
	var runner = _nearest(at, runners)
	if runner != null and runner.position.distance_to(at) > 40.0:
		runner.command_move(at)


## Spare cash goes into taking over the best racket we already run.
func _buy_out() -> void:
	var best = null
	for b in main.businesses:
		if b.takeover_error(family, main.legal_cash(family) - _reserve()) == "" and (best == null or b.takings > best.takings):
			best = b
	if best != null:
		main._do_takeover(family, best.index)


func _nearest(p: Vector2, list: Array):
	var best = null
	var best_d := INF
	for n in list:
		var dist := p.distance_to(n.position)
		if dist < best_d:
			best_d = dist
			best = n
	return best
