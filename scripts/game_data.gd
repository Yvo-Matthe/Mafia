class_name GameData
extends RefCounted
## Tuning constants and static data for a match. Change balance here.

# The city is a grid of blocks; every 2 x 2 blocks form one named district.
# A block is 3 x 3 lots: eight buildings around an empty lot in the middle.
const BLOCK := Vector2(392, 392)  # 3 lots of 100 px + gaps + sidewalks: (392 - 2*34)/3 - 8 = 100
const STREET := 110.0  # road width, kept free for traffic; people use the sidewalks
const SIDEWALK := 34.0  # walkway round the edge of every block (room for two people side by side)
# Getting past a crowd that blocks the sidewalk: a walker steps out up to
# this far into the road beside it, then back onto the sidewalk when there
# is room. Looks this far (beyond touching) ahead for people in the way, and
# keeps to the side it picked for at least DODGE_TIME seconds.
const DETOUR_ROAD := 26.0
const DODGE_LOOK := 18.0
const DODGE_TIME := 0.5
# How hard someone walking past pushes people standing still (1 = as hard
# as they push him). Low, so standing crews aren't shoved along the street.
const PASSER_PUSH := 0.25
## Map sizes picked in the lobby. Each is cut from (or, for Extra large,
## grown around) the Large city: `offset` is where the Large map's first
## district sits on this map, so the rich middle of town is the same on
## every size. Sides must be a multiple of 4 blocks (a precinct is 2 x 2
## districts of 2 x 2 blocks).
const MAP_SIZES := [
	{"name": "Small", "cols": 8, "rows": 8, "offset": Vector2i(-2, -1)},
	{"name": "Medium", "cols": 12, "rows": 8, "offset": Vector2i(-1, -1)},
	{"name": "Large", "cols": 16, "rows": 12, "offset": Vector2i(0, 0)},
	{"name": "Extra large", "cols": 20, "rows": 16, "offset": Vector2i(1, 1)},
]
const DEFAULT_MAP_SIZE := 2
const DISTRICT_SPAN := 2  # blocks per district side
## The city for this match, set by set_map_size() before it is built.
static var map_size := DEFAULT_MAP_SIZE
static var COLS := 16  # blocks across
static var ROWS := 12  # blocks down
static var DISTRICT_COLS := 8  # COLS / DISTRICT_SPAN
static var DISTRICT_ROWS := 6  # ROWS / DISTRICT_SPAN
static var WORLD_SIZE := Vector2(COLS * BLOCK.x + (COLS + 1) * STREET, ROWS * BLOCK.y + (ROWS + 1) * STREET)

const MAX_FAMILIES := 6
const NEUTRAL := -1
## Family index used by the police. They belong to no team.
const POLICE := MAX_FAMILIES

const START_MONEY := 1500  # no starting turf: enough for one cheap thug and a little over
## Everything a family earns is paid out on the hour of the city clock (see
## CLOCK_SPEEDS for how long an hour lasts).
const HQ_INCOME := 500  # paid every hour while the HQ stands
## Everything a family earns per hour (HQ, protection, takings, rackets,
## district bonuses) is multiplied by this: slows crew growth (Yvo, 2027-01-01).
const INCOME_MULT := 0.8
## Controlling a district pays its bonus times this (on top of INCOME_MULT):
## 1.5 x 0.8 = 1.2x the bonus before 2027-01-01 (Yvo asked for a bit more).
const DISTRICT_BONUS_MULT := 1.5


## A district's hourly bonus for its controller at the current money pace.
static func district_bonus(bonus: float) -> int:
	return earned(bonus * DISTRICT_BONUS_MULT)
const POP_CAP := 30
const QUEUE_MAX := 5

## Colours a family can wear, picked in the lobby. No two families may share one.
const PALETTE := [
	{"name": "Blue", "color": Color(0.30, 0.56, 0.96)},
	{"name": "Red", "color": Color(0.92, 0.26, 0.24)},
	{"name": "Green", "color": Color(0.30, 0.80, 0.42)},
	{"name": "Gold", "color": Color(0.95, 0.74, 0.20)},
	{"name": "Purple", "color": Color(0.66, 0.40, 0.92)},
	{"name": "Orange", "color": Color(0.98, 0.52, 0.16)},
	{"name": "Teal", "color": Color(0.20, 0.78, 0.80)},
	{"name": "Pink", "color": Color(0.96, 0.44, 0.70)},
	{"name": "White", "color": Color(0.90, 0.90, 0.88)},
	{"name": "Brown", "color": Color(0.62, 0.42, 0.26)},
]
const DEFAULT_SHORT := ["Corrado", "Moretti", "Bellini", "Vitale", "Russo", "Gallo"]
const NAME_MAX := 16

## Each family's look for this match, set from the lobby seats by
## apply_styles(). Before that they hold the defaults.
static var FAMILY_SHORT: Array = DEFAULT_SHORT.duplicate()
static var FAMILY_NAMES: Array = DEFAULT_SHORT.map(func(n): return "The %s Family" % n)
static var FAMILY_COLORS: Array = range(MAX_FAMILIES).map(func(i): return PALETTE[i]["color"])


## Tidy a typed family or boss name: trimmed, single spaces, at most NAME_MAX.
static func clean_name(text: String) -> String:
	var parts := Array(text.strip_edges().split(" ", false))
	return " ".join(parts).left(NAME_MAX).strip_edges()


## An array with one entry per family, all set to v.
static func per_family(v) -> Array:
	var out := []
	out.resize(MAX_FAMILIES)
	out.fill(v)
	return out


## Set names and colours from the seats ({name, color} on each slot).
static func apply_styles(slots: Array) -> void:
	for i in mini(slots.size(), MAX_FAMILIES):
		var s: Dictionary = slots[i]
		var n := clean_name(str(s.get("name", "")))
		if n == "":
			n = DEFAULT_SHORT[i]
		FAMILY_SHORT[i] = n
		FAMILY_NAMES[i] = "The %s Family" % n
		FAMILY_COLORS[i] = PALETTE[clampi(int(s.get("color", i)), 0, PALETTE.size() - 1)]["color"]

## The hiring board has one fixed slot per type, in this order (cheapest
## first), so every kind of gangster is always on offer in the same place.
## The hitman has his own slot after them (see HITMAN_SLOT), and so has the
## racketeer (RACKETEER_SLOT, on the row below). UNIT_KINDS is every type that
## travels over the network, in order; index 7 and up are sent with an extra
## bit (see Main._pack_units), so the list can grow to 15 entries.
const UNIT_ORDER := ["lookout", "thug", "enforcer", "gunman"]
const UNIT_KINDS := ["thug", "enforcer", "gunman", "lookout", "hitman", "boss", "guard", "racketeer"]
const UNIT_TYPES := {
	"thug": {
		"name": "Thug", "letter": "T", "cost": 900, "build_time": 4.5,
		"hp": 80.0, "damage": 8.0, "range": 40.0, "cooldown": 0.8,
		"speed": 115.0, "radius": 10.0, "spot": 150.0,
		"role": "Cheap muscle for rackets",
		"blurb": "Cheap street muscle. Good at leaning on businesses (often a good talker), weak in a gunfight.",
	},
	"enforcer": {
		"name": "Enforcer", "letter": "E", "cost": 1800, "build_time": 7.5,
		"hp": 230.0, "damage": 14.0, "range": 45.0, "cooldown": 1.0,
		"speed": 82.0, "radius": 13.0, "spot": 130.0,
		"role": "Tough, takes a beating",
		"blurb": "A tough bodyguard with lots of health. Holds the line up close and protects the crew.",
	},
	"gunman": {
		"name": "Gunman", "letter": "G", "cost": 2700, "build_time": 9.0,
		"hp": 70.0, "damage": 32.0, "range": 170.0, "cooldown": 1.6,
		"speed": 95.0, "radius": 9.0, "spot": 260.0,
		"role": "Shoots hard from range",
		"blurb": "Fires from a distance and hits hard, but can't take much punishment.",
	},
	# The special: an experienced contract killer who shoots from twice as far
	# as anyone else and hits very hard, but not every shot lands (see
	# hit_chance). Costs a fortune to hire and to keep.
	"hitman": {
		"name": "Hitman", "letter": "H", "cost": 9000, "build_time": 12.0,
		"hp": 110.0, "damage": 110.0, "range": 380.0, "cooldown": 3.5,
		"speed": 100.0, "radius": 10.0, "spot": 340.0, "sniper": true,
		"role": "Sniper for chiefs and bosses",
		"blurb": "A contract killer who shoots from twice as far as anyone else.",
	},
	# A sharp-eyed runner: weak in a fight, but picks rival gangsters out of
	# the crowd from far off and finds hidden headquarters.
	"lookout": {
		"name": "Lookout", "letter": "L", "cost": 600, "build_time": 3.75,
		"hp": 45.0, "damage": 4.0, "range": 35.0, "cooldown": 1.0,
		"speed": 135.0, "radius": 9.0, "spot": 420.0,
		"role": "Fast scout, spots rivals",
		"blurb": "A fast, sharp-eyed runner. Weak in a fight, but picks rivals out of the crowd from far off and finds hidden headquarters.",
	},
	# Hired at a building we own (not at the HQ) and stays inside it for good:
	# shoots rivals coming to the door from the windows and fights anyone who
	# gets in. Never walks the street and takes no orders.
	"guard": {
		"name": "Guard", "letter": "D", "cost": 900, "build_time": 0.0,
		"hp": 120.0, "damage": 12.0, "range": 110.0, "cooldown": 1.0,
		"speed": 0.0, "radius": 10.0, "spot": 150.0,
		"role": "Hired to guard one building",
	},
	# Runs an illegal operation in a middle lot: a Distillery, Numbers Den or
	# Gambling Den only works with one of these inside. Hired at the HQ, he
	# walks there and goes in. Carries no gun and never fights, so he needs
	# protecting on the way; a police raid takes him to jail.
	"racketeer": {
		"name": "Racketeer", "letter": "R", "cost": 1080, "build_time": 4.5,
		"hp": 60.0, "damage": 0.0, "range": 0.0, "cooldown": 1.0,
		"speed": 105.0, "radius": 9.0, "spot": 140.0, "unarmed": true,
		"role": "Runs a racket, can't fight",
		"blurb": "Runs a Distillery, Numbers Den or Gambling Den from the inside. No gun and no fighting at all: guard him on the way there.",
	},
	# One per family, never hired. If the boss is killed the family is out;
	# arrested, he just sits in jail like anyone else.
	"boss": {
		"name": "Boss", "letter": "B", "cost": 0, "build_time": 0.0,
		"hp": 600.0, "damage": 20.0, "range": 120.0, "cooldown": 1.0,
		"speed": 92.0, "radius": 14.0, "spot": 200.0,
	},
}
const BOSS_SKILLS := [4, 4, 4, 4]
const BOSS_COLOR := Color(0.95, 0.80, 0.30)

