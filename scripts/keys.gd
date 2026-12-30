extends Node
## Key bindings (autoload "Keys"). Every game command has a name, a label
## for the settings screen and up to two keys. Players change them in
## Settings > Controls; the choice is stored in the [keys] section of
## settings.cfg in the game folder (GamePaths.settings_path()).
## Esc is fixed: it always closes screens and opens the pause menu, so a
## player can never lock themselves out of the menu.
## A key is stored as text, such as "T", "Shift+1" or "F5"
## (OS.get_keycode_string / OS.find_keycode_from_string).

signal changed

## [action, label, default keys]. The order is the order on the settings screen.
const ACTIONS := [
	["camera_up", "Scroll camera up", ["Up"]],
	["camera_down", "Scroll camera down", ["Down"]],
	["camera_left", "Scroll camera left", ["Left"]],
	["camera_right", "Scroll camera right", ["Right"]],
	["home", "Camera to our HQ", ["H", "Space"]],
	["boss", "Select the boss", ["G"]],
	["select_all", "Select all crew", ["F"]],
	["attack_move", "Attack-move (then click)", ["A"]],
	["stop", "Stop", ["S"]],
	["mode_evasive", "Attack mode: Evasive", ["Z"]],
	["mode_cautious", "Attack mode: Cautious", ["X"]],
	["mode_aggressive", "Attack mode: Aggressive", ["Y"]],
	["boss_hq", "Boss hides in HQ / steps out", ["J"]],
	["all_out", "All crew out of HQ", ["K"]],
	["picked_out", "Picked crew out of HQ", ["L"]],
	["repair_hq", "Repair the HQ on / off", ["U"]],
	["hire_menu", "Show / hide the hire menu", ["C"]],
	["hire_1", "Hire recruit 1", ["Shift+1"]],
	["hire_2", "Hire recruit 2", ["Shift+2"]],
	["hire_3", "Hire recruit 3", ["Shift+3"]],
	["hire_4", "Hire recruit 4", ["Shift+4"]],
	["hire_hitman", "Hire the hitman", ["Shift+5"]],
	["hire_racketeer", "Hire a racketeer", ["Shift+6"]],
	["group_1", "Select group 1", ["1"]],
	["group_2", "Select group 2", ["2"]],
	["group_3", "Select group 3", ["3"]],
	["group_4", "Select group 4", ["4"]],
	["group_5", "Select group 5", ["5"]],
	["group_6", "Select group 6", ["6"]],
	["group_7", "Select group 7", ["7"]],
	["group_8", "Select group 8", ["8"]],
	["group_9", "Select group 9", ["9"]],
	["group_save_1", "Save selection as group 1", ["Ctrl+1"]],
	["group_save_2", "Save selection as group 2", ["Ctrl+2"]],
	["group_save_3", "Save selection as group 3", ["Ctrl+3"]],
	["group_save_4", "Save selection as group 4", ["Ctrl+4"]],
	["group_save_5", "Save selection as group 5", ["Ctrl+5"]],
	["group_save_6", "Save selection as group 6", ["Ctrl+6"]],
	["group_save_7", "Save selection as group 7", ["Ctrl+7"]],
	["group_save_8", "Save selection as group 8", ["Ctrl+8"]],
	["group_save_9", "Save selection as group 9", ["Ctrl+9"]],
	["takeover", "Buy out a business (or take one over from an ally)", ["T"]],
	["guards_out", "Call our crew out of a building", ["O"]],
	["hire_guard", "Hire a guard for our building", ["I"]],
	["dismiss_guard", "Let a building's guard go", ["Shift+I"]],
	["send_racketeer", "Send a racketeer to run the picked racket", ["E"]],
	["bribe", "Bribe a chief / bail out / buy a bank manager", ["B"]],
	["bank_deposit", "Deposit clean money at a bank", ["D"]],
	["bank_withdraw", "Withdraw money from a bank", ["W"]],
	["find_bank", "Camera to the next bank", ["Q"]],
	["renew", "Keep a chief on the payroll", ["N"]],
	["ping", "Call allies to the mouse", ["V"]],
	["gift", "Give money to an ally", ["M"]],
	["territory", "Territory screen", ["Tab"]],
	["pause", "Pause", ["P", "Pause"]],
	["clock_faster", "City clock faster", ["Equal", "Kp Add"]],
	["clock_slower", "City clock slower", ["Minus", "Kp Subtract"]],
	["quick_save", "Quick save", ["F5"]],
	["quick_load", "Quick load", ["F9"]],
	["saves", "Save / load screen", ["F10"]],
	["help", "Help: skills, gangster types, keys", ["F1"]],
	["mute", "Sound on / off", ["F8"]],
	["restart", "Play again (after a match)", ["R"]],
]

