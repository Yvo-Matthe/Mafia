extends CanvasLayer
## Screen-space interface: treasury bar, recruit panel, selection info,
## business panel, territory screen, notifications, minimap and the
## end-of-match banner.

var main: Node

var _clock: Label
## Top left, under the bar: the ways to win this match and how close we are.
var _goals: Label
## Red line under the goals naming our crew the police are after.
var _wanted: Label
var _money: Label
var _income: Label
var _districts: Label
var _army: Label
var _rivals := {}  # family -> Label
var _gift_btn: Button
var _boss_btn: Button
var _out_btn: Button
var _repair_btn: Button
var _buttons: Array = []  # one per hiring board slot
var _hitman_button: Button
var _reputation: Label
## The recruit panel's fixed size; it never grows or shrinks.
const RECRUIT_PANEL_SIZE := Vector2(870, 380)
## Every hire button has the same fixed size, so nothing shifts when the
## names, skills or prices on them change.
const HIRE_BUTTON_SIZE := Vector2(160, 128)
## Size of the hire panel while it is folded away.
const HIRE_FOLDED_SIZE := Vector2(330, 44)

var _hire_panel: PanelContainer
var _hire_body: VBoxContainer
var _hire_toggle: Button
var hire_menu_open := true

var _queue: Label
## Who is sitting in our HQ right now and how healthy they are.
var _in_hq_list: Label
var _in_hq_buttons: HFlowContainer
var _in_hq_row: HBoxContainer
var _picked_out_btn: Button
var _pick_all_btn: Button
## Units the HQ buttons stand for, in order, so they are only rebuilt when
## someone goes in or comes out.
var _in_hq_units: Array = []
var _selection: Label
var _skills: Label
var _promote_row: HBoxContainer
var _promote_buttons := {}
var _notice: Label
var _notice_time := 0.0
var _paused: PanelContainer
var _paused_info: Label
var _paused_save: Button
var _end_panel: PanelContainer
var _end_title: Label
var _end_reason: Label
var _score_scroll: ScrollContainer
var _score_grid: GridContainer
var _minimap: Control
## Extra height of the top bar when rival families need a second row.
var _top_extra := 0
var _zone: Label
var _rackets: Label
var _biz_panel: PanelContainer
var _biz_title: Label
var _biz_info: Label
## Health bar in the info panel, shown for a selected gangster or cop.
var _hp_bar: ProgressBar
var _biz_button: Button
var _guards_button: Button
var _guard_row: HBoxContainer
## Evasive / Cautious / Aggressive for the selected crew.
var _mode_row: HBoxContainer
var _mode_buttons: Array = []
var _hire_guard_button: Button
var _dismiss_guard_button: Button
var _renew_button: CheckButton
var _lot_row: HBoxContainer
var _send_racketeer_btn: Button
var _racketeer_button: Button
var _racketeer_info: Label
var _lot_buttons := {}  # operation kind -> Button
var _bank_row: HBoxContainer
var _bank_buttons := {}  # "deposit" / "withdraw" -> Button
## City Hall panel: one row per ward (label + bribe + campaign buttons) and
## the permit buttons. Filled the first time it is shown.
var _hall_box: VBoxContainer
var _hall_rows: Array = []  # [Label, bribe Button, campaign Button] per ward
var _permit_buttons: Array = []
## Shown whenever one of our crew stands at a bank door.
var _bank_bar: PanelContainer
var _bank_bar_label: Label
var _bank_bar_buttons := {}  # "deal" / "deposit" / "withdraw" -> Button
var _territory: PanelContainer
var _territory_grid: GridContainer
var _territory_totals: Label
var _territory_timer := 0.0
var _save_panel: PanelContainer
var _save_rows: VBoxContainer
var _save_status: Label
var _paused_before_save := false
## Buttons whose text ends in a key hint: [Button, text, action]. Redone when keys change.
var _keyed: Array = []
var _help: Label
var _controls: ControlsPanel
var _paper: PanelContainer
var _paper_issue: Label
var _paper_headline: Label
var _paper_body: Label
## The menu bar across the very top of the window: Game, View, Help.
const MENU_BAR_HEIGHT := 30
var _menus := {}  # menu title -> PopupMenu
var _help_panel: HelpPanel
var _paused_before_help := false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top bar
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = MENU_BAR_HEIGHT
	_top_extra = MENU_BAR_HEIGHT  # everything hung under the bar moves below the menu bar
	top.add_theme_stylebox_override("panel", _panel_style())
	root.add_child(top)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	top.add_child(rows)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 22)
	rows.add_child(bar)
	_clock = _label(bar, 20, Color(0.8, 0.85, 1.0))
	_money = _label(bar, 22, Color(0.95, 0.85, 0.4))
	_money.mouse_filter = Control.MOUSE_FILTER_PASS
	_income = _label(bar, 18)
	_districts = _label(bar, 18)
	_rackets = _label(bar, 18)
	_army = _label(bar, 18)
	# With more than two rival families they get a row of their own, and
	# everything hung under the bar moves down by _top_extra.
	var others: Array = main.active_families().filter(func(f): return f != main.local_family)
	var rival_row := bar
	if others.size() > 2:
		rival_row = HBoxContainer.new()
		rival_row.add_theme_constant_override("separation", 22)
		rows.add_child(rival_row)
		_top_extra += 26
	for f in others:
		_rivals[f] = _label(rival_row, 16, GameData.FAMILY_COLORS[f].lightened(0.3))
	# Screen buttons sit under the bar's right end so a full four-family
	# bar can't push them off screen.
	var screens := HBoxContainer.new()
	screens.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	screens.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	screens.offset_top = 56 + _top_extra
	screens.offset_right = -12
	screens.add_theme_constant_override("separation", 8)
	root.add_child(screens)
	_boss_btn = Button.new()
	_boss_btn.tooltip_text = "Send the boss home to wait inside the headquarters, where nobody can shoot him and his wounds heal. Press again to bring him out. If the HQ burns down he has to run."
	_boss_btn.focus_mode = Control.FOCUS_NONE
	_boss_btn.pressed.connect(func(): main.request_boss_hq())
	screens.add_child(_boss_btn)
	_out_btn = Button.new()
	_out_btn.tooltip_text = "Everyone hiding in the headquarters steps out and is selected. Send crew in by right-clicking our HQ; wounded crew heal while they wait inside."
	_out_btn.focus_mode = Control.FOCUS_NONE
	_out_btn.pressed.connect(func(): main.request_leave_hq())
	_out_btn.visible = false
	screens.add_child(_out_btn)
	_repair_btn = Button.new()
	_key_button(_repair_btn, "Repair HQ", "repair_hq")
	_repair_btn.tooltip_text = "Builders patch up the headquarters for $%d per point of damage, %d points a second, paid from dirty money first. They down tools while the HQ is under fire and stop when it is whole or the money runs out. A burned-down HQ can't be repaired: its lot reopens as an ordinary business anyone can take." % [int(GameData.HQ_REPAIR_COST), int(GameData.HQ_REPAIR_RATE)]
	_repair_btn.focus_mode = Control.FOCUS_NONE
	_repair_btn.pressed.connect(func(): main.request_repair_hq())
	_repair_btn.visible = false
	screens.add_child(_repair_btn)
	_gift_btn = Button.new()
	_key_button(_gift_btn, "Give $%d to ally" % GameData.GIFT_AMOUNT, "gift")
	_gift_btn.tooltip_text = "Hand money to the ally who has the least. V drops a call for help at the mouse that your allies see."
	_gift_btn.focus_mode = Control.FOCUS_NONE
	_gift_btn.pressed.connect(func(): main.request_gift())
	_gift_btn.visible = not main.allies_of(main.local_family).is_empty()
	screens.add_child(_gift_btn)
	var bank_btn := Button.new()
	_key_button(bank_btn, "Banks", "find_bank")
	bank_btn.tooltip_text = "Show the next bank on the map. Send one of our crew to its door to deposit, withdraw or buy the manager to launder dirty money."
	bank_btn.focus_mode = Control.FOCUS_NONE
	bank_btn.pressed.connect(func(): main.find_next_bank())
	screens.add_child(bank_btn)
	var pause_btn := Button.new()
	_key_button(pause_btn, "Pause", "pause")
	pause_btn.tooltip_text = "Freeze the match. Online it pauses for every player."
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.pressed.connect(main.toggle_pause)
	screens.add_child(pause_btn)
	var terr_btn := Button.new()
	_key_button(terr_btn, "Territory", "territory")
	terr_btn.focus_mode = Control.FOCUS_NONE
	terr_btn.pressed.connect(toggle_territory)
	screens.add_child(terr_btn)
	var save_btn := Button.new()
	_key_button(save_btn, "Save / Load", "saves")
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.pressed.connect(toggle_save_panel)
	screens.add_child(save_btn)

	_goals = _label(root, 15, Color(0.95, 0.85, 0.5))
	_goals.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_goals.offset_top = 58 + _top_extra
	_goals.offset_left = 12
	_goals.add_theme_color_override("font_outline_color", Color.BLACK)
	_goals.add_theme_constant_override("outline_size", 4)
	_wanted = _label(root, 15, Color(1.0, 0.4, 0.35))
	_wanted.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_wanted.offset_top = 80 + _top_extra
	_wanted.offset_left = 12
	_wanted.add_theme_color_override("font_outline_color", Color.BLACK)
	_wanted.add_theme_constant_override("outline_size", 4)

	# Recruit panel (bottom-left). It has a fixed place and size so the hire
	# buttons never move: the queue, selection and help text below them
	# change all the time, so they sit in a scroll area of their own.
	# It can be folded away to a small bar to free the screen.
	var cmd := PanelContainer.new()
	_hire_panel = cmd
	cmd.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	cmd.offset_left = 12
	cmd.offset_bottom = -12
	cmd.clip_contents = true
	cmd.add_theme_stylebox_override("panel", _panel_style())
	root.add_child(cmd)
	var outer := VBoxContainer.new()
	cmd.add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var title := _label(head, 16)
	title.text = "Hire at headquarters"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hire_toggle = Button.new()
	_hire_toggle.focus_mode = Control.FOCUS_NONE
	_hire_toggle.pressed.connect(toggle_hire_menu)
	head.add_child(_hire_toggle)
	_hire_body = VBoxContainer.new()
	_hire_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_hire_body)
	var col := _hire_body
	_reputation = _label(col, 13, Color(0.85, 0.78, 0.55))
	var row := HBoxContainer.new()
	col.add_child(row)
	for i in GameData.BOARD_SIZE:
		var b := Button.new()
		b.custom_minimum_size = HIRE_BUTTON_SIZE
		b.clip_text = true
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(main.recruit.bind(i))
		row.add_child(b)
		_buttons.append(b)
	_hitman_button = Button.new()
	_hitman_button.custom_minimum_size = HIRE_BUTTON_SIZE + Vector2(16, 0)
	_hitman_button.clip_text = true
	_hitman_button.focus_mode = Control.FOCUS_NONE
	_hitman_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hitman_button.add_theme_font_size_override("font_size", 12)
	_hitman_button.add_theme_color_override("font_color", Color(1.0, 0.78, 0.72))
	_hitman_button.pressed.connect(main.recruit.bind(GameData.HITMAN_SLOT))
	row.add_child(VSeparator.new())
	row.add_child(_hitman_button)
	# The racketeer on a row of his own below: he runs rackets, he doesn't fight.
	var row2 := HBoxContainer.new()
	col.add_child(row2)
	_racketeer_button = Button.new()
	_racketeer_button.custom_minimum_size = Vector2(HIRE_BUTTON_SIZE.x * 2.0, 0)
	_racketeer_button.clip_text = true
	_racketeer_button.focus_mode = Control.FOCUS_NONE
	_racketeer_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_racketeer_button.add_theme_font_size_override("font_size", 12)
	_racketeer_button.add_theme_color_override("font_color", Color(0.8, 0.95, 0.75))
	_racketeer_button.pressed.connect(main.recruit.bind(GameData.RACKETEER_SLOT))
	row2.add_child(_racketeer_button)
	_racketeer_info = _label(row2, 12, Color(0.8, 0.85, 0.75))
	_racketeer_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_racketeer_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(scroll)
	var scroll_box := VBoxContainer.new()
	scroll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(scroll_box)
	col = scroll_box  # everything below scrolls
	_queue = _label(col, 14)
	_in_hq_list = _label(col, 13, Color(0.98, 0.9, 0.55))
	_in_hq_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_in_hq_buttons = HFlowContainer.new()
	_in_hq_buttons.visible = false
	col.add_child(_in_hq_buttons)
	_in_hq_row = HBoxContainer.new()
	_in_hq_row.visible = false
	col.add_child(_in_hq_row)
	_picked_out_btn = Button.new()
	_picked_out_btn.focus_mode = Control.FOCUS_NONE
	_picked_out_btn.add_theme_font_size_override("font_size", 12)
	_picked_out_btn.tooltip_text = "Only the crew picked above step out of the headquarters and are selected. The rest stay inside."
	_picked_out_btn.pressed.connect(func(): main.request_leave_hq_picked())
	_in_hq_row.add_child(_picked_out_btn)
	_pick_all_btn = Button.new()
	_pick_all_btn.focus_mode = Control.FOCUS_NONE
	_pick_all_btn.add_theme_font_size_override("font_size", 12)
	_pick_all_btn.pressed.connect(_toggle_pick_all)
	_in_hq_row.add_child(_pick_all_btn)
	_selection = _label(col, 14, Color(0.6, 1.0, 0.6))
	_skills = _label(col, 13, Color(0.85, 0.9, 0.85))
	for l in [_queue, _selection, _skills]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_promote_row = HBoxContainer.new()
	_promote_row.visible = false
	col.add_child(_promote_row)
	for spec in GameData.SPECIALTY_ORDER:
		var info: Dictionary = GameData.SPECIALTIES[spec]
		var pb := Button.new()
		pb.text = "Make %s" % info["name"]
		pb.tooltip_text = "%s. Costs $%d." % [info["blurb"], GameData.PROMOTE_COST]
		pb.focus_mode = Control.FOCUS_NONE
		pb.pressed.connect(main.promote_selected.bind(spec))
		_promote_row.add_child(pb)
		_promote_buttons[spec] = pb
	_help = _label(col, 12, Color(0.7, 0.7, 0.7))

	# Minimap (bottom-right)
	_minimap = preload("res://scripts/minimap.gd").new()
	_minimap.main = main
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	# Keep the city's shape: fit it in a 360 x 236 box.
	var fit := minf(360.0 / GameData.WORLD_SIZE.x, 236.0 / GameData.WORLD_SIZE.y)
	var mini_size := (GameData.WORLD_SIZE * fit).round()
	_minimap.offset_left = -12 - mini_size.x
	_minimap.offset_top = -12 - mini_size.y
	_minimap.offset_right = -12
	_minimap.offset_bottom = -12
	root.add_child(_minimap)
	# Which police precinct the mouse (or, failing that, the camera) is over.
	_zone = _label(root, 15, Color(0.75, 0.85, 1.0))
	_zone.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_zone.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_zone.offset_left = -700
	_zone.offset_right = -12
	_zone.offset_top = -40 - mini_size.y
	_zone.offset_bottom = -16 - mini_size.y

	_layout_hire_menu()
	Keys.changed.connect(_layout_hire_menu)
	_build_business_panel(root)
	_build_territory(root)
	_build_save_panel(root)
	_build_newspaper(root)
	_build_help_panel(root)

	# Notifications and pause
	_notice = _label(root, 20, Color(1.0, 0.92, 0.6))
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.offset_top = 96 + _top_extra
	_notice.offset_left = -300
	_notice.offset_right = 300
	_build_pause_menu(root)

	# End banner
	_end_panel = PanelContainer.new()
	_end_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_end_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_end_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_end_panel.visible = false
	var end_style := _panel_style()
	end_style.bg_color.a = 0.97  # the score table must read cleanly over the city
	end_style.set_content_margin_all(18)
	_end_panel.add_theme_stylebox_override("panel", end_style)
	root.add_child(_end_panel)
	var end_box := VBoxContainer.new()
	end_box.alignment = BoxContainer.ALIGNMENT_CENTER
	end_box.add_theme_constant_override("separation", 14)
	_end_panel.add_child(end_box)
	_end_title = _label(end_box, 44)
	_end_reason = _label(end_box, 20)
	_score_scroll = ScrollContainer.new()
	_score_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_score_scroll.visible = false
	end_box.add_child(_score_scroll)
	_score_grid = GridContainer.new()
	_score_grid.add_theme_constant_override("h_separation", 22)
	_score_grid.add_theme_constant_override("v_separation", 2)
	_score_scroll.add_child(_score_grid)
	var again := Button.new()
	_key_button(again, "Back to menu" if main.online else "Play again", "restart")
	again.focus_mode = Control.FOCUS_NONE
	again.pressed.connect(main.restart)
	end_box.add_child(again)
	for l in [_end_title, _end_reason]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_build_menu_bar(root)
	_refresh_key_hints()
	Keys.changed.connect(_refresh_key_hints)


