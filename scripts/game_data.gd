class_name GameData
extends RefCounted
## Tuning constants and static data for a match. Change balance here.

# The city is a grid of blocks; every 2 x 2 blocks form one named district.
const BLOCK := Vector2(380, 320)
const STREET := 80.0
const COLS := 16  # blocks across
const ROWS := 12  # blocks down
const DISTRICT_SPAN := 2  # blocks per district side
const DISTRICT_COLS := 8  # COLS / DISTRICT_SPAN
const DISTRICT_ROWS := 6  # ROWS / DISTRICT_SPAN
const WORLD_SIZE := Vector2(COLS * BLOCK.x + (COLS + 1) * STREET, ROWS * BLOCK.y + (ROWS + 1) * STREET)

const MAX_FAMILIES := 4
const NEUTRAL := -1
## Family index used by the police. They belong to no team.
const POLICE := 4

const START_MONEY := 900  # no starting turf, so a little more cash
const INCOME_INTERVAL := 3.0  # seconds between payouts
const HQ_INCOME := 25  # paid every interval while the HQ stands
const POP_CAP := 30
const QUEUE_MAX := 5

const FAMILY_NAMES := ["The Corrado Family", "The Moretti Family", "The Bellini Family", "The Vitale Family"]
const FAMILY_SHORT := ["Corrado", "Moretti", "Bellini", "Vitale"]
const FAMILY_COLORS := [
	Color(0.30, 0.56, 0.96), Color(0.92, 0.26, 0.24),
	Color(0.30, 0.80, 0.42), Color(0.95, 0.74, 0.20),
]

const UNIT_ORDER := ["thug", "enforcer", "hitman", "lookout"]
const UNIT_TYPES := {
	"thug": {
		"name": "Thug", "letter": "T", "cost": 150, "build_time": 3.0,
		"hp": 80.0, "damage": 8.0, "range": 40.0, "cooldown": 0.8,
		"speed": 115.0, "radius": 10.0, "spot": 150.0,
	},
	"enforcer": {
		"name": "Enforcer", "letter": "E", "cost": 300, "build_time": 5.0,
		"hp": 230.0, "damage": 14.0, "range": 45.0, "cooldown": 1.0,
		"speed": 82.0, "radius": 13.0, "spot": 130.0,
	},
	"hitman": {
		"name": "Hitman", "letter": "H", "cost": 450, "build_time": 6.0,
		"hp": 70.0, "damage": 32.0, "range": 170.0, "cooldown": 1.6,
		"speed": 95.0, "radius": 9.0, "spot": 260.0,
	},
	# A sharp-eyed runner: weak in a fight, but picks rival gangsters out of
	# the crowd from far off and finds hidden headquarters.
	"lookout": {
		"name": "Lookout", "letter": "L", "cost": 100, "build_time": 2.5,
		"hp": 45.0, "damage": 4.0, "range": 35.0, "cooldown": 1.0,
		"speed": 135.0, "radius": 9.0, "spot": 420.0,
	},
}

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
const CIVILIANS := 1000  # passers-by walking the streets (drawn locally)

# --- Day and night ----------------------------------------------------------------
# The city clock runs at the clock speed picked in the lobby, in game minutes
# per real second: at 1 an hour takes a real minute and a day 24 minutes; at
# 2 an hour takes 30 seconds; at 0.5 two minutes. Matches start in the
# morning. At night everyone sees less far, and the streets empty out. Every
# Sunday at midnight the newspaper sums up the week.
const CLOCK_SPEEDS := [0.5, 1.0, 2.0]
const DEFAULT_CLOCK_SPEED := 1
const WEEKDAYS := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
const NEWSPAPER := "The City Gazette"
const START_HOUR := 8.0
const NIGHT_SIGHT := 0.65  # spot ranges are this much shorter at night
const CHIEF_OFFICE_HOURS := Vector2(7.0, 19.0)  # leaves home, leaves the office
const CHIEF_SPEED := 70.0
const BRIBE_REACH := 110.0  # one of our crew must be this close to the chief
const CHIEF_HP := 120.0
const HEAT_PER_CHIEF_KILL := 4.0  # on top of being wanted for shooting at him
const CHIEF_REPLACE_TIME := 90.0  # seconds before a new chief takes office

# --- Prison -----------------------------------------------------------------------
# Arrested gangsters sit in the city prison, then walk home from its gate.
# A gangster of ours standing at the gate can bail them all out early.
const PRISON_CROSSING := Vector2i(8, 6)  # the street crossing it stands on
const BAIL_COST := 250  # per gangster
const PRISON_REACH := 140.0

