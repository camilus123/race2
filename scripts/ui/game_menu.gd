class_name GameMenu
extends CanvasLayer
## All menu screens, built in code and fully usable with a gamepad (d-pad / stick, A accept, B back):
## main, car colour, settings, pause and results with name entry and leaderboard.

signal start_requested
signal resume_requested
signal restart_requested
signal menu_requested
signal quit_requested
signal paint_changed(color: Color)
signal score_submitted(player: String)

const AMBER := Color(1.0, 0.72, 0.15)
const SWATCHES := ["#b01e24", "#e8e8ea", "#101114", "#1d4fa8", "#0f6b3c", "#f2c21a", "#e2601c", "#7a1fa2", "#8a9199", "#12b5c9"]
const FPS_CAPS := [0, 60, 120, 144, 165, 240]

var current := ""
var track_id := ""
var car_id := ""

var _root: Control
var _screens: Dictionary = {}
var _first_focus: Dictionary = {}
var _nav_held: Dictionary = {}
var _settings_back := "main"
var _boards: Array[GridContainer] = []
var _subtitle: Label
var _hsv: Array[HSlider] = []
var _res_title: Label
var _res_time: Label
var _res_rank: Label
var _res_splits: Label
var _name_row: HBoxContainer
var _name_edit: LineEdit
var _highlight_rank := 0
var _updating := false


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = _make_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_main()
	_build_colour()
	_build_settings()
	_build_pause()
	_build_results()
	show_screen("")


# ---------------------------------------------------------------- public
func show_screen(screen: String) -> void:
	current = screen
	for key: String in _screens:
		_screens[key].visible = key == screen
	if screen != "" and _first_focus.has(screen):
		(_first_focus[screen] as Control).grab_focus.call_deferred()
	if screen == "main" or screen == "results":
		refresh_boards()


func set_context(track: String, car: String, track_name: String, car_name: String) -> void:
	track_id = track
	car_id = car
	_subtitle.text = "%s   ·   %s" % [track_name, car_name]
	refresh_boards()


func refresh_boards() -> void:
	var board := Save.board(track_id, car_id)
	for grid in _boards:
		for child in grid.get_children():
			child.queue_free()
		if board.is_empty():
			grid.add_child(_label("No times yet", 22, Color(1, 1, 1, 0.6)))
			continue
		for i in board.size():
			var color := AMBER if i + 1 == _highlight_rank and grid.get_meta("highlight", false) else Color.WHITE
			grid.add_child(_label("%d." % (i + 1), 22, color))
			grid.add_child(_label(String(board[i]["name"]), 22, color))
			grid.add_child(_label(Save.format_time(board[i]["time"]), 22, color))


func show_results(time: float, rank: int, splits: Array, ref_splits: Array, ref_time: float) -> void:
	_highlight_rank = 0
	_res_title.text = "NEW RECORD" if rank == 1 else "FINISHED"
	_res_time.text = Save.format_time(time)
	if rank > 0:
		_res_rank.text = "Position %d on the leaderboard. Enter your name:" % rank
	else:
		_res_rank.text = "Not in the top ten this time."
	var lines := PackedStringArray()
	for i in splits.size():
		var line := "Split %d   %s" % [i + 1, Save.format_time(splits[i])]
		if i < ref_splits.size():
			var d := float(splits[i]) - float(ref_splits[i])
			line += "   %s%.3f" % ["+" if d >= 0.0 else "-", absf(d)]
		lines.append(line)
	if ref_time > 0.0:
		var d := time - ref_time
		lines.append("Finish     %s   %s%.3f" % [Save.format_time(time), "+" if d >= 0.0 else "-", absf(d)])
	_res_splits.text = "\n".join(lines)
	_name_row.visible = rank > 0
	_name_edit.text = String(Save.settings["player_name"])
	show_screen("results")
	if rank > 0:
		_name_edit.grab_focus.call_deferred()
		_name_edit.select_all.call_deferred()


## Called once the score is stored, to lock the name row and highlight the new entry.
func score_saved(rank: int) -> void:
	_highlight_rank = rank
	_name_row.visible = false
	_res_rank.text = "Saved at position %d." % rank
	refresh_boards()
	(_first_focus["results"] as Control).grab_focus.call_deferred()


func pending_name() -> String:
	var n := _name_edit.text.strip_edges().left(12)
	return n if n != "" else "PLAYER"


func open_settings(back_to: String) -> void:
	_settings_back = back_to
	show_screen("settings")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and current in ["colour", "settings"]:
		show_screen(_settings_back if current == "settings" else "main")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") and current == "pause":
		resume_requested.emit()
		get_viewport().set_input_as_handled()