# --- Menu bar ----------------------------------------------------------------------

## [id, label, action for the key hint ("" = none)] per menu; id -1 = separator.
const MENU_GAME := 0
const MENU_VIEW := 1
const MENU_HELP := 2
const MENU_ITEMS := {
	"Game": [
		["pause", "Pause / resume", "pause"],
		["saves", "Save / load...", "saves"],
		["quick_save", "Quick save", "quick_save"],
		["quick_load", "Quick load", "quick_load"],
		["-", "", ""],
		["clock_faster", "City clock faster", "clock_faster"],
		["clock_slower", "City clock slower", "clock_slower"],
		["clock_0", "", ""],
		["clock_1", "", ""],
		["clock_2", "", ""],
		["clock_3", "", ""],
		["clock_4", "", ""],
		["-", "", ""],
		["mute", "Sound on / off", "mute"],
		["controls", "Settings: controls and sound...", ""],
		["-", "", ""],
		["quit", "Quit to menu", ""],
	],
	"View": [
		["territory", "Territory screen", "territory"],
		["hire_menu", "Show / hide the hire menu", "hire_menu"],
		["home", "Camera to our HQ", "home"],
		["boss", "Select the boss", "boss"],
		["find_bank", "Camera to the next bank", "find_bank"],
		["city_hall", "Camera to City Hall", ""],
	],
	"Crew": [
		["mode_evasive", "Attack mode: Evasive", "mode_evasive"],
		["mode_cautious", "Attack mode: Cautious", "mode_cautious"],
		["mode_aggressive", "Attack mode: Aggressive", "mode_aggressive"],
		["-", "", ""],
		["stop", "Stop", "stop"],
	],
	"Help": [
		["help_skills", "Skills explained...", "help"],
		["help_types", "Gangster types...", ""],
		["help_money", "Money and banks...", ""],
		["help_politics", "City Hall: mayors, governor, elections...", ""],
		["help_keys", "Keys and mouse...", ""],
	],
}


func _build_menu_bar(root: Control) -> void:
	var strip := PanelContainer.new()
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_bottom = MENU_BAR_HEIGHT
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.11, 0.09, 0.97)
	sb.border_color = Color(0.55, 0.45, 0.25, 0.8)
	sb.border_width_bottom = 1
	sb.content_margin_left = 6
	strip.add_theme_stylebox_override("panel", sb)
	root.add_child(strip)
	var bar := MenuBar.new()
	bar.flat = true
	bar.focus_mode = Control.FOCUS_NONE
	strip.add_child(bar)
	for title in MENU_ITEMS:
		var pm := PopupMenu.new()
		pm.name = title
		pm.add_theme_font_size_override("font_size", 15)
		pm.id_pressed.connect(_on_menu_item.bind(title))
		pm.about_to_popup.connect(_refresh_menu.bind(title))
		bar.add_child(pm)
		_menus[title] = pm
	_refresh_menu_labels()


## Labels with the current keys; redone whenever keys change.
func _refresh_menu_labels() -> void:
	for title in _menus:
		var pm: PopupMenu = _menus[title]
		pm.clear()
		var items: Array = MENU_ITEMS[title]
		for i in items.size():
			var it: Array = items[i]
			if it[0] == "-":
				pm.add_separator()
				continue
			var label: String = it[1]
			if it[0] == "quit" and main.online:
				label = "Leave the match"
			if it[2] != "":
				label += "    [%s]" % Keys.hint(it[2])
			if it[0].begins_with("clock_") and it[0].substr(6).is_valid_int():
				var sp: float = GameData.CLOCK_SPEEDS[int(it[0].substr(6))]
				pm.add_radio_check_item("    Clock: 1 day = %s  (%s game min per second)" % [GameData.clock_day_text(sp), str(sp)], i)
				continue
			pm.add_item(label, i)


## Grey out what can't be done right now, just before a menu opens.
func _refresh_menu(title: String) -> void:
	var pm: PopupMenu = _menus[title]
	var items: Array = MENU_ITEMS[title]
	for idx in pm.item_count:
		var id := pm.get_item_id(idx)
		if id < 0 or id >= items.size():
			continue
		var why := ""
		match items[id][0]:
			"pause":
				why = "The match is over." if main.game_over else ""
			"quick_save":
				why = main.save_error()
			"quick_load":
				why = main.load_error("quick")
			"boss":
				why = "" if main.boss_of(main.local_family) != null else "Our boss is gone."
			"mode_evasive", "mode_cautious", "mode_aggressive", "stop":
				why = "" if main.selected.any(func(u): return is_instance_valid(u) and u.takes_mode()) else "Select some of our crew first."
			"clock_faster":
				why = "The clock is already at its fastest." if main.clock_speed_index() == GameData.CLOCK_SPEEDS.size() - 1 else ""
			"clock_slower":
				why = "The clock is already at its slowest." if main.clock_speed_index() == 0 else ""
		if items[id][0].begins_with("clock_") and items[id][0].substr(6).is_valid_int():
			pm.set_item_checked(idx, int(items[id][0].substr(6)) == main.clock_speed_index())
		pm.set_item_disabled(idx, why != "")
		pm.set_item_tooltip(idx, why)


func _on_menu_item(id: int, title: String) -> void:
	var cmd: String = MENU_ITEMS[title][id][0]
	if cmd.begins_with("clock_") and cmd.substr(6).is_valid_int():
		main.set_clock_speed(GameData.CLOCK_SPEEDS[int(cmd.substr(6))])
		return
	match MENU_ITEMS[title][id][0]:
		"pause":
			main.toggle_pause()
		"saves":
			toggle_save_panel()
		"quick_save":
			main.quick_save()
		"quick_load":
			main.load_from("quick")
		"clock_faster":
			main.step_clock_speed(1)
		"clock_slower":
			main.step_clock_speed(-1)
		"mute":
			Sfx.toggle_mute()
			notify("Sound off" if Sfx.muted else "Sound on")
		"controls":
			_open_controls()
		"quit":
			main.quit_to_menu()
		"territory":
			toggle_territory()
		"hire_menu":
			toggle_hire_menu()
		"home":
			main.center_camera(main.hqs[main.local_family].position)
		"boss":
			main.select_boss()
		"find_bank":
			main.find_next_bank()
		"mode_evasive":
			main.request_mode(main.selected, GameData.MODE_EVASIVE)
		"mode_cautious":
			main.request_mode(main.selected, GameData.MODE_CAUTIOUS)
		"mode_aggressive":
			main.request_mode(main.selected, GameData.MODE_AGGRESSIVE)
		"stop":
			main.request_stop(main.selected)
		"help_skills":
			open_help(HelpPanel.TAB_SKILLS)
		"help_types":
			open_help(HelpPanel.TAB_TYPES)
		"help_money":
			open_help(HelpPanel.TAB_MONEY)
		"help_politics":
			open_help(HelpPanel.TAB_POLITICS)
		"city_hall":
			main.center_camera(main.city_hall.hall_rect.get_center())
			main.select_hall("hall")
		"help_keys":
			open_help(HelpPanel.TAB_KEYS)


# --- Help window -------------------------------------------------------------------

func _build_help_panel(root: Control) -> void:
	_help_panel = HelpPanel.new()
	_help_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_help_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_help_panel.visible = false
	_help_panel.closed.connect(close_help)
	root.add_child(_help_panel)


func help_visible() -> bool:
	return _help_panel.visible


## True while a screen covers the map (help, saves, territory, newspaper,
## controls): the mouse wheel and screen-edge scrolling then leave the map alone.
func covers_map() -> bool:
	return _help_panel.visible or _save_panel.visible or _territory.visible or _paper.visible or _controls.visible


## Opening help pauses a single player match until it closes, like the save screen.
func open_help(tab := HelpPanel.TAB_SKILLS) -> void:
	_help_panel.show_tab(tab)
	if _help_panel.visible:
		return
	_help_panel.visible = true
	if not main.online:
		_paused_before_help = main.get_tree().paused
		main.get_tree().paused = true
		set_paused(main.get_tree().paused and not main.game_over)


func close_help() -> void:
	if not _help_panel.visible:
		return
	_help_panel.visible = false
	if not main.online:
		if not main.game_over:
			main.get_tree().paused = _paused_before_help
		set_paused(main.get_tree().paused and not main.game_over)


func toggle_help() -> void:
	if _help_panel.visible:
		close_help()
	else:
		open_help()


## Sets a button to "text  [key]" and keeps the key part up to date.
func _key_button(b: Button, text: String, action: String, extra := "") -> void:
	_keyed.append([b, text, action, extra])
	b.text = "%s  [%s%s]" % [text, Keys.hint(action), extra]