# --- Hidden families ------------------------------------------------------------
# Rival gangsters dress like everyone else in the crowd. One of ours only
# makes them out within its `spot` range (allies share what they see); until
# then they look like any other passer-by. Firing a gun gives a gangster away
# to anyone within EXPOSED_SIGHT for a few seconds. Every family's
# headquarters stands somewhere random in the city and stays off the map
# until one of our crew walks within HQ_REVEAL of it.
const HQ_SPOT := 260.0  # how far an HQ's own guards make out gangsters
const EXPOSE_TIME := 4.0
const EXPOSED_SIGHT := 450.0
const HQ_REVEAL := 380.0
const HQ_MIN_DISTRICTS_APART := 3  # HQs are at least this many districts apart
const CIVILIANS := 2000  # passers-by at the busiest hour (drawn locally)

# --- Day and night ----------------------------------------------------------------
# The city clock runs at the clock speed picked in the lobby, in game minutes
# per real second: at 4.8 (the default) a day takes 5 real minutes (an hour
# 12.5 s); at 1 an hour takes a real minute and a day 24 minutes. The
# speed can be changed during the match from the Game menu. Matches start in
# the morning. At night everyone sees less far, and the streets empty out. Every
# Sunday at midnight the newspaper sums up the week.
const CLOCK_SPEEDS := [0.5, 1.0, 2.0, 4.8, 10.0]
const DEFAULT_CLOCK_SPEED := 3  # index: 4.8 game minutes per real second, a day in 5 minutes
## Money pace. Everything paid or rolled per game hour or day (income,
## laundering, wages, bank interest, bribes, raid and Treasury chances) is
## scaled by `econ`, so a fast clock doesn't flood the city with money: up to
## ECONOMY_PACE game minutes per second amounts are as listed in this file;
## faster than that they shrink so money comes in no faster in real time than
## at 1 game minute per second (the old default). At the default 4.8 that is
## about a fifth (21%), at 10 a tenth. One-off prices (hiring, buy-outs,
## rackets, bank managers) never change.
const ECONOMY_PACE := 1.0
static var econ := 1.0


static func set_econ(clock_speed: float) -> void:
	econ = minf(1.0, ECONOMY_PACE / maxf(clock_speed, 0.01))


## A per-hour (or per-day) amount at the current money pace; never below 1.
static func hourly(v: float) -> int:
	return 0 if v <= 0.0 else maxi(1, roundi(v * econ))


## An hourly earning (income, not a cost) at the current money pace.
static func earned(v: float) -> int:
	return hourly(v * INCOME_MULT)


## Chiefs walk to work and home at most this many game hours; on a fast clock
## they hurry (otherwise a long walk would eat the whole working day).
const CHIEF_WALK_HOURS_MAX := 2.0
const WEEKDAYS := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
const NEWSPAPER := "The City Gazette"
const START_HOUR := 8.0


const NIGHT_SIGHT := 0.65  # spot ranges are this much shorter at night
const CHIEF_OFFICE_HOURS := Vector2(7.0, 19.0)  # leaves home, leaves the office
## Everyone on foot walks at this share of the speeds listed here (gangster
## types, cops, chiefs, civilians), so fights are easier to catch. 1.0 = the
## old pace.
const MOVE_SPEED := 0.52
## Cops just walking the beat or heading back to the station stroll at this
## share of their pace; hunting, raiding or in a fight they go full speed.
const COP_BEAT_PACE := 0.75
const CHIEF_SPEED := 70.0 * MOVE_SPEED
const BRIBE_REACH := 110.0  # one of our crew must be this close to the chief
## One of our Lookouts this close to a cop (about a block away) can tell whose
## payroll he is on. Further off, a bought cop looks like any other.
const LOOKOUT_NEAR := 470.0
## A Lookout who walks this close to the building a chief, mayor or the
## governor lives in finds out who lives there; until then it looks like any
## other shop to his family.
const HOME_SPOT := 260.0
const CHIEF_HP := 120.0
const HEAT_PER_CHIEF_KILL := 4.0  # on top of being wanted for shooting at him
const CHIEF_REPLACE_TIME := 90.0  # seconds before a new chief takes office


## How long one game day takes in real time at this clock speed: "5 min", "2 min 24 s".
static func clock_day_text(speed: float) -> String:
	var secs := roundi(24.0 * 60.0 / speed)
	if secs < 60:
		return "%d s" % secs
	if secs % 60 == 0:
		return "%d min" % (secs / 60)
	return "%d min %d s" % [secs / 60, secs % 60]

# --- Prison -----------------------------------------------------------------------
# Arrested gangsters sit in the city prison, then walk home from its gate.
# A gangster of ours standing at the gate can bail them all out early.
## The street crossing the prison gate faces, on this match's map (the
## middle of the city; set by set_map_size()).
static var PRISON_CROSSING := Vector2i(8, 6)
## The block (column, row) and lot (0-2, 0-2) of City Hall, in the City Hall
## district. LARGE_CITY_HALL_BLOCK is on the Large map; CITY_HALL_BLOCK on this one.
const LARGE_CITY_HALL_BLOCK := Vector2i(10, 4)
static var CITY_HALL_BLOCK := LARGE_CITY_HALL_BLOCK
const CITY_HALL_LOT := Vector2i(1, 0)
## The governor's State House stands on the same block, across the middle lot.
const STATE_HOUSE_LOT := Vector2i(1, 2)


## Public buildings that take one of the eight spots around a block's
## middle lot: a police station by the crossing in the middle of every
## precinct, the prison, City Hall and the banks. Nobody can take them over, so the
## block's other buildings are enough to open its middle lot. Each entry is
## {kind: "station" / "prison" / "city_hall" / "bank", block: Vector2i, lot: Vector2i,
## precinct (stations only), bank (banks only)}. A station or the prison takes the bottom-left
## lot of the block above and right of its crossing, so its door opens onto
## that crossing.
static func special_lots() -> Array:
	var out := []
	var span := Vector2i(COLS / PRECINCT_COLS, ROWS / PRECINCT_ROWS)
	for r in PRECINCT_ROWS:
		for c in PRECINCT_COLS:
			var cross := Vector2i(c * span.x + span.x / 2, r * span.y + span.y / 2)
			out.append({"kind": "station", "block": cross + Vector2i(0, -1), "lot": Vector2i(0, 2), "precinct": r * PRECINCT_COLS + c})
	out.append({"kind": "prison", "block": PRISON_CROSSING + Vector2i(0, -1), "lot": Vector2i(0, 2)})
	out.append({"kind": "city_hall", "block": CITY_HALL_BLOCK, "lot": CITY_HALL_LOT})
	out.append({"kind": "state_house", "block": CITY_HALL_BLOCK, "lot": STATE_HOUSE_LOT})
	if Net.state_police:
		out.append({"kind": "state_police", "block": CITY_HALL_BLOCK, "lot": STATE_POLICE_LOT})
	if Net.state_security:
		out.append({"kind": "state_security", "block": CITY_HALL_BLOCK, "lot": STATE_SECURITY_LOT})
	for i in BANKS.size():
		out.append({"kind": "bank", "block": BANKS[i]["block"], "lot": BANK_LOT, "bank": i})
	return out
const BAIL_COST := 250  # per gangster