## Up and down are handled here rather than left to the engine, so that they always work: from
## the very first press on a gamepad, when nothing is focused yet, and wrapping round at both ends.
func _input(event: InputEvent) -> void:
	if current == "":
		return
	var dir := 0
	for pair: Array in [["ui_up", -1], ["ui_down", 1]]:
		var action: String = pair[0]
		if not event.is_action(action):
			continue
		if event is InputEventKey:
			if event.is_pressed():
				dir = pair[1]
		else:
			# A stick sends a stream of values: act once when it is pushed, again only after it
			# has come back.
			var held: bool = event.get_action_strength(action) > 0.5
			if held and not _nav_held.get(action, false):
				dir = pair[1]
			_nav_held[action] = held
			get_viewport().set_input_as_handled()   # the engine must not also act on the held stick
	var f := get_viewport().gui_get_focus_owner()
	var inside: bool = f != null and (_screens[current] as Node).is_ancestor_of(f)
	if dir == 0:
		# A press of A with nothing focused picks the first item instead of doing nothing.
		if not inside and event.is_action_pressed("ui_accept") and _first_focus.has(current):
			(_first_focus[current] as Control).grab_focus()
			get_viewport().set_input_as_handled()
		return
	if inside and f is OptionButton and (f as OptionButton).get_popup().visible:
		return
	var items: Array[Control] = []
	_focusables(_screens[current], items)
	if items.is_empty():
		return
	var at := items.find(f)
	var next: Control = items[0] if at < 0 else items[posmod(at + dir, items.size())]
	if at < 0 and _first_focus.has(current) and (_first_focus[current] as Control).is_visible_in_tree():
		next = _first_focus[current]
	next.grab_focus()
	get_viewport().set_input_as_handled()

func _focusables(node: Node, out: Array[Control]) -> void:
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			if not c.visible:
				continue
			if c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and (c as BaseButton).disabled):
				out.append(c)
		_focusables(child, out)


# ---------------------------------------------------------------- screens
func _build_main() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 60)
	var left := _vbox(14)
	left.add_child(_label("RACE2", 84, AMBER))
	_subtitle = _label("", 24, Color(1, 1, 1, 0.8))
	left.add_child(_subtitle)
	left.add_child(_spacer(18))
	var start := _button("Start time trial", func() -> void: start_requested.emit())
	left.add_child(start)
	left.add_child(_button("Car colour", func() -> void: show_screen("colour")))
	left.add_child(_button("Settings", func() -> void: open_settings("main")))
	left.add_child(_button("Quit", func() -> void: quit_requested.emit()))
	row.add_child(left)
	var right := _vbox(10)
	right.add_child(_label("Best times", 32))
	right.add_child(_board(false))
	row.add_child(right)
	_add_screen("main", row, start, Control.PRESET_CENTER_LEFT)


func _build_colour() -> void:
	var box := _vbox(14)
	box.add_child(_label("Car colour", 40, AMBER))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	var first: Button = null
	for hex: String in SWATCHES:
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 56)
		var color := Color(hex)
		for state: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(state, _flat(color, 8, 0))
		var focus := _flat(color, 8, 0)
		focus.border_color = Color.WHITE
		focus.set_border_width_all(5)
		b.add_theme_stylebox_override("focus", focus)
		b.pressed.connect(func() -> void: _set_paint(color, true))
		b.focus_entered.connect(func() -> void: _set_paint(color, true))
		grid.add_child(b)
		if first == null:
			first = b
	box.add_child(grid)
	box.add_child(_label("Custom", 26))
	for name: String in ["Hue", "Saturation", "Brightness"]:
		var line := HBoxContainer.new()
		var l := _label(name, 22)
		l.custom_minimum_size.x = 150
		line.add_child(l)
		var s := HSlider.new()
		s.min_value = 0.0
		s.max_value = 1.0
		s.step = 0.005
		s.custom_minimum_size = Vector2(300, 32)
		s.value_changed.connect(func(_v: float) -> void: _hsv_changed())
		line.add_child(s)
		_hsv.append(s)
		box.add_child(line)
	box.add_child(_spacer(8))
	box.add_child(_button("Done", func() -> void: show_screen("main")))
	_add_screen("colour", box, first, Control.PRESET_CENTER_LEFT)
	_set_paint(Color(String(Save.settings["paint"])), false)


func _set_paint(color: Color, save: bool) -> void:
	_updating = true
	_hsv[0].value = color.h
	_hsv[1].value = color.s
	_hsv[2].value = color.v
	_updating = false
	if save:
		Save.settings["paint"] = "#" + color.to_html(false)
		Save.save_settings()
	paint_changed.emit(color)