func _refresh_key_hints() -> void:
	for k in _keyed:
		k[0].text = "%s  [%s%s]" % [k[1], Keys.hint(k[2]), k[3]]
	var h := func(a): return Keys.hint(a)
	_help.text = ("Left-drag: select · Right-click: move / attack / send crew inside a business or our HQ\n" +
		"%s + click: attack-move · %s: stop · %s/%s/%s: evasive/cautious/aggressive · %s: select all · %s: hire · %s: save group, %s: pick it\n" +
		"%s: boss · %s: boss hides in HQ · %s: all out of HQ · %s: picked crew out · %s: repair HQ · %s: home · %s: hide this menu\n" +
		"Click a business: details, %s: buy it out · Click a middle lot: start a racket, %s: send a racketeer to run it\n" +
		"Click a station or chief, %s: bribe · Click the prison, %s: bail out our crew\n" +
		"Banks (%s finds one): send crew to the door, then %s deposit, %s withdraw, %s buy the manager to launder\n" +
		"Rivals look like civilians until spotted · %s: territory · %s / Esc: pause · %s/%s: quick save/load · %s: saves") % [
		h.call("attack_move"), h.call("stop"), h.call("mode_evasive"), h.call("mode_cautious"), h.call("mode_aggressive"), h.call("select_all"), _range_hint("hire_1", "hire_racketeer"),
		_range_hint("group_save_1", "group_save_9"), _range_hint("group_1", "group_9"),
		h.call("boss"), h.call("boss_hq"), h.call("all_out"), h.call("picked_out"), h.call("repair_hq"), h.call("home"), h.call("hire_menu"),
		h.call("takeover"), h.call("send_racketeer"), h.call("bribe"), h.call("bribe"),
		h.call("find_bank"), h.call("bank_deposit"), h.call("bank_withdraw"), h.call("bribe"),
		h.call("territory"), h.call("pause"), h.call("quick_save"), h.call("quick_load"), h.call("saves")]
	if not main.allies_of(main.local_family).is_empty():
		_help.text += "\nAllies: %s calls them to the mouse · %s gives the poorest ally $%d" % [h.call("ping"), h.call("gift"), GameData.GIFT_AMOUNT]
	_help.text += "\n%s: help (skills, gangster types) · Change keys: Game menu > Settings" % h.call("help")
	_help_panel.set_keys_text(_help.text)
	_refresh_menu_labels()
	_gift_btn.tooltip_text = "Hand money to the ally who has the least. %s drops a call for help at the mouse that your allies see." % h.call("ping")


## "Shift+1-5" for two keys that only differ in the last part, else "Shift+1-Shift+5".
func _range_hint(first: String, last: String) -> String:
	var a := Keys.hint(first)
	var b := Keys.hint(last)
	var cut := a.rfind("+") + 1
	if cut > 0 and b.begins_with(a.substr(0, cut)):
		return "%s-%s" % [a, b.substr(cut)]
	return "%s-%s" % [a, b]


func _open_controls() -> void:
	_paused.visible = false
	_controls.open()


func _build_pause_menu(root: Control) -> void:
	_paused = PanelContainer.new()
	_paused.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_paused.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_paused.grow_vertical = Control.GROW_DIRECTION_BOTH
	_paused.custom_minimum_size = Vector2(320, 0)
	_paused.add_theme_stylebox_override("panel", _panel_style())
	_paused.visible = false
	root.add_child(_paused)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_paused.add_child(box)
	var title := _label(box, 44)
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paused_info = _label(box, 15, Color(0.75, 0.75, 0.75))
	_paused_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var resume := Button.new()
	_key_button(resume, "Resume", "pause", " / Esc")
	resume.focus_mode = Control.FOCUS_NONE
	resume.pressed.connect(main.toggle_pause)
	box.add_child(resume)
	_paused_save = Button.new()
	_key_button(_paused_save, "Save / Load", "saves")
	_paused_save.focus_mode = Control.FOCUS_NONE
	_paused_save.pressed.connect(toggle_save_panel)
	box.add_child(_paused_save)
	var settings := Button.new()
	settings.text = "Settings: controls and sound"
	settings.tooltip_text = "Change which key does what."
	settings.focus_mode = Control.FOCUS_NONE
	settings.pressed.connect(_open_controls)
	box.add_child(settings)
	_controls = ControlsPanel.new()
	_controls.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_controls.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_controls.grow_vertical = Control.GROW_DIRECTION_BOTH
	_controls.visible = false
	_controls.closed.connect(func(): set_paused(main.get_tree().paused))
	root.add_child(_controls)
	var quit := Button.new()
	quit.text = "Leave the match" if main.online else "Quit to menu"
	quit.tooltip_text = "The computer takes over your family." if main.online else "Unsaved progress is lost."
	quit.focus_mode = Control.FOCUS_NONE
	quit.pressed.connect(main.quit_to_menu)
	box.add_child(quit)


func _build_business_panel(root: Control) -> void:
	_biz_panel = PanelContainer.new()
	# Above the minimap, so it never covers the recruit panel.
	_biz_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_biz_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_biz_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_biz_panel.offset_left = -12
	_biz_panel.offset_right = -12
	_biz_panel.offset_top = -260
	_biz_panel.offset_bottom = -260
	_biz_panel.custom_minimum_size = Vector2(360, 0)
	_biz_panel.add_theme_stylebox_override("panel", _panel_style())
	_biz_panel.visible = false
	root.add_child(_biz_panel)
	var col := VBoxContainer.new()
	_biz_panel.add_child(col)
	_biz_title = _label(col, 20, Color(0.95, 0.85, 0.5))
	_hp_bar = ProgressBar.new()
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(0, 10)
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.2, 0.2, 0.22)
	_hp_bar.add_theme_stylebox_override("background", bg)
	_hp_bar.add_theme_stylebox_override("fill", StyleBoxFlat.new())
	_hp_bar.visible = false
	col.add_child(_hp_bar)
	_biz_info = _label(col, 14)
	_biz_button = Button.new()
	_biz_button.focus_mode = Control.FOCUS_NONE
	_biz_button.pressed.connect(_on_panel_button)
	col.add_child(_biz_button)
	_guards_button = Button.new()
	_guards_button.focus_mode = Control.FOCUS_NONE
	_guards_button.pressed.connect(func(): main.guards_out_selected())
	_guards_button.visible = false
	col.add_child(_guards_button)
	_guard_row = HBoxContainer.new()
	_guard_row.visible = false
	col.add_child(_guard_row)
	_hire_guard_button = Button.new()
	_hire_guard_button.focus_mode = Control.FOCUS_NONE
	_hire_guard_button.pressed.connect(func(): main.hire_guard_selected())
	_guard_row.add_child(_hire_guard_button)
	_dismiss_guard_button = Button.new()
	_dismiss_guard_button.focus_mode = Control.FOCUS_NONE
	_dismiss_guard_button.pressed.connect(func(): main.dismiss_guard_selected())
	_guard_row.add_child(_dismiss_guard_button)
	_mode_row = HBoxContainer.new()
	_mode_row.visible = false
	col.add_child(_mode_row)
	for m in GameData.ATTACK_MODES.size():
		var mb := Button.new()
		mb.focus_mode = Control.FOCUS_NONE
		mb.toggle_mode = true
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.tooltip_text = GameData.ATTACK_MODES[m]["tip"]
		mb.pressed.connect(func(): main.request_mode(main.selected, m))
		_mode_row.add_child(mb)
		_mode_buttons.append(mb)
	_renew_button = CheckButton.new()
	_renew_button.focus_mode = Control.FOCUS_NONE
	_renew_button.text = "Keep him on the payroll: pay again when the deal runs out  [%s]" % Keys.hint("renew")
	_renew_button.toggled.connect(func(_on): main.toggle_renew_selected())
	_renew_button.visible = false
	col.add_child(_renew_button)
	_lot_row = HBoxContainer.new()
	col.add_child(_lot_row)
	for k in GameData.ILLEGAL_ORDER:
		var info: Dictionary = GameData.ILLEGAL_TYPES[k]
		var b := Button.new()
		b.text = "%s\n$%d" % [info["name"], info["cost"]]
		b.custom_minimum_size = Vector2(130, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func(): main.build_selected(k))
		_lot_row.add_child(b)
		_lot_buttons[k] = b
	_send_racketeer_btn = Button.new()
	_send_racketeer_btn.focus_mode = Control.FOCUS_NONE
	_send_racketeer_btn.visible = false
	_send_racketeer_btn.pressed.connect(func(): main.send_racketeer_selected())
	col.add_child(_send_racketeer_btn)
	_bank_row = HBoxContainer.new()
	_bank_row.visible = false
	col.add_child(_bank_row)
	for a in [["deposit", "Deposit $%d" % GameData.BANK_MOVE, "bank_deposit"], ["withdraw", "Withdraw $%d" % GameData.BANK_MOVE, "bank_withdraw"]]:
		var b := Button.new()
		_key_button(b, a[1], a[2])
		b.custom_minimum_size = Vector2(170, 34)
		b.focus_mode = Control.FOCUS_NONE
		var action: String = a[0]
		b.pressed.connect(func(): main.bank_selected(action))
		_bank_row.add_child(b)
		_bank_buttons[action] = b
	_hall_box = VBoxContainer.new()
	_hall_box.visible = false
	col.add_child(_hall_box)
	_build_bank_bar(root)


## A bar under the top bar that pops up while our crew is at a bank door.
func _build_bank_bar(root: Control) -> void:
	_bank_bar = PanelContainer.new()
	_bank_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_bank_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bank_bar.offset_top = 96 + _top_extra
	var style := _panel_style()
	style.border_color = Color(0.4, 0.75, 0.4)
	style.set_border_width_all(2)
	_bank_bar.add_theme_stylebox_override("panel", style)
	_bank_bar.visible = false
	root.add_child(_bank_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_bank_bar.add_child(row)
	_bank_bar_label = _label(row, 16, Color(0.75, 0.95, 0.7))
	for a in [["deposit", "Deposit $%d" % GameData.BANK_MOVE, "bank_deposit"], ["withdraw", "Withdraw $%d" % GameData.BANK_MOVE, "bank_withdraw"], ["deal", "Buy the manager", "bribe"]]:
		var b := Button.new()
		_key_button(b, a[1], a[2])
		b.focus_mode = Control.FOCUS_NONE
		var action: String = a[0]
		b.pressed.connect(func(): main.bank_action(main.bank_with_crew(main.local_family), action))
		row.add_child(b)
		_bank_bar_buttons[action] = b


func _update_bank_bar() -> void:
	var p: int = main.local_family
	var k = main.bank_with_crew(p)
	_bank_bar.visible = k != null and main.selected_bank != k and not main.eliminated[p]
	if not _bank_bar.visible:
		return
	_bank_bar_label.text = "Our crew is at %s · account $%s" % [k.bank_name, GameData.money_text(main.savings[p])]
	for a in _bank_bar_buttons:
		var e: String = main.bank_error(p, k.index, a)
		var b: Button = _bank_bar_buttons[a]
		b.disabled = e != ""
		b.tooltip_text = e
	var deal: Button = _bank_bar_buttons["deal"]
	deal.visible = k.launderer != p
	deal.text = "%s $%d  [%s]" % ["Buy the manager away" if k.launderer >= 0 else "Buy the manager to launder", k.deal_cost(p), Keys.hint("bribe")]


func _build_territory(root: Control) -> void:
	_territory = PanelContainer.new()
	_territory.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_territory.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_territory.grow_vertical = Control.GROW_DIRECTION_BOTH
	_territory.add_theme_stylebox_override("panel", _panel_style())
	_territory.visible = false
	root.add_child(_territory)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_territory.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := _label(head, 26, Color(0.95, 0.85, 0.5))
	title.text = "Territory and rackets"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close := Button.new()
	_key_button(close, "Close", "territory")
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle_territory)
	head.add_child(close)
	var hint := _label(col, 13, Color(0.7, 0.7, 0.7))
	hint.text = "Income is paid every hour on the city clock. Run a district by holding more than half its businesses. Click a district to go there.\nRival turf shows as our crew last saw it."
	_territory_grid = GridContainer.new()
	_territory_grid.columns = 7
	_territory_grid.add_theme_constant_override("h_separation", 22)
	_territory_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(_territory_grid)
	_territory_totals = _label(col, 16, Color(0.95, 0.85, 0.4))