# --- Money and banks -------------------------------------------------------------
# Cash comes in two kinds. Clean money is legal: takings of businesses we
# own outright. Dirty money is everything from the street: protection,
# rackets, district bonuses, the HQ's own business and contract killings.
# Street costs (hiring, wages, bribes, bail, rackets, promotions, gifts) are
# paid dirty first, then clean. Buying a business needs clean money, paid
# from cash first, then the bank by cheque. Only clean money and the bank
# count for Fortune and Godfather.
# Every hour the family's fronts launder some dirty money: the HQ and each
# owned business run a little through their books, keeping a cut. A bank
# whose manager we have bought launders much more, straight into our
# account there. Too much dirty cash at home draws the Treasury men, who
# may seize part of it unless the HQ's precinct chief is on our payroll.
const BANK_LOT := Vector2i(2, 0)  # top-right lot of the block
## Every bank, by its block on the Large map. Blocks outside the Large map
## (negative, or past 15 x 11) only exist on the Extra large map; smaller
## maps keep the banks that fall inside them. BANKS is this match's list.
const ALL_BANKS := [
	{"name": "First National Bank", "block": Vector2i(9, 4)},
	{"name": "Harbor Savings & Loan", "block": Vector2i(4, 1)},
	{"name": "Uptown Trust Company", "block": Vector2i(12, 2)},
	{"name": "Westside Savings Bank", "block": Vector2i(1, 6)},
	{"name": "Bayview Bank", "block": Vector2i(13, 7)},
	{"name": "Farmers & Merchants Bank", "block": Vector2i(5, 10)},
	{"name": "Union Bank", "block": Vector2i(10, 9)},
	{"name": "Lakeshore Bank", "block": Vector2i(-1, -1)},
	{"name": "Northgate Savings", "block": Vector2i(15, -1)},
	{"name": "Pioneer Trust", "block": Vector2i(16, 12)},
	{"name": "Southport Bank", "block": Vector2i(2, 13)},
]
static var BANKS: Array = ALL_BANKS.slice(0, 7)
const BANK_REACH := 110.0  # one of our crew must be this close to the bank door
const BANK_DEAL_COST := 2500  # buy the manager; a rival pays BANK_STEAL_FACTOR times that
const BANK_STEAL_FACTOR := 2.0
const BANK_LAUNDER := 800  # dirty dollars a bought bank washes per hour
const BANK_LAUNDER_CUT := 0.2  # the manager keeps this share
const HQ_LAUNDER := 120  # dirty dollars the HQ's front washes per hour
const FRONT_LAUNDER := 40  # per business we own outright, per hour
const FRONT_LAUNDER_CUT := 0.1
const BANK_INTEREST := 0.02  # paid on deposits every payday
const BANK_MOVE := 1000  # deposit / withdraw step in the bank panel
const DIRTY_SAFE := 4000  # dirty cash on hand above this draws the Treasury
const SEIZE_CHANCE := 0.12  # per hour while over DIRTY_SAFE
const SEIZE_SHARE := 0.4  # of the dirty cash on hand
const AI_BANK_DIRTY := 2500  # computer families buy a bank manager past this
const AI_SECURITY_MARGIN := 0.7  # with State Security on, past this share of its line...
const AI_MAX_BANKS := 3  # ...they buy more managers, up to this many
const PRISON_REACH := 140.0

# --- Rackets -----------------------------------------------------------------
# Crew sent to a building walk to its door and go inside to take it over.
# A free business is ours once the meter is full; a rival's has to be
# drained first. A business we took over pays protection, and can then be
# bought out for cash, which makes it pay its full takings instead of a cut.
const EXTORT_RATE := 9.6  # meter points per second per gangster inside (was 12: takeovers 1.25x slower)
const MAX_EXTORTERS := 3  # more crew than this doesn't lean any harder
const OWNED_DRAIN_FACTOR := 0.5  # a taken-over business resists twice as long
const EXTORT_ZONE := 34.0  # how close to the walls a click still picks a building
const GUARD_RANGE := 110.0  # crew inside step out to fight rivals this close to the door
const MAX_GUARDS := 5  # hired guards per building
const GUARD_SKILLS := [2, 2, 1, 1]  # Eyes, Shooting, Stealth, Talk of a hired guard
const GUARD_COVER := 0.75  # guards posted inside our own building take this share of damage
const DOOR_REACH := 26.0  # how close to the door a gangster has to get to go in
const HQ_HEAL_TIME := 30.0  # real seconds inside our HQ to heal from nearly dead to full health
const HQ_REPAIR_RATE := 25.0  # HQ health a repair crew puts back each second
const HQ_REPAIR_COST := 1.0  # dollars per point of HQ health repaired (full HQ is 2500)
const HQ_REPAIR_DELAY := 5.0  # repairs pause until the HQ has gone this long without being shot
const PROTECTION_SHARE := 0.4  # cut of the takings a protected business pays
const TAKEOVER_PRICE := 2  # buying out costs this many hours of takings
const DISTRICT_MAJORITY := 0.5  # hold more than this share to run a district

# Takings are paid every hour by a business you own (protection pays
# PROTECTION_SHARE of it), before the district's wealth multiplier.
const BUSINESS_TYPES := {
	"barber": {"name": "Barber", "letter": "Br", "takings": 40, "color": Color(0.55, 0.62, 0.70)},
	"bakery": {"name": "Bakery", "letter": "Bk", "takings": 60, "color": Color(0.80, 0.66, 0.44)},
	"laundry": {"name": "Laundry", "letter": "Ld", "takings": 60, "color": Color(0.50, 0.70, 0.78)},
	"grocer": {"name": "Grocer", "letter": "Gr", "takings": 60, "color": Color(0.48, 0.70, 0.40)},
	"diner": {"name": "Diner", "letter": "Dn", "takings": 80, "color": Color(0.82, 0.44, 0.40)},
	"pawn": {"name": "Pawn Shop", "letter": "Pw", "takings": 100, "color": Color(0.70, 0.60, 0.30)},
	"pool": {"name": "Pool Hall", "letter": "Pl", "takings": 100, "color": Color(0.30, 0.60, 0.42)},
	"bar": {"name": "Bar", "letter": "Ba", "takings": 120, "color": Color(0.66, 0.40, 0.24)},
	"restaurant": {"name": "Restaurant", "letter": "Rs", "takings": 140, "color": Color(0.72, 0.30, 0.34)},
	"warehouse": {"name": "Warehouse", "letter": "Wh", "takings": 160, "color": Color(0.46, 0.44, 0.40)},
	"hotel": {"name": "Hotel", "letter": "Ht", "takings": 180, "color": Color(0.60, 0.52, 0.70)},
	"speakeasy": {"name": "Speakeasy", "letter": "Sp", "takings": 200, "color": Color(0.58, 0.34, 0.58)},
	"bookie": {"name": "Bookmaker", "letter": "Bm", "takings": 220, "color": Color(0.36, 0.52, 0.30)},
	"nightclub": {"name": "Nightclub", "letter": "Nc", "takings": 240, "color": Color(0.80, 0.30, 0.62)},
	"casino": {"name": "Casino", "letter": "Cs", "takings": 320, "color": Color(0.90, 0.72, 0.24)},
}
const BUSINESS_OWNERS := [
	"Sal's", "Vinnie's", "Rosa's", "Mickey's", "Lou's", "Frankie's", "Angelo's", "Dot's",
	"Benny's", "Carmine's", "Nell's", "Paulie's", "Gino's", "Ida's", "Max's", "Tommy's",
	"Fat Joe's", "Lucky's", "Stella's", "Murph's", "Sid's", "Nico's", "Bella's", "Duke's",
]

# The kinds of businesses a district tends to have, by neighbourhood type.
const MIXES := {
	"italian": ["bakery", "restaurant", "diner", "bar", "grocer", "barber"],
	"garment": ["laundry", "warehouse", "diner", "pawn", "grocer"],
	"chinatown": ["restaurant", "laundry", "grocer", "bookie", "speakeasy"],
	"docks": ["warehouse", "bar", "warehouse", "pawn", "speakeasy"],
	"slum": ["bar", "pool", "pawn", "diner", "barber", "speakeasy"],
	"casino": ["casino", "nightclub", "hotel", "bar", "bookie"],
	"finance": ["hotel", "restaurant", "bookie", "diner", "barber"],
	"industry": ["warehouse", "diner", "bar", "pawn", "grocer"],
	"nightlife": ["nightclub", "bar", "speakeasy", "pool", "restaurant", "bookie"],
	"homes": ["bakery", "barber", "grocer", "laundry", "diner", "restaurant"],
	"uptown": ["hotel", "restaurant", "nightclub", "casino", "bookie"],
}

