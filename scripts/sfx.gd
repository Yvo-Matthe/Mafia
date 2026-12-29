extends Node
## Sound (autoload "Sfx"): what the crew say when picked and when given an
## order, a sound for each kind of building you click, and the street noise
## of the city that changes from day to night.
## Every file in res://sounds/ is made by tools/make_sounds.py; no recordings.
## Volumes are 0..1 per group, kept in the [audio] section of settings.cfg in
## the game folder (GamePaths.settings_path()). Each group has its own audio
## bus under Master.

signal changed

const SECTION := "audio"
const GROUPS := ["master", "voices", "buildings", "street"]
const LABELS := {"master": "All sound", "voices": "Crew voices", "buildings": "Building clicks", "street": "Street noise"}
const DEFAULTS := {"master": 0.8, "voices": 1.0, "buildings": 0.7, "street": 0.6}
const BUS := {"voices": "Voices", "buildings": "Buildings", "street": "Street"}

## Voices of ordinary crew, picked per gangster by name so a man always
## sounds the same. The boss and the police each have their own.
const GANG_VOICES := ["v1", "v2", "v3", "v4"]
## Never two lines closer than this, so a drag-select or a burst of orders
## doesn't stutter.
const VOICE_GAP := 0.35
## Seconds between street sounds (horn, tram bell, dog, siren).
const STREET_EVENT := Vector2(7.0, 20.0)

var volume := DEFAULTS.duplicate()
var muted := false
## The file of the last voice line or building sound (for the --sound-test).
var last_played := ""

var _cache := {}  # "dir/kind" -> Array[AudioStream]
var _last := {}  # "dir/kind" -> index played last time
var _voice: AudioStreamPlayer
var _voice_at := -10.0
var _click: AudioStreamPlayer
var _day: AudioStreamPlayer
var _night: AudioStreamPlayer
var _event: AudioStreamPlayer
var _main: Node = null
var _next_event := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus click while the match is paused
	for g in BUS:
		if AudioServer.get_bus_index(BUS[g]) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, BUS[g])
			AudioServer.set_bus_send(i, "Master")
	_voice = _player("voices")
	_click = _player("buildings")
	_event = _player("street")
	_day = _player("street")
	_night = _player("street")
	_load()
	_apply()