func _build_save_panel(root: Control) -> void:
	_save_panel = PanelContainer.new()
	_save_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_save_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_save_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_save_panel.custom_minimum_size = Vector2(720, 0)
	_save_panel.add_theme_stylebox_override("panel", _panel_style())
	_save_panel.visible = false
	root.add_child(_save_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_save_panel.add_child(box)
	var title := _label(box, 26, Color(0.95, 0.85, 0.5))
	title.text = "Save or load the game"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_rows = VBoxContainer.new()
	_save_rows.add_theme_constant_override("separation", 6)
	box.add_child(_save_rows)
	_save_status = _label(box, 15, Color(1.0, 0.9, 0.6))
	_save_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var close := Button.new()
	close.text = "Close  [Esc]"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(toggle_save_panel)
	box.add_child(close)


func save_panel_visible() -> bool:
	return _save_panel.visible


## Opening the save screen pauses a single player match until it closes.
func toggle_save_panel() -> void:
	_save_panel.visible = not _save_panel.visible
	if not main.online:
		if _save_panel.visible:
			_paused_before_save = main.get_tree().paused
			main.get_tree().paused = true
		elif not main.game_over:
			main.get_tree().paused = _paused_before_save
		set_paused(main.get_tree().paused and not main.game_over)
	if _save_panel.visible:
		_save_status.text = ""
		_refresh_save_rows()


func _refresh_save_rows() -> void:
	for c in _save_rows.get_children():
		c.queue_free()
	for slot in SaveGame.SLOTS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_save_rows.add_child(row)
		var info := _label(row, 15)
		info.text = SaveGame.describe(slot)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var save := Button.new()
		save.text = "Save here"
		save.focus_mode = Control.FOCUS_NONE
		save.disabled = main.save_error() != ""
		save.tooltip_text = main.save_error()
		save.pressed.connect(_on_save.bind(slot))
		row.add_child(save)
		var load := Button.new()
		load.text = "Load"
		load.focus_mode = Control.FOCUS_NONE
		load.disabled = main.load_error(slot) != ""
		load.tooltip_text = main.load_error(slot)
		load.pressed.connect(main.load_from.bind(slot))
		row.add_child(load)
	if main.save_error() != "":
		_save_status.text = main.save_error()


func _on_save(slot: String) -> void:
	var err: String = main.save_to(slot)
	_save_status.text = err if err != "" else "Saved to %s." % SaveGame.slot_label(slot).to_lower()
	_refresh_save_rows()


func _build_newspaper(root: Control) -> void:
	_paper = PanelContainer.new()
	_paper.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_paper.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_paper.grow_vertical = Control.GROW_DIRECTION_BOTH
	_paper.custom_minimum_size = Vector2(620, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.93, 0.9, 0.82)
	style.border_color = Color(0.2, 0.18, 0.15)
	style.set_border_width_all(3)
	style.set_content_margin_all(22)
	_paper.add_theme_stylebox_override("panel", style)
	_paper.visible = false
	root.add_child(_paper)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_paper.add_child(col)
	var ink := Color(0.1, 0.09, 0.08)
	var mast := _label(col, 38, ink)
	mast.text = GameData.NEWSPAPER.to_upper()
	mast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paper_issue = _label(col, 13, Color(0.3, 0.28, 0.25))
	_paper_issue.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(HSeparator.new())
	_paper_headline = _label(col, 26, ink)
	_paper_headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paper_headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(HSeparator.new())
	_paper_body = _label(col, 16, Color(0.15, 0.14, 0.12))
	_paper_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var close := Button.new()
	close.text = "Fold the paper"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(func(): _paper.visible = false)
	col.add_child(close)


## The weekly front page: what the city has been talking about.
func show_newspaper(paper: Dictionary) -> void:
	_paper_issue.text = "Sunday edition  ·  Week %d  ·  Five cents" % paper["week"]
	_paper_headline.text = paper["headline"]
	_paper_body.text = "\n\n".join(paper["stories"])
	_paper.visible = true


func newspaper_visible() -> bool:
	return _paper.visible


func close_newspaper() -> void:
	_paper.visible = false


func territory_visible() -> bool:
	return _territory.visible


## Fold the hire panel down to its title bar, or open it again.
func toggle_hire_menu() -> void:
	hire_menu_open = not hire_menu_open
	_layout_hire_menu()


func _layout_hire_menu() -> void:
	var size: Vector2 = RECRUIT_PANEL_SIZE if hire_menu_open else HIRE_FOLDED_SIZE
	_hire_body.visible = hire_menu_open
	_hire_panel.offset_right = 12 + size.x
	_hire_panel.offset_top = -12 - size.y
	_hire_toggle.text = "%s  [%s]" % ["Hide" if hire_menu_open else "Show", Keys.hint("hire_menu")]
	_hire_toggle.tooltip_text = "Fold the hire menu away to see more of the city" if hire_menu_open else "Open the hire menu"


func toggle_territory() -> void:
	_territory.visible = not _territory.visible
	if _territory.visible:
		_refresh_territory()


func _refresh_territory() -> void:
	for c in _territory_grid.get_children():
		_territory_grid.remove_child(c)
		c.queue_free()
	var p: int = main.local_family
	for h in ["District", "Run by", "Businesses", "Ours (protected / owned)", "Rivals", "Our income", "Bonus"]:
		_label(_territory_grid, 14, Color(0.7, 0.65, 0.5)).text = h
	var total_ours := 0
	for d in main.districts:
		var go := Button.new()
		go.text = d.district_name
		go.flat = true
		go.alignment = HORIZONTAL_ALIGNMENT_LEFT
		go.focus_mode = Control.FOCUS_NONE
		go.pressed.connect(func():
			main.center_camera(d.center())
			toggle_territory())
		_territory_grid.add_child(go)
		var boss := "nobody"
		var boss_col := Color(0.7, 0.7, 0.7)
		if d.shown_controller != GameData.NEUTRAL:
			boss = GameData.FAMILY_SHORT[d.shown_controller]
			boss_col = GameData.FAMILY_COLORS[d.shown_controller].lightened(0.3)
		_label(_territory_grid, 15, boss_col).text = boss
		var known: Array = d.known_takings()
		_label(_territory_grid, 15).text = "%d  ($%d takings)" % [d.businesses.size(), known[0]] if known[1] == 0 \
			else "%d  ($%d+ takings, %d unscouted)" % [d.businesses.size(), known[0], known[1]]
		var held: int = d.held_by(p)
		var owned: int = d.owned_by(p)
		total_ours += held
		_label(_territory_grid, 15, GameData.FAMILY_COLORS[p].lightened(0.4)).text = "%d  (%d / %d)" % [held, held - owned, owned]
		var rivals := []
		for f in main.active_families():
			if f != p and d.shown_held_by(f) > 0:
				rivals.append("%s %d" % [GameData.FAMILY_SHORT[f], d.shown_held_by(f)])
		_label(_territory_grid, 14, Color(0.85, 0.7, 0.7)).text = ", ".join(rivals) if not rivals.is_empty() else "-"
		_label(_territory_grid, 15, Color(0.95, 0.85, 0.4)).text = "$%d" % d.income_for(p)
		_label(_territory_grid, 14, Color(0.8, 0.8, 0.8)).text = "$%d%s" % [GameData.district_bonus(d.bonus), "  (ours)" if d.controller == p else ""]
	var parts: Dictionary = main.income_breakdown(p)
	_territory_totals.text = "Protection $%d  +  Owned businesses $%d  +  Back-room rackets $%d  +  District bonuses $%d  +  Headquarters $%d  =  $%d per hour\nOnly owned businesses pay clean money ($%d). The rest is dirty: our fronts and %d bought bank(s) launder up to $%d of it an hour.\nBusinesses: %d of %d (%d owned)  ·  Whole blocks: %d (%d rackets)  ·  Districts run: %d of %d" % [
		parts["protection"], parts["owned"], parts["illegal"], parts["bonus"], parts["hq"], main.income_of(p), main.clean_income_of(p), main.banks_of(p).size(), main.launder_capacity(p),
		total_ours, main.businesses.size(), main.businesses_held(p, true), main.blocks_held(p), main.operations_of(p), main.districts_owned(p), main.districts.size()]


func _on_panel_button() -> void:
	if main.selected_hall == "state":
		main.request_city("bribe", -1)
	elif main.selected_lot != null:
		main.request_city("tip", main.selected_lot.index)
	elif main.prison_selected:
		main.bail_selected()
	elif main.selected_bank != null:
		main.bank_selected("deal")
	elif main.selected_precinct >= 0:
		main.bribe_selected()
	else:
		main.takeover_selected()


## A cop on the street: who he is and what he's up to. Cops take no orders.
func _update_cop_panel() -> void:
	var c = main.selected_cop
	var pr: Dictionary = main.police.deal(c.home)
	_biz_title.text = c.display_name()
	var task: int = c.current_task()
	_set_hp_bar(c.hp / c.max_hp)
	var trooper: bool = main.police.is_trooper(c)
	var lines := [
		"%s, under %s" % ["State trooper" if trooper else pr["name"], pr["chief"]],
		"Right now: %s" % Cop.TASKS[task],
		"Health %d / %d · Shooting %d · Eyes %d" % [ceili(c.hp), int(c.max_hp), GameData.COP_SKILLS[GameData.SHOOTING], GameData.COP_SKILLS[GameData.EYES]],
	]
	var payer: int = main.police.cop_owner_shown(c)
	if payer == main.local_family:
		lines.append("Bribed by us: he leaves our crew alone %s" % ("anywhere in the city" if trooper else "in his precinct"))
	elif payer >= 0:
		lines.append("Bribed by the %ss (our Lookout nearby can tell): he leaves their crew alone" % GameData.FAMILY_SHORT[payer])
	elif main.police.lookout_near(c):
		lines.append("Nobody bribes him (our Lookout nearby would see it)")
	else:
		lines.append("Not bribed by us. Whether someone else pays him only shows")
		lines.append("while one of our Lookouts is in the neighbourhood.")
	if task == 2:
		lines.append("A raid squad: stop it before it searches the place, or the racket shuts.")
		lines.append("Shooting a cop makes our gangster wanted at once.")
	elif task == 1:
		lines.append("Hunting a gangster the police want. Pay %s to call it off." % ("the State Police chief" if trooper else "the chief"))
	else:
		lines.append("Cops only go after wanted gangsters and anyone who shoots at them.")
	_biz_info.text = "\n".join(lines)
	_biz_button.visible = false


## Our selected crew: who they are, their health and what they're up to.
func _update_unit_panel() -> void:
	_biz_button.visible = false
	var units: Array = main.selected.filter(func(u): return is_instance_valid(u) and u.hp > 0.0)
	var settable: Array = units.filter(func(u): return u.takes_mode())
	_mode_row.visible = not settable.is_empty()
	for m in _mode_buttons.size():
		var mb: Button = _mode_buttons[m]
		var n: int = settable.filter(func(u): return u.mode == m).size()
		mb.set_pressed_no_signal(n > 0)
		var label: String = GameData.ATTACK_MODES[m]["name"]
		if n > 0 and n < settable.size():
			label += " (%d)" % n
		mb.text = "%s  [%s]" % [label, Keys.hint(GameData.ATTACK_MODES[m]["key"])]
	if units.is_empty():
		_biz_title.text = "Nobody selected"
		_biz_info.text = ""
		return
	var lines := []
	if units.size() == 1:
		var u = units[0]
		_biz_title.text = u.display_name() + ("  ·  HUNTED" if u.is_hunted() else ("  ·  WANTED" if u.is_wanted() else ""))
		lines.append("%s of the %s family%s" % [u.stats["name"], GameData.FAMILY_SHORT[u.family], " (%s)" % GameData.SPECIALTIES[u.specialty]["name"] if u.specialty != "" else ""])
		_set_hp_bar(u.hp / u.max_hp)
		lines.append("Health %d / %d" % [ceili(u.hp), int(u.max_hp)])
		lines.append("Right now: %s" % u.activity_text())
		if u.takes_mode():
			lines.append("Attack mode: %s" % u.mode_name())
		var sk := []
		for k in GameData.SKILLS.size():
			sk.append("%s %d" % [GameData.SKILL_NAMES[k], u.skill(k)])
		lines.append(" · ".join(sk))
		lines.append("Damage %d · Range %d · %d kills · wage $%d/day" % [roundi(u.stats["damage"]), roundi(u.attack_range()), u.kills, u.wage()])
		if u.is_hunted():
			lines.append("HUNTED BY THE POLICE: they track him wherever he goes")
		elif u.is_wanted():
			lines.append("WANTED BY THE POLICE: cops search where he was last seen")
		elif u.heat > 0.05:
			lines.append("Not wanted. Police heat %.1f, wanted at %d, cooling off" % [u.heat, int(GameData.WANTED_HEAT)])
		else:
			lines.append("Not wanted by the police")
		if u.is_wanted():
			lines.append("Wanted for about %d more seconds if he lies low. Cops arrest him on" % ceili(wanted_seconds(u)))
			lines.append("sight unless their precinct chief is on our payroll.")
		if u.type_id == "boss":
			lines.append("If he dies, the family is finished.")
	else:
		_biz_title.text = "%d of our crew selected" % units.size()
		var total := 0.0
		var top := 0.0
		for u in units:
			total += u.hp
			top += u.max_hp
		_set_hp_bar(total / top)
		lines.append("Health together %d / %d" % [ceili(total), int(top)])
		var shown := 0
		for u in units:
			if shown == 9 and units.size() > 10:
				lines.append("... and %d more" % (units.size() - shown))
				break
			lines.append("%s, %s · %d / %d hp%s" % [u.display_name(), u.stats["name"], ceili(u.hp), int(u.max_hp), "  · WANTED" if u.is_wanted() else ""])
			shown += 1
	_biz_info.text = "\n".join(lines)


## Fill the panel's health bar, green to red as health runs out.
func _set_hp_bar(frac: float) -> void:
	_hp_bar.value = clampf(frac, 0.0, 1.0) * 100.0
	var fill := _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null:
		fill.bg_color = Color(0.85, 0.2, 0.15).lerp(Color(0.3, 0.8, 0.3), clampf(frac, 0.0, 1.0))


## State Security's office: what they do and how far their file on us is.
func _update_security_panel() -> void:
	var ss = main.state_security
	var p: int = main.local_family
	_biz_title.text = "State Security"
	_biz_button.visible = false
	var lines := [
		"Agents who go after dirty money. Hold more than $%s of dirty cash" % GameData.money_text(GameData.SECURITY_DIRTY),
		"and they open a file on us. Get under the line within %d game hours" % int(GameData.SECURITY_HOURS),
		"(launder or spend it) and the case is dropped. If not, %d%% of the time" % roundi(GameData.SECURITY_RAID_CHANCE * 100.0),
		"agents walk to our HQ (seize %d%% of the dirty cash) and our best racket" % roundi(GameData.SECURITY_SEIZE * 100.0),
		"(shut down for good). Shoot them before they get in. Nobody can bribe them.",
	]
	var dir = main.police.director()
	if dir != null:
		var dp: Dictionary = main.police.deal(main.police.agent_index())
		if dir.hp <= 0.0:
			lines.append("Their director was shot: State Security does nothing until a new one")
			lines.append("takes office in about %d game hours." % ceili(dp["vacant_left"] / main.seconds_per_hour()))
		else:
			lines.append("Run by %s, who is %s. He can't be bribed, but he can be shot:" % [dp["chief"], dir.activity()])
			lines.append("then State Security does nothing for %d game hours." % int(GameData.SECURITY_VACANT_HOURS))
	if ss == null:
		pass
	elif ss.file_text(p) != "":
		lines.append("")
		lines.append(ss.file_text(p))
	else:
		lines.append("")
		lines.append("No case against us right now. Our dirty cash: $%s" % GameData.money_text(main.dirty[p]))
	_biz_info.text = "\n".join(lines)


func _update_precinct_panel() -> void:
	var i: int = main.selected_precinct
	var pr: Dictionary = main.police.deal(i)
	var p: int = main.local_family
	var state_office: bool = main.police.is_state(i)
	_biz_title.text = "State Police office" if state_office else "%s police station" % pr["name"]
	var chief = main.police.chief_of(i)
	var lines := []
	if chief.hp <= 0.0:
		lines.append("The chief was shot. A new one takes office in %d seconds" % int(pr["vacant_left"]))
	else:
		lines.append("Run by %s, who is %s (in by 7:00, home after 19:00)" % [pr["chief"], chief.activity()])
	var shown: int = main.police.shown_payroll(i)
	if pr["payroll"] == p:
		lines.append("On our payroll for %d more hours%s: his cops leave our crew alone here" % [ceili(pr["time_left"]), ", then we pay again" if pr["renew"] else ""])
	elif shown >= 0:
		lines.append("On the %s payroll for %d more hours" % [GameData.FAMILY_SHORT[shown], ceili(pr["time_left"])])
	elif pr["payroll"] >= 0 or chief.hp > 0.0 and main.police.courier(i, p) == null:
		lines.append("Get one of our crew close to him to see who pays him")
	else:
		lines.append("Nobody pays him off right now")
	if pr["grudge"] == p:
		lines.append("He holds a grudge: we shot his men, so he won't take our money for now")
	if state_office:
		lines.append("State troopers walk the whole city, across precinct borders. They hunt")
		lines.append("gangsters the police hunt anywhere, and now and then raid one racket of a")
		lines.append("family drawn at random. Local chiefs and mayors can't call them off: only")
		lines.append("this chief or the governor can. Meet him with one of our crew to pay him.")
	else:
		lines.append("Meet him with one of our crew to pay him. Paid off, his cops ignore our")
		lines.append("crew here, even wanted ones, and kills here add no heat. Shooting a cop")
		lines.append("ends the deal. Shoot a rival's chief to end theirs, but expect a manhunt.")
	_biz_info.text = "\n".join(lines)
	var cost: int = main.police.bribe_cost(i, p) if shown >= 0 or pr["payroll"] < 0 else maxi(10, int(round((GameData.STATE_BRIBE_COST if state_office else GameData.BRIBE_COST) * GameData.econ / 10.0)) * 10)
	var err: String = main.police.bribe_error(i, p, main.cash(p))
	_biz_button.visible = true
	_biz_button.disabled = err != ""
	var verb := "Keep him paid" if pr["payroll"] == p else ("Buy him away" if pr["payroll"] >= 0 else "Bribe the chief")
	var hours: float = main.police.bribe_hours(i, p)
	_biz_button.text = "%s: $%d for %d hours  [%s]" % [verb, cost, int(hours), Keys.hint("bribe")]
	_biz_button.tooltip_text = err if err != "" else "A day, plus %d hours per Talk point of our best talker %s (most %d hours)" % [GameData.BRIBE_HOURS_PER_TALK, "near him" if state_office else "in this precinct", GameData.BRIBE_HOURS_MAX]
	_renew_button.visible = pr["payroll"] == p
	_renew_button.set_pressed_no_signal(pr["renew"])


static func _signed_pct(mult: float) -> String:
	var v := roundi((mult - 1.0) * 100.0)
	return "%+d%%" % v


func _update_lot_panel() -> void:
	var l = main.selected_lot
	var p: int = main.local_family
	var dname: String = main.districts[l.district].district_name
	_biz_button.visible = l.kind != "" and main.is_enemy(p, l.owner_family)
	var lines := []
	if l.kind == "":
		_biz_title.text = "Vacant lot in %s" % dname
		if l.holder() == p:
			lines.append("We hold all %d businesses around it. Start a racket here:" % l.ring.size())
			for k in GameData.ILLEGAL_ORDER:
				var info: Dictionary = GameData.ILLEGAL_TYPES[k]
				lines.append("%s: $%d per hour, %s raid risk each hour" % [info["name"], GameData.earned(l.value_of(k, main.runners_if_opened(p, l))), _pct_text(info["raid"] * GameData.econ)])
			lines.append("Numbers and Gambling dens earn %d%% more with one of our Distilleries" % roundi((GameData.SUPPLIED_MULT - 1.0) * 100.0))
			lines.append("behind them (each supplies %d dens), %d%% less without." % [GameData.DISTILLERY_SUPPLIES, roundi((1.0 - GameData.UNSUPPLIED_MULT) * 100.0)])
			lines.append("A Numbers Den's runners add %d%% for each business we hold elsewhere in %s (%d now)." % [roundi(GameData.RUNNER_BONUS * 100.0), dname, main.runners_if_opened(p, l)])
			lines.append("Gambling's high rollers: %s in a district this rich, and some nights are lucky or unlucky." % _signed_pct(GameData.racket_mult("gambling", l.wealth, 0)))
			lines.append("Pay off the precinct chief and the cops won't raid it.")
			lines.append("It needs a racketeer inside to run. It loses money at first and makes its")
			lines.append("full takings after %d hours of running." % int(GameData.STARTUP_HOURS))
		else:
			lines.append("Take over all %d businesses around this lot to open" % l.ring.size())
			lines.append("an illegal racket here. We hold %d of %d." % [l.held_count(p), l.ring.size()])
			if l.ring.size() < 8:
				lines.append("The public building on this block can't be taken and doesn't count.")
			if l.holder() >= 0:
				lines.append("The %ss hold the whole block." % GameData.FAMILY_SHORT[l.holder()])
	else:
		_biz_title.text = "%s in %s" % [l.type_name(), dname]
		lines.append("Run by the %ss · %s per hour" % [GameData.FAMILY_SHORT[l.owner_family], BackLot.money_text(l.income_per_hour())])
		if l.owner_family == p or not main.is_enemy(p, l.owner_family):
			if not l.staffed:
				lines.append("No racketeer inside: it earns nothing. Hire one at the headquarters and send him here.")
			else:
				lines.append("A racketeer runs it (Talk %d: +%d%% takings)" % [l.worker_talk, roundi((GameData.racketeer_mult(l.worker_talk) - 1.0) * 100.0)])
			if l.startup < 1.0:
				lines.append("Starting up: %d%% of the way to full takings%s" % [roundi(l.startup * 100.0), " (still losing money)" if GameData.startup_mult(l.startup) < 0.0 else ""])
		if l.supply > 0:
			lines.append("Gets its liquor from a %s Distillery: +%d%% income" % [GameData.FAMILY_SHORT[l.owner_family], roundi((GameData.SUPPLIED_MULT - 1.0) * 100.0)])
		elif l.supply < 0:
			lines.append("No Distillery supplies it: %d%% less income. Open one (each supplies %d dens)" % [roundi((1.0 - GameData.UNSUPPLIED_MULT) * 100.0), GameData.DISTILLERY_SUPPLIES])
		elif l.kind == "distillery":
			lines.append("Supplies up to %d of its family's Numbers and Gambling dens while it runs" % GameData.DISTILLERY_SUPPLIES)
		if l.has_runners():
			lines.append("Runners sell tickets in %d more %s businesses in %s: +%d%% income" % [l.runners, GameData.FAMILY_SHORT[l.owner_family], dname, roundi((l.runner_mult() - 1.0) * 100.0)])
			lines.append("Each business the family holds elsewhere in the district adds %d%%." % roundi(GameData.RUNNER_BONUS * 100.0))
		if l.has_high_rollers():
			lines.append("High rollers in %s: %s income (richer districts pay more)" % [dname, _signed_pct(l.high_roller_mult())])
			if l.luck == 1:
				lines.append("Lucky night: pays %d times as much until tomorrow evening" % roundi(GameData.LUCKY_MULT))
			elif l.luck == 2:
				lines.append("Unlucky night: a big winner broke the bank, it loses money until tomorrow evening")
			else:
				lines.append("Each evening brings a lucky night (%d%%, pays x%d) or an unlucky one (%d%%, loses money)" % [roundi(GameData.LUCKY_CHANCE * 100.0), roundi(GameData.LUCKY_MULT), roundi(GameData.UNLUCKY_CHANCE * 100.0)])
		if l.closed_hours > 0:
			lines.append("Shut by a police raid for %d more hours" % l.closed_hours)
		if l.holder() != l.owner_family:
			lines.append("Earns nothing until its family holds the whole block again")
		if l.owner_family != p:
			lines.append("Take all %d businesses around it and it's ours" % l.ring.size())
		lines.append("%s chance of a raid each hour unless the chief, mayor or governor is paid" % _pct_text(GameData.ILLEGAL_TYPES[l.kind]["raid"] * GameData.econ))
		if main.is_enemy(p, l.owner_family):
			lines.append("Tip off the police and a raid squad goes now, unless its family pays them here.")
			var terr: String = main.city_hall.tip_error(p, l)
			_biz_button.disabled = terr != ""
			_biz_button.text = "Tip off the police: $%d  [%s]" % [GameData.TIP_COST, Keys.hint("bribe")]
			_biz_button.tooltip_text = terr
	_biz_info.text = "\n".join(lines)
	_lot_row.visible = l.kind == "" and l.holder() == p
	var show_send: bool = l.kind != "" and l.owner_family == p and not l.staffed
	if show_send:
		var serr: String = main.send_racketeer_error(p, l)
		_send_racketeer_btn.text = "Send a racketeer to run it  [%s]" % Keys.hint("send_racketeer")
		_send_racketeer_btn.disabled = serr != ""
		_send_racketeer_btn.tooltip_text = serr
	if _send_racketeer_btn.visible != show_send:
		_send_racketeer_btn.visible = show_send
	for k in _lot_buttons:
		var err: String = l.build_error(p, k, main.cash(p))
		_lot_buttons[k].disabled = err != ""
		_lot_buttons[k].tooltip_text = err if err != "" else GameData.ILLEGAL_TYPES[k]["blurb"]


func _update_prison_panel() -> void:
	var p: int = main.local_family
	_biz_title.text = "City prison"
	var lines := []
	var n: int = main.jailed(p)
	if n == 0:
		lines.append("None of our crew is locked up")
	else:
		lines.append("%d of our crew %s inside" % [n, "is" if n == 1 else "are"])
		if main.is_authority:
			var times: Array = main.jail.filter(func(j): return j["family"] == p).map(func(j): return int(j["time"]))
			lines.append("Out in %s seconds, then they walk home" % ", ".join(times.map(func(t): return str(t))))
	lines.append("Bail is $%d a head, paid by one of our crew at the gate" % GameData.BAIL_COST)
	_biz_info.text = "\n".join(lines)
	var err: String = main.bail_error(p)
	_biz_button.visible = n > 0
	_biz_button.disabled = err != ""
	_biz_button.text = "Bail them out for $%d  [%s]" % [n * GameData.BAIL_COST, Keys.hint("bribe")]
	_biz_button.tooltip_text = err


func _update_bank_panel() -> void:
	var k = main.selected_bank
	var p: int = main.local_family
	_biz_title.text = k.bank_name
	var lines := []
	lines.append("Our account: $%s clean, safe from everything, %s interest each payday" % [GameData.money_text(main.savings[p]), _pct_text(GameData.BANK_INTEREST * GameData.econ)])
	lines.append("We buy businesses from it by cheque. The bank only takes clean money.")
	if k.launderer == p:
		lines.append("The manager is ours: he washes up to $%d of dirty money an hour" % GameData.hourly(GameData.BANK_LAUNDER))
		lines.append("into our account, keeping %d%%." % roundi(GameData.BANK_LAUNDER_CUT * 100.0))
	elif k.launderer >= 0:
		lines.append("The manager washes money for the %ss. We can buy him away." % GameData.FAMILY_SHORT[k.launderer])
	else:
		lines.append("Buy the manager and he washes up to $%d of our dirty money an hour" % GameData.hourly(GameData.BANK_LAUNDER))
		lines.append("into our account, keeping %d%%." % roundi(GameData.BANK_LAUNDER_CUT * 100.0))
	lines.append("One of our crew has to be at the door: right-click near it to send them.")
	_biz_info.text = "\n".join(lines)
	var err: String = main.bank_error(p, k.index, "deal")
	_biz_button.visible = k.launderer != p
	_biz_button.disabled = err != ""
	_biz_button.text = "%s: $%d  [%s]" % ["Buy the manager away" if k.launderer >= 0 else "Buy the manager", k.deal_cost(p), Keys.hint("bribe")]
	_biz_button.tooltip_text = err
	_bank_row.visible = true
	for a in _bank_buttons:
		var e: String = main.bank_error(p, k.index, a)
		_bank_buttons[a].disabled = e != ""
		_bank_buttons[a].tooltip_text = e


func _fill_hall_box() -> void:
	for w in main.city_hall.wards.size():
		var info := _label(_hall_box, 13)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(420, 0)
		var row := HBoxContainer.new()
		_hall_box.add_child(row)
		var bribe := Button.new()
		bribe.focus_mode = Control.FOCUS_NONE
		bribe.custom_minimum_size = Vector2(230, 30)
		var ward: int = w
		bribe.pressed.connect(func(): main.request_city("bribe", ward))
		row.add_child(bribe)
		var gift := Button.new()
		gift.focus_mode = Control.FOCUS_NONE
		gift.custom_minimum_size = Vector2(180, 30)
		gift.text = "Campaign: give $%d" % GameData.CAMPAIGN_STEP
		gift.pressed.connect(func(): main.request_city("campaign", ward))
		row.add_child(gift)
		var keep := CheckButton.new()
		keep.focus_mode = Control.FOCUS_NONE
		keep.text = "Keep paying"
		keep.tooltip_text = "Keep him on the payroll: pay again on its own when the deal runs out"
		keep.toggled.connect(func(on): main.request_city("renew_on" if on else "renew_off", ward))
		row.add_child(keep)
		_hall_rows.append([info, bribe, gift, keep])
	var head := _label(_hall_box, 14, Color(0.95, 0.85, 0.5))
	head.text = "Permits (a week each, clean money):"
	var prow := HBoxContainer.new()
	_hall_box.add_child(prow)
	for k in GameData.PERMIT_ORDER.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(205, 30)
		var idx: int = k
		b.pressed.connect(func(): main.request_city("permit", idx))
		prow.add_child(b)
		_permit_buttons.append(b)


## Who an official works for, in a few words, as this screen knows it.
func _official_status(w: int) -> String:
	var ch = main.city_hall
	var d: Dictionary = ch.governor if w < 0 else ch.wards[w]
	var shown: int = ch.shown_payer(w)
	var p: int = main.local_family
	if shown == p and p >= 0:
		return ("our own man, elected, %d h until the next election" if d.get("elected", false) else "on our payroll for %d more hours") % ceili(d["time_left"])
	if shown >= 0:
		return ("elected for the %ss" if d.get("elected", false) else "on the %s payroll") % GameData.FAMILY_SHORT[shown]
	if d["payroll"] >= 0:
		return "a Lookout of ours near him could tell who pays him"
	return "nobody pays him"


func _update_hall_panel() -> void:
	var ch = main.city_hall
	var p: int = main.local_family
	if _hall_rows.is_empty():
		_fill_hall_box()
	_biz_title.text = "City Hall"
	var h: int = ch.next_election_hour()
	var lines := [
		"Each ward's mayor works here by day and walks home at night. Pay him off",
		"(meet him with one of our crew) and the cops of his whole ward leave our",
		"crew alone and won't raid our rackets there. Rivals can buy him away.",
		"Election: %s %02d:00, in %d hours. Votes = campaign gifts + %d per district" % [
			GameData.WEEKDAYS[(h / 24) % 7], h % 24, ceili(ch.hours_to_election()), GameData.DISTRICT_VOTES],
		"we run in the ward. The winner's man works for them until the next one.",
	]
	var ours := []
	for k in GameData.PERMIT_ORDER:
		if ch.has_permit(p, k):
			ours.append("%s %d h" % [GameData.PERMITS[k]["name"], ceili(ch.permits[p][k])])
	lines.append("Our permits: " + (", ".join(ours) if not ours.is_empty() else "none"))
	if not ch.crew_at_hall(p):
		lines.append("Gifts and permits need one of our crew at the door.")
	_biz_info.text = "\n".join(lines)
	_biz_button.visible = false
	for w in _hall_rows.size():
		var row: Array = _hall_rows[w]
		var o = ch.official(w)
		var votes := []
		for f in main.active_families():
			var v: int = ch.votes(w, f)
			if v > 0:
				votes.append("%s %d" % [GameData.FAMILY_SHORT[f], v])
		row[0].text = "%s%s (%s): %s, %s. %s. Votes: %s" % [
			"> " if main.selected_ward == w else "", ch.wards[w]["name"], ch.ward_precincts_text(w), o.official_name(), o.activity(),
			_official_status(w).capitalize().substr(0, 1) + _official_status(w).substr(1), "none yet" if votes.is_empty() else ", ".join(votes)]
		var err: String = ch.bribe_error(w, p)
		row[1].text = "%s: $%d, %d h" % ["Buy him away" if ch.wards[w]["payroll"] >= 0 and ch.wards[w]["payroll"] != p else ("Pay him again" if ch.wards[w]["payroll"] == p else "Bribe the mayor"), ch.bribe_cost(w, p), int(ch.bribe_hours(w, p))]
		row[1].disabled = err != ""
		row[1].tooltip_text = err
		var e2: String = ch.campaign_error(p, w)
		row[2].disabled = e2 != ""
		row[2].tooltip_text = e2 if e2 != "" else "Votes in %s at the next election" % ch.wards[w]["name"]
		var keep_ok: bool = ch.renew_error(w, p) == ""
		if row[3].visible != keep_ok:
			row[3].visible = keep_ok
		row[3].set_pressed_no_signal(ch.wards[w].get("renew", false))
	for k in _permit_buttons.size():
		var kind: String = GameData.PERMIT_ORDER[k]
		var info: Dictionary = GameData.PERMITS[kind]
		var e3: String = ch.permit_error(p, kind)
		_permit_buttons[k].text = "%s: $%d" % [info["name"], ch.permit_cost(kind)]
		_permit_buttons[k].disabled = e3 != ""
		_permit_buttons[k].tooltip_text = (e3 + "\n" if e3 != "" else "") + info["blurb"] + " for a week"


func _update_state_panel() -> void:
	var ch = main.city_hall
	var p: int = main.local_family
	var o = ch.official(-1)
	_biz_title.text = "State House"
	var lines := [
		"%s works here by day and walks home at night. He is %s." % [o.official_name(), o.activity()],
		"Right now %s." % _official_status(-1),
		("Paid off, he covers all %d wards: every cop in the city leaves our crew" % ch.wards.size()) if ch.wards.size() > 1 else "Paid off, he covers the whole city: every cop in it leaves our crew",
		"alone and nobody raids our rackets, like having every mayor at once.",
		"Meet him with one of our crew to hand him the envelope.",
	]
	if main.police.state_on:
		lines.insert(4, "He keeps the State Police troopers off us too (State Security: nobody).")
	_biz_info.text = "\n".join(lines)
	var err: String = ch.bribe_error(-1, p)
	_biz_button.visible = true
	_biz_button.disabled = err != ""
	_biz_button.text = "%s: $%d for %d hours  [%s]" % ["Buy him away" if ch.governor["payroll"] >= 0 and ch.governor["payroll"] != p else "Bribe the governor", ch.bribe_cost(-1, p), int(ch.bribe_hours(-1, p)), Keys.hint("bribe")]
	_biz_button.tooltip_text = err
	_renew_button.visible = ch.renew_error(-1, p) == ""
	_renew_button.set_pressed_no_signal(ch.governor.get("renew", false))


func _update_business_panel() -> void:
	if main.selected_cop != null and not (is_instance_valid(main.selected_cop) and main.selected_cop.hp > 0.0):
		main.selected_cop = null
	# Hide only the rows the shown panel doesn't use. Hiding a button and showing it
	# again in the same frame cancels a click in progress, so a row that stays on
	# screen must never be switched off and back on here.
	var showing := "hall" if main.selected_hall == "hall" else "state" if main.selected_hall == "state" else "security" if main.selected_hall == "security" else "bank" if main.selected_bank != null else ("cop" if main.selected_cop != null else ("lot" if main.selected_lot != null else ("prison" if main.prison_selected else ("precinct" if main.selected_precinct >= 0 else ("unit" if main.selected_business == null and not main.selected.is_empty() else "business")))))
	if showing != "lot":
		_lot_row.visible = false
		if _send_racketeer_btn.visible:
			_send_racketeer_btn.visible = false
	if showing != "bank":
		_bank_row.visible = false
	if showing != "hall":
		_hall_box.visible = false
	if showing != "precinct" and showing != "state":
		_renew_button.visible = false
	if showing != "business":
		_guards_button.visible = false
		_guard_row.visible = false
	if showing != "unit":
		_mode_row.visible = false
	_hp_bar.visible = showing == "unit" or showing == "cop"
	if showing == "hall":
		_biz_panel.visible = true
		_hall_box.visible = true
		_update_hall_panel()
		return
	if showing == "state":
		_biz_panel.visible = true
		_update_state_panel()
		return
	if showing == "security":
		_biz_panel.visible = true
		_update_security_panel()
		return
	if main.selected_bank != null:
		_biz_panel.visible = true
		_update_bank_panel()
		return
	if main.selected_cop != null:
		_biz_panel.visible = true
		_update_cop_panel()
		return
	if main.selected_lot != null:
		_biz_panel.visible = true
		_update_lot_panel()
		return
	if main.prison_selected:
		_biz_panel.visible = true
		_update_prison_panel()
		return
	if main.selected_precinct >= 0:
		_biz_panel.visible = true
		_update_precinct_panel()
		return
	var b = main.selected_business
	if b == null and not main.selected.is_empty():
		_biz_panel.visible = true
		_update_unit_panel()
		return
	_biz_panel.visible = b != null
	if b == null:
		_guards_button.visible = false
		_guard_row.visible = false
		return
	var p: int = main.local_family
	_biz_title.text = b.business_name
	var lines := [
		"%s in %s, %s" % [b.type_name(), main.districts[b.district].district_name, b.status_text()],
		"Takings $%d/h · protection $%d/h · buy-out $%d" % [b.hourly_takings(), b.protection(), b.takeover_cost(p)],
	]
	if not b.earnings_shown():
		lines[1] = "Takings $?/h · protection $?/h · buy-out $?"
		lines.append("Send crew close by to find out what it earns (a Lookout can tell from a block away)")
	for ch in main.police.chiefs:
		if ch.home_business == b and ch.hp > 0.0 and ch.home_known_by(p):
			lines.append("%s of the %s lives upstairs (%s)" % [main.police.deal(ch.precinct)["chief"], main.police.deal(ch.precinct)["name"], ch.activity()])
	for o in main.city_hall.officials:
		if o.home_business == b and o.home_known_by(p):
			lines.append("%s lives upstairs (%s)" % [o.official_name(), o.activity()])
	if not b.meter_visible():
		lines.append("None of our crew is close enough to see who leans on it")
	elif b.contested:
		lines.append("Rival crews are fighting over it")
	elif b.control_family != GameData.NEUTRAL and b.control < 99.5:
		lines.append("%s pressure: %d%%" % [GameData.FAMILY_SHORT[b.control_family], int(b.control)])
	var ins: Array = []
	for f in b.inside.size():
		if b.inside[f] > 0:
			ins.append("%d %s" % [b.inside[f], GameData.FAMILY_SHORT[f]])
	if not ins.is_empty():
		lines.append("Inside: " + ", ".join(ins))
	var lot = main.backlots[b.block]
	lines.append("Block: we hold %d of %d%s" % [lot.held_count(p), lot.ring.size(), "  (the middle lot is open to us)" if lot.holder() == p else ""])
	var allys: bool = b.is_allys(p)
	var ours: bool = b.owner_family >= 0 and main.teams[b.owner_family] == main.teams[p]
	var crew_in: int = b.inside[p] - (b.guards if b.owner_family == p else 0)
	if allys:
		lines.append("Our allies the %ss hold it. Send crew inside, then take it over for free" % GameData.FAMILY_SHORT[b.owner_family])
	elif not ours:
		lines.append("Select crew and right-click it: they go inside and take it over")
		if b.meter_visible() and b.owner_family >= 0 and b.inside[b.owner_family] > 0:
			lines.append("Guarded: beat everyone inside before it can be taken")
	else:
		if b.owner_family == p:
			lines.append("Hired guards: %d of %d (they shoot rivals at the door; $%d a day each)" % [b.guards, GameData.MAX_GUARDS, GameData.wage_of("guard", GameData.GUARD_SKILLS)])
		if crew_in > 0:
			lines.append("%d of our crew are posted inside too" % crew_in)
		if b.inside[p] > 0:
			lines.append("Rivals must kill everyone inside to take it")
		else:
			lines.append("Hire guards, or right-click it with crew to post them inside")
	_biz_info.text = "\n".join(lines)
	_guards_button.visible = crew_in > 0
	_guards_button.text = "Call our %d crew out  [%s]" % [crew_in, Keys.hint("guards_out")]
	_guard_row.visible = b.owner_family == p
	var gerr: String = main.guard_error(p, b)
	_hire_guard_button.disabled = gerr != ""
	_hire_guard_button.text = "Hire a guard $%d  [%s]" % [GameData.guard_price(), Keys.hint("hire_guard")]
	_hire_guard_button.tooltip_text = gerr if gerr != "" else "Stays inside for good, then $%d a day like the rest of the crew" % GameData.wage_of("guard", GameData.GUARD_SKILLS)
	_dismiss_guard_button.disabled = b.guards <= 0
	_dismiss_guard_button.text = "Let one go  [%s]" % Keys.hint("dismiss_guard")
	if allys:
		var ally_err: String = b.ally_takeover_error(p)
		_biz_button.visible = true
		_biz_button.disabled = ally_err != ""
		_biz_button.text = "Take it over from the %ss  [%s]" % [GameData.FAMILY_SHORT[b.owner_family], Keys.hint("takeover")]
		_biz_button.tooltip_text = ally_err if ally_err != "" else "It becomes ours as it is; the %ss lose it" % GameData.FAMILY_SHORT[b.owner_family]
		return
	var err: String = b.takeover_error(p, main.legal_cash(p))
	_biz_button.visible = b.owner_family == p and b.status != Business.Status.OWNED
	_biz_button.disabled = err != ""
	_biz_button.text = "Buy it out for $%d  [%s]" % [b.takeover_cost(p), Keys.hint("takeover")]
	_biz_button.tooltip_text = err if err != "" else "Pays its full takings ($%d) instead of protection ($%d)" % [b.hourly_takings(), b.protection()]


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.06, 0.88)
	sb.border_color = Color(0.55, 0.45, 0.25, 0.8)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(10)
	return sb