func _hsv_changed() -> void:
	if _updating:
		return
	var color := Color.from_hsv(_hsv[0].value, _hsv[1].value, _hsv[2].value)
	Save.settings["paint"] = "#" + color.to_html(false)
	Save.save_settings()
	paint_changed.emit(color)


func _build_settings() -> void:
	var box := _vbox(10)
	box.add_child(_label("Settings", 40, AMBER))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 56)
	box.add_child(cols)
	var left := _vbox(8)
	var right := _vbox(8)
	cols.add_child(left)
	cols.add_child(right)

	left.add_child(_label("Graphics", 28, AMBER))
	var first := _options(left, "Quality", ["Low", "Medium", "High", "Ultra"], int(Save.settings["quality"]),
		func(i: int) -> void: Save.set_setting("quality", i))
	_slider(left, "Resolution scale (FSR)", "render_scale", 0.5, 1.0, 0.05, true)
	_toggle(left, "Fullscreen", "fullscreen")
	_toggle(left, "V-sync", "vsync")
	var caps: Array = []
	for fps: int in FPS_CAPS:
		caps.append("Off" if fps == 0 else "%d fps" % fps)
	_options(left, "Frame cap", caps, maxi(FPS_CAPS.find(int(Save.settings["max_fps"])), 0),
		func(i: int) -> void: Save.set_setting("max_fps", FPS_CAPS[i]))
	_toggle(left, "Motion blur", "motion_blur")
	left.add_child(_label("Time of day", 28, AMBER))
	_slider(left, "Start time", "start_time", 0.0, 23.5, 0.5, false,
		func(v: float) -> String: return "%02d:%02d" % [int(v), int(fposmod(v, 1.0) * 60.0)])
	_options(left, "Time passes", ["Frozen", "10x faster", "30x faster", "60x faster"], int(Save.settings["time_flow"]),
		func(i: int) -> void: Save.set_setting("time_flow", i))

	right.add_child(_label("Game", 28, AMBER))
	var name_line := HBoxContainer.new()
	var nl := _label("Player name", 22)
	nl.custom_minimum_size.x = 260
	name_line.add_child(nl)
	var name_edit := LineEdit.new()
	name_edit.max_length = 12
	name_edit.text = String(Save.settings["player_name"])
	name_edit.custom_minimum_size.x = 300
	name_edit.text_changed.connect(func(t: String) -> void:
		Save.settings["player_name"] = t.strip_edges() if t.strip_edges() != "" else "PLAYER"
		Save.save_settings())
	name_line.add_child(name_edit)
	right.add_child(name_line)
	_toggle(right, "Speed in mph", "units_mph")
	_toggle(right, "Show best-time ghost", "ghost")
	_toggle(right, "Oncoming traffic", "traffic")
	right.add_child(_label("Audio", 28, AMBER))
	_slider(right, "Master volume", "master_volume", 0.0, 1.0, 0.05, true)
	right.add_child(_label("Controls", 28, AMBER))
	_slider(right, "Stick deadzone", "stick_deadzone", 0.0, 0.4, 0.01, true)
	_slider(right, "Steering sensitivity", "steer_sensitivity", 0.5, 2.0, 0.05, true)
	_slider(right, "Rumble strength", "rumble_strength", 0.0, 2.0, 0.1, true)
	box.add_child(_spacer(4))
	box.add_child(_label("Quality changes to plants and shadows fully apply as you drive on.", 18, Color(1, 1, 1, 0.55)))
	box.add_child(_button("Back", func() -> void: show_screen(_settings_back)))
	_add_screen("settings", box, first, Control.PRESET_CENTER)


func _options(parent: Control, text: String, items: Array, selected: int, on_pick: Callable) -> OptionButton:
	var line := HBoxContainer.new()
	var l := _label(text, 22)
	l.custom_minimum_size.x = 260
	line.add_child(l)
	var ob := OptionButton.new()
	for item: String in items:
		ob.add_item(item)
	ob.selected = clampi(selected, 0, items.size() - 1)
	ob.custom_minimum_size.x = 200
	ob.item_selected.connect(on_pick)
	line.add_child(ob)
	parent.add_child(line)
	return ob


func _build_pause() -> void:
	var box := _vbox(14)
	box.add_child(_label("Paused", 56, AMBER))
	var resume := _button("Resume", func() -> void: resume_requested.emit())
	box.add_child(resume)
	box.add_child(_button("Restart", func() -> void: restart_requested.emit()))
	box.add_child(_button("Settings", func() -> void: open_settings("pause")))
	box.add_child(_button("Quit to menu", func() -> void: menu_requested.emit()))
	_add_screen("pause", box, resume, Control.PRESET_CENTER)


