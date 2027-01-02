extends Control
## Title screen and pre-match lobby. Single player and hosting both lead to
## the lobby, where each of the four family seats is set to a player, a
## computer family or empty, and given a team.
## Command-line shortcuts (after `--`): --autoplay, --host, --join=<address>,
## --slots=you,ai,open,closed  --teams=0,1,2,3  --load=quick|1|2|3
## --colors=4,1,2,3 (GameData.PALETTE)  --names=Corleone,,,  --bosses=Vito,,,
## --win=last,control=60,fortune=100000,godfather=2 (only these ways to win are on)

const SEAT_CHOICES_ONLINE := ["open", "ai", "closed"]
const SEAT_CHOICES_OFFLINE := ["ai", "closed"]
const SEAT_LABELS := {"open": "Open for a player", "ai": "Computer", "closed": "Empty"}

var _main_box: VBoxContainer
var _lobby_box: VBoxContainer
var _rows: VBoxContainer
var _status: Label
var _lobby_status: Label
var _presets: HBoxContainer
var _start: Button
var _difficulty: OptionButton
var _ai_level: OptionButton
var _map_size: OptionButton
var _earnings_view: OptionButton
var _state_police: CheckBox
var _state_security: CheckBox
var _clock_speed: OptionButton
## One row per way to win: [CheckButton, OptionButton or null].
var _win_rows: Array = []
var _port: LineEdit
var _address: LineEdit
var _buttons: Array[Button] = []
var _cancel: Button
var _load_box: VBoxContainer
var _load_rows: VBoxContainer
var _menu_panel: PanelContainer
var _controls: ControlsPanel


func _ready() -> void:
	name = "Menu"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_build()
	_status.text = Net.status_message
	Net.status_message = ""
	_handle_command_line.call_deferred()