func _player(group: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = BUS[group]
	add_child(p)
	return p


# --- Crew voices ------------------------------------------------------------

## A gangster of ours was picked (by click, box, group key or boss key).
func unit_selected(u) -> void:
	if u == null or not is_instance_valid(u):
		return
	if u.get("type_id") == "boss":
		_say("boss", "boss_select")
	else:
		_say(_voice_of(u), "select")


## An order was given to these gangsters. kind: "move", "attack", "enter"
## (walk into a business to take it over) or "home" (into our HQ).
func unit_ordered(units: Array, kind: String) -> void:
	var u = null
	for x in units:
		if is_instance_valid(x):
			u = x
			if x.get("type_id") == "boss":
				break  # the boss answers for the group when he's in it
	if u == null:
		return
	if u.get("type_id") == "boss":
		_say("boss", "boss_attack" if kind == "attack" else "boss_move")
	else:
		_say(_voice_of(u), kind)


## A policeman was clicked.
func cop_selected() -> void:
	_say("cop", "cop")


## A precinct chief was clicked.
func chief_selected() -> void:
	_say("boss", "chief")


func _voice_of(u) -> String:
	var id: int = u.get("name_id") if u.get("name_id") != null else 0
	return GANG_VOICES[posmod(id, GANG_VOICES.size())]


func _say(dir: String, kind: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _voice_at < VOICE_GAP:
		return
	var s := _pick("voices/%s" % dir, kind)
	if s == null:
		return
	_voice_at = now
	last_played = s.resource_path
	_voice.stream = s
	_voice.play()


# --- Buildings --------------------------------------------------------------

## A building was clicked: "shop", "hq", "lot", "bank", "station" or "prison".
func building_selected(kind: String) -> void:
	var s := _pick("buildings", kind)
	if s == null:
		return
	last_played = s.resource_path
	_click.stream = s
	_click.play()


# --- Street noise -----------------------------------------------------------

## Main calls this when a match starts; the street goes quiet when it ends.
func start_street(main: Node) -> void:
	_main = main
	_day.stream = _looped(_pick("street", "day_loop"))
	_night.stream = _looped(_pick("street", "night_loop"))
	_day.volume_db = linear_to_db(0.001)
	_night.volume_db = linear_to_db(0.001)
	_day.play()
	_night.play()
	_next_event = randf_range(STREET_EVENT.x, STREET_EVENT.y)


func stop_street() -> void:
	_main = null
	_day.stop()
	_night.stop()
	_event.stop()


## For tests: is the street loop for day and night running.
func street_running() -> bool:
	return _day.playing and _night.playing and _day.stream != null and _night.stream != null


func _looped(s: AudioStream) -> AudioStream:
	if s is AudioStreamOggVorbis:
		s = s.duplicate()
		s.loop = true
	return s


func _process(delta: float) -> void:
	if _main == null:
		return
	if not is_instance_valid(_main):
		stop_street()
		return
	var dark: float = _main.darkness() if _main.has_method("darkness") else 0.0
	# Fade between the busy day and the quiet night with the light.
	_day.volume_db = linear_to_db(maxf(1.0 - dark, 0.001))
	_night.volume_db = linear_to_db(maxf(dark, 0.001))
	if _main.get_tree().paused:
		return
	_next_event -= delta
	if _next_event <= 0.0:
		_next_event = randf_range(STREET_EVENT.x, STREET_EVENT.y) * (1.6 if dark > 0.5 else 1.0)
		var pool := ["horn", "horn", "tram_bell", "siren", "dog"] if dark < 0.5 else ["dog", "siren", "horn"]
		var s := _pick("street", pool[randi() % pool.size()])
		if s != null:
			_event.stream = s
			_event.volume_db = randf_range(-8.0, -2.0)  # some near, some streets away
			_event.play()


# --- Files ------------------------------------------------------------------

## A random take of a sound, never the same one twice in a row. Files are
## named kind_1.ogg, kind_2.ogg... or just kind.ogg.
func _pick(dir: String, kind: String) -> AudioStream:
	var key := dir + "/" + kind
	if not _cache.has(key):
		var list := []
		var base := "res://sounds/%s/%s" % [dir, kind]
		if ResourceLoader.exists(base + ".ogg"):
			list.append(load(base + ".ogg"))
		var i := 1
		while ResourceLoader.exists("%s_%d.ogg" % [base, i]):
			list.append(load("%s_%d.ogg" % [base, i]))
			i += 1
		_cache[key] = list
	var takes: Array = _cache[key]
	if takes.is_empty():
		return null
	var n := randi() % takes.size()
	if takes.size() > 1 and n == _last.get(key, -1):
		n = (n + 1) % takes.size()
	_last[key] = n
	return takes[n]


# --- Settings ---------------------------------------------------------------

func set_volume(group: String, v: float) -> void:
	volume[group] = clampf(v, 0.0, 1.0)
	_apply()
	_save()


func toggle_mute() -> void:
	muted = not muted
	_apply()
	_save()


func _apply() -> void:
	var m := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(m, linear_to_db(maxf(volume["master"], 0.0001)))
	AudioServer.set_bus_mute(m, muted or volume["master"] <= 0.0)
	for g in BUS:
		var i := AudioServer.get_bus_index(BUS[g])
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(volume[g], 0.0001)))
		AudioServer.set_bus_mute(i, volume[g] <= 0.0)
	changed.emit()


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(GamePaths.settings_path()) != OK:
		return
	for g in GROUPS:
		volume[g] = clampf(float(cfg.get_value(SECTION, g, DEFAULTS[g])), 0.0, 1.0)
	muted = bool(cfg.get_value(SECTION, "muted", false))


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(GamePaths.settings_path())  # keep the keys and anything else in the file
	for g in GROUPS:
		cfg.set_value(SECTION, g, snappedf(volume[g], 0.01))
	cfg.set_value(SECTION, "muted", muted)
	cfg.save(GamePaths.settings_path())


func _exit_tree() -> void:
	_cache.clear()  # let the sounds go before the engine shuts down
	for p in [_voice, _click, _day, _night, _event]:
		p.stop()
		p.stream = null