const SECTION := "keys"

## action -> Array of keycodes (keycode | modifier masks), 0 = unbound.
var _bound := {}


func _ready() -> void:
	reset_to_defaults(false)
	_load()


func actions() -> Array:
	return ACTIONS.map(func(a): return a[0])


func label_of(action: String) -> String:
	for a in ACTIONS:
		if a[0] == action:
			return a[1]
	return action


## The keys of an action, as keycodes with modifiers. Always two entries.
func keys_of(action: String) -> Array:
	return _bound.get(action, [0, 0])


## Which action this key press is for, or "" if none. A binding with
## Shift/Ctrl/Alt must be pressed with exactly those; a plain binding also
## fires while a modifier is held, unless another action owns that combo.
func action_for(event: InputEventKey) -> String:
	var full := event.get_keycode_with_modifiers()
	var plain := event.keycode
	var fallback := ""
	for a in ACTIONS:
		var ks: Array = _bound[a[0]]
		if full in ks:
			return a[0]
		if fallback == "" and plain != full and plain in ks:
			fallback = a[0]
	return fallback


## True while a key of this action is held (for camera scrolling).
func is_held(action: String) -> bool:
	for k in keys_of(action):
		if k != 0 and Input.is_key_pressed(k & KEY_CODE_MASK) and _mods_held(k):
			return true
	return false


func _mods_held(k: int) -> bool:
	if k & KEY_MASK_SHIFT and not Input.is_key_pressed(KEY_SHIFT):
		return false
	if k & KEY_MASK_CTRL and not Input.is_key_pressed(KEY_CTRL):
		return false
	if k & KEY_MASK_ALT and not Input.is_key_pressed(KEY_ALT):
		return false
	return true


## Text for one key, such as "Shift+1". "" for unbound.
static func key_text(k: int) -> String:
	if k == 0:
		return ""
	return OS.get_keycode_string(k)


## Short hint for buttons and help text: "P", "H / Space", or "-" if unbound.
func hint(action: String) -> String:
	var parts := keys_of(action).filter(func(k): return k != 0).map(func(k): return key_text(k))
	return " / ".join(parts) if not parts.is_empty() else "-"


## Esc and the keys of modifier keys on their own can't be bound.
static func can_bind(k: int) -> bool:
	var code := k & KEY_CODE_MASK
	return code not in [KEY_ESCAPE, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_NONE, KEY_UNKNOWN]


## Put key k on slot 0/1 of action. Any other action using the same key
## loses it; returns that action's label (or "") so the screen can say so.
func bind(action: String, slot: int, k: int) -> String:
	var taken := ""
	if k != 0:
		for a in ACTIONS:
			var ks: Array = _bound[a[0]]
			for s in 2:
				if ks[s] == k and not (a[0] == action and s == slot):
					ks[s] = 0
					taken = a[1]
	_bound[action][slot] = k
	_save()
	changed.emit()
	return taken


func reset_to_defaults(save := true) -> void:
	for a in ACTIONS:
		var ks := [0, 0]
		for i in a[2].size():
			ks[i] = OS.find_keycode_from_string(a[2][i])
		_bound[a[0]] = ks
	if save:
		_save()
		changed.emit()


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(GamePaths.settings_path()) != OK or not cfg.has_section(SECTION):
		return
	for a in ACTIONS:
		if not cfg.has_section_key(SECTION, a[0]):
			continue  # a command added after these settings were saved keeps its default
		var texts = cfg.get_value(SECTION, a[0], [])
		if not texts is Array:
			continue
		var ks := [0, 0]
		for i in mini(texts.size(), 2):
			ks[i] = OS.find_keycode_from_string(str(texts[i])) if str(texts[i]) != "" else 0
		_bound[a[0]] = ks


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(GamePaths.settings_path())  # keep any other settings in the file
	for a in ACTIONS:
		cfg.set_value(SECTION, a[0], _bound[a[0]].map(func(k): return key_text(k)))
	cfg.save(GamePaths.settings_path())