# --- Rackets -----------------------------------------------------------------
# Crew standing at a business lean on it. A free business starts paying
# protection once its meter is full; a rival's has to be drained first.
# A business under your protection can then be taken over for cash, which
# makes it pay its full takings instead of a cut.
const EXTORT_RATE := 12.0  # meter points per second per gangster
const MAX_EXTORTERS := 3  # more crew than this doesn't lean any harder
const OWNED_DRAIN_FACTOR := 0.5  # a taken-over business resists twice as long
const EXTORT_ZONE := 34.0  # how far from the walls crew still counts
const PROTECTION_SHARE := 0.4  # cut of the takings a protected business pays
const TAKEOVER_PRICE := 30  # takeover costs this many times the takings
const DISTRICT_MAJORITY := 0.5  # hold more than this share to run a district

# Takings are paid every INCOME_INTERVAL by a business you own (protection
# pays PROTECTION_SHARE of it), before the district's wealth multiplier.
const BUSINESS_TYPES := {
	"barber": {"name": "Barber", "letter": "Br", "takings": 2, "color": Color(0.55, 0.62, 0.70)},
	"bakery": {"name": "Bakery", "letter": "Bk", "takings": 3, "color": Color(0.80, 0.66, 0.44)},
	"laundry": {"name": "Laundry", "letter": "Ld", "takings": 3, "color": Color(0.50, 0.70, 0.78)},
	"grocer": {"name": "Grocer", "letter": "Gr", "takings": 3, "color": Color(0.48, 0.70, 0.40)},
	"diner": {"name": "Diner", "letter": "Dn", "takings": 4, "color": Color(0.82, 0.44, 0.40)},
	"pawn": {"name": "Pawn Shop", "letter": "Pw", "takings": 5, "color": Color(0.70, 0.60, 0.30)},
	"pool": {"name": "Pool Hall", "letter": "Pl", "takings": 5, "color": Color(0.30, 0.60, 0.42)},
	"bar": {"name": "Bar", "letter": "Ba", "takings": 6, "color": Color(0.66, 0.40, 0.24)},
	"restaurant": {"name": "Restaurant", "letter": "Rs", "takings": 7, "color": Color(0.72, 0.30, 0.34)},
	"warehouse": {"name": "Warehouse", "letter": "Wh", "takings": 8, "color": Color(0.46, 0.44, 0.40)},
	"hotel": {"name": "Hotel", "letter": "Ht", "takings": 9, "color": Color(0.60, 0.52, 0.70)},
	"speakeasy": {"name": "Speakeasy", "letter": "Sp", "takings": 10, "color": Color(0.58, 0.34, 0.58)},
	"bookie": {"name": "Bookmaker", "letter": "Bm", "takings": 11, "color": Color(0.36, 0.52, 0.30)},
	"nightclub": {"name": "Nightclub", "letter": "Nc", "takings": 12, "color": Color(0.80, 0.30, 0.62)},
	"casino": {"name": "Casino", "letter": "Cs", "takings": 16, "color": Color(0.90, 0.72, 0.24)},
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
# interval to whoever runs the district; `mix` names an entry of MIXES.
# The poorer neighbourhoods sit at the edges, the money in the middle.
const DISTRICTS := [
	# Row 1 (north)
	{"name": "Little Italy", "wealth": 0.9, "bonus": 10, "mix": "italian"},
	{"name": "Garment District", "wealth": 1.0, "bonus": 12, "mix": "garment"},
	{"name": "Chinatown", "wealth": 1.0, "bonus": 14, "mix": "chinatown"},
	{"name": "North End", "wealth": 0.9, "bonus": 10, "mix": "homes"},
	{"name": "Theater District", "wealth": 1.2, "bonus": 16, "mix": "nightlife"},
	{"name": "Hell's Kitchen", "wealth": 0.9, "bonus": 12, "mix": "slum"},
	{"name": "Fish Market", "wealth": 1.0, "bonus": 14, "mix": "docks"},
	{"name": "The Docks", "wealth": 1.2, "bonus": 20, "mix": "docks"},
	# Row 2
	{"name": "Bowery", "wealth": 0.8, "bonus": 12, "mix": "slum"},
	{"name": "Lower East Side", "wealth": 0.8, "bonus": 10, "mix": "homes"},
	{"name": "Mulberry Bend", "wealth": 0.9, "bonus": 12, "mix": "italian"},
	{"name": "Printing House Row", "wealth": 1.0, "bonus": 12, "mix": "garment"},
	{"name": "Gaslight Square", "wealth": 1.2, "bonus": 16, "mix": "nightlife"},
	{"name": "Union Square", "wealth": 1.1, "bonus": 14, "mix": "homes"},
	{"name": "Canal Street", "wealth": 1.0, "bonus": 12, "mix": "chinatown"},
	{"name": "Meatpacking", "wealth": 0.9, "bonus": 12, "mix": "industry"},
	# Row 3
	{"name": "Five Points", "wealth": 0.8, "bonus": 12, "mix": "slum"},
	{"name": "Old Town", "wealth": 1.0, "bonus": 14, "mix": "italian"},
	{"name": "Midtown", "wealth": 1.2, "bonus": 16, "mix": "uptown"},
	{"name": "Casino Row", "wealth": 1.5, "bonus": 25, "mix": "casino"},
	{"name": "Financial District", "wealth": 1.4, "bonus": 22, "mix": "finance"},
	{"name": "City Hall", "wealth": 1.3, "bonus": 20, "mix": "finance"},
	{"name": "Rail Yards", "wealth": 0.9, "bonus": 12, "mix": "industry"},
	{"name": "Tenderloin", "wealth": 0.9, "bonus": 14, "mix": "nightlife"},
	# Row 4
	{"name": "Kerry Patch", "wealth": 0.8, "bonus": 10, "mix": "homes"},
	{"name": "Market Street", "wealth": 1.0, "bonus": 14, "mix": "garment"},
	{"name": "Uptown", "wealth": 1.3, "bonus": 20, "mix": "uptown"},
	{"name": "The Strip", "wealth": 1.5, "bonus": 25, "mix": "casino"},
	{"name": "Park Avenue", "wealth": 1.4, "bonus": 22, "mix": "uptown"},
	{"name": "Jazz Alley", "wealth": 1.1, "bonus": 16, "mix": "nightlife"},
	{"name": "Gasworks", "wealth": 0.8, "bonus": 10, "mix": "industry"},
	{"name": "Coney Strip", "wealth": 1.1, "bonus": 16, "mix": "nightlife"},
	# Row 5
	{"name": "Brickyards", "wealth": 0.8, "bonus": 10, "mix": "industry"},
	{"name": "Ironworks", "wealth": 0.9, "bonus": 12, "mix": "industry"},
	{"name": "Greek Town", "wealth": 1.0, "bonus": 12, "mix": "italian"},
	{"name": "Riverside", "wealth": 1.2, "bonus": 16, "mix": "homes"},
	{"name": "Bayview", "wealth": 1.1, "bonus": 14, "mix": "uptown"},
	{"name": "Southside", "wealth": 0.9, "bonus": 12, "mix": "slum"},
	{"name": "Polish Hill", "wealth": 0.9, "bonus": 10, "mix": "homes"},
	{"name": "Stockyards", "wealth": 0.9, "bonus": 12, "mix": "industry"},
	# Row 6 (south)
	{"name": "Waterfront", "wealth": 1.1, "bonus": 18, "mix": "docks"},
	{"name": "Shipyards", "wealth": 1.0, "bonus": 14, "mix": "docks"},
	{"name": "Back of the Yards", "wealth": 0.8, "bonus": 10, "mix": "slum"},
	{"name": "Little Dublin", "wealth": 0.9, "bonus": 12, "mix": "homes"},
	{"name": "Boardwalk", "wealth": 1.2, "bonus": 18, "mix": "casino"},
	{"name": "Red Hook", "wealth": 1.0, "bonus": 14, "mix": "docks"},
	{"name": "Cannery Row", "wealth": 0.9, "bonus": 12, "mix": "industry"},
	{"name": "Harlem Heights", "wealth": 0.9, "bonus": 10, "mix": "nightlife"},
]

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
const COP_COLOR := Color(0.20, 0.30, 0.62)
const HEAT_PER_KILL := 1.0
const HEAT_PER_COP_KILL := 2.0
const HEAT_DECAY := 1.0 / 90.0  # heat lost per second: one kill cools off in 90 s
const WANTED_HEAT := 3.0  # kills (minus cool-off) before the police search for a gangster
const HUNT_HEAT := 5.0  # kills before they hunt it down wherever it goes
const HUNTERS_WANTED := 2  # cops sent after a wanted gangster
const HUNTERS_HUNTED := 4  # cops sent after a hunted one
const PATROLS := 12  # foot patrols walking the beat, one per precinct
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
const PRECINCT_COLS := 4  # DISTRICT_COLS / PRECINCT_SPAN
const PRECINCT_ROWS := 3  # DISTRICT_ROWS / PRECINCT_SPAN
const BRIBE_COST := 600
const OUTBID_FACTOR := 2  # buying a rival's chief costs this many times more
const BRIBE_TIME := 180.0  # seconds the chief stays bought
const GRUDGE_TIME := 90.0  # a chief won't take money from cop shooters for this long
const CHIEFS := [
	"Chief O'Malley", "Captain Brennan", "Chief Kowalski", "Captain Doyle",
	"Chief Harrigan", "Captain Rourke", "Chief Lindqvist", "Captain Mahoney",
	"Chief Sullivan", "Captain Novak", "Chief Fitzgerald", "Captain Keane",
]


static func stats_of(type_id: String) -> Dictionary:
	return COP_STATS if type_id == "cop" else UNIT_TYPES[type_id]
