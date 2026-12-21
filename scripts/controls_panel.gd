class_name ControlsPanel
extends PanelContainer
## Settings > Controls: one row per command with two key buttons. Click a
## button, then press the new key (Shift/Ctrl/Alt combos work). Esc cancels,
## right-click clears a key. Used on the title screen and in the pause menu.

signal closed

var _rows: Dictionary = {}  # action -> [Button, Button]
var _waiting_action := ""
var _waiting_slot := -1
var _status: Label


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # works while the match is paused
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.09, 0.08, 0.97)
	sb.border_color = Color(0.55, 0.45, 0.25)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(20)
	add_theme_stylebox_override("panel", sb)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Settings: Controls"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	box.add_child(title)
	var tip := Label.new()
	tip.text = "Click a key, then press the new one (Shift, Ctrl or Alt combos work).\nRight-click a key to clear it. Esc always opens the pause menu."
	tip.add_theme_font_size_override("font_size", 14)
	tip.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	box.add_child(tip)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 440)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	for h in ["Command", "Key", "Second key"]:
		var l := Label.new()
		l.text = h
		l.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
		grid.add_child(l)
	for action in Keys.actions():
		var l := Label.new()
		l.text = Keys.label_of(action)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var pair := []
		for slot in 2:
			var b := Button.new()
			b.custom_minimum_size = Vector2(130, 0)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(_start_wait.bind(action, slot))
			b.gui_input.connect(_on_key_button_input.bind(action, slot))
			grid.add_child(b)
			pair.append(b)
		_rows[action] = pair

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 14)
	_status.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
	box.add_child(_status)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	box.add_child(buttons)
	var reset := Button.new()
	reset.text = "Reset to defaults"
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(_on_reset)
	buttons.add_child(reset)
	var back := Button.new()
	back.text = "Back"
	back.focus_mode = Control.FOCUS_NONE
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(close)
	buttons.add_child(back)
	_refresh()


func open() -> void:
	_waiting_action = ""
	_status.text = ""
	_refresh()
	visible = true


func close() -> void:
	_waiting_action = ""
	visible = false
	closed.emit()


func is_waiting() -> bool:
	return _waiting_action != ""


func _refresh() -> void:
	for action in _rows:
		var ks := Keys.keys_of(action)
		for slot in 2:
			var b: Button = _rows[action][slot]
			if action == _waiting_action and slot == _waiting_slot:
				b.text = "Press a key..."
			else:
				var t := Keys.key_text(ks[slot])
				b.text = t if t != "" else "—"


func _start_wait(action: String, slot: int) -> void:
	_waiting_action = action
	_waiting_slot = slot
	_status.text = "Press the new key for \"%s\". Esc cancels." % Keys.label_of(action)
	_refresh()


func _on_key_button_input(event: InputEvent, action: String, slot: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		Keys.bind(action, slot, 0)
		_waiting_action = ""
		_status.text = "Cleared a key for \"%s\"." % Keys.label_of(action)
		_refresh()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()  # keys never reach the game behind this screen
	if _waiting_action == "":
		if event.keycode == KEY_ESCAPE:
			close()
		return
	if event.keycode == KEY_ESCAPE:
		_waiting_action = ""
		_status.text = "Cancelled."
		_refresh()
		return
	var k: int = event.get_keycode_with_modifiers()
	if not Keys.can_bind(k):
		return  # a lone Shift/Ctrl/Alt: wait for the key that goes with it
	var action := _waiting_action
	_waiting_action = ""
	var taken := Keys.bind(action, _waiting_slot, k)
	_status.text = "%s set to %s." % [Keys.label_of(action), Keys.key_text(k)]
	if taken != "":
		_status.text += " It was on \"%s\", which no longer has it." % taken
	_refresh()


func _on_reset() -> void:
	Keys.reset_to_defaults()
	_waiting_action = ""
	_status.text = "All keys are back to the defaults."
	_refresh()