func _label(parent: Node, font_size: int, color := Color(0.92, 0.92, 0.92)) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func notify(text: String) -> void:
	_notice.text = text
	_notice_time = 3.0


func set_paused(p: bool) -> void:
	if not p or main.game_over:
		_controls.visible = false  # someone else resumed the match
	_paused.visible = p and not _save_panel.visible and not _controls.visible and not _help_panel.visible and not main.game_over
	if not _paused.visible:
		return
	if main.online and main.paused_by >= 0:
		var who := "You" if main.paused_by == main.local_family else "The %s player" % GameData.FAMILY_SHORT[main.paused_by]
		_paused_info.text = "%s paused the game for everyone.\nAny player can resume it." % who
	else:
		_paused_info.text = "The city waits for you."
	_paused_save.visible = not (main.online and not main.is_authority)  # only the host saves online


## The local family is out but the war goes on; the player can keep watching.
func show_eliminated() -> void:
	_end_title.text = "Your family has fallen."
	_end_title.add_theme_color_override("font_color", GameData.FAMILY_COLORS[main.local_family].lightened(0.3))
	var allies: Array = main.allies_of(main.local_family)
	if allies.is_empty():
		_end_reason.text = "Your boss is dead. The war goes on without you."
	else:
		_end_reason.text = "Your boss is dead, but the %ss fight on. If they win, so do you." % GameData.FAMILY_SHORT[allies[0]]
	# The host keeps the tallies, so it can show the score so far; the
	# others see the full table when the match ends.
	_fill_score(main.score.table(main) if main.is_authority else [])
	_end_panel.visible = true


