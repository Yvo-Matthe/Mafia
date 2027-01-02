extends Node
## Autoload. Holds the match setup (who sits in each family's seat) and how
## this copy of the game takes part (alone, hosting or joining) across the
## change from the menu scene to the match scene.

enum Mode { SINGLE, HOST, CLIENT }

const DEFAULT_PORT := 7777
const MAX_CLIENTS := GameData.MAX_FAMILIES - 1

## One seat per family: {kind: "human" | "ai" | "open" | "closed", team, peer,
## name, color, boss}. A human seat's peer is that player's multiplayer id (the
## host is 1). name is the family name ("" = the default), color an index into
## GameData.PALETTE and boss the boss's name ("" = a random one).
var slots: Array = []
var mode := Mode.SINGLE
var local_family := 0
var autoplay := false
## Picked by the host for each match; decides where every headquarters stands.
var match_seed := 0
## Police difficulty, an index into GameData.DIFFICULTIES.
var difficulty := 1
## Computer family difficulty, an index into GameData.AI_LEVELS.
var ai_level := GameData.DEFAULT_AI_LEVEL
## Index into GameData.EARNINGS_VIEWS: 1 = earnings hidden until scouted.
var earnings_view := GameData.DEFAULT_EARNINGS_VIEW
## Lobby options: State Police troopers, State Security agents.
var state_police := false
var state_security := false


## Both state options in one number for the lobby and start RPCs.
func state_bits() -> int:
	return (1 if state_police else 0) | (2 if state_security else 0)


func set_state_bits(bits: int) -> void:
	state_police = bits & 1 != 0
	state_security = bits & 2 != 0
## Index into GameData.MAP_SIZES.
var map_size := GameData.DEFAULT_MAP_SIZE
## Index into GameData.CLOCK_SPEEDS.
var clock_speed := GameData.DEFAULT_CLOCK_SPEED
## Which ways to win are on, and their targets: {on: [bool], target: [int]},
## indexed like GameData.WIN_CONDITIONS.
var win_rules: Dictionary = GameData.default_win_rules()
## Shown on the menu after a match ends or a connection drops.
var status_message := ""
## Set once every other player's match scene has finished loading.
var loaded_peers := {}
## A saved match (see SaveGame) for the next match scene to restore, or empty.
var pending_load := {}


func _ready() -> void:
	slots = default_slots(false)


func is_online() -> bool:
	return mode != Mode.SINGLE


func default_slots(online: bool) -> Array:
	var out := [{"kind": "human", "team": 0, "peer": 1}]
	out.append({"kind": "open" if online else "ai", "team": 1, "peer": 0})
	for i in range(2, GameData.MAX_FAMILIES):
		out.append({"kind": "closed", "team": i, "peer": 0})
	for i in out.size():
		out[i].merge(default_style(i))
	return out


static func default_style(i: int) -> Dictionary:
	return {"name": "", "color": i, "boss": ""}


## The family's chosen boss name, or "" for a random one.
func boss_name(family: int) -> String:
	if family < 0 or family >= slots.size():
		return ""
	return GameData.clean_name(str(slots[family].get("boss", "")))


func family_of_peer(peer: int) -> int:
	for i in slots.size():
		if slots[i]["kind"] == "human" and slots[i]["peer"] == peer:
			return i
	return -1


## The seats as a match uses them: unfilled open seats are left empty.
func match_slots() -> Array:
	var out := []
	for s in slots:
		var c: Dictionary = s.duplicate()
		if c["kind"] == "open":
			c["kind"] = "closed"
		out.append(c)
	return out


## Browsers can't open UDP sockets, so the web version has no online play.
static func online_available() -> bool:
	return not OS.has_feature("web")


func host(port: int) -> Error:
	if not online_available():
		return ERR_UNAVAILABLE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	loaded_peers.clear()
	mode = Mode.HOST
	slots = default_slots(true)
	return OK


func join(address: String, port: int) -> Error:
	if not online_available():
		return ERR_UNAVAILABLE
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	loaded_peers.clear()
	mode = Mode.CLIENT
	return OK


func play_single() -> void:
	leave()
	slots = default_slots(false)


## Called by the match scene when it is ready. Lives here rather than in the
## match scene because that scene may not exist yet on the other side.
func announce_loaded() -> void:
	_peer_loaded.rpc()


@rpc("any_peer", "call_remote", "reliable")
func _peer_loaded() -> void:
	loaded_peers[multiplayer.get_remote_sender_id()] = true


func leave() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.SINGLE


func win_on(i: int) -> bool:
	return bool(win_rules["on"][i])


func win_target(i: int) -> int:
	return int(win_rules["target"][i])


## Turns a saved or received rule set into a valid one; anything missing
## falls back to the lobby defaults.
static func clean_win_rules(r) -> Dictionary:
	var out := GameData.default_win_rules()
	if typeof(r) != TYPE_DICTIONARY or not r.has("on") or not r.has("target"):
		return out
	for i in mini(r["on"].size(), GameData.WIN_CONDITIONS.size()):
		out["on"][i] = bool(r["on"][i])
	for i in mini(r["target"].size(), GameData.WIN_CONDITIONS.size()):
		out["target"][i] = maxi(1, int(r["target"][i])) if i != GameData.WIN_LAST else 0
	return out


## Whether buildings hide what they earn until our crew scouts them.
func earnings_hidden() -> bool:
	return earnings_view == 1