# Row-major, top-left to bottom-right: DISTRICT_COLS across, DISTRICT_ROWS
# down. `wealth` scales every business's takings; `bonus` is paid each
# hour to whoever runs the district; `mix` names an entry of MIXES.
# The poorer neighbourhoods sit at the edges, the money in the middle.
const LARGE_DISTRICTS := [
	# Row 1 (north)
	{"name": "Little Italy", "wealth": 0.9, "bonus": 200, "mix": "italian"},
	{"name": "Garment District", "wealth": 1.0, "bonus": 240, "mix": "garment"},
	{"name": "Chinatown", "wealth": 1.0, "bonus": 280, "mix": "chinatown"},
	{"name": "North End", "wealth": 0.9, "bonus": 200, "mix": "homes"},
	{"name": "Theater District", "wealth": 1.2, "bonus": 320, "mix": "nightlife"},
	{"name": "Hell's Kitchen", "wealth": 0.9, "bonus": 240, "mix": "slum"},
	{"name": "Fish Market", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "The Docks", "wealth": 1.2, "bonus": 400, "mix": "docks"},
	# Row 2
	{"name": "Bowery", "wealth": 0.8, "bonus": 240, "mix": "slum"},
	{"name": "Lower East Side", "wealth": 0.8, "bonus": 200, "mix": "homes"},
	{"name": "Mulberry Bend", "wealth": 0.9, "bonus": 240, "mix": "italian"},
	{"name": "Printing House Row", "wealth": 1.0, "bonus": 240, "mix": "garment"},
	{"name": "Gaslight Square", "wealth": 1.2, "bonus": 320, "mix": "nightlife"},
	{"name": "Union Square", "wealth": 1.1, "bonus": 280, "mix": "homes"},
	{"name": "Canal Street", "wealth": 1.0, "bonus": 240, "mix": "chinatown"},
	{"name": "Meatpacking", "wealth": 0.9, "bonus": 240, "mix": "industry"},
	# Row 3
	{"name": "Five Points", "wealth": 0.8, "bonus": 240, "mix": "slum"},
	{"name": "Old Town", "wealth": 1.0, "bonus": 280, "mix": "italian"},
	{"name": "Midtown", "wealth": 1.2, "bonus": 320, "mix": "uptown"},
	{"name": "Casino Row", "wealth": 1.5, "bonus": 500, "mix": "casino"},
	{"name": "Financial District", "wealth": 1.4, "bonus": 440, "mix": "finance"},
	{"name": "City Hall", "wealth": 1.3, "bonus": 400, "mix": "finance"},
	{"name": "Rail Yards", "wealth": 0.9, "bonus": 240, "mix": "industry"},
	{"name": "Tenderloin", "wealth": 0.9, "bonus": 280, "mix": "nightlife"},
	# Row 4
	{"name": "Kerry Patch", "wealth": 0.8, "bonus": 200, "mix": "homes"},
	{"name": "Market Street", "wealth": 1.0, "bonus": 280, "mix": "garment"},
	{"name": "Uptown", "wealth": 1.3, "bonus": 400, "mix": "uptown"},
	{"name": "The Strip", "wealth": 1.5, "bonus": 500, "mix": "casino"},
	{"name": "Park Avenue", "wealth": 1.4, "bonus": 440, "mix": "uptown"},
	{"name": "Jazz Alley", "wealth": 1.1, "bonus": 320, "mix": "nightlife"},
	{"name": "Gasworks", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Coney Strip", "wealth": 1.1, "bonus": 320, "mix": "nightlife"},
	# Row 5
	{"name": "Brickyards", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Ironworks", "wealth": 0.9, "bonus": 240, "mix": "industry"},
	{"name": "Greek Town", "wealth": 1.0, "bonus": 240, "mix": "italian"},
	{"name": "Riverside", "wealth": 1.2, "bonus": 320, "mix": "homes"},
	{"name": "Bayview", "wealth": 1.1, "bonus": 280, "mix": "uptown"},
	{"name": "Southside", "wealth": 0.9, "bonus": 240, "mix": "slum"},
	{"name": "Polish Hill", "wealth": 0.9, "bonus": 200, "mix": "homes"},
	{"name": "Stockyards", "wealth": 0.9, "bonus": 240, "mix": "industry"},
	# Row 6 (south)
	{"name": "Waterfront", "wealth": 1.1, "bonus": 360, "mix": "docks"},
	{"name": "Shipyards", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Back of the Yards", "wealth": 0.8, "bonus": 200, "mix": "slum"},
	{"name": "Little Dublin", "wealth": 0.9, "bonus": 240, "mix": "homes"},
	{"name": "Boardwalk", "wealth": 1.2, "bonus": 360, "mix": "casino"},
	{"name": "Red Hook", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Cannery Row", "wealth": 0.9, "bonus": 240, "mix": "industry"},
	{"name": "Harlem Heights", "wealth": 0.9, "bonus": 200, "mix": "nightlife"},
]

## The ring of poorer outskirts the Extra large map adds round the Large
## city, handed out in reading order to the districts outside it.
const OUTER_DISTRICTS := [
	{"name": "Northshore", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Pigtown", "wealth": 0.8, "bonus": 200, "mix": "slum"},
	{"name": "Swede Hollow", "wealth": 0.8, "bonus": 200, "mix": "homes"},
	{"name": "Tannery Row", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Old Mill", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Cork Hill", "wealth": 0.9, "bonus": 200, "mix": "homes"},
	{"name": "Lantern Row", "wealth": 1.0, "bonus": 240, "mix": "nightlife"},
	{"name": "Copper Flats", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Salt Marsh", "wealth": 0.8, "bonus": 200, "mix": "slum"},
	{"name": "Lighthouse Point", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Goat Hill", "wealth": 0.7, "bonus": 160, "mix": "slum"},
	{"name": "Dutch Flats", "wealth": 0.8, "bonus": 200, "mix": "homes"},
	{"name": "Quarry Town", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Cherry Hill", "wealth": 0.9, "bonus": 240, "mix": "homes"},
	{"name": "Sawmill Bend", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Tin Can Alley", "wealth": 0.7, "bonus": 160, "mix": "slum"},
	{"name": "Ferry Landing", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Lumber Wharf", "wealth": 0.9, "bonus": 240, "mix": "docks"},
	{"name": "Glass Works", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Paddy's Market", "wealth": 0.9, "bonus": 200, "mix": "garment"},
	{"name": "Mission Hill", "wealth": 0.9, "bonus": 200, "mix": "homes"},
	{"name": "Silk Row", "wealth": 1.0, "bonus": 240, "mix": "chinatown"},
	{"name": "Pier Forty", "wealth": 1.0, "bonus": 280, "mix": "docks"},
	{"name": "Mudflats", "wealth": 0.7, "bonus": 160, "mix": "slum"},
	{"name": "Railroad Flats", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Little Napoli", "wealth": 0.9, "bonus": 240, "mix": "italian"},
	{"name": "Gravel Pits", "wealth": 0.7, "bonus": 160, "mix": "industry"},
	{"name": "Shantytown", "wealth": 0.7, "bonus": 160, "mix": "slum"},
	{"name": "Coal Yards", "wealth": 0.8, "bonus": 200, "mix": "industry"},
	{"name": "Seaside Park", "wealth": 1.1, "bonus": 320, "mix": "casino"},
	{"name": "Fisherman's Cove", "wealth": 1.0, "bonus": 240, "mix": "docks"},
	{"name": "Dead Man's Point", "wealth": 0.8, "bonus": 200, "mix": "slum"},
]

## This match's districts, row-major: DISTRICT_COLS across, DISTRICT_ROWS
## down (set by set_map_size()).
static var DISTRICTS: Array = LARGE_DISTRICTS.duplicate()


## Lay out the city for map size i (an index into MAP_SIZES): grid size,
## districts, precincts, prison, City Hall and banks. Call before the city
## is built; every player must use the same size.
static func set_map_size(i: int) -> void:
	map_size = clampi(i, 0, MAP_SIZES.size() - 1)
	var m: Dictionary = MAP_SIZES[map_size]
	var off: Vector2i = m["offset"]
	COLS = m["cols"]
	ROWS = m["rows"]
	DISTRICT_COLS = COLS / DISTRICT_SPAN
	DISTRICT_ROWS = ROWS / DISTRICT_SPAN
	PRECINCT_COLS = DISTRICT_COLS / PRECINCT_SPAN
	PRECINCT_ROWS = DISTRICT_ROWS / PRECINCT_SPAN
	WORLD_SIZE = Vector2(COLS * BLOCK.x + (COLS + 1) * STREET, ROWS * BLOCK.y + (ROWS + 1) * STREET)
	PRISON_CROSSING = Vector2i(COLS / 2, ROWS / 2)
	var block_off := off * DISTRICT_SPAN
	CITY_HALL_BLOCK = LARGE_CITY_HALL_BLOCK + block_off
	DISTRICTS = []
	var outer := 0
	for dr in DISTRICT_ROWS:
		for dc in DISTRICT_COLS:
			var big := Vector2i(dc, dr) - off
			if big.x >= 0 and big.y >= 0 and big.x < 8 and big.y < 6:
				DISTRICTS.append(LARGE_DISTRICTS[big.y * 8 + big.x])
			else:
				DISTRICTS.append(OUTER_DISTRICTS[outer % OUTER_DISTRICTS.size()])
				outer += 1
	BANKS = []
	for b in ALL_BANKS:
		var at: Vector2i = b["block"] + block_off
		if at.x >= 0 and at.y >= 0 and at.x < COLS and at.y < ROWS:
			BANKS.append({"name": b["name"], "block": at})


static func map_size_name(i: int) -> String:
	var m: Dictionary = MAP_SIZES[clampi(i, 0, MAP_SIZES.size() - 1)]
	return "%s (%d x %d blocks)" % [m["name"], m["cols"], m["rows"]]

# --- Back rooms ----------------------------------------------------------------
# The empty lot in the middle of a block opens up to a family that holds all
# eight buildings around it. There it can set up an illegal operation that
# pays far more than any shop, but only while the whole block stays its
# own, and the police raid it now and then unless the precinct's chief is on
# the payroll. A family that takes the whole block takes the operation too.
const ILLEGAL_ORDER := ["distillery", "numbers", "gambling"]
const ILLEGAL_TYPES := {
	"distillery": {"name": "Distillery", "letter": "Ds", "cost": 1200, "income": 280, "raid": 0.04,
		"color": Color(0.62, 0.44, 0.22), "blurb": "Bathtub gin for every bar in town, and liquor for our numbers and gambling dens"},
	"numbers": {"name": "Numbers Den", "letter": "Nm", "cost": 1600, "income": 380, "raid": 0.07,
		"color": Color(0.36, 0.62, 0.52), "blurb": "A daily lottery: its runners sell tickets in every business we hold in the district"},
	"gambling": {"name": "Gambling Den", "letter": "Gd", "cost": 2200, "income": 520, "raid": 0.10,
		"color": Color(0.86, 0.26, 0.34), "blurb": "Dice, cards and roulette: high rollers pay big in rich districts, and some nights the house loses"},
}
# A running Distillery supplies the liquor for its family's Numbers and
# Gambling dens. A supplied den earns more than its listed income, a den
# without a Distillery behind it earns less. Each Distillery supplies a few
# dens, the best paying ones first.
const SUPPLIED_TYPES := ["numbers", "gambling"]
const DISTILLERY_SUPPLIES := 2  # dens one running Distillery can supply
const SUPPLIED_MULT := 1.25  # income of a den with a Distillery behind it
const UNSUPPLIED_MULT := 0.7  # income of a den with no Distillery behind it
# A Numbers Den's runners sell tickets in every business the family holds in
# the den's district outside the den's own block (protected or owned), so a
# den in a district we run can earn more than a Gambling Den. It still wants
# liquor from a Distillery and still gets raided.
const RUNNER_TYPES := ["numbers"]
const RUNNER_BONUS := 0.04  # extra income per business held in the district
# A Gambling Den lives off high rollers: on top of the district's wealth,
# which every racket gets, it earns HIGH_ROLLERS x (wealth - 1) more, so the
# richest districts (wealth 1.5) add 50% and the poorest (0.8) take 20% off.
const HIGH_ROLLER_TYPES := ["gambling"]
const HIGH_ROLLERS := 1.0
# Lucky and unlucky nights: each evening at LUCK_HOUR a running Gambling Den
# draws its luck for the next 24 hours. A lucky night pays LUCKY_MULT times
# its income; an unlucky one, when a big winner walks out with the bank,
# makes it LOSE UNLUCKY_MULT times its income every hour (taken from our
# cash). Other nights are ordinary. On average it pays about its income.
const LUCK_HOUR := 20
const LUCKY_CHANCE := 0.2
const LUCKY_MULT := 2.0
const UNLUCKY_CHANCE := 0.15
const UNLUCKY_MULT := -0.4


## What sets racket k apart on a lot of the given wealth: a Numbers Den's
## runners (r businesses held elsewhere in the district), a Gambling Den's
## high rollers. Multiplies the listed income after the district's wealth.
static func racket_mult(k: String, wealth: float, r: int) -> float:
	if k in RUNNER_TYPES:
		return 1.0 + RUNNER_BONUS * r
	if k in HIGH_ROLLER_TYPES:
		return maxf(0.2, 1.0 + HIGH_ROLLERS * (wealth - 1.0))
	return 1.0

const RAID_CLOSED_HOURS := 4  # a raided operation stays shut this long
# A racket only runs with a racketeer working inside (see the "racketeer"
# unit). A new racket costs money to get going: it starts out losing
# STARTUP_LOSS of its income an hour and climbs to its full income over
# STARTUP_HOURS of being run. Losing the racketeer (killed, jailed in a raid,
# walked out) sets that progress back by STARTUP_SETBACK: the next one has
# to learn the ropes. A better talker brings in more customers.
const STARTUP_HOURS := 24.0  # in-game hours from opening to full income
const STARTUP_LOSS := 0.6  # first hour: minus this share of the income
const STARTUP_SETBACK := 0.5  # share of the progress lost with the racketeer
const RACKETEER_TALK_BONUS := 0.06  # income per Talk point above 1
const SPARE_RACKETEERS := 1  # racketeers allowed beyond one per racket (they don't count as crew)
const RACKETEER_SLOT := 5  # recruit slot number, after the hitman (key Shift+6)


## How a racket's startup progress (0..1) changes its income: negative at
## first, break-even a little over a third of the way, full income at 1.
static func startup_mult(progress: float) -> float:
	return lerpf(-STARTUP_LOSS, 1.0, clampf(progress, 0.0, 1.0))


## Income multiplier from the racketeer's Talk.
static func racketeer_mult(talk: int) -> float:
	return 1.0 + RACKETEER_TALK_BONUS * maxi(talk - 1, 0)
# A raid is a squad of cops that walks from the precinct station to the
# racket. Once enough of them stand outside it long enough, the place is
# shut. Kill or drive off the squad first and the racket keeps running (but
# whoever shoots a cop is wanted at once).
const RAID_SQUAD := 4
const RAID_REACH := 200.0  # cops this close to the racket's block are searching it
const RAID_SEARCH_TIME := 12.0  # seconds of searching with at least 2 cops there
const RAID_GIVE_UP := 150.0  # seconds before a squad that can't get there gives up

# --- Police --------------------------------------------------------------------
# Every kill a gangster makes adds heat, and heat cools off over time. At
# WANTED_HEAT the police search the spot where it was last seen; at HUNT_HEAT
# they always know where it is and send more cops. Cops only shoot wanted
# gangsters (and anyone who shoots a cop), and a gangster they bring down is
# arrested instead of killed: it sits in jail, then walks back to its HQ.
const COP_STATS := {
	"name": "Cop", "letter": "P", "cost": 0, "build_time": 0.0,
	"hp": 140.0, "damage": 10.0, "range": 60.0, "cooldown": 0.9,
	"speed": 110.0, "radius": 11.0, "spot": 0.0,
}
const COP_SKILLS := [3, 2, 1, 1]  # eyes, shooting, stealth, talk
const COP_COLOR := Color(0.20, 0.30, 0.62)
const HEAT_PER_KILL := 1.0
const HEAT_PER_COP_KILL := 2.0
const HEAT_DECAY := 1.0 / 90.0  # heat lost per second: one kill cools off in 90 s
const WANTED_HEAT := 3.0  # kills (minus cool-off) before the police search for a gangster
const HUNT_HEAT := 5.0  # kills before they hunt it down wherever it goes
const HUNTERS_WANTED := 2  # cops sent after a wanted gangster
const HUNTERS_HUNTED := 4  # cops sent after a hunted one
## Foot patrols walking the beat: one per precinct (see PRECINCT_COLS).
static func patrols() -> int:
	return PRECINCT_COLS * PRECINCT_ROWS
const COP_MAX_HUNTERS := 18  # cops on top of the patrols for manhunts
# Police difficulty, picked in the lobby: how many cops walk each patrol
# together, and how often the search for a wanted gangster is updated.
const DIFFICULTIES := [
	{"name": "Easy", "patrol": 1, "tip": 7.0},
	{"name": "Medium", "patrol": 2, "tip": 5.0},
	{"name": "Hard", "patrol": 4, "tip": 3.0},
]
const COP_SPAWN_TIME := 2.5  # seconds between new cops leaving the station
const COP_SIGHT := 260.0  # how far a cop spots a wanted gangster
const TIP_INTERVAL := 5.0  # how often the search area is updated
const SEARCH_SPREAD := 180.0  # how far around the search spot cops look
const JAIL_TIME := 60.0  # seconds an arrested gangster spends locked up

# Every 2 x 2 districts form a precinct with its own station and chief. Pay
# the chief and his cops leave your gangsters alone there, even wanted ones,
# and kills there add no heat, until the time runs out or you shoot a cop.
# A chief already on a rival's payroll can be bought away for more.
const PRECINCT_SPAN := 2  # districts per precinct side
static var PRECINCT_COLS := 4  # DISTRICT_COLS / PRECINCT_SPAN
static var PRECINCT_ROWS := 3  # DISTRICT_ROWS / PRECINCT_SPAN
const BRIBE_COST := 1800  # 3x the old 600 (Yvo, 2027-01-02: police bribes were too cheap)
const OUTBID_FACTOR := 2  # buying a rival's chief costs this many times more
const BRIBE_HOURS := 24.0  # game hours the chief stays bought...
const BRIBE_HOURS_PER_TALK := 8.0  # ...plus this per Talk point of our best talker there
const BRIBE_HOURS_MAX := 96.0
## Standing arrangement: when a deal runs out, the family's envelope keeps
## coming without anyone having to visit, at this share of the usual price.
const RENEW_PRICE_FACTOR := 1.0
const GRUDGE_TIME := 90.0  # a chief won't take money from cop shooters for this long

# --- State Police and State Security (lobby options, off by default) ----------
# State Police: troopers from their own office on the City Hall block. They
# walk the whole city, across precinct borders, chase hunted gangsters
# anywhere and raid rackets now and then, far less often than the local
# police. Bribes to local chiefs or mayors don't stop them: only their own
# chief, bribed like a precinct chief, or the governor.
# State Security: agents with an office next door who open a file on any
# family holding more than SECURITY_DIRTY of dirty cash. Nobody can bribe
# them. Get under the line within SECURITY_HOURS (a game day), by laundering
# or spending, and the case is dropped. Otherwise the case is complete and
# sometimes (SECURITY_RAID_CHANCE) their agents walk out to raid the HQ
# (seize SECURITY_SEIZE of the dirty cash) and the best racket (shut down for
# good). Shoot all the agents of a squad to stop it.
const STATE_POLICE_LOT := Vector2i(0, 1)  # on the City Hall block, door to the west
const STATE_SECURITY_LOT := Vector2i(2, 1)  # on the City Hall block, door to the east
const STATE_COP_COLOR := Color(0.55, 0.45, 0.25)  # khaki troopers
const STATE_PATROLS := 2  # trooper patrols walking the whole city
const STATE_PATROL_SIZE := 2  # troopers per patrol
const STATE_HUNTERS := 2  # troopers who join the hunt for each hunted gangster
const STATE_MAX_HUNTERS := 6
## Chance each game hour that the State Police raid one racket somewhere in
## the city (scaled by the money pace like police raids: about 1 in 24 an
## hour, roughly one raid a game day, on the default clock).
const STATE_RAID_CHANCE := 0.2
const STATE_BRIBE_COST := 2700  # 1.5x a precinct chief: he covers his troopers city-wide
const STATE_CHIEF := "Commissioner Harlan"
const STATE_CHIEFS := ["Commissioner Harlan", "Commissioner Voss", "Commissioner Ridley", "Commissioner Stanton", "Commissioner Crane"]
const SECURITY_DIRTY := 10000  # dirty cash on hand over this opens a file
const SECURITY_HOURS := 24.0  # game hours over the line before they strike
const SECURITY_SEIZE := 0.5  # share of the dirty cash they take
## Their director can be shot (he can't be bribed). Without one State
## Security does nothing: no new cases, no agents, open cases on hold.
## A new director takes office this many game hours later.
const SECURITY_VACANT_HOURS := 48.0
const SECURITY_DIRECTORS := ["Director Kessler", "Director Thorne", "Director Whitlock", "Director Ames", "Director Brandt"]
## When a case is complete they only sometimes act on it: this is the chance
## their agents come. Otherwise the file goes back in the drawer.
const SECURITY_RAID_CHANCE := 0.5
## The agents walk from their office: one squad to the HQ (seizes the dirty
## cash), one to the family's best racket (shuts it down for good and jails
## its racketeer). Shoot every agent of a squad to stop it.
const SECURITY_SQUAD := 3
const SECURITY_WORK_TIME := 12.0  # seconds at the door to do the job
const SECURITY_GIVE_UP := 240.0  # seconds before a squad that can't get there goes home
const AGENT_COLOR := Color(0.13, 0.13, 0.15)  # dark suits
# --- City Hall: mayors, the governor, permits, tip-offs, elections ------------
# The precincts are grouped into wards of about four (Small 1 ward, Medium 2
# of 3, Large 3 of 4, Extra large 5 of 4). Each ward has a mayor; paying him
# off works like paying every chief in his ward at once: their cops leave
# our crew alone and won't raid our rackets there. The governor covers every
# ward in the city in one deal. Mayors work at City Hall, the governor at the
# State House; both walk home at night like the chiefs, and are paid the same
# way, by one of our crew meeting them. Like chiefs they can be shot:
# the deal ends and a new one takes office CHIEF_REPLACE_TIME later.
# Prices are the numbers below, cut by Talk like a chief's bribe, and like it
# scaled by the money pace (econ: about a fifth on the default 5-minute day).
# Permits are scaled the same way; tip-offs and campaign gifts are one-off
# payments and are not.
const WARD_SIZE := 4  # precincts per ward, about
const MAYOR_BRIBE_COST := 9000  # 3x too, so a mayor still costs more than a chief
const MAYOR_HOURS := 48.0  # game hours a mayor stays bought, plus Talk hours as chiefs
const MAYOR_HOURS_MAX := 120.0
## The governor costs this many times one mayor for every ward in the city.
const GOVERNOR_FACTOR := 1.25
const GOVERNOR_HOURS := 72.0
const GOVERNOR_HOURS_MAX := 144.0
## Shooting a cop in a ward also ends that family's deal with its mayor.
# Permits, bought at City Hall with clean money (cash or bank), for a week:
#   Trade licence: businesses we own outright take this much more.
#   Building permit: buy-outs cost this much less.
const PERMITS := {
	"trade": {"name": "Trade licence", "cost": 2500, "hours": 168.0, "bonus": 0.25,
		"blurb": "Businesses we own outright take 25% more"},
	"build": {"name": "Building permit", "cost": 2000, "hours": 168.0, "bonus": 0.25,
		"blurb": "Buy-outs cost 25% less"},
}
const PERMIT_ORDER := ["trade", "build"]
## Our crew must be this close to the City Hall door for permits and campaigns.
const HALL_REACH := 110.0
# Tip-offs: pay an informer to send the police after a rival racket we know
# of. If its family pays the chief, mayor or governor there, the tip goes
# nowhere (and the money is gone).
const TIP_COST := 800
const TIP_COOLDOWN_HOURS := 24.0  # a game day (5 real minutes on the default clock)
# Elections: every ELECTION_DAYS days at noon each ward elects its mayor.
# Votes = campaign money given in that ward since the last election, plus
# DISTRICT_VOTES for every district of the ward the family runs. The family
# with the most votes gets its own man in: he works for it until the next
# election and nobody can buy him away. No votes at all: an independent wins,
# open to bribes. Campaign money is spent either way.
const ELECTION_DAYS := 4
const ELECTION_HOUR := 12
const CAMPAIGN_STEP := 1000
const DISTRICT_VOTES := 1500
const MAYORS := [
	"Mayor Whitfield", "Mayor Delancey", "Mayor Ashcombe", "Mayor Pruitt", "Mayor Carraway",
	"Mayor Hollis", "Mayor Vanderhoff", "Mayor Thorne", "Mayor Ellery", "Mayor Kincaid",
]
const GOVERNORS := ["Governor Harland Pryce", "Governor Edmund Vale", "Governor Silas Brandt"]
const CHIEFS := [
	"Chief O'Malley", "Captain Brennan", "Chief Kowalski", "Captain Doyle",
	"Chief Harrigan", "Captain Rourke", "Chief Lindqvist", "Captain Mahoney",
	"Chief Sullivan", "Captain Novak", "Chief Fitzgerald", "Captain Keane",
	"Chief Callahan", "Captain Dunne", "Chief Petrovic", "Captain Quinn",
	"Chief Gallagher", "Captain Moran", "Chief Halloran", "Captain Byrne",
]


static func stats_of(type_id: String) -> Dictionary:
	return COP_STATS if type_id == "cop" else UNIT_TYPES[type_id]


# --- Gangster skills -----------------------------------------------------------
# Every gangster has four skills, 1 (green) to 5 (the best on the street):
#   Eyes      how far it sees, and from how far it recognises a rival
#   Shooting  how hard and how well it hits
#   Stealth   how close others must come to recognise it; less heat per kill
#   Talk      leans on businesses faster and gets cheaper bribes
# Hires come with random skills and cost more the better they are. Skills
# grow slowly with use. A veteran can be promoted once into a specialist,
# which lifts one skill past the normal cap and gives a title.
# All of a gangster's skill data is plain ints, floats and strings (see
# Unit.skill_state()), so it saves and travels over the network as is.
const SKILLS := ["eyes", "shooting", "stealth", "talk"]
const SKILL_NAMES := ["Eyes", "Shooting", "Stealth", "Talk"]
const EYES := 0
const SHOOTING := 1
const STEALTH := 2
const TALK := 3
const SKILL_MAX := 5  # cap for hiring and training
const SPECIAL_LEVEL := 7  # a specialist's signature skill

## Hiring price: the type's base cost plus this much per skill at each level,
## so one 5 costs far more than two 3s. A 1/1/1/1 thug costs $900; a
## 5/5/5/5 gunman about $9,400. (6x the 2026 prices, Yvo asked 2027-01-01.)
const SKILL_PRICE := [0, 0, 180, 480, 960, 1680]
## Which skills each type tends to be good at (rolled with an extra die).
const TYPE_TALENTS := {
	"thug": [TALK],
	"boss": [],
	"enforcer": [EYES, SHOOTING],
	"gunman": [SHOOTING, STEALTH],
	"hitman": [SHOOTING, STEALTH, EYES],
	"lookout": [EYES],
	"racketeer": [TALK],
}

## The hiring board: this many candidates wait at each family's HQ.
const BOARD_SIZE := 4  # one slot per entry of UNIT_ORDER
## Family reputation = businesses held + REP_PER_DISTRICT per district run.
## More reputation draws better recruits: the best skill a candidate can
## roll goes up at each threshold.
const REP_PER_DISTRICT := 5
const REP_TIERS := [0, 60, 180]  # skill cap 3, then 4, then 5
const REP_TIER_NAMES := ["Street crew", "Known outfit", "Feared family"]

## Experience needed to go from level L to L + 1 is XP_PER_LEVEL * L.
const XP_PER_LEVEL := 12.0
const XP_HIT := 1.0  # shooting, per hit landed
const XP_KILL := 4.0  # shooting, per kill
const XP_QUIET_KILL := 3.0  # stealth, per kill that doesn't make it wanted
const XP_SHOOK_OFF := 10.0  # stealth, when the police stop looking for it
const XP_EXTORT := 0.25  # talk, per second leaning on a business
const XP_SPOT := 3.0  # eyes, per enemy it picks out on its own
const XP_PATROL := 0.08  # eyes, per second walking the streets

## Promotion into a specialist.
const VETERAN_TOTAL := 15  # skills added up before a gangster can be promoted
const PROMOTE_COST := 800
const MAX_SPECIALISTS := 3  # per family, so they stay special
const SPECIALTIES := {
	"lookout": {"name": "Lookout", "skill": EYES, "blurb": "Eyes 7: sees and recognises rivals from much further"},
	"sharpshooter": {"name": "Sharpshooter", "skill": SHOOTING, "blurb": "Shooting 7 and a third more range"},
	"ghost": {"name": "Ghost", "skill": STEALTH, "blurb": "Stealth 7: hard to recognise, kills barely raise heat"},
	"fixer": {"name": "Fixer", "skill": TALK, "blurb": "Talk 7: fast rackets and bribes at half price"},
}
const SPECIALTY_ORDER := ["lookout", "sharpshooter", "ghost", "fixer"]
const SPECIALIST_HP := 1.25  # specialists are tougher too

## Wages. Every gangster but the boss draws pay once per in-game day: a
## share of what he would cost to hire with his current skills, so better
## (and better-trained) gangsters cost more to keep. Specialists draw extra.
## A family that can't pay everyone pays the cheapest first; each unpaid
## gangster may walk out.
const WAGE_SHARE := 0.27  # was 0.8 before prices went 6x: wages are 2x the old ones
const SPECIALIST_WAGE := 1.5
const QUIT_CHANCE := 0.5  # per unpaid gangster


static func wage_of(type_id: String, skills: Array, specialty := "") -> int:
	if type_id == "boss":
		return 0
	var w := hire_price(type_id, skills) * WAGE_SHARE
	if specialty != "":
		w *= SPECIALIST_WAGE
	if type_id == "hitman":
		w *= HITMAN_WAGE
	return maxi(5, int(round(w * econ / 5.0)) * 5)


# --- The hitman ------------------------------------------------------------------
# One hitman waits at every headquarters, apart from the hiring board (its
# slot is HITMAN_SLOT, key 5). He comes with every skill at least
# HITMAN_MIN_SKILL and Shooting at least HITMAN_MIN_SHOOTING, whatever the
# family's reputation. A family keeps one hitman at a time. Send him after a
# police chief or a rival boss and he takes his shot from long range: a hit
# on a chief or a boss does CONTRACT_DAMAGE times the damage.
const HITMAN_SLOT := 4  # recruit slot number; the board uses 0..BOARD_SIZE-1
const MAX_HITMEN := 1
const HITMAN_MIN_SKILL := 3
const HITMAN_MIN_SHOOTING := 4
const HITMAN_WAGE := 1.5  # on top of the normal share of his price
const HITMAN_REFRESH := 180.0  # seconds before a new hitman offers his services
const CONTRACT_DAMAGE := 1.5
const SNIPER_SHOT_TIME := 0.3  # how long the long shot's tracer stays up


## A long-range shot's chance to land: better shooters hit more often, and
## every shot is harder the further away the target is. Shooting 5 lands 85%
## of shots up close and 45% at full range; Shooting 4 lands 77% and 37%.
static func hit_chance(shooting: int, distance: float, reach: float) -> float:
	return clampf(0.45 + 0.08 * shooting - 0.4 * distance / maxf(reach, 1.0), 0.15, 0.95)


## A hitman's skills: experienced in everything, a crack shot.
static func roll_hitman_skills(rng: RandomNumberGenerator) -> Array:
	var out := []
	for k in SKILLS.size():
		var lo := HITMAN_MIN_SHOOTING if k == SHOOTING else HITMAN_MIN_SKILL
		out.append(rng.randi_range(lo, SKILL_MAX))
	return out


const FIRST_NAMES := [
	"Sal", "Vinnie", "Tony", "Frankie", "Joey", "Mickey", "Lou", "Carmine", "Paulie", "Benny",
	"Nicky", "Sonny", "Rocco", "Eddie", "Jimmy", "Angelo", "Tommy", "Gino", "Max", "Duke",
	"Bugsy", "Dutch", "Lucky", "Fats", "Rosa", "Stella", "Dot", "Nell", "Ida", "Bella", "Mae", "Vera",
]
const NICKNAMES := [
	"the Knife", "the Bull", "Two Guns", "the Ghost", "Fingers", "the Mouth", "Big", "Little",
	"the Weasel", "Ice", "the Priest", "Scarface", "the Hammer", "Slick", "the Fox", "Lefty",
]
const LAST_NAMES := [
	"Russo", "Esposito", "Romano", "Greco", "Marino", "Costa", "Ricci", "Bruno", "Galli", "Conti",
	"Moretti", "De Luca", "Barbieri", "Ferraro", "Lombardi", "Gallo", "O'Hara", "Malone", "Kelly",
	"Doyle", "Novak", "Kowalski", "Weiss", "Klein", "Rosen", "Levine", "Byrne", "Quinn",
]


## A name id packs first name, nickname (0 = none) and surname into 16 bits.
static func gangster_name(name_id: int) -> String:
	var first: String = FIRST_NAMES[(name_id >> 10) % FIRST_NAMES.size()]
	var nick: int = (name_id >> 5) & 31
	var last: String = LAST_NAMES[(name_id & 31) % LAST_NAMES.size()]
	if nick > 0 and nick <= NICKNAMES.size():
		return "%s \"%s\" %s" % [first, NICKNAMES[nick - 1], last]
	return "%s %s" % [first, last]


static func random_name_id(rng: RandomNumberGenerator) -> int:
	var nick := rng.randi_range(1, NICKNAMES.size()) if rng.randf() < 0.35 else 0
	return (rng.randi_range(0, FIRST_NAMES.size() - 1) << 10) | (nick << 5) | rng.randi_range(0, LAST_NAMES.size() - 1)


static func skill_cap_for_reputation(rep: int) -> int:
	var cap := 3
	for i in range(1, REP_TIERS.size()):
		if rep >= REP_TIERS[i]:
			cap = 3 + i
	return mini(cap, SKILL_MAX)


static func reputation_tier(rep: int) -> int:
	var tier := 0
	for i in REP_TIERS.size():
		if rep >= REP_TIERS[i]:
			tier = i
	return tier


## Random skills for a new face. Most are average; the type's talents get a
## second roll and keep the better one.
static func roll_skills(type_id: String, cap: int, rng: RandomNumberGenerator) -> Array:
	var out := []
	for k in SKILLS.size():
		var lvl := _roll(cap, rng)
		if TYPE_TALENTS[type_id].has(k):
			lvl = maxi(lvl, _roll(cap, rng))
		out.append(lvl)
	return out


static func _roll(cap: int, rng: RandomNumberGenerator) -> int:
	# Roughly bell-shaped between 1 and cap, so top skills are rare.
	return clampi(1 + int(floor((rng.randf() + rng.randf()) / 2.0 * cap)), 1, cap)


## Price of one hired guard; his daily wage is wage_of("guard", GUARD_SKILLS).
static func guard_price() -> int:
	return hire_price("guard", GUARD_SKILLS)


static func hire_price(type_id: String, skills: Array) -> int:
	var price: int = UNIT_TYPES[type_id]["cost"]
	for lvl in skills:
		price += SKILL_PRICE[clampi(lvl, 0, SKILL_PRICE.size() - 1)]
	return price


static func skill_total(skills: Array) -> int:
	var t := 0
	for lvl in skills:
		t += lvl
	return t


static func xp_to_next(level: int) -> float:
	return XP_PER_LEVEL * level


# Effect hooks. Other systems (fog of war, recognition, the police) read
# skills only through these, so balance lives here.

## Shooting: damage multiplier. 1 = 0.85x, 3 = 1.15x, 5 = 1.45x, 7 = 1.75x.
static func damage_mult(shooting: int) -> float:
	return 0.7 + 0.15 * shooting


## Eyes: how far beyond its weapon range a gangster notices enemies on its own.
## Attack modes: how readily a gangster picks a fight on his own. Orders
## (attack, attack-move) are always obeyed; the mode only changes what he
## does by himself. Every new gangster starts Cautious.
const MODE_EVASIVE := 0
const MODE_CAUTIOUS := 1
const MODE_AGGRESSIVE := 2
## aggro: share of the usual spotting reach at which he opens fire unasked
## (0 = never). leash: how far he chases a target he picked himself.
## on_the_move: also takes on rivals met while walking somewhere.
## flee: when shot (or, unarmed, when rivals come close) he runs instead.
const ATTACK_MODES := [
	{"name": "Evasive", "key": "mode_evasive", "aggro": 0.0, "leash": 0.0, "on_the_move": false, "flee": true,
		"tip": "Avoids fights: doesn't shoot on his own, runs when shot, stays inside a building rather than stepping out. Good for racketeers, lookouts and the wounded."},
	{"name": "Cautious", "key": "mode_cautious", "aggro": 1.0, "leash": 320.0, "on_the_move": false, "flee": false,
		"tip": "Fights when he has to: shoots rivals near him while standing, fights back, but doesn't chase far and keeps walking when he has somewhere to go."},
	{"name": "Aggressive", "key": "mode_aggressive", "aggro": 1.5, "leash": 600.0, "on_the_move": true, "flee": false,
		"tip": "Looks for trouble: spots fights from further away, takes on rivals met on the way and chases them a long way. For assaults and ambushes."},
]
## How far an evasive gangster runs from whoever shot at him.
const FLEE_DISTANCE := 220.0
## The computer switches its own crew to Evasive below this share of health.
const AI_WOUNDED := 0.35


static func aggro_range(eyes: int) -> float:
	return 60.0 + 30.0 * eyes


## Eyes: how far a gangster sees (for fog of war). 3 = 400, 5 = 520, 7 = 640.
static func sight_range(eyes: int) -> float:
	return 220.0 + 60.0 * eyes


## How close a watcher with `eyes` must be to tell that a figure with
## `stealth` is a rival gangster (or a bought chief, stealth 1) rather than
## someone walking the street. Never less than arm's length.
static func recognise_range(eyes: int, stealth: int) -> float:
	return maxf(50.0, 90.0 + 45.0 * eyes - 30.0 * stealth)


## Eyes: how far a gangster picks rival gangsters out of the crowd, as a
## share of its type's `spot` range. 1 = 0.8x, 3 = 1x, 5 = 1.2x, 7 = 1.4x.
static func spot_mult(eyes: int) -> float:
	return 0.7 + 0.1 * eyes


## Stealth: how much closer than usual a watcher has to come to make this
## gangster out. 1 = 1.1x, 3 = 1x, 5 = 0.9x, 7 = 0.8x.
static func hidden_mult(stealth: int) -> float:
	return clampf(1.15 - 0.05 * stealth, 0.6, 1.1)


## Stealth: share of the normal heat a kill adds. 1 = 100%, 5 = 40%, 7 = 10%.
static func heat_mult(stealth: int) -> float:
	return clampf(1.15 - 0.15 * stealth, 0.1, 1.0)


## Stealth: how far a cop spots this gangster when it is wanted.
static func cop_sight_vs(stealth: int) -> float:
	return COP_SIGHT * clampf(1.2 - 0.1 * stealth, 0.5, 1.1)


## Talk: how hard a gangster leans on a business. 1 = 0.85x, 5 = 1.45x.
static func extort_mult(talk: int) -> float:
	return 0.7 + 0.15 * talk


## Talk: share of the bribe price paid, using the best talker the family has
## inside that precinct. 1 = 100%, 5 = 60%, Fixer = 50%.
static func bribe_mult(best_talk: int) -> float:
	if best_talk <= 0:
		return 1.0
	return clampf(1.1 - 0.1 * best_talk, 0.5, 1.0)


## Co-op. Allies can call each other to a spot on the map (V) and hand each
## other money (M). Computer allies answer calls with spare crew, help defend
## an ally's HQ, and bail out an ally who runs dry.
const PING_TIME := 4.0  # seconds a call stays on the map
const PING_COOLDOWN := 2.0
const GIFT_AMOUNT := 500
# Computer family difficulty, picked in the lobby. Easy families mind their
# own rackets and only fight back; Medium ones raid rivals they find; Hard
# ones hire more, move in bigger crews, hunt rival gangsters they spot and
# go for rival headquarters early.
#   think: seconds between decisions   queue: hires waiting at the HQ
#   wages: share of a day's takings the wage bill may eat   army: most gangsters kept
#   crew: gangsters per takeover crew   rivals: lean on rivals' businesses
#   rival_bonus: extra wish to take a rival's business over a free one
#   hunt: how close a spotted rival gangster must be to send idle crew after him (0 = never)
#   all_in: army size to storm a known rival HQ (0 = never)   all_in_after: not before (s)
#   crew_mode: attack mode of its fighters at home; crews sent to attack go Aggressive
#   on Medium and Hard (lookouts, racketeers and the wounded go Evasive on every level)
const AI_LEVELS := [
	{"name": "Easy", "think": 2.0, "queue": 1, "wages": 0.3, "army": 10, "crew": 2, "rivals": false, "guard_spots": 0, "guards": 0,
		"rival_bonus": 0.0, "hunt": 0.0, "all_in": 0, "all_in_after": 0.0, "crew_mode": MODE_CAUTIOUS,
		"tip": "Builds its rackets quietly and hardly ever attacks; only fights back."},
	{"name": "Medium", "think": 1.0, "queue": 2, "wages": 0.5, "army": 40, "crew": 2, "rivals": true, "guard_spots": 3, "guards": 1,
		"rival_bonus": 0.0, "hunt": 350.0, "all_in": 22, "all_in_after": 360.0, "crew_mode": MODE_CAUTIOUS,
		"tip": "Takes rival businesses and attacks rival crews it runs into."},
	{"name": "Hard", "think": 0.6, "queue": 3, "wages": 0.8, "army": 99, "crew": 3, "rivals": true, "guard_spots": 6, "guards": 2,
		"rival_bonus": 25.0, "hunt": 900.0, "all_in": 12, "all_in_after": 180.0, "crew_mode": MODE_AGGRESSIVE,
		"tip": "Hires more, hunts rival crews, steals businesses and storms headquarters early."},
]
const DEFAULT_AI_LEVEL := 1

## Lobby choice: whether every building shows what it earns, or only once
## one of our gangsters has been close enough to find out (the computer
## families always know).
const EARNINGS_VIEWS := [
	{"name": "Shown", "tip": "Every building shows what it earns an hour."},
	{"name": "Hidden until scouted", "tip": "A building's earnings show as $? until one of your gangsters has been close by. A Lookout finds out from much further away."},
]
const DEFAULT_EARNINGS_VIEW := 0
const EARNINGS_SCOUT := 110.0  # any gangster this close learns what a building earns
const EARNINGS_SCOUT_LOOKOUT := 360.0  # a Lookout reads it from about a block away

const AI_GIFT_RICH := 2500  # a computer ally with this much helps out...
const AI_GIFT_POOR := 300  # ...an ally down to this much
const AI_GIFT_EVERY := 60.0  # at most once a minute
const AI_PING_ANSWER := 0.5  # share of its crew a computer ally sends
const ALLY_HELP_RADIUS := 1400.0  # computer allies defend HQs this close


# --- How to win ---------------------------------------------------------------
# Each way to win is switched on or off in the lobby, and the ones with a
# target get it picked there too. Several can be on at once: the first one
# met ends the war. Even with Last family standing off, a side with no rival
# family left wins, since there is nobody left to beat.
const WIN_LAST := 0
const WIN_CONTROL := 1
const WIN_FORTUNE := 2
const WIN_GODFATHER := 3
const WIN_CONDITIONS := [
	{"name": "Last family standing", "targets": [],
		"hint": "Kill every rival boss. A family whose boss dies is out."},
	{"name": "City control", "targets": [50, 60, 75, 100], "default": 100,
		"hint": "Your side controls this share of the city's districts."},
	{"name": "Fortune", "targets": [50000, 100000, 250000], "default": 100000,
		"hint": "Your side holds this much cash (allies add up)."},
	{"name": "Godfather by date", "targets": [1, 2, 4], "default": 2,
		"hint": "Highest score when this many weeks have passed. Score = cash + $1,000 per reputation point, allies added up. The weekly newspaper prints the race."},
]
## Godfather score: cash plus this much per reputation point (a point per
## business held, five per district).
const SCORE_PER_REPUTATION := 1000


## The lobby's starting rules: Last family standing and taking the whole city,
## as before win conditions could be picked.
static func default_win_rules() -> Dictionary:
	var on := [true, true, false, false]
	var target := []
	for c in WIN_CONDITIONS:
		target.append(c.get("default", 0))
	return {"on": on, "target": target}


## How a target reads in the lobby and on screen.
static func win_target_text(i: int, value: int) -> String:
	match i:
		WIN_CONTROL:
			return "%d%% of districts" % value
		WIN_FORTUNE:
			return "$%s" % money_text(value)
		WIN_GODFATHER:
			return "after %d week%s" % [value, "" if value == 1 else "s"]
	return ""


## 100000 -> "100,000".
static func money_text(value: int) -> String:
	var s := str(absi(value))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if value < 0 else "") + s + out


## Kill marks. Where someone dies, a white circle stays on the ground for a
## day on the city clock, fading as it gets older, so you can see where the
## fighting is. Everyone sees every mark (bodies get found).
const KILL_MARK_HOURS := 24.0  # in-game hours a mark stays on the ground
const KILL_MARK_RADIUS := 12.0