func show_end(team: int, reason: String, table: Array = []) -> void:
	_paused.visible = false
	if team < 0:
		_end_title.text = "Match over."
	else:
		var won: bool = team == main.teams[main.local_family]
		var allied: bool = main.active_families().filter(func(f): return main.teams[f] == team).size() > 1
		if won:
			_end_title.text = "Your side takes the city." if allied else "The city is yours."
		else:
			_end_title.text = "Your family has fallen."
		var lead: int = main.local_family if won else main.active_families().filter(func(f): return main.teams[f] == team)[0]
		_end_title.add_theme_color_override("font_color", GameData.FAMILY_COLORS[lead].lightened(0.3))
	_end_reason.text = reason + "\nTime: %d:%02d" % [int(main.match_time) / 60, int(main.match_time) % 60]
	_fill_score(table)
	_end_panel.visible = true


## The score screen: one column per family (ours first), one line per
## Score.ROWS entry; kills, deaths and hires are split by unit type.
func _fill_score(table: Array) -> void:
	for c in _score_grid.get_children():
		_score_grid.remove_child(c)
		c.queue_free()
	_score_scroll.visible = not table.is_empty()
	if table.is_empty():
		return
	var cols := table.duplicate()
	cols.sort_custom(func(a, b): return a["family"] == main.local_family and b["family"] != main.local_family)
	_score_grid.columns = cols.size() + 1
	var dim := Color(0.62, 0.62, 0.62)
	_score_cell("", 16, dim)
	for e in cols:
		var f: int = e["family"]
		var head: String = "You" if f == main.local_family else GameData.FAMILY_SHORT[f]
		if e.get("eliminated", false):
			head += " (out)"
		_score_cell(head, 17, GameData.FAMILY_COLORS[f].lightened(0.3), true)
	for r in Score.ROWS:
		if r.has("header"):
			_score_cell(r["header"].to_upper(), 14, Color(0.85, 0.72, 0.42))
			for e in cols:
				_score_cell("", 14, dim)
			continue
		var big: bool = r.get("bold", false)
		_score_cell(r["label"], 18 if big else 15, Color(1, 0.92, 0.6) if big else Color(0.9, 0.9, 0.9))
		for e in cols:
			var v := int(e["values"].get(r["key"], 0))
			var t := ("$" + GameData.money_text(v)) if r.get("money", false) else str(v)
			_score_cell(t, 18 if big else 15, Color(1, 0.92, 0.6) if big else Color(0.92, 0.92, 0.92), true)
		if not r.has("types"):
			continue
		var kinds := []
		for e in cols:
			for k in e["types"].get(r["key"], {}):
				if not kinds.has(k):
					kinds.append(k)
		kinds.sort_custom(func(a, b): return Score.TYPE_ORDER.find(a) < Score.TYPE_ORDER.find(b))
		for k in kinds:
			_score_cell("    " + Score.kind_label(k, 2), 13, dim)
			for e in cols:
				var n := int(e["types"].get(r["key"], {}).get(k, 0))
				_score_cell(str(n) if n > 0 else "-", 13, dim, true)
	await get_tree().process_frame
	var vp := get_viewport().get_visible_rect().size
	_score_scroll.custom_minimum_size = Vector2(minf(_score_grid.size.x + 16, vp.x - 80), minf(_score_grid.size.y + 4, vp.y - 280))