# --- Layout ------------------------------------------------------------------

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.06, 0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.09, 0.08)
	sb.border_color = Color(0.55, 0.45, 0.25)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	_menu_panel = panel
	_controls = ControlsPanel.new()
	_controls.visible = false
	_controls.closed.connect(func(): _menu_panel.visible = true)
	center.add_child(_controls)
	var stack := VBoxContainer.new()
	panel.add_child(stack)

	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 14)
	_main_box.custom_minimum_size = Vector2(500, 0)
	stack.add_child(_main_box)
	_label(_main_box, "Mafia: City of Families", 36, Color(0.95, 0.85, 0.5))
	_label(_main_box, "Take the city, one district at a time.", 16, Color(0.75, 0.75, 0.75))
	_buttons.append(_button(_main_box, "Play against the computer", _on_single))
	_buttons.append(_button(_main_box, "Load a saved game", _show_load.bind(true)))
	_buttons.append(_button(_main_box, "Settings: controls and sound", _show_controls))

	var online_title := _label(_main_box, "Online, up to 4 players", 20, Color(0.92, 0.92, 0.92))
	var host_row := HBoxContainer.new()
	_main_box.add_child(host_row)
	_port = LineEdit.new()
	_port.text = str(Net.DEFAULT_PORT)
	_port.placeholder_text = "Port"
	_port.custom_minimum_size = Vector2(110, 0)
	host_row.add_child(_port)
	var host_btn := _button(host_row, "Host a game", _on_host)
	host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_buttons.append(host_btn)

	var join_row := HBoxContainer.new()
	_main_box.add_child(join_row)
	_address = LineEdit.new()
	_address.text = "127.0.0.1"
	_address.placeholder_text = "Host address, e.g. 192.168.1.20 or 1.2.3.4:7777"
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_address)
	_buttons.append(_button(join_row, "Join", _on_join))

	_cancel = _button(_main_box, "Cancel", _on_leave_lobby)
	_cancel.visible = false
	_status = _label(_main_box, "", 15, Color(1.0, 0.9, 0.6))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var online_note := _label(_main_box, "Over the internet the host must forward UDP port %d on their router." % Net.DEFAULT_PORT,
		13, Color(0.6, 0.6, 0.6))
	online_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var quit_btn := _button(_main_box, "Quit", func(): get_tree().quit())
	_buttons.append(quit_btn)
	if not Net.online_available():
		# Browser version: no online play and nothing to quit to.
		for c in [online_title, host_row, join_row, online_note, quit_btn]:
			c.visible = false
		_label(_main_box, "Online play needs the Windows version. This browser version is against the computer only.",
			13, Color(0.6, 0.6, 0.6)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_load_box = VBoxContainer.new()
	_load_box.add_theme_constant_override("separation", 12)
	_load_box.custom_minimum_size = Vector2(640, 0)
	_load_box.visible = false
	stack.add_child(_load_box)
	_label(_load_box, "Load a saved game", 30, Color(0.95, 0.85, 0.5))
	_label(_load_box, "Pick up a match where you saved it. Saved online matches carry on here against the computer.",
		14, Color(0.7, 0.7, 0.7)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(_load_box, ("Saves are kept in this browser, on this computer." if OS.has_feature("web")
		else "Saves are kept in " + GamePaths.saves_dir_for_display()),
		12, Color(0.55, 0.55, 0.55)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_load_rows = VBoxContainer.new()
	_load_rows.add_theme_constant_override("separation", 8)
	_load_box.add_child(_load_rows)
	_button(_load_box, "Back", _show_load.bind(false))

	_lobby_box = VBoxContainer.new()
	_lobby_box.add_theme_constant_override("separation", 12)
	_lobby_box.custom_minimum_size = Vector2(560, 0)
	_lobby_box.visible = false
	stack.add_child(_lobby_box)
	_label(_lobby_box, "Set up the match", 30, Color(0.95, 0.85, 0.5))
	_label(_lobby_box, "Families on the same team are allies. Computer families can fill any seat.",
		14, Color(0.7, 0.7, 0.7)).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	_lobby_box.add_child(_rows)
	_presets = HBoxContainer.new()
	_presets.alignment = BoxContainer.ALIGNMENT_CENTER
	_presets.add_theme_constant_override("separation", 12)
	_lobby_box.add_child(_presets)
	_button(_presets, "Co-op vs computer", _preset_coop).tooltip_text = \
		"All players (and open seats) on one team against computer families. Alone, one computer family joins your side."
	_button(_presets, "Free for all", _preset_free_for_all).tooltip_text = "Every family for itself."
	var diff_row := HBoxContainer.new()
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_box.add_child(diff_row)
	var diff_label := _label(diff_row, "Police", 16, Color(0.85, 0.85, 0.9))
	diff_label.custom_minimum_size = Vector2(80, 0)
	_difficulty = OptionButton.new()
	for d in GameData.DIFFICULTIES:
		_difficulty.add_item("%s: %d cop%s per patrol" % [d["name"], d["patrol"], "" if d["patrol"] == 1 else "s"])
	_difficulty.item_selected.connect(func(idx):
		Net.difficulty = idx
		_sync_lobby())
	diff_row.add_child(_difficulty)
	var ai_label := _label(diff_row, "   Computer", 16, Color(0.85, 0.85, 0.9))
	ai_label.custom_minimum_size = Vector2(100, 0)
	_ai_level = OptionButton.new()
	for lv in GameData.AI_LEVELS:
		_ai_level.add_item(lv["name"])
		_ai_level.set_item_tooltip(_ai_level.item_count - 1, lv["tip"])
	_ai_level.tooltip_text = "How aggressive the computer families play.\n" + "\n".join(
		GameData.AI_LEVELS.map(func(lv): return "%s: %s" % [lv["name"], lv["tip"]]))
	_ai_level.item_selected.connect(func(idx):
		Net.ai_level = idx
		_sync_lobby())
	diff_row.add_child(_ai_level)
	var clock_label := _label(diff_row, "   Clock", 16, Color(0.85, 0.85, 0.9))
	clock_label.custom_minimum_size = Vector2(80, 0)
	_clock_speed = OptionButton.new()
	for sp in GameData.CLOCK_SPEEDS:
		_clock_speed.add_item("1 day = %s" % GameData.clock_day_text(sp))
	_clock_speed.tooltip_text = "How fast the city clock runs: %s game minutes per real second. A day has 24 hours.\nIt can be changed during the match from the Game menu." % ", ".join(GameData.CLOCK_SPEEDS.map(func(v): return str(v)))
	_clock_speed.item_selected.connect(func(idx):
		Net.clock_speed = idx
		_sync_lobby())
	diff_row.add_child(_clock_speed)
	var map_row := HBoxContainer.new()
	map_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_box.add_child(map_row)
	_label(map_row, "City size", 16, Color(0.85, 0.85, 0.9)).custom_minimum_size = Vector2(100, 0)
	_map_size = OptionButton.new()
	for i in GameData.MAP_SIZES.size():
		_map_size.add_item(GameData.map_size_name(i))
	_map_size.tooltip_text = "How big the city is. Small and Medium are the middle of town; Extra large adds poorer outskirts round it."
	_map_size.item_selected.connect(func(idx):
		Net.map_size = idx
		_sync_lobby())
	map_row.add_child(_map_size)
	_label(map_row, "   Building income", 16, Color(0.85, 0.85, 0.9)).custom_minimum_size = Vector2(150, 0)
	_earnings_view = OptionButton.new()
	for v in GameData.EARNINGS_VIEWS:
		_earnings_view.add_item(v["name"])
		_earnings_view.set_item_tooltip(_earnings_view.item_count - 1, v["tip"])
	_earnings_view.tooltip_text = "Whether you can see what each building earns.\n" + "\n".join(
		GameData.EARNINGS_VIEWS.map(func(v): return "%s: %s" % [v["name"], v["tip"]]))
	_earnings_view.item_selected.connect(func(idx):
		Net.earnings_view = idx
		_sync_lobby())
	map_row.add_child(_earnings_view)
	var state_row := HBoxContainer.new()
	state_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_lobby_box.add_child(state_row)
	_state_police = CheckBox.new()
	_state_police.text = "Enable State Police"
	_state_police.tooltip_text = "State troopers from their own office walk the whole city, across precinct borders.\nThey hunt gangsters the police hunt anywhere and now and then raid one racket of a family drawn at random.\nOnly a bribe to their own chief, or to the governor, keeps them off you."
	_state_police.toggled.connect(func(on):
		Net.state_police = on
		_sync_lobby())
	state_row.add_child(_state_police)
	_label(state_row, "    ", 16, Color(0.85, 0.85, 0.9))
	_state_security = CheckBox.new()
	_state_security.text = "Enable State Security"
	_state_security.tooltip_text = "Agents who open a file on any family holding over $%s of dirty cash.\nStill over the line after %d game hours? Sometimes agents walk to your HQ to seize %d%% of it\nand shut down your best racket. Shoot them to stop them. They can't be bribed." % [
		GameData.money_text(GameData.SECURITY_DIRTY), int(GameData.SECURITY_HOURS), roundi(GameData.SECURITY_SEIZE * 100.0)]
	_state_security.toggled.connect(func(on):
		Net.state_security = on
		_sync_lobby())
	state_row.add_child(_state_security)
	_build_win_rows()
	_lobby_status = _label(_lobby_box, "", 15, Color(1.0, 0.9, 0.6))
	_lobby_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_lobby_box.add_child(actions)
	var back := _button(actions, "Back", _on_leave_lobby)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start = _button(actions, "Start the war", _on_start)
	_start.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _button(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 40)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _set_waiting(waiting: bool) -> void:
	for b in _buttons:
		b.disabled = waiting
	_cancel.visible = waiting


func _show_lobby(show: bool) -> void:
	_lobby_box.visible = show
	_main_box.visible = not show
	if show:
		_refresh_lobby()



func _show_controls() -> void:
	_menu_panel.visible = false
	_controls.open()


func _show_load(show: bool) -> void:
	_load_box.visible = show
	_main_box.visible = not show
	if not show:
		return
	for c in _load_rows.get_children():
		c.queue_free()
	for slot in SaveGame.SLOTS:
		var b := _button(_load_rows, SaveGame.describe(slot), _load_slot.bind(slot))
		b.disabled = SaveGame.read(slot).is_empty()


func _load_slot(slot: String) -> void:
	var data := SaveGame.read(slot)
	if data.is_empty():
		_status.text = "%s is empty or can't be read." % SaveGame.slot_label(slot)
		return
	SaveGame.start(get_tree(), data)


# --- Lobby ---------------------------------------------------------------------

func _can_edit() -> bool:
	return Net.mode != Net.Mode.CLIENT


func _refresh_lobby() -> void:
	GameData.apply_styles(Net.slots)
	for c in _rows.get_children():
		c.queue_free()
	var me := multiplayer.get_unique_id()
	for i in Net.slots.size():
		var slot: Dictionary = Net.slots[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_rows.add_child(row)
		var mine: bool = _can_edit_style(i)
		var col := OptionButton.new()
		col.tooltip_text = "Family colour"
		for c in GameData.PALETTE.size():
			col.add_icon_item(_swatch_icon(GameData.PALETTE[c]["color"]), GameData.PALETTE[c]["name"])
		col.select(clampi(int(slot.get("color", i)), 0, GameData.PALETTE.size() - 1))
		col.custom_minimum_size = Vector2(110, 0)
		col.disabled = not mine
		col.item_selected.connect(func(idx): _set_style(i, "color", idx))
		row.add_child(col)
		var fam := LineEdit.new()
		fam.text = str(slot.get("name", ""))
		fam.placeholder_text = GameData.DEFAULT_SHORT[i]
		fam.tooltip_text = "Family name"
		fam.max_length = GameData.NAME_MAX
		fam.custom_minimum_size = Vector2(120, 0)
		fam.editable = mine
		_commit_on_leave(fam, func(t): _set_style(i, "name", t))
		row.add_child(fam)

		if slot["kind"] == "human":
			var who := Label.new()
			who.text = "You" if slot["peer"] == me else "Player (joined)"
			who.custom_minimum_size = Vector2(220, 0)
			row.add_child(who)
		else:
			var choices: Array = SEAT_CHOICES_ONLINE if Net.is_online() else SEAT_CHOICES_OFFLINE
			var seat := OptionButton.new()
			seat.custom_minimum_size = Vector2(220, 0)
			for k in choices:
				seat.add_item(SEAT_LABELS[k])
			var at := choices.find(slot["kind"])
			if at < 0:
				seat.add_item(SEAT_LABELS[slot["kind"]])
				at = seat.item_count - 1
			seat.select(at)
			seat.disabled = not _can_edit()
			seat.item_selected.connect(func(idx): _set_seat(i, choices[idx] if idx < choices.size() else slot["kind"]))
			row.add_child(seat)

		var team := OptionButton.new()
		for t in GameData.MAX_FAMILIES:
			team.add_item("Team %d" % (t + 1))
		team.select(slot["team"])
		team.disabled = not _can_edit() or slot["kind"] == "closed"
		team.item_selected.connect(func(idx): _set_team(i, idx))
		row.add_child(team)
		var boss := LineEdit.new()
		boss.text = str(slot.get("boss", ""))
		boss.placeholder_text = "Boss: random name"
		boss.tooltip_text = "Name of the family's boss"
		boss.max_length = GameData.NAME_MAX
		boss.custom_minimum_size = Vector2(170, 0)
		boss.editable = mine
		_commit_on_leave(boss, func(t): _set_style(i, "boss", t))
		row.add_child(boss)

	_presets.visible = _can_edit()
	_difficulty.select(Net.difficulty)
	_difficulty.disabled = not _can_edit()
	_ai_level.select(Net.ai_level)
	_ai_level.disabled = not _can_edit()
	_clock_speed.select(Net.clock_speed)
	_clock_speed.disabled = not _can_edit()
	_map_size.select(Net.map_size)
	_map_size.disabled = not _can_edit()
	_earnings_view.select(Net.earnings_view)
	_earnings_view.disabled = not _can_edit()
	_state_police.set_pressed_no_signal(Net.state_police)
	_state_police.disabled = not _can_edit()
	_state_security.set_pressed_no_signal(Net.state_security)
	_state_security.disabled = not _can_edit()
	_refresh_win_rows()
	var err := _setup_error()
	_start.visible = _can_edit()
	_start.disabled = err != ""
	if not _can_edit():
		_lobby_status.text = "Waiting for the host to start the match..."
	elif err != "":
		_lobby_status.text = err
	elif Net.slots.any(func(s): return s["kind"] == "open"):
		_lobby_status.text = "Open seats will be left empty if you start now."
	else:
		_lobby_status.text = ""


func _setup_error() -> String:
	var teams := {}
	for s in Net.slots:
		if s["kind"] == "human" or s["kind"] == "ai":
			teams[s["team"]] = true
	if teams.size() < 2:
		return "Put at least two families on different teams."
	var colors := {}
	for s in Net.slots:
		if s["kind"] != "closed":
			if colors.has(int(s.get("color", -1))):
				return "Two families have the same colour: give each its own."
			colors[int(s.get("color", -1))] = true
	if not Net.win_rules["on"].has(true):
		return "Switch on at least one way to win."
	return ""


## Players on team 1, the computer on team 2. Empty seats fill with computer
## families so there is someone to fight; a lone player gets a computer ally.
func _preset_coop() -> void:
	for slot in Net.slots:
		if slot["kind"] == "closed":
			slot["kind"] = "ai"
		slot["team"] = 1 if slot["kind"] == "ai" else 0
	var ai_seats := Net.slots.filter(func(sl): return sl["kind"] == "ai")
	var players := Net.slots.size() - ai_seats.size()
	if players == 1 and ai_seats.size() >= 3:
		ai_seats[0]["team"] = 0
	_sync_lobby()


func _preset_free_for_all() -> void:
	for i in Net.slots.size():
		Net.slots[i]["team"] = i
	_sync_lobby()


## The host sets up every family; a joined player only their own.
func _can_edit_style(i: int) -> bool:
	if _can_edit():
		return true
	var slot: Dictionary = Net.slots[i]
	return slot["kind"] == "human" and slot["peer"] == multiplayer.get_unique_id()


func _swatch_icon(c: Color) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


## A name box sends its text when Enter is pressed or it loses focus, so the
## lobby isn't rebuilt (and the box emptied) halfway through typing.
func _commit_on_leave(box: LineEdit, commit: Callable) -> void:
	var before := box.text
	box.text_submitted.connect(func(_t): box.release_focus())
	box.focus_exited.connect(func():
		if box.text != before:
			commit.call(box.text))


## key is "name", "boss" or "color". Picking a colour another family wears
## swaps the two, so no two families ever look alike.
func _set_style(i: int, key: String, value) -> void:
	if Net.mode == Net.Mode.CLIENT:
		_request_style.rpc_id(1, i, key, value)
		return
	if key == "color":
		var c := clampi(int(value), 0, GameData.PALETTE.size() - 1)
		for j in Net.slots.size():
			if j != i and int(Net.slots[j].get("color", j)) == c:
				Net.slots[j]["color"] = Net.slots[i].get("color", i)
		Net.slots[i]["color"] = c
	elif key == "name" or key == "boss":
		Net.slots[i][key] = GameData.clean_name(str(value))
	else:
		return
	_sync_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _request_style(i: int, key: String, value) -> void:
	if Net.mode != Net.Mode.HOST or i < 0 or i >= Net.slots.size():
		return
	if Net.family_of_peer(multiplayer.get_remote_sender_id()) != i:
		return
	_set_style(i, key, value)


func _set_seat(i: int, kind: String) -> void:
	Net.slots[i]["kind"] = kind
	_sync_lobby()


func _set_team(i: int, team: int) -> void:
	Net.slots[i]["team"] = team
	_sync_lobby()


func _sync_lobby() -> void:
	_refresh_lobby()
	if Net.mode == Net.Mode.HOST:
		_lobby_sync.rpc(Net.slots, Net.difficulty, Net.clock_speed, Net.win_rules, Net.ai_level, Net.map_size, Net.earnings_view, Net.state_bits())


@rpc("authority", "call_remote", "reliable")
func _lobby_sync(slots: Array, difficulty: int, clock_speed: int, win_rules: Dictionary, ai_level: int, map_size: int, earnings_view: int, state_bits: int = 0) -> void:
	Net.earnings_view = clampi(earnings_view, 0, GameData.EARNINGS_VIEWS.size() - 1)
	Net.set_state_bits(state_bits)
	Net.slots = slots
	Net.map_size = map_size
	Net.win_rules = Net.clean_win_rules(win_rules)
	Net.difficulty = difficulty
	Net.ai_level = ai_level
	Net.clock_speed = clock_speed
	_show_lobby(true)


func _on_start() -> void:
	if _setup_error() != "":
		return
	var match_seed := randi()
	if Net.mode == Net.Mode.HOST:
		start_match.rpc(Net.match_slots(), match_seed, Net.difficulty, Net.clock_speed, Net.win_rules, Net.ai_level, Net.map_size, Net.earnings_view, Net.state_bits())
	else:
		start_match(Net.match_slots(), match_seed, Net.difficulty, Net.clock_speed, Net.win_rules, Net.ai_level, Net.map_size, Net.earnings_view, Net.state_bits())


@rpc("authority", "call_local", "reliable")
func start_match(slots: Array, match_seed: int, difficulty: int, clock_speed: int, win_rules: Dictionary, ai_level: int, map_size: int, earnings_view: int, state_bits: int = 0) -> void:
	Net.earnings_view = clampi(earnings_view, 0, GameData.EARNINGS_VIEWS.size() - 1)
	Net.set_state_bits(state_bits)
	Net.slots = slots
	Net.map_size = map_size
	Net.win_rules = Net.clean_win_rules(win_rules)
	Net.match_seed = match_seed
	Net.difficulty = difficulty
	Net.ai_level = ai_level
	Net.clock_speed = clock_speed
	Net.local_family = Net.family_of_peer(multiplayer.get_unique_id())
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_leave_lobby() -> void:
	Net.leave()
	Net.slots = Net.default_slots(false)
	_status.text = ""
	_set_waiting(false)
	_show_lobby(false)


# --- Main menu actions ---------------------------------------------------------

func _handle_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	Net.autoplay = "--autoplay" in args
	var join_to := ""
	var hosting := false
	for a in args:
		if a.begins_with("--load="):
			_load_slot(a.trim_prefix("--load="))
			return
		if a == "--host":
			hosting = true
		elif a.begins_with("--join="):
			join_to = a.trim_prefix("--join=")
	if join_to != "":
		_address.text = join_to
		_on_join()
		return
	if hosting:
		_on_host()
	elif Net.autoplay:
		_on_single()
	else:
		return
	_apply_slot_args(args)
	if Net.autoplay:
		_maybe_autostart()


func _apply_slot_args(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--slots="):
			var kinds := a.trim_prefix("--slots=").split(",")
			for i in mini(kinds.size(), Net.slots.size()):
				if i > 0 and kinds[i] in ["ai", "open", "closed"]:
					Net.slots[i]["kind"] = kinds[i]
		elif a.begins_with("--difficulty="):
			Net.difficulty = clampi(int(a.trim_prefix("--difficulty=")), 0, GameData.DIFFICULTIES.size() - 1)
		elif a.begins_with("--map-size="):
			Net.map_size = clampi(int(a.trim_prefix("--map-size=")), 0, GameData.MAP_SIZES.size() - 1)
		elif a == "--earnings-hidden":
			Net.earnings_view = 1
		elif a == "--state-police":
			Net.state_police = true
		elif a == "--state-security":
			Net.state_security = true
		elif a.begins_with("--ai-level="):
			Net.ai_level = clampi(int(a.trim_prefix("--ai-level=")), 0, GameData.AI_LEVELS.size() - 1)
		elif a.begins_with("--win="):
			_apply_win_arg(a.trim_prefix("--win="))
		elif a.begins_with("--colors="):
			var cols := a.trim_prefix("--colors=").split(",")
			for i in mini(cols.size(), Net.slots.size()):
				Net.slots[i]["color"] = clampi(int(cols[i]), 0, GameData.PALETTE.size() - 1)
		elif a.begins_with("--names="):
			var names := a.trim_prefix("--names=").split(",")
			for i in mini(names.size(), Net.slots.size()):
				Net.slots[i]["name"] = GameData.clean_name(names[i])
		elif a.begins_with("--bosses="):
			var bosses := a.trim_prefix("--bosses=").split(",")
			for i in mini(bosses.size(), Net.slots.size()):
				Net.slots[i]["boss"] = GameData.clean_name(bosses[i])
		elif a.begins_with("--teams="):
			var teams := a.trim_prefix("--teams=").split(",")
			for i in mini(teams.size(), Net.slots.size()):
				Net.slots[i]["team"] = clampi(int(teams[i]), 0, GameData.MAX_FAMILIES - 1)
	_sync_lobby()


## --win=last,control=60: only the named ways to win are on; a number after
## = sets the target (any value, for tests).
func _apply_win_arg(text: String) -> void:
	var names := ["last", "control", "fortune", "godfather"]
	var rules := GameData.default_win_rules()
	rules["on"] = [false, false, false, false]
	for part in text.split(","):
		var kv := part.split("=")
		var i := names.find(kv[0])
		if i < 0:
			continue
		rules["on"][i] = true
		if kv.size() > 1 and i != GameData.WIN_LAST:
			rules["target"][i] = maxi(1, int(kv[1]))
	Net.win_rules = rules


## Under --autoplay, start as soon as no seat is waiting for a player.
func _maybe_autostart() -> void:
	if Net.autoplay and _can_edit() and not Net.slots.any(func(s): return s["kind"] == "open"):
		_on_start()


func _on_single() -> void:
	Net.play_single()
	_show_lobby(true)


func _on_host() -> void:
	var port := int(_port.text) if _port.text.is_valid_int() else Net.DEFAULT_PORT
	var err := Net.host(port)
	if err != OK:
		_status.text = "Could not open port %d (error %d). Is another game already hosting?" % [port, err]
		return
	_show_lobby(true)
	var ips := Array(IP.get_local_addresses()).filter(
		func(a): return a.count(".") == 3 and not a.begins_with("127.") and not a.begins_with("169.254."))
	_lobby_status.text = "Hosting on port %d. Your local address: %s" % [port, ", ".join(ips) if not ips.is_empty() else "unknown"]
	if Net.autoplay:
		print("NET: hosting on port %d" % port)


func _on_join() -> void:
	var text := _address.text.strip_edges()
	var port := Net.DEFAULT_PORT
	if text.contains(":"):
		port = int(text.get_slice(":", 1))
		text = text.get_slice(":", 0)
	var err := Net.join(text, port)
	if err != OK:
		_status.text = "Could not connect to %s:%d (error %d)." % [text, port, err]
		return
	_status.text = "Connecting to %s:%d..." % [text, port]
	_set_waiting(true)


func _on_peer_connected(id: int) -> void:
	if Net.mode != Net.Mode.HOST:
		return
	var seat := -1
	for kind in ["open", "closed"]:
		for i in range(1, Net.slots.size()):
			if seat < 0 and Net.slots[i]["kind"] == kind:
				seat = i
	if seat < 0:
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	Net.slots[seat]["kind"] = "human"
	Net.slots[seat]["peer"] = id
	_sync_lobby()
	_maybe_autostart()


func _on_peer_disconnected(id: int) -> void:
	if Net.mode != Net.Mode.HOST:
		return
	var seat := Net.family_of_peer(id)
	if seat >= 0:
		Net.slots[seat]["kind"] = "open"
		Net.slots[seat]["peer"] = 0
		_sync_lobby()


func _on_connected() -> void:
	_status.text = "Connected. Waiting for the host..."


func _on_connection_failed() -> void:
	Net.leave()
	_set_waiting(false)
	_status.text = "Could not reach the host. Check the address and that port %d is open." % Net.DEFAULT_PORT
	if Net.autoplay:
		print("NET: connection failed")
		get_tree().quit(1)


func _on_server_disconnected() -> void:
	Net.leave()
	_set_waiting(false)
	_show_lobby(false)
	_status.text = "The host closed the game."


# --- Ways to win ---------------------------------------------------------------

func _build_win_rows() -> void:
	_label(_lobby_box, "How to win (the first goal reached ends the war)", 16, Color(0.85, 0.85, 0.9))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	var center := CenterContainer.new()
	center.add_child(grid)
	_lobby_box.add_child(center)
	for i in GameData.WIN_CONDITIONS.size():
		var c: Dictionary = GameData.WIN_CONDITIONS[i]
		var check := CheckButton.new()
		check.text = c["name"]
		check.tooltip_text = c["hint"]
		check.custom_minimum_size = Vector2(240, 0)
		check.toggled.connect(func(on):
			Net.win_rules["on"][i] = on
			_sync_lobby())
		grid.add_child(check)
		var pick: OptionButton = null
		if c["targets"].is_empty():
			var l := Label.new()
			l.text = "kill every rival boss"
			l.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
			grid.add_child(l)
		else:
			pick = OptionButton.new()
			pick.tooltip_text = c["hint"]
			for v in c["targets"]:
				pick.add_item(GameData.win_target_text(i, v))
			pick.item_selected.connect(func(idx):
				if idx < c["targets"].size():
					Net.win_rules["target"][i] = c["targets"][idx]
				_sync_lobby())
			grid.add_child(pick)
		_win_rows.append([check, pick])


func _refresh_win_rows() -> void:
	for i in _win_rows.size():
		var check: CheckButton = _win_rows[i][0]
		check.set_pressed_no_signal(Net.win_on(i))
		check.disabled = not _can_edit()
		var pick = _win_rows[i][1]
		if pick == null:
			continue
		var targets: Array = GameData.WIN_CONDITIONS[i]["targets"]
		var idx := targets.find(Net.win_target(i))
		if idx < 0:  # a test target from the command line
			if pick.item_count == targets.size():
				pick.add_item("")
			idx = pick.item_count - 1
			pick.set_item_text(idx, GameData.win_target_text(i, Net.win_target(i)))
		pick.select(idx)
		pick.disabled = not _can_edit() or not Net.win_on(i)