func _build_results() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 60)
	var left := _vbox(10)
	_res_title = _label("FINISHED", 56, AMBER)
	left.add_child(_res_title)
	_res_time = _label("", 72)
	left.add_child(_res_time)
	_res_rank = _label("", 22, Color(1, 1, 1, 0.85))
	left.add_child(_res_rank)
	_name_row = HBoxContainer.new()
	_name_edit = LineEdit.new()
	_name_edit.max_length = 12
	_name_edit.custom_minimum_size.x = 280
	_name_edit.text_submitted.connect(func(_t: String) -> void: score_submitted.emit(pending_name()))
	_name_row.add_child(_name_edit)
	_name_row.add_child(_button("Save", func() -> void: score_submitted.emit(pending_name())))
	left.add_child(_name_row)
	_res_splits = _label("", 20, Color(1, 1, 1, 0.85))
	left.add_child(_res_splits)
	left.add_child(_spacer(8))
	var retry := _button("Try again", func() -> void: restart_requested.emit())
	left.add_child(retry)
	left.add_child(_button("Main menu", func() -> void: menu_requested.emit()))
	row.add_child(left)
	var right := _vbox(10)
	right.add_child(_label("Best times", 32))
	right.add_child(_board(true))
	row.add_child(right)
	_add_screen("results", row, retry, Control.PRESET_CENTER)


# ---------------------------------------------------------------- helpers
func _add_screen(key: String, content: Control, focus: Control, preset: int) -> void:
	var holder := MarginContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right"]:
		holder.add_theme_constant_override(side, 120)
	var panel := PanelContainer.new()
	panel.add_child(content)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if preset == Control.PRESET_CENTER_LEFT else Control.SIZE_SHRINK_CENTER
	holder.add_child(panel)
	_root.add_child(holder)
	_screens[key] = holder
	_first_focus[key] = focus


func _board(highlight: bool) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 4)
	grid.custom_minimum_size = Vector2(420, 0)
	grid.set_meta("highlight", highlight)
	_boards.append(grid)
	return grid


func _toggle(parent: Control, text: String, key: String) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = bool(Save.settings[key])
	c.toggled.connect(func(on: bool) -> void: Save.set_setting(key, on))
	parent.add_child(c)
	return c


func _slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float, percent: bool, custom := Callable()) -> void:
	var line := HBoxContainer.new()
	var l := _label(text, 22)
	l.custom_minimum_size.x = 260
	line.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(Save.settings[key])
	s.custom_minimum_size = Vector2(300, 32)
	var value := _label("", 22)
	value.custom_minimum_size.x = 80
	var fmt := func(v: float) -> String:
		if custom.is_valid():
			return custom.call(v)
		return ("%d%%" % roundi(v * 100.0)) if percent else ("%.2f" % v)
	value.text = fmt.call(s.value)
	s.value_changed.connect(func(v: float) -> void:
		value.text = fmt.call(v)
		Save.set_setting(key, v))
	line.add_child(s)
	line.add_child(value)
	parent.add_child(line)


func _vbox(sep: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


func _label(text: String, font_size: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(320, 52)
	b.pressed.connect(action)
	return b


func _flat(color: Color, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s


func _make_theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 24
	th.set_stylebox("panel", "PanelContainer", _flat(Color(0.04, 0.05, 0.07, 0.84), 16, 40))
	th.set_stylebox("normal", "Button", _flat(Color(1, 1, 1, 0.07), 8, 12))
	th.set_stylebox("hover", "Button", _flat(Color(1, 1, 1, 0.16), 8, 12))
	th.set_stylebox("pressed", "Button", _flat(AMBER.darkened(0.2), 8, 12))
	th.set_stylebox("focus", "Button", _flat(AMBER, 8, 12))
	th.set_color("font_focus_color", "Button", Color.BLACK)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	var focus_ring := StyleBoxFlat.new()
	focus_ring.bg_color = Color(0, 0, 0, 0)
	focus_ring.border_color = AMBER
	focus_ring.set_border_width_all(3)
	focus_ring.set_corner_radius_all(6)
	for state: String in ["normal", "pressed", "hover", "hover_pressed"]:
		th.set_stylebox(state, "CheckButton", _flat(Color(1, 1, 1, 0.07), 8, 12))
	th.set_color("font_focus_color", "CheckButton", Color.WHITE)
	th.set_color("font_pressed_color", "CheckButton", Color.WHITE)
	th.set_color("font_hover_pressed_color", "CheckButton", Color.WHITE)
	for type: String in ["CheckButton", "OptionButton", "HSlider", "LineEdit"]:
		th.set_stylebox("focus", type, focus_ring)
	return th