func _score_cell(text: String, font_size: int, color: Color, right := false) -> void:
	var l := _label(_score_grid, font_size, color)
	l.text = text
	if right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.custom_minimum_size.x = 70


## The hitman sits apart from the board: one at a time, at a steep price.
func _update_hitman_button(hq) -> void:
	var b := _hitman_button
	var c: Array = hq.hitman
	if c.is_empty():
		b.text = "Hitman\nNobody offering"
		b.disabled = true
		return
	var sk: Array = c[2]
	var st: Dictionary = GameData.UNIT_TYPES["hitman"]
	b.text = "HITMAN  $%d  [%s]\n%s\n%s\nEye %d · Sho %d\nSte %d · Tlk %d\nWage $%d/day" % [
		c[3], Keys.hint("hire_hitman"), GameData.UNIT_TYPES["hitman"]["role"], GameData.gangster_name(c[1]), sk[0], sk[1], sk[2], sk[3], GameData.wage_of("hitman", sk)]
	b.tooltip_text = ("%s, contract killer\nShoots from %d away (others: 35 to 170) for %d damage, but not every shot lands:\n%d%% up close, %d%% at full range. Hits police chiefs and bosses half as hard again.\n" +
		"Right-click a chief or a rival boss to send him after them. One hitman per family.\nHP %d · Speed %d") % [
		GameData.gangster_name(c[1]), st["range"], st["damage"],
		roundi(GameData.hit_chance(sk[1], 0.0, st["range"]) * 100.0), roundi(GameData.hit_chance(sk[1], st["range"], st["range"]) * 100.0),
		st["hp"], roundi(st["speed"] * GameData.MOVE_SPEED)]
	var err: String = hq.enqueue_error(GameData.HITMAN_SLOT)
	b.disabled = err != ""
	if err != "":
		b.tooltip_text += "\n" + err


## The racketeer: hired like the rest, sent to run one of our rackets.
func _update_racketeer_button(hq) -> void:
	var b := _racketeer_button
	var c: Array = hq.racketeer
	var p: int = main.local_family
	var waiting: int = main.backlots.filter(func(l): return l.owner_family == p and l.needs_worker()).size()
	var free: int = main.free_racketeers(p).size()
	_racketeer_info.text = "Rackets only earn with a racketeer inside. %s" % (
		("%d of ours wait for one (%d free racketeer%s)." % [waiting, free, "" if free == 1 else "s"]) if waiting > 0 else "Every racket of ours has one.")
	if c.is_empty():
		b.text = "RACKETEER\nNobody looking for work"
		b.disabled = true
		return
	var sk: Array = c[2]
	var st: Dictionary = GameData.UNIT_TYPES["racketeer"]
	b.text = "RACKETEER  $%d  [%s]   %s\n%s · Talk %d (+%d%% takings)\nWage $%d/day · no gun, can't fight" % [
		c[3], Keys.hint("hire_racketeer"), GameData.gangster_name(c[1]), st["role"], sk[3], roundi((GameData.racketeer_mult(sk[3]) - 1.0) * 100.0), GameData.wage_of("racketeer", sk)]
	b.tooltip_text = ("%s, racketeer\n%s\nRight-click one of our rackets with him selected (or pick the racket and press %s) and he walks there and runs it.\n" +
		"Doesn't count as crew: one per racket plus %d spare.\nA new racket loses money at first and earns its full takings after %d hours. A raid takes the racketeer to jail.\nEyes %d · Shooting %d · Stealth %d · Talk %d · HP %d · Speed %d") % [
		GameData.gangster_name(c[1]), st["blurb"], Keys.hint("send_racketeer"), GameData.SPARE_RACKETEERS, int(GameData.STARTUP_HOURS), sk[0], sk[1], sk[2], sk[3], st["hp"], roundi(st["speed"] * GameData.MOVE_SPEED)]
	var err: String = hq.enqueue_error(GameData.RACKETEER_SLOT)
	b.disabled = err != ""
	if err != "":
		b.tooltip_text += "\n" + err


