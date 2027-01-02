class_name HelpPanel
extends PanelContainer
## Help > Skills / Gangster types / Keys. Opened from the menu bar at the top
## of the screen (or F1). Every number is read from GameData, so the help
## stays true when the balance changes.

signal closed

var _tabs: TabContainer
var _keys_text: RichTextLabel

const GOLD := "#f2d880"
const DIM := "#b0b0b0"
const TAB_SKILLS := 0
const TAB_TYPES := 1
const TAB_MONEY := 2
const TAB_KEYS := 4
const TAB_POLITICS := 3


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # readable while the match is paused
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.09, 0.08, 0.97)
	sb.border_color = Color(0.55, 0.45, 0.25)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(16)
	add_theme_stylebox_override("panel", sb)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Help"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	box.add_child(title)

	_tabs = TabContainer.new()
	_tabs.custom_minimum_size = Vector2(860, 560)
	box.add_child(_tabs)
	_page("Skills", skills_text())
	_page("Gangster types", types_text())
	_page("Money", money_text())
	_page("City Hall", politics_text())
	_keys_text = _page("Keys", "")

	var close := Button.new()
	close.text = "Close  [Esc]"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): closed.emit())
	box.add_child(close)


func _page(title: String, text: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.name = title
	r.bbcode_enabled = true
	r.scroll_active = true
	r.selection_enabled = false
	r.add_theme_font_size_override("normal_font_size", 15)
	r.add_theme_font_size_override("bold_font_size", 15)
	r.add_theme_constant_override("table_h_separation", 18)
	r.add_theme_constant_override("table_v_separation", 3)
	r.text = text
	_tabs.add_child(r)
	return r


func show_tab(i: int) -> void:
	_tabs.current_tab = clampi(i, 0, _tabs.get_tab_count() - 1)


func set_keys_text(text: String) -> void:
	_keys_text.text = "[color=%s]Every key can be changed in Game > Settings: controls and sound.[/color]\n\n%s" % [DIM, text.replace(" · ", "\n")]


# --- Texts -----------------------------------------------------------------------

static func _h(text: String) -> String:
	return "[font_size=20][color=%s]%s[/color][/font_size]\n" % [GOLD, text]


static func _pct(x: float) -> String:
	if x < 0.1 and not is_equal_approx(x * 100.0, roundf(x * 100.0)):
		return "%.1f%%" % (x * 100.0)
	return "%d%%" % roundi(x * 100.0)


static func _x(x: float) -> String:
	return "%.2fx" % x


## A table: one header column, then one column per skill level.
static func _table(levels: Array, rows: Array) -> String:
	var s := "[table=%d]" % (levels.size() + 1)
	s += "[cell][color=%s]Level[/color][/cell]" % DIM
	for l in levels:
		s += "[cell][b]%s[/b][/cell]" % ("%d (specialist)" % l if l > GameData.SKILL_MAX else str(l))
	for row in rows:
		s += "[cell][color=%s]%s[/color][/cell]" % [DIM, row[0]]
		for l in levels:
			s += "[cell]%s[/cell]" % row[1].call(l)
	return s + "[/table]\n"


static func skills_text() -> String:
	var lv := [1, 2, 3, 4, 5, GameData.SPECIAL_LEVEL]
	var t := ""
	t += "Every gangster has four skills from 1 (green) to %d (the best on the street). Hover a recruit or select a gangster to see his.\n" % GameData.SKILL_MAX
	t += "Skills grow slowly by doing the job, and a veteran can be promoted into a specialist whose one skill goes to %d.\n\n" % GameData.SPECIAL_LEVEL

	t += _h("Eyes: seeing and spotting")
	t += "How far he sees through the fog, and from how far he picks rival gangsters out of the crowd (rivals look like ordinary people until someone spots them). Also how far off he notices enemies and joins a fight on his own.\n"
	t += _table(lv, [
		["Sees as far as", func(l): return str(int(GameData.sight_range(l)))],
		["Spots rivals (x type range)", func(l): return _x(GameData.spot_mult(l))],
		["Recognises Stealth 3 at", func(l): return str(int(GameData.recognise_range(l, 3)))],
	])
	t += "[color=%s]Grows by walking the streets and by spotting rivals himself. Lookouts are often born with good Eyes.[/color]\n\n" % DIM

	t += _h("Shooting: hitting hard")
	t += "How much damage each shot does. For the Hitman it is also how often his long shots land.\n"
	t += _table(lv, [
		["Damage", func(l): return _x(GameData.damage_mult(l))],
		["Hitman: up close", func(l): return _pct(GameData.hit_chance(l, 0.0, 1.0))],
		["Hitman: full range", func(l): return _pct(GameData.hit_chance(l, 1.0, 1.0))],
	])
	t += "[color=%s]Grows with every hit and kill. Enforcers, Gunmen and Hitmen are often good shots.[/color]\n\n" % DIM

	t += _h("Stealth: staying unseen")
	t += "How close rivals and cops must come before they know who he is, and how much police heat a kill adds. At heat 3 the police want him, at 5 they hunt him.\n"
	t += _table(lv, [
		["Rivals must come within", func(l): return _x(GameData.hidden_mult(l))],
		["Heat from a kill", func(l): return _pct(GameData.heat_mult(l))],
		["Wanted: cops see him at", func(l): return str(int(GameData.cop_sight_vs(l)))],
	])
	t += "[color=%s]Grows with kills that don't make him wanted, and when he shakes off the police. Gunmen and Hitmen are often stealthy.[/color]\n\n" % DIM

	t += _h("Talk: rackets and bribes")
	t += "Talk does nothing in a fight. It makes a gangster better at taking over businesses and at bribing police chiefs.\n"
	t += _table(lv, [
		["Pressure on a business", func(l): return _x(GameData.extort_mult(l))],
		["Chief's bribe price", func(l): return _pct(GameData.bribe_mult(l))],
		["Bribe lasts (game hours)", func(l): return str(int(minf(GameData.BRIBE_HOURS + GameData.BRIBE_HOURS_PER_TALK * l, GameData.BRIBE_HOURS_MAX)))],
	])
	t += "Businesses: the whole crew inside leans on it, each by his own Talk, so good talkers take it faster.\n"
	t += "Bribes: only your best talker inside that precinct counts, so bring one good talker along.\n"
	t += "[color=%s]Grows while leaning on a business. Thugs are often good talkers.[/color]\n\n" % DIM

	t += _h("Hiring, wages and growing")
	t += "- Better skills cost more: each skill adds %s to the price for level 1 to 5. One 5 costs far more than two 3s.\n" % ", ".join(GameData.SKILL_PRICE.slice(1).map(func(p): return "$%d" % p))
	t += "- Wages: once a game day every gangster (not the boss) is paid %s of what he would cost to hire now, so trained gangsters cost more to keep.\n" % _pct(GameData.WAGE_SHARE)
	t += "- Reputation (a point per business, %d per district) brings better recruits: best skill on offer is 3, then 4 at %d, then 5 at %d.\n" % [GameData.REP_PER_DISTRICT, GameData.REP_TIERS[1], GameData.REP_TIERS[2]]
	t += "- Each type has talents: it rolls those skills twice and keeps the better one. Every recruit is different, so check the numbers before you hire.\n\n"

	t += _h("Specialists")
	t += "A gangster whose four skills add up to %d or more can be promoted once for $%d (at most %d per family). One skill jumps to %d, he gets %s more health and draws %s the wage.\n" % [
		GameData.VETERAN_TOTAL, GameData.PROMOTE_COST, GameData.MAX_SPECIALISTS, GameData.SPECIAL_LEVEL,
		_pct(GameData.SPECIALIST_HP - 1.0), _x(GameData.SPECIALIST_WAGE)]
	for k in GameData.SPECIALTY_ORDER:
		var s: Dictionary = GameData.SPECIALTIES[k]
		t += "- [b]%s[/b] (%s): %s\n" % [s["name"], GameData.SKILL_NAMES[s["skill"]], s["blurb"]]
	return t


static func _m(v: float) -> String:
	return "$" + GameData.money_text(int(v))


static func money_text() -> String:
	var t := "Your family has three kinds of money, shown in the top bar: [b]clean[/b] cash, [b]dirty[/b] cash and money in the [b]bank[/b].\n\n"

	t += _h("Where it comes from")
	t += "- [b]Clean:[/b] the takings of businesses you own outright (bought out), and dirty money you have laundered.\n"
	t += "- [b]Dirty:[/b] protection money from businesses you only lean on, your illegal rackets (distillery, numbers, gambling) and the Hitman's contracts.\n"
	t += "  A [b]Numbers Den[/b] earns %d%% more for every business you hold elsewhere in its district (its runners sell tickets there), so in a district you run it can beat a Gambling Den.\n" % roundi(GameData.RUNNER_BONUS * 100.0)
	t += "  A [b]Gambling Den[/b] lives off high rollers: it earns extra in rich districts (+%d%% in the richest) and less in poor ones. Each evening it may have a lucky night (%d%% chance, pays %d times as much for a day) or an unlucky one (%d%% chance, a big winner makes it lose money for a day).\n" % [roundi((GameData.racket_mult("gambling", 1.5, 0) - 1.0) * 100.0), roundi(GameData.LUCKY_CHANCE * 100.0), roundi(GameData.LUCKY_MULT), roundi(GameData.UNLUCKY_CHANCE * 100.0)]
	t += "  Both dens still need liquor from a Distillery and can be raided, so bribe the chief either way.\n"
	t += "- [b]Bank:[/b] clean money you deposit, interest, and dirty money a bought bank manager washes for you.\n\n"

	t += _h("What each can pay for")
	var yes := "[color=#8fd48f]Yes[/color]"
	var no := "[color=#e08080]No[/color]"
	t += "[table=4]"
	for h in ["", "Dirty", "Clean", "Bank"]:
		t += "[cell][color=%s]%s[/color][/cell]" % [DIM, h]
	var rows := [
		["Hiring, wages and promotions", yes, yes, no],
		["Bribing chiefs, bail, bank managers", yes, yes, no],
		["Starting rackets, repairing the HQ", yes, yes, no],
		["Giving money to allies", yes, yes, no],
		["Buying out a business", no, yes, yes],
		["Counts for the Fortune and Godfather wins", no, yes, yes],
	]
	for r in rows:
		for c in r:
			t += "[cell]%s[/cell]" % c
	t += "[/table]\n"
	t += "Street costs always take dirty money first, so your clean money is kept for buying businesses. Buying a business takes clean cash first, then the rest straight from your bank account.\n\n"

	t += _h("The bank")
	t += "- Send one of your crew to a bank's door (the Banks button finds one), then deposit or withdraw %s at a time.\n" % _m(GameData.BANK_MOVE)
	t += "- Only clean money goes in. Every game day the bank pays [b]%s interest[/b]: %s in the bank earns %s a day.\n" % [_pct(GameData.BANK_INTEREST * GameData.econ), _m(10000), _m(10000 * GameData.BANK_INTEREST * GameData.econ)]
	t += "- Money in the bank can't be spent on the street: withdraw it first for wages, hiring or bribes.\n"
	t += "- Clean cash is never seized, so the interest is the main reason to deposit.\n\n"

	t += _h("Laundering: turning dirty into clean")
	t += "- Your HQ washes %s an hour, and every business you own outright %s more. They keep %s.\n" % [_m(GameData.hourly(GameData.HQ_LAUNDER)), _m(GameData.hourly(GameData.FRONT_LAUNDER)), _pct(GameData.FRONT_LAUNDER_CUT)]
	t += "- Buy a bank's manager for %s and he washes %s an hour straight into your account there, keeping %s. A rival who wants him must pay %s.\n\n" % [_m(GameData.BANK_DEAL_COST), _m(GameData.hourly(GameData.BANK_LAUNDER)), _pct(GameData.BANK_LAUNDER_CUT), _m(GameData.BANK_DEAL_COST * GameData.BANK_STEAL_FACTOR)]

	t += _h("What buildings earn")
	t += "- Each building shows its takings an hour ($X/h), or what it pays its family and its full takings ($X / Y).\n"
	t += "- With the lobby setting [b]Building income: Hidden until scouted[/b], a building shows $?/h until one of your gangsters has been close by. A [b]Lookout[/b] finds out from about a block away. Your own buildings always show.\n"

	t += _h("The Treasury")
	t += "Holding more than %s of dirty cash is risky: every game hour there is a %s chance that Treasury agents seize %s of it. Paying the police chief of your HQ's precinct keeps them away. Launder it or spend it before it piles up.\n" % [_m(GameData.DIRTY_SAFE), _pct(GameData.SEIZE_CHANCE * GameData.econ), _pct(GameData.SEIZE_SHARE)]

	t += _h("State Police and State Security (lobby options)")
	t += "- [b]State Police[/b]: khaki troopers from their own office on the City Hall block. They walk the whole city, across precinct borders, hunt gangsters the police hunt anywhere, and now and then (about %s of game hours) raid one racket somewhere in the city. The family is drawn at random among those running one, each with the same odds, and never the family raided last time if anyone else runs one. Local chiefs and mayors can't call them off; a bribed governor does. Their own chief can be bribed like a precinct chief, for %s, and then covers us city-wide.\n" % [_pct(GameData.STATE_RAID_CHANCE * GameData.econ), _m(int(round(GameData.STATE_BRIBE_COST * GameData.econ / 10.0)) * 10)]
	t += "- [b]State Security[/b]: agents next door who open a file on any family holding more than %s of dirty cash. Get under the line within %d game hours (launder or spend it) and the case is dropped. Otherwise, %s of the time, dark-suited agents walk out to your HQ, to seize %s of the dirty cash, and to your best racket, to shut it down for good and jail its racketeer. Shoot every agent of a squad to stop it. They can't be bribed, but their director (who walks home at night like a chief) can be shot: then State Security does nothing until a new director arrives %d game hours later.\n" % [_m(GameData.SECURITY_DIRTY), int(GameData.SECURITY_HOURS), _pct(GameData.SECURITY_RAID_CHANCE), _pct(GameData.SECURITY_SEIZE), int(GameData.SECURITY_VACANT_HOURS)]
	return t


static func politics_text() -> String:
	var t := ""
	t += _h("Mayors and wards")
	t += "The city's police precincts are grouped into [b]wards[/b] of about %d (Small map 1 ward, Medium 2, Large 3, Extra large 5). Each ward has a [b]mayor[/b]. He works at City Hall by day (in by 7:00, out after 19:00) and walks home at night, like a police chief.\n" % GameData.WARD_SIZE
	t += "- Meet him with one of your crew and pay [b]%s[/b] (less with a good talker): for %d hours, plus %d per Talk point (most %d), the cops of every precinct in his ward leave your crew alone, add no heat for kills there and won't raid your rackets.\n" % [_m(GameData.MAYOR_BRIBE_COST * GameData.econ), int(GameData.MAYOR_HOURS), int(GameData.BRIBE_HOURS_PER_TALK), int(GameData.MAYOR_HOURS_MAX)]
	t += "- A rival can buy him away for %d times the price. Shooting a cop in his ward ends your deal with him.\n" % GameData.OUTBID_FACTOR
	t += "- [b]Keep paying[/b] (or [b]Keep him on the payroll[/b] for the governor and every police chief, the State Police chief too): when the deal runs out the envelope goes again on its own, if you have the money. An elected mayor is yours until the next election anyway.\n\n"
	t += _h("The governor")
	t += "He works at the [b]State House[/b], across the block from City Hall, and walks home at night too. One deal with him covers [b]every ward in the city[/b]: it costs %s times a mayor for every ward (%s on the Large map) and lasts %d hours plus Talk (most %d). With the State Police on, he keeps their troopers off you too.\n\n" % [_x(GameData.GOVERNOR_FACTOR), _m(GameData.MAYOR_BRIBE_COST * GameData.econ * GameData.GOVERNOR_FACTOR * 3), int(GameData.GOVERNOR_HOURS), int(GameData.GOVERNOR_HOURS_MAX)]
	t += _h("Seeing them")
	t += "Chiefs, mayors and the governor only show on the map while one of your crew can see them on the street. Where they live looks like any other shop until one of your [b]Lookouts[/b] walks close by; then the building gets their sign. Mayors and the governor can be shot like a chief: the shooter becomes wanted, the dead man's deal ends (an elected mayor's too) and a new one takes office a while later.\n\n"
	t += _h("Elections")
	t += "Every %d days at %d:00 each ward elects its mayor. Votes are the campaign money given at City Hall (%s a gift) plus %d for every district of the ward your family runs. Most votes wins: that mayor is [b]your own man[/b] until the next election and nobody can buy him. With no votes an independent wins, open to bribes. Campaign money is spent either way.\n\n" % [GameData.ELECTION_DAYS, GameData.ELECTION_HOUR, _m(GameData.CAMPAIGN_STEP), GameData.DISTRICT_VOTES]
	t += _h("Permits")
	t += "Bought at City Hall with clean money (one of your crew at the door), each for a week:\n"
	for k in GameData.PERMIT_ORDER:
		var info: Dictionary = GameData.PERMITS[k]
		t += "- [b]%s[/b], %s: %s.\n" % [info["name"], _m(info["cost"] * GameData.econ), info["blurb"]]
	t += "\n"
	t += _h("Tip-offs")
	t += "Click a rival's racket and pay an informer %s: a police squad goes to raid it at once, unless its family pays the chief, the mayor or the governor there (then the money is lost). Your informer then lies low for %d hours.\n" % [_m(GameData.TIP_COST), int(GameData.TIP_COOLDOWN_HOURS)]
	return t


static func types_text() -> String:
	var t := "Recruits wait at your headquarters. Each type has its own strengths; on top of that every recruit rolls his own skills.\n\n"
	var order: Array = GameData.UNIT_ORDER.duplicate()
	order.append("hitman")
	order.append("racketeer")
	order.append("boss")
	var uses := {
		"lookout": "Send ahead of your crew to spot rivals before they spot you, find rival headquarters, and watch a chief's cops. Keep him out of fights.",
		"thug": "Fill a crew that takes over businesses. Cheap enough to lose. A Thug with good Talk is your racket man and your bribe man.",
		"enforcer": "Goes in front and soaks up the shots. Guards the HQ, the boss and businesses you just took.",
		"gunman": "Stands behind the Enforcers and does the killing. Fragile, keep him out of close range.",
		"hitman": "One per family, from his own spot on the hire menu. Kills police chiefs and rival bosses from far away (his hits on them do %s damage). Misses more the further he shoots. Very expensive to hire and to keep (%s wage)." % [_x(GameData.CONTRACT_DAMAGE), _x(GameData.HITMAN_WAGE)],
		"racketeer": ("Runs a Distillery, Numbers Den or Gambling Den: a racket earns nothing without one inside. Right-click the racket with him selected, or pick the racket and press %s. " +
			"A new racket loses money at first (%d%% of its takings an hour) and earns its full takings after %d hours. Each Talk point above 1 adds %d%%. " +
			"He doesn't count toward the crew limit: you can keep one per racket plus %d spare. No gun: escort him. A police raid takes him to jail, and the next racketeer has to learn the ropes (the racket loses %d%% of its startup progress).") % [
			Keys.hint("send_racketeer"), roundi(GameData.STARTUP_LOSS * 100.0), int(GameData.STARTUP_HOURS), roundi(GameData.RACKETEER_TALK_BONUS * 100.0), GameData.SPARE_RACKETEERS, roundi(GameData.STARTUP_SETBACK * 100.0)],
		"boss": "Your family's head. Never hired: if he is killed your family is out of the game. Keep him safe in the HQ when things get hot.",
	}
	var talent_names := func(id: String) -> String:
		var ks: Array = GameData.TYPE_TALENTS.get(id, [])
		return ", ".join(ks.map(func(k): return GameData.SKILL_NAMES[k])) if not ks.is_empty() else "-"
	t += "[table=7]"
	for h in ["Type", "Price", "Health", "Damage / shot", "Range", "Speed", "Talents"]:
		t += "[cell][color=%s]%s[/color][/cell]" % [DIM, h]
	for id in order:
		var u: Dictionary = GameData.UNIT_TYPES[id]
		t += "[cell][b]%s[/b][/cell]" % u["name"]
		t += "[cell]%s[/cell]" % ("from $%d" % u["cost"] if u["cost"] > 0 else "-")
		if u.get("unarmed", false):
			t += "[cell]%d[/cell][cell]no gun[/cell][cell]-[/cell][cell]%d[/cell]" % [int(u["hp"]), int(u["speed"])]
		else:
			t += "[cell]%d[/cell][cell]%d every %.1f s[/cell]" % [int(u["hp"]), int(u["damage"]), u["cooldown"]]
			t += "[cell]%d[/cell][cell]%d[/cell]" % [int(u["range"]), int(u["speed"])]
		t += "[cell]%s[/cell]" % ("all %d" % GameData.BOSS_SKILLS[0] if id == "boss" else talent_names.call(id))
	t += "[/table]\n[color=%s]Price is with the weakest skills; better recruits cost more. Damage is before the Shooting skill.[/color]\n\n" % DIM
	for id in order:
		var u: Dictionary = GameData.UNIT_TYPES[id]
		t += _h(u["name"])
		if u.has("blurb"):
			t += "%s\n" % u["blurb"]
		t += "[color=%s]Use it to:[/color] %s\n\n" % [GOLD, uses[id]]
	t += "[color=%s]The Hitman always comes with every skill at least %d and Shooting at least %d.[/color]\n\n" % [DIM, GameData.HITMAN_MIN_SKILL, GameData.HITMAN_MIN_SHOOTING]
	t += _h("Attack modes")
	t += "Each gangster has an attack mode: how readily he starts a fight by himself. Pick crew and use the buttons on their panel or the Crew menu. Orders to attack or attack-move are always obeyed. New gangsters start [b]Cautious[/b].\n\n"
	var best_use := ["Racketeers, Lookouts scouting, the boss on the move, or wounded gangsters heading home.",
		"Normal movement through contested territory and most jobs.",
		"Armed crews hitting rival businesses, territory assaults and ambushes."]
	for m in GameData.ATTACK_MODES.size():
		var md: Dictionary = GameData.ATTACK_MODES[m]
		t += "[b]%s[/b]  [color=%s][%s][/color]\n%s\n[color=%s]Best for:[/color] %s\n\n" % [md["name"], DIM, Keys.hint(md["key"]), md["tip"], GOLD, best_use[m]]
	t += "[color=%s]A Racketeer has no gun: Evasive and Cautious ones run when shot (Evasive ones also walk off when armed rivals come near); an Aggressive one stands his ground. Hired guards don't take modes.[/color]\n" % DIM
	return t
