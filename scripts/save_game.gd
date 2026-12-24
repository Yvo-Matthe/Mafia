class_name SaveGame
extends RefCounted
## Saved matches on disk: a quick save (F5 / F9) and three numbered slots,
## kept as JSON files in the saves folder inside the game folder (see
## GamePaths; next to Mafia.exe on Windows).
##
## A save holds everything the host simulates: money, every business and
## district, headquarters and their recruit queues, every gangster and cop
## with its orders and heat, the jail and the police payroll. Loading starts
## a fresh copy of the same city and puts all of that back. Online matches
## can be saved by the host; loading one plays it on this computer, with the
## computer running the families other players had.

const VERSION := 1
const SLOTS := ["quick", "1", "2", "3"]


static func slot_label(slot: String) -> String:
	return "Quick save" if slot == "quick" else "Slot %s" % slot


static func path(slot: String) -> String:
	return GamePaths.saves_dir().path_join(slot + ".json")


static func exists(slot: String) -> bool:
	return FileAccess.file_exists(path(slot))


## Returns "" on success, otherwise what went wrong.
static func write(slot: String, data: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(GamePaths.saves_dir())
	data["version"] = VERSION
	data["saved_at"] = Time.get_datetime_string_from_system(false, true)
	# Write next to the old save first so a crash can't leave a half file.
	var tmp := path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "Could not write the save (error %d)" % FileAccess.get_open_error()
	f.store_string(JSON.stringify(data))
	f.close()
	var err := DirAccess.rename_absolute(tmp, path(slot))
	if err != OK:
		return "Could not write the save (error %d)" % err
	return ""


## The saved match, or an empty dictionary if the slot is empty or unreadable.
static func read(slot: String) -> Dictionary:
	if not exists(slot):
		return {}
	var text := FileAccess.get_file_as_string(path(slot))
	var data = JSON.parse_string(text)
	if not data is Dictionary or int(data.get("version", 0)) != VERSION:
		return {}
	return data


## One line for a slot button: when, who, how long in, how much cash.
static func describe(slot: String) -> String:
	if not exists(slot):
		return "%s: empty" % slot_label(slot)
	var d := read(slot)
	if d.is_empty():
		return "%s: unreadable (made by another version)" % slot_label(slot)
	var f := int(d["local_family"])
	var t := int(d["match_time"])
	return "%s: %s  ·  %s  ·  %d:%02d in  ·  $%d" % [
		slot_label(slot), str(d["saved_at"]).replace("T", " ").left(16),
		family_short(d, f), t / 60, t % 60, int(d["money"][f])]


## Start the saved match: set up the seats it had and load the match scene,
## which picks the rest up from Net.pending_load.
static func start(tree: SceneTree, data: Dictionary) -> void:
	upgrade(data)
	tree.paused = false
	Net.leave()
	Net.slots = []
	var me := int(data["local_family"])
	for i in GameData.MAX_FAMILIES:
		var kind: String = data["kinds"][i]
		if kind == "human":
			kind = "human" if i == me else "ai"
		var slot := {"kind": kind, "team": int(data["slot_teams"][i]), "peer": 1 if i == me else 0}
		slot.merge(style_of(data, i))
		Net.slots.append(slot)
	Net.local_family = me
	Net.pending_load = data
	tree.change_scene_to_file("res://scenes/main.tscn")


## Saves from before six families had four of everything, and the police
## were family 4: pad every per-family list with empty seats and move the
## cops to GameData.POLICE.
static func upgrade(data: Dictionary) -> void:
	var old: int = data["kinds"].size()
	if old >= GameData.MAX_FAMILIES:
		return
	var pads := {"kinds": "closed", "teams": -1, "eliminated": true, "money": 0, "dirty": 0,
		"savings": 0, "boss_dead": false, "known_hqs": 0, "hq_burned": false, "hqs": null}
	for key in pads:
		if data.has(key):
			while data[key].size() < GameData.MAX_FAMILIES:
				data[key].append(pads[key])
	while data["slot_teams"].size() < GameData.MAX_FAMILIES:
		data["slot_teams"].append(data["slot_teams"].size())
	for u in data["units"]:
		if int(u["family"]) == old:
			u["family"] = GameData.POLICE


## A seat's name, colour and boss name as saved; older saves get the defaults.
static func style_of(data: Dictionary, i: int) -> Dictionary:
	var out := Net.default_style(i)
	var styles = data.get("styles", [])
	if styles is Array and i < styles.size() and styles[i] is Dictionary:
		out["name"] = GameData.clean_name(str(styles[i].get("name", "")))
		out["color"] = clampi(int(styles[i].get("color", i)), 0, GameData.PALETTE.size() - 1)
		out["boss"] = GameData.clean_name(str(styles[i].get("boss", "")))
	return out


static func family_short(data: Dictionary, f: int) -> String:
	var n: String = style_of(data, f)["name"]
	return n if n != "" else GameData.DEFAULT_SHORT[f]


static func vec(v: Vector2) -> Array:
	return [v.x, v.y]


static func to_vec(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))