func _process(delta: float) -> void:
	var p: int = main.local_family
	_goals.text = goals_text()
	var units: Array = main.get_units(p)
	_wanted.text = wanted_text(units)
	if main.state_security != null and main.state_security.file_text(p) != "":
		_wanted.text = (_wanted.text + "\n" if _wanted.text != "" else "") + main.state_security.file_text(p)
	_money.text = "%s  $%d · dirty $%d · bank $%d" % [GameData.FAMILY_SHORT[p], main.money[p], main.dirty[p], main.savings[p]]
	_money.tooltip_text = "Clean money is legal: it buys businesses and counts toward a fortune.\nDirty money from the street pays crew, bribes, bail and rackets.\nOur fronts and bought banks launder $%d of it an hour.%s" % [
		main.launder_capacity(p), ("\nOver $%d dirty at home draws the Treasury!" % GameData.DIRTY_SAFE if main.dirty[p] > GameData.DIRTY_SAFE else "") + ("\nOver $%d dirty opens a State Security file!" % GameData.SECURITY_DIRTY if main.state_security != null and main.dirty[p] > GameData.SECURITY_DIRTY else "")]
	_money.add_theme_color_override("font_color", Color(1.0, 0.55, 0.4) if main.dirty[p] > GameData.DIRTY_SAFE else Color(0.95, 0.85, 0.4))
	var h: float = main.clock_hours()
	var day: int = main.day_number()
	var part := "night" if main.darkness() > 0.5 else ("evening" if h >= 17.0 else ("morning" if h < 12.0 else "afternoon"))
	_clock.text = "%s, day %d  %02d:%02d  %s" % [GameData.WEEKDAYS[(day - 1) % 7].substr(0, 3), day, int(h), int(fmod(h, 1.0) * 60.0), part]
	_income.text = "+$%d/h ($%d clean)  ·  Washes $%d/h  ·  Wages $%d/day, payday in %dh" % [
		main.income_of(p), main.clean_income_of(p), main.launder_capacity(p), main.wages_of(p), int(ceil(main.payday_in / main.day_seconds * 24.0))]
	_districts.text = "Districts %d / %d" % [main.districts_owned(p), main.districts.size()]
	_rackets.text = "Businesses %d (%d owned)" % [main.businesses_held(p), main.businesses_held(p, true)]
	var crew_n: int = units.filter(func(u): return u.type_id != "racketeer").size()
	_army.text = "Crew %d / %d" % [crew_n, GameData.POP_CAP]
	var racketeers: int = units.size() - crew_n
	if racketeers > 0:
		_army.text += " · %d racketeer%s" % [racketeers, "" if racketeers == 1 else "s"]
	var wanted := units.filter(func(u): return u.is_wanted()).size()
	if main.jailed(p) > 0:
		_army.text += " · %d in jail" % main.jailed(p)
	if wanted > 0:
		_army.text += " · %d wanted" % wanted
	if main.boss_of(p) == null and not main.eliminated[p]:
		_army.text += " · boss in jail"
	var boss = main.boss_of(p)
	var home_hq = main.hqs[p]
	var hiding: bool = main.boss_in_hq(p)
	var heading: bool = boss != null and main.is_authority and boss.hq_bound
	_boss_btn.text = "%s  [%s]" % ["Boss: step out" if hiding else ("Boss: heading to HQ" if heading else "Boss: hide in HQ"), Keys.hint("boss_hq")]
	_boss_btn.disabled = boss == null or main.eliminated[p] or (not hiding and (home_hq == null or home_hq.hp <= 0.0))
	var in_hq: int = main.units_in_hq(p).size()
	_out_btn.visible = in_hq > 0
	_out_btn.text = "All out of HQ (%d)  [%s]" % [in_hq, Keys.hint("all_out")]
	if in_hq > 0:
		var healing := 0
		for u in main.units_in_hq(p):
			if u.hp < u.max_hp:
				healing += 1
		_army.text += " · %d safe in HQ%s%s" % [in_hq, " (boss too)" if hiding else "", (", %d healing" % healing) if healing > 0 else ""]
	if home_hq != null and home_hq.hp > 0.0 and (home_hq.repairing or home_hq.hp < HQ.MAX_HP):
		_repair_btn.visible = true
		var state := "Stop repairs" if home_hq.repairing else "Repair HQ"
		if home_hq.repairing and home_hq.repair_paused():
			state = "Repairs paused (under fire)"
		_repair_btn.text = "%s %d%%  [%s]" % [state, int(home_hq.hp / HQ.MAX_HP * 100.0), Keys.hint("repair_hq")]
	else:
		_repair_btn.visible = false
	if _gift_btn.visible:
		_gift_btn.disabled = main.eliminated[p] or main.cash(p) <= 0 or main.allies_of(p).is_empty()
	for f in _rivals:
		var tag := ""
		if main.eliminated[f]:
			tag = "  (out)"
		elif main.teams[f] == main.teams[p]:
			tag = "  (ally)"
		if main.teams[f] == main.teams[p]:
			_rivals[f].text = "%s $%d · %d dist · %d biz · %d crew%s" % [GameData.FAMILY_SHORT[f], main.cash(f), main.districts_owned(f), main.businesses_held(f), main.get_units(f).size(), tag]
		else:
			var where := "HQ found" if main.knows_hq(p, f) else "HQ unknown"
			_rivals[f].text = "%s · %s%s" % [GameData.FAMILY_SHORT[f], where, tag]

	var hq = main.hqs[p]
	var rep: int = main.reputation(p)
	var tier := GameData.reputation_tier(rep)
	var next := ""
	if tier + 1 < GameData.REP_TIERS.size():
		next = " · %d more for skill-%d recruits" % [GameData.REP_TIERS[tier + 1] - rep, GameData.skill_cap_for_reputation(GameData.REP_TIERS[tier + 1])]
	_reputation.text = "Reputation %d: %s (recruits up to skill %d)%s" % [rep, GameData.REP_TIER_NAMES[tier], GameData.skill_cap_for_reputation(rep), next]
	for i in _buttons.size():
		var b: Button = _buttons[i]
		var t: String = GameData.UNIT_ORDER[i]
		var st: Dictionary = GameData.UNIT_TYPES[t]
		if i >= hq.board.size() or hq.board[i] == null or hq.board[i].is_empty():
			# The slot keeps its type even before the first candidate arrives.
			b.text = "%s  [%s]\n%s\n\nNobody waiting yet" % [st["name"].to_upper(), Keys.hint("hire_%d" % (i + 1)), st["role"]]
			b.tooltip_text = st["blurb"]
			b.disabled = true
			continue
		var c: Array = hq.board[i]
		var sk: Array = c[2]
		b.text = "%s  $%d  [%s]\n%s\n%s\nEye %d · Sho %d\nSte %d · Tlk %d\nWage $%d/day" % [
			st["name"].to_upper(), c[3], Keys.hint("hire_%d" % (i + 1)), st["role"], GameData.gangster_name(c[1]), sk[0], sk[1], sk[2], sk[3], GameData.wage_of(t, sk)]
		b.tooltip_text = "%s, %s\n%s\nEyes %d · Shooting %d · Stealth %d · Talk %d\nHP %d · Damage %d · Range %d · Speed %d" % [
			GameData.gangster_name(c[1]), st["name"], st["blurb"], sk[0], sk[1], sk[2], sk[3], st["hp"], st["damage"], st["range"], roundi(st["speed"] * GameData.MOVE_SPEED)]
		var err: String = hq.enqueue_error(i)
		b.disabled = err != ""
		if err != "":
			b.tooltip_text += "\n" + err
	_update_hitman_button(hq)
	_update_racketeer_button(hq)
	if hq.queue.is_empty():
		_queue.text = "Queue: empty"
	else:
		var names: Array = hq.queue.map(func(c): return GameData.gangster_name(c[1]))
		_queue.text = "Queue: %s  (%d%%)" % [", ".join(names), int(hq.current_build_fraction() * 100.0)]
	_update_in_hq_list()

	_skills.text = ""
	var promote_on := false  # set once at the end: toggling it off and on cancels clicks
	if main.hq_selected:
		_selection.text = "Headquarters selected: right-click to set the rally point"
	elif main.selected.is_empty():
		_selection.text = ""
	elif main.selected.size() == 1:
		var u = main.selected[0]
		_selection.text = "%s, %s · %d kills · wage $%d/day%s" % [u.display_name(), u.stats["name"], u.kills, u.wage(), "  ·  WANTED" if u.is_wanted() else ""]
		var parts := []
		for k in GameData.SKILLS.size():
			var lvl: int = u.skill(k)
			var txt := "%s %d" % [GameData.SKILL_NAMES[k], lvl]
			if lvl < GameData.SKILL_MAX and main.is_authority:
				txt += " (%d%%)" % int(u.xp[k] / GameData.xp_to_next(u.skills[k]) * 100.0)
			parts.append(txt)
		_skills.text = "  ·  ".join(parts)
		if u.type_id == "boss":
			_skills.text += "\nIf he dies, the family is finished."
		elif u.type_id == "hitman":
			var reach: float = u.attack_range()
			_skills.text += "\nContract killer: right-click a police chief or a rival boss. Lands %d%% of shots up close, %d%% at full range." % [
				roundi(GameData.hit_chance(u.skill(GameData.SHOOTING), 0.0, reach) * 100.0), roundi(GameData.hit_chance(u.skill(GameData.SHOOTING), reach, reach) * 100.0)]
		elif u.specialty != "":
			_skills.text += "\n" + GameData.SPECIALTIES[u.specialty]["blurb"]
		elif u.is_veteran():
			_skills.text += "\nVeteran: promote into a specialist for $%d (%d of %d specialists)" % [GameData.PROMOTE_COST, main.specialists(p), GameData.MAX_SPECIALISTS]
			promote_on = true
			for spec in _promote_buttons:
				_promote_buttons[spec].disabled = main.promote_error(p, u, spec) != ""
		else:
			_skills.text += "\nSkills grow with use. At a total of %d he can be promoted (now %d)." % [GameData.VETERAN_TOTAL, GameData.skill_total(u.skills)]
	else:
		var counts := {}
		for u in main.selected:
			counts[u.stats["name"]] = counts.get(u.stats["name"], 0) + 1
		var parts := []
		for k in counts:
			parts.append("%d %s%s" % [counts[k], k, "s" if counts[k] > 1 else ""])
		_selection.text = "Selected: " + ", ".join(parts)
		var wanted_sel: int = main.selected.filter(func(u): return u.is_wanted()).size()
		if wanted_sel > 0:
			_selection.text += "  ·  %d wanted by the police" % wanted_sel
	_promote_row.visible = promote_on

	_update_business_panel()
	_update_bank_bar()
	if _territory.visible:
		_territory_timer -= delta
		if _territory_timer <= 0.0:
			_territory_timer = 0.5
			_refresh_territory()

	_notice_time -= delta
	_notice.visible = _notice_time > 0.0
	_minimap.refresh(delta)
	var zi: int = main.police.hovered if main.police.hovered >= 0 else main.police.precinct_at(main.camera.position)
	_zone.text = "%s · %s · %s · %s" % [main.police.precincts[zi]["name"], main.police.precincts[zi]["chief"], main.police.status_text(zi), main.city_hall.wards[main.city_hall.ward_of[zi]]["name"]]


## "Wanted by the police: ..." naming our wanted crew, or "" if none.
func wanted_text(units: Array) -> String:
	var hot: Array = units.filter(func(u): return u.is_wanted())
	if hot.is_empty():
		return ""
	hot.sort_custom(func(a, b): return a.heat > b.heat)
	var parts := []
	for u in hot.slice(0, 4):
		var tag := "HUNTED" if u.is_hunted() else "wanted"
		var where := ""
		if u.in_hq:
			where = ", in our HQ"
		elif u.inside != null:
			where = ", inside"
		parts.append("%s (%s %ds%s)" % [u.display_name(), tag, ceili(wanted_seconds(u)), where])
	var more := "  and %d more" % (hot.size() - 4) if hot.size() > 4 else ""
	return "Wanted by the police: " + ", ".join(parts) + more


## Seconds until this gangster's heat drops below wanted, if he kills no one.
static func wanted_seconds(u) -> float:
	return maxf(u.heat - GameData.WANTED_HEAT, 0.0) / GameData.HEAT_DECAY


## "To win: ..." with our progress on every goal that is on.
func goals_text() -> String:
	var p: int = main.local_family
	var parts := []
	if Net.win_on(GameData.WIN_LAST):
		var left: int = main.active_families().filter(func(f): return not main.eliminated[f] and main.teams[f] != main.teams[p]).size()
		parts.append("kill every rival boss (%d left)" % left)
	if Net.win_on(GameData.WIN_CONTROL):
		parts.append("control %d of %d districts (we have %d)" % [main.districts_needed(), main.districts.size(), main.team_districts(main.teams[p])])
	if Net.win_on(GameData.WIN_FORTUNE):
		parts.append("hold $%s cash (we have $%s)" % [GameData.money_text(Net.win_target(GameData.WIN_FORTUNE)), GameData.money_text(main.team_cash(main.teams[p]))])
	if Net.win_on(GameData.WIN_GODFATHER):
		var ranking: Array = main.godfather_ranking()
		var rank := ranking.find(main.teams[p]) + 1
		var left: int = main.godfather_weeks_left()
		parts.append("top score %s (we are %s, $%s)" % [
			"this week" if left == 0 else "in %d weeks" % (left + 1),
			"out" if rank == 0 else "#%d" % rank, GameData.money_text(main.godfather_score(main.teams[p]))])
	return "To win: " + "  ·  or  ".join(parts) if not parts.is_empty() else ""


## List the crew sitting in our HQ under the hire buttons, one button each
## with their health, so you can see who is healing and choose who steps
## out: click a name to pick it, Shift+click to pick more, double-click to
## send one out at once. It lives in the scroll area, so the hire buttons
## above never move.
func _update_in_hq_list() -> void:
	var inside: Array = main.units_in_hq(main.local_family)
	main._prune_hq_picked()
	if inside.is_empty():
		_in_hq_list.text = ""
		_in_hq_list.visible = false
		_in_hq_buttons.visible = false
		_in_hq_row.visible = false
		_set_in_hq_buttons([])
		return
	_in_hq_list.visible = true
	_in_hq_buttons.visible = true
	_in_hq_row.visible = true
	_in_hq_list.text = "In HQ (%d): click to pick who steps out, Shift+click to add more, double-click to send one out now" % inside.size()
	_set_in_hq_buttons(inside)
	for i in inside.size():
		var u = inside[i]
		var b: Button = _in_hq_buttons.get_child(i)
		var pct := int(round(u.hp / u.max_hp * 100.0)) if u.max_hp > 0.0 else 100
		var picked: bool = main.hq_picked.has(u)
		b.text = "%s%s (%s) %d%%%s" % ["✔ " if picked else "", u.display_name(), u.stats["name"], pct, " healing" if pct < 100 else ""]
		b.set_pressed_no_signal(picked)
	var n: int = main.hq_picked.size()
	_picked_out_btn.text = "Send picked out (%d)  [%s]" % [n, Keys.hint("picked_out")]
	_picked_out_btn.disabled = n == 0
	_pick_all_btn.text = "Unpick all" if n == inside.size() else "Pick all"


func _set_in_hq_buttons(inside: Array) -> void:
	if inside == _in_hq_units:
		return
	_in_hq_units = inside.duplicate()
	for c in _in_hq_buttons.get_children():
		_in_hq_buttons.remove_child(c)
		c.queue_free()
	for u in inside:
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_color_override("font_color", Color(0.98, 0.9, 0.55))
		b.add_theme_color_override("font_pressed_color", Color(0.6, 1.0, 0.6))
		b.tooltip_text = "Click: pick only this one. Shift+click: add or remove. Double-click: send this one out now."
		b.gui_input.connect(_on_in_hq_button_input.bind(u))
		_in_hq_buttons.add_child(b)


func _on_in_hq_button_input(event: InputEvent, u) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		return
	get_viewport().set_input_as_handled()  # we choose the pressed look, not the button
	if not is_instance_valid(u):
		return
	if event.double_click:
		main.request_leave_hq_units([u])
		main.hq_picked.erase(u)
	else:
		main.pick_in_hq(u, event.shift_pressed)
	_update_in_hq_list()


func _toggle_pick_all() -> void:
	var inside: Array = main.units_in_hq(main.local_family)
	main.hq_picked = [] if main.hq_picked.size() == inside.size() else inside.duplicate()
	_update_in_hq_list()


## A chance as a percentage, with one decimal when it is small: "7%", "1.4%".
static func _pct_text(p: float) -> String:
	return ("%.1f%%" % (p * 100.0)) if p < 0.1 else ("%d%%" % roundi(p * 100.0))
