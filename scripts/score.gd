class_name Score
extends RefCounted
## What each family did over the match, for the score screen at the end.
##
## The host keeps the tallies (add/add_type) and sends the finished table to
## everyone when the match ends. To count something new, call add() where it
## happens and give it a line in ROWS: nothing else needs to change.

## The lines of the score table, top to bottom. "key" is a tally from add();
## "live" lines are read from the city when the table is made (see _live);
## "types" lines list a breakdown from add_type() one line per unit type.
const ROWS := [
	{"key": "points", "label": "Score", "live": true, "bold": true},
	{"header": "Money"},
	{"key": "clean", "label": "Earned legit", "money": true},
	{"key": "dirty", "label": "Earned illegal", "money": true},
	{"key": "laundered", "label": "Laundered", "money": true},
	{"key": "worth", "label": "Money at the end", "live": true, "money": true},
	{"header": "Turf"},
	{"key": "owned", "label": "Buildings owned", "live": true},
	{"key": "protected", "label": "Paying protection", "live": true},
	{"key": "rackets", "label": "Rackets running", "live": true},
	{"key": "districts", "label": "Districts held", "live": true},
	{"key": "takeovers", "label": "Takeovers"},
	{"key": "taken_from_rivals", "label": "  of them from rivals"},
	{"key": "lost", "label": "Buildings lost"},
	{"header": "Police"},
	{"key": "bribes", "label": "Bribes paid"},
	{"key": "bribe_spent", "label": "Spent on bribes", "money": true},
	{"key": "arrested", "label": "Crew arrested"},
	{"key": "security_seized", "label": "Seized by State Security", "money": true},
	{"header": "Fights"},
	{"key": "kills", "label": "Kills", "types": "kills"},
	{"key": "deaths", "label": "Deaths", "types": "deaths"},
	{"key": "hired", "label": "Hired", "types": "hired"},
]

## Points for the Score line (Claude's pick; tune freely).
const POINTS := {
	"per_dollar_earned": 0.01,  # 1 point per $100 earned, legit or not
	"owned": 20, "protected": 5, "rackets": 30, "districts": 50,
	"takeovers": 10, "kills": 5, "deaths": -3,
}

## Unit kinds in the order the breakdowns list them.
const TYPE_ORDER := ["boss", "hitman", "gunman", "enforcer", "thug", "lookout", "racketeer", "guard",
	"sharpshooter", "ghost", "fixer", "veteran_lookout", "cop", "chief"]

var fam: Array = []


func _init() -> void:
	reset()


func reset() -> void:
	fam = []
	for f in GameData.MAX_FAMILIES:
		fam.append({})


func add(f: int, key: String, n := 1) -> void:
	if f < 0 or f >= fam.size() or n == 0:
		return
	fam[f][key] = int(fam[f].get(key, 0)) + n


## A tally broken down by unit kind (kills, deaths, hired): also adds to key.
func add_type(f: int, key: String, kind: String, n := 1) -> void:
	if f < 0 or f >= fam.size():
		return
	add(f, key, n)
	var by: Dictionary = fam[f].get(key + "_by", {})
	by[kind] = int(by.get(kind, 0)) + n
	fam[f][key + "_by"] = by


func get_n(f: int, key: String) -> int:
	return int(fam[f].get(key, 0))


## The kind a unit counts as: its speciality once promoted, else its type.
static func kind_of(u) -> String:
	if u.get("family") == GameData.POLICE:
		return "cop"
	var sp: String = u.get("specialty") if u.get("specialty") != null else ""
	if sp == "lookout":
		return "veteran_lookout"
	return sp if sp != "" else String(u.get("type_id"))


static func kind_label(kind: String, n: int) -> String:
	var one := kind.capitalize()
	if GameData.UNIT_TYPES.has(kind):
		one = GameData.UNIT_TYPES[kind]["name"]
	elif kind == "veteran_lookout":
		one = "Lookout (veteran)"
	elif GameData.SPECIALTIES.has(kind):
		one = GameData.SPECIALTIES[kind]["name"]
	elif kind == "cop":
		one = "Cop"
	elif kind == "chief":
		one = "Police chief"
	if n == 1:
		return one
	if one == "Boss":
		return "Bosses"
	if one == "Police chief":
		return "Police chiefs"
	if one.ends_with("man"):
		return one.substr(0, one.length() - 3) + "men"
	if one.ends_with(")"):
		return one.replace("Lookout", "Lookouts")
	return one + "s"


func pack() -> Array:
	return fam.duplicate(true)


func unpack(a) -> void:
	reset()
	if a is Array:
		for f in mini(a.size(), fam.size()):
			if a[f] is Dictionary:
				for k in a[f]:
					var v = a[f][k]
					if v is Dictionary:
						var by := {}
						for t in v:
							by[String(t)] = int(v[t])
						fam[f][String(k)] = by
					else:
						fam[f][String(k)] = int(v)


## Numbers read from the city right now (what each family holds at the end).
func _live(main, f: int) -> Dictionary:
	var owned: int = main.businesses_held(f, true)
	var d := {
		"owned": owned,
		"protected": main.businesses_held(f) - owned,
		"rackets": main.operations_of(f),
		"districts": main.districts_owned(f),
		"worth": main.money[f] + main.dirty[f] + main.savings[f],
	}
	var pts := (get_n(f, "clean") + get_n(f, "dirty")) * POINTS["per_dollar_earned"]
	for k in POINTS:
		if k != "per_dollar_earned":
			pts += POINTS[k] * (d[k] if d.has(k) else get_n(f, k))
	d["points"] = maxi(0, roundi(pts))
	return d


## Host side: the finished table, one entry per family that played:
## {family, values: {key: int}, types: {key: {kind: int}}}. Sent as-is online.
func table(main) -> Array:
	var out := []
	for f in main.active_families():
		var vals: Dictionary = _live(main, f)
		var types := {}
		for r in ROWS:
			if not r.has("key") or r.get("live", false):
				continue
			vals[r["key"]] = get_n(f, r["key"])
			if r.has("types"):
				types[r["key"]] = fam[f].get(r["types"] + "_by", {}).duplicate()
		out.append({"family": f, "eliminated": bool(main.eliminated[f]), "values": vals, "types": types})
	return out


## Plain-text table for test output.
static func table_text(t: Array) -> String:
	var lines := []
	for e in t:
		var parts := []
		for r in ROWS:
			if r.has("key"):
				parts.append("%s=%d" % [r["key"], int(e["values"].get(r["key"], 0))])
		for k in e["types"]:
			var by: Dictionary = e["types"][k]
			if not by.is_empty():
				parts.append("%s_by=%s" % [k, JSON.stringify(by)])
		lines.append("%s: %s" % [GameData.FAMILY_SHORT[e["family"]], " ".join(parts)])
	return "\n".join(lines)
