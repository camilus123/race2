class_name GameMenu
extends CanvasLayer
## All menu screens, built in code and fully usable with a gamepad (d-pad / stick, A accept, B back):
## main, race against computer drivers and how it ended, track, car, car colour, settings (with the buttons and keys), pause and results with name entry (typed, or
## picked from an on-screen keyboard with the pad) and leaderboard.

signal start_requested
signal race_requested
signal resume_requested
signal restart_requested
signal menu_requested
signal quit_requested
signal paint_changed(color: Color)
signal score_submitted(player: String)
signal track_picked(id: String)
signal car_shown(id: String)       # to be looked at behind the menu
signal car_picked(id: String)

const AMBER := Color(1.0, 0.72, 0.15)
const SWATCHES := ["#b01e24", "#e8e8ea", "#101114", "#1d4fa8", "#0f6b3c", "#f2c21a", "#e2601c", "#7a1fa2", "#8a9199", "#12b5c9"]
const FPS_CAPS := [0, 60, 120, 144, 165, 240]

var current := ""
var track_id := ""
var car_id := ""
var weather_names: Array = []           # the kinds of weather of this track, set before the menu is built
var weather_choices: Array[int] = []    # and which each of them is in the setting
var tracks: Array[Dictionary] = []      # what there is to drive on, see Data.tracks(); set before the menu is built
var cars: Array[Dictionary] = []        # what there is to drive, see Data.cars(); likewise
var driven := ""                        # the car that is chosen
var has_sea := true                     # whether the sea is among the sounds of this track; likewise

var _root: Control
var _screens: Dictionary = {}
var _first_focus: Dictionary = {}
var _nav_held: Dictionary = {}
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _tab := 0
var _preset: OptionButton
var _gfx: Dictionary = {}        # setting key -> its control
var _upscaler: OptionButton
var _upscaler_note: Label       # says which upscaler really runs
var _settings_back := "main"
var _boards: Array[GridContainer] = []
var ground_names: Array = []            # how much snow can lie on this track; empty where there is none
var _board_titles: Array[Label] = []     # they say which leaderboard is shown: dry, wet or changing weather
var _subtitle: Label
var _track_button: Button
var _track_buttons: Array[Button] = []
var _track_name: Label
var _track_about: Label
var _track_best: Label
var _track_credits: Label
var _car_button: Button
var _car_buttons: Array[Button] = []
var _car_name: Label
var _car_class: Label
var _car_facts: Dictionary = {}  # what it is about -> the label with the figure
var _car_about: Label
var _seen_car := ""              # the one whose figures are shown
var _paints: Array[Color] = []   # the colours offered now
var _paint_grid: GridContainer
var _paint_title: Label
var _stock := Color.WHITE        # the paint the car comes in
var _hsv: Array[HSlider] = []
var _res_title: Label
var _res_time: Label
var _res_rank: Label
var _res_splits: Label
var _stand_title: Label
var _stand_note: Label
var _stand_grid: GridContainer
var _stand_rows: Array = []      # the labels of each row
var _name_row: HBoxContainer
var _name_edit: LineEdit
var _highlight_rank := 0
var _updating := false
var _quiet_until := 0            # no focus sound before this moment (a screen has just opened)
var _pad_mode := false           # the last thing touched was a gamepad
var _capture := {}               # the binding being changed: {action, pad, button, armed, left}
var _bind_buttons: Array = []    # [action, pad, button] for every cell of the bindings screen
var _bind_hint: Label
var _kb_text: Label
var _kb_value := ""
var _kb_back := "main"
var _kb_done := Callable()
var _save_button: Button


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = _make_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_main()
	_build_race()
	_build_gathering()
	_build_standings()
	_build_tracks()
	_build_cars()
	_build_colour()
	_build_settings()
	_build_pause()
	_build_results()
	_build_bindings()
	_build_keyboard()
	show_screen("")
	get_viewport().gui_focus_changed.connect(func(_c: Control) -> void:
		if current != "" and Time.get_ticks_msec() >= _quiet_until:
			Sounds.ui("ui_move"))


# ---------------------------------------------------------------- public
func show_screen(screen: String) -> void:
	if current == "cars" and screen != "cars":
		car_shown.emit(driven)          # whatever was looked at, this is the one that was chosen
	if screen == "colour" and _paint_title != null and driven != "":
		_offer_paints()
	current = screen
	_quiet_until = Time.get_ticks_msec() + 120
	_end_capture()
	for key: String in _screens:
		_screens[key].visible = key == screen
	if screen != "" and _first_focus.has(screen):
		(_first_focus[screen] as Control).grab_focus.call_deferred()
	if screen == "main" or screen == "results":
		refresh_boards()


func set_context(track: String, car: String, track_name: String, car_name: String, board_name := "") -> void:
	track_id = track
	car_id = car
	for title in _board_titles:
		title.text = "Best times" if board_name == "" else "Best times   ·   %s" % board_name
	_subtitle.text = "%s   ·   %s" % [track_name, car_name]
	_track_button.text = "Track:  %s" % track_name
	for k in tracks.size():
		if tracks[k]["id"] == track:
			_first_focus["tracks"] = _track_buttons[k]
	refresh_boards()


## The car that is driven: its name, and the colours that suit it.
func set_car(def: CarDefinition) -> void:
	driven = def.id
	_car_button.text = "Car:  %s" % def.display_name
	for k in cars.size():
		if cars[k]["id"] == driven:
			_first_focus["cars"] = _car_buttons[k]
	_paints = def.colours.duplicate()
	if _paints.is_empty():
		for hex: String in SWATCHES:
			_paints.append(Color(hex))
	_stock = def.paint
	_paint_title.text = def.display_name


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
	if rank > 0 and _pad_mode:
		_save_button.grab_focus.call_deferred()     # A saves under the name shown; the keyboard is one step away
	elif rank > 0:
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
	_set_tab(0, false, false)
	_refresh_gfx()
	show_screen("settings")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and current in ["against", "colour", "tracks", "cars", "settings", "bindings", "keyboard"]:
		Sounds.ui("ui_back")
		show_screen({"settings": _settings_back, "bindings": "settings", "keyboard": _kb_back}.get(current, "main"))
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") and current == "pause":
		Sounds.ui("ui_back")
		resume_requested.emit()
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	if not _capture.is_empty():
		_capture["armed"] = true
		_capture["left"] = float(_capture["left"]) - dt
		if float(_capture["left"]) <= 0.0:
			_end_capture()


## Up and down are handled here rather than left to the engine, so that they always work: from
## the very first press on a gamepad, when nothing is focused yet, and wrapping round at both ends.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		_pad_mode = true
	elif event is InputEventKey or event is InputEventMouseButton:
		_pad_mode = false
	if current == "":
		return
	if not _capture.is_empty():
		# Waiting for the key or button an action is to be put on.
		if event is InputEventMouseButton or (event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE):
			_end_capture()
		elif bool(_capture["armed"]) and ((event is InputEventKey) != bool(_capture["pad"])) and not event is InputEventMouseMotion:
			var to := InputSetup.describe(event)
			if not to.is_empty():
				Save.settings["bindings"] = InputSetup.rebind(String(_capture["action"]), to).duplicate(true)
				Save.save_settings()
				Sounds.ui("ui_accept")
				_end_capture()
		if not event is InputEventMouseMotion:
			get_viewport().set_input_as_handled()
		return
	if current == "keyboard" and event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_X:
			_kb_type("<")
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_Y:
			_kb_type(" ")
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_START:
			_kb_finish()
			get_viewport().set_input_as_handled()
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
	if current == "settings" and not (f is OptionButton and (f as OptionButton).get_popup().visible):
		var step := 0
		if event is InputEventJoypadButton and event.pressed:
			step = -1 if event.button_index == JOY_BUTTON_LEFT_SHOULDER else (1 if event.button_index == JOY_BUTTON_RIGHT_SHOULDER else 0)
		elif event is InputEventKey and event.pressed and not event.echo:
			step = -1 if event.keycode == KEY_PAGEUP else (1 if event.keycode == KEY_PAGEDOWN else 0)
		var on_tab: bool = f is Button and _tabs.has(f as Button)
		if step == 0 and on_tab:
			step = -1 if event.is_action_pressed("ui_left") else (1 if event.is_action_pressed("ui_right") else 0)
		if step != 0:
			_set_tab(_tab + step, on_tab)
			get_viewport().set_input_as_handled()
			return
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
	# In a grid (colour swatches, the bindings, the on-screen keyboard) up and down stay in the
	# column, and leave the grid from its first and last rows.
	if at >= 0 and f.get_parent() is GridContainer:
		var grid := f.get_parent() as GridContainer
		var to := f.get_index() + dir * grid.columns
		var cell: Node = grid.get_child(to) if to >= 0 and to < grid.get_child_count() else null
		if cell is Control and (cell as Control).focus_mode == Control.FOCUS_ALL and (cell as Control).visible:
			next = cell
		else:
			var k := at
			while k >= 0 and k < items.size() and items[k].get_parent() == grid:
				k += dir
			next = items[posmod(k, items.size())]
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
	left.add_child(_button("Race against others", func() -> void: show_screen("against")))
	_track_button = _button("Track", func() -> void: show_screen("tracks"))
	left.add_child(_track_button)
	_car_button = _button("Car", func() -> void: show_screen("cars"))
	left.add_child(_car_button)
	left.add_child(_button("Car colour", func() -> void: show_screen("colour")))
	left.add_child(_button("Settings", func() -> void: open_settings("main")))
	left.add_child(_button("Quit", func() -> void: quit_requested.emit()))
	row.add_child(left)
	var right := _vbox(10)
	_board_titles.append(_label("Best times", 32))
	right.add_child(_board_titles[-1])
	right.add_child(_board(false))
	row.add_child(right)
	_add_screen("main", row, start, Control.PRESET_CENTER_LEFT)


## How many others there are and how good they are.
func _build_race() -> void:
	var box := _vbox(12)
	box.add_child(_label("Race against others", 40, AMBER))
	var about := _label("The whole track from a standing start, with you at the back of the grid. The others drive cars that are about as quick here as yours. Traffic, weather and time of day are as in the settings.", 20, Color(1, 1, 1, 0.8))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size.x = 560
	box.add_child(about)
	box.add_child(_spacer(4))
	var counts: Array = []
	for n in range(1, Opponents.MOST + 1):
		counts.append(str(n))
	_options(box, "Opponents", counts, int(Save.settings["rivals"]) - 1, func(i: int) -> void: Save.set_setting("rivals", i + 1))
	_options(box, "How good they are", ["Easy", "Normal", "Hard", "Very hard"], int(Save.settings["rival_skill"]), func(i: int) -> void: Save.set_setting("rival_skill", i))
	_toggle(box, "Keep the field together", "rivals_together")
	var note := _label("Those far ahead of you ease off a little, and those far behind try harder.", 18, Color(1, 1, 1, 0.55))
	box.add_child(note)
	box.add_child(_spacer(6))
	var start := _button("Start race", func() -> void: race_requested.emit())
	box.add_child(start)
	box.add_child(_button("Back", func() -> void: show_screen("main")))
	_add_screen("against", box, start, Control.PRESET_CENTER_LEFT)


## Shown while their cars are put together.
func _build_gathering() -> void:
	var box := _vbox(8)
	var l := _label("Getting the others to the start...", 32, AMBER)
	box.add_child(l)
	_add_screen("gathering", box, l, Control.PRESET_CENTER)
	_first_focus.erase("gathering")


func _build_standings() -> void:
	var box := _vbox(10)
	_stand_title = _label("", 56, AMBER)
	box.add_child(_stand_title)
	_stand_grid = GridContainer.new()
	_stand_grid.columns = 4
	_stand_grid.add_theme_constant_override("h_separation", 36)
	_stand_grid.add_theme_constant_override("v_separation", 6)
	box.add_child(_stand_grid)
	_stand_note = _label("", 18, Color(1, 1, 1, 0.55))
	box.add_child(_stand_note)
	box.add_child(_spacer(8))
	var retry := _button("Race again", func() -> void: restart_requested.emit())
	box.add_child(retry)
	box.add_child(_button("Main menu", func() -> void: menu_requested.emit()))
	_add_screen("standings", box, retry, Control.PRESET_CENTER)


func show_standings(order: Array, place: int) -> void:
	_stand_title.text = "YOU WON" if place == 1 else "YOU FINISHED %s" % Hud.ordinal(place)
	fill_standings(order)
	show_screen("standings")


## Also called while the last ones are still coming in.
func fill_standings(order: Array) -> void:
	while _stand_rows.size() < order.size():
		var row: Array[Label] = []
		for k in 4:
			var l := _label("", 24)
			_stand_grid.add_child(l)
			row.append(l)
		row[1].custom_minimum_size.x = 190
		row[2].custom_minimum_size.x = 260
		row[3].custom_minimum_size.x = 170
		row[3].horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_stand_rows.append(row)
	var first := -1.0
	var out := 0
	for k in _stand_rows.size():
		var row: Array[Label] = _stand_rows[k]
		for l in row:
			l.visible = k < order.size()
		if k >= order.size():
			continue
		var s: Opponents.Standing = order[k]
		if k == 0:
			first = s.time
		row[0].text = "%d." % s.place
		row[1].text = s.name
		row[2].text = s.car_name
		row[3].text = "driving" if s.time < 0.0 else (Save.format_time(s.time) if k == 0 else "+%.3f" % (s.time - first))
		out += int(s.time < 0.0)
		for l in row:
			l.add_theme_color_override("font_color", AMBER if s.driver == null else (Color.WHITE if s.time >= 0.0 else Color(1, 1, 1, 0.6)))
	_stand_note.text = "Still on the road: %d" % out if out > 0 else "All are in."


## One button for each track, and beside them what the one under the focus is like, the best time on it
## and where its map comes from.
func _build_tracks() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 50)
	var left := _vbox(10)
	left.add_child(_label("Track", 40, AMBER))
	var list := _vbox(8)
	for info in tracks:
		var id: String = info["id"]
		var b := _button(String(info.get("name", id)), func() -> void: track_picked.emit(id))
		b.focus_entered.connect(_show_track.bind(info))
		_follow_mouse(b)
		list.add_child(b)
		_track_buttons.append(b)
	var scroll := ScrollContainer.new()         # mods can bring any number of them
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(340, clampf(tracks.size() * 70.0, 70.0, 420.0))
	scroll.add_child(list)
	left.add_child(scroll)
	left.add_child(_spacer(8))
	var back := _button("Back", func() -> void: show_screen("main"))
	left.add_child(back)
	row.add_child(left)
	var right := _vbox(10)
	right.custom_minimum_size = Vector2(620, 430)
	_track_name = _label("", 32)
	_track_best = _label("", 22, Color(1, 1, 1, 0.8))
	_track_about = _label("", 22)
	_track_credits = _label("", 16, Color(1, 1, 1, 0.6))
	right.add_child(_track_name)
	right.add_child(_track_best)
	right.add_child(_track_about)
	right.add_child(_spacer(6))
	right.add_child(_track_credits)
	for l: Label in [_track_about, _track_credits]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 620
	row.add_child(right)
	_add_screen("tracks", row, _track_buttons[0] if not _track_buttons.is_empty() else back, Control.PRESET_CENTER_LEFT)


## The focus goes where the mouse is moved, so that what is lit, what is shown and what A or Enter takes are the same.
## A mouse that only rests there while the pad is used leaves it alone.
func _follow_mouse(b: Button) -> void:
	b.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion and (event as InputEventMouseMotion).relative != Vector2.ZERO and not b.has_focus():
			b.grab_focus())


func _show_track(info: Dictionary) -> void:
	_track_name.text = String(info.get("name", info["id"]))
	var board := Save.board(info["id"], car_id)
	_track_best.text = "%.0f km   ·   Best  %s" % [float(info.get("length_m", 0.0)) / 1000.0, Save.format_time(board[0]["time"]) if not board.is_empty() else "none yet"]
	_track_about.text = String(info.get("description", ""))
	_track_credits.text = "Map data\n" + "\n".join(PackedStringArray(info.get("attribution", [])))


## One button for each car, and beside them the figures of the one under the focus. It stands behind the menu
## meanwhile, so the panel stays narrow.
func _build_cars() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	var left := _vbox(10)
	left.add_child(_label("Car", 40, AMBER))
	var list := _vbox(8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for info in cars:
		var id: String = info["id"]
		var b := _button(String(info.get("name", id)), func() -> void: car_picked.emit(id))
		b.custom_minimum_size.x = 280
		b.clip_text = true
		b.focus_entered.connect(_show_car.bind(info))
		_follow_mouse(b)
		list.add_child(b)
		_car_buttons.append(b)
	var scroll := ScrollContainer.new()         # mods can bring any number of them
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(296, clampf(cars.size() * 66.0 - 8.0, 58.0, 520.0))
	scroll.add_child(list)
	left.add_child(scroll)
	left.add_child(_spacer(4))
	var back := _button("Back", func() -> void: show_screen("main"))
	back.custom_minimum_size.x = 280
	left.add_child(back)
	row.add_child(left)
	var right := _vbox(8)
	right.custom_minimum_size.x = 330
	_car_name = _label("", 32)
	_car_name.clip_text = true
	right.add_child(_car_name)
	_car_class = _label("", 22, AMBER)
	right.add_child(_car_class)
	right.add_child(_spacer(4))
	var facts := GridContainer.new()
	facts.columns = 2
	facts.add_theme_constant_override("h_separation", 20)
	facts.add_theme_constant_override("v_separation", 6)
	for what: String in ["Power", "Weight", "Drive", "0-100 km/h", "Top speed", "Best time"]:
		var l := _label(what, 22, Color(1, 1, 1, 0.65))
		l.custom_minimum_size.x = 130
		facts.add_child(l)
		var value := _label("", 22)
		facts.add_child(value)
		_car_facts[what] = value
		_car_facts[what + " title"] = l
	right.add_child(facts)
	right.add_child(_spacer(4))
	_car_about = _label("", 18, Color(1, 1, 1, 0.85))
	right.add_child(_car_about)
	var note := _label("Figures as measured in this game on a dry road, weight with the driver.", 16, Color(1, 1, 1, 0.55))
	right.add_child(note)
	for l: Label in [_car_about, note]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 330
	row.add_child(right)
	_add_screen("cars", row, _car_buttons[0] if not _car_buttons.is_empty() else back, Control.PRESET_CENTER_LEFT)


func _show_car(info: Dictionary) -> void:
	var id: String = info["id"]
	_seen_car = id
	_car_name.text = String(info.get("name", id))
	var kind := String(info.get("class", ""))
	_car_class.text = "   ·   ".join(PackedStringArray([kind, "your car"] if id == driven and kind != "" else ([kind] if id != driven else ["Your car"])))
	_car_facts["Power"].text = "%d hp" % roundi(info["power"])
	_car_facts["Weight"].text = "%d kg" % roundi(float((info["body"] as Dictionary).get("mass", 1320.0)))
	var front := float((info["gearbox"] as Dictionary).get("front_drive_share", 0.4))
	_car_facts["Drive"].text = "Rear wheels" if front <= 0.0 else ("Front wheels" if front >= 1.0 else "All four wheels")
	var measured: Dictionary = info.get("measured", {})
	var mph := bool(Save.settings["units_mph"])
	_car_facts["0-100 km/h title"].text = "0-62 mph" if mph else "0-100 km/h"
	_car_facts["0-100 km/h"].text = "%.1f s" % float(measured["zero_100"]) if measured.get("zero_100") is float else "not measured"
	_car_facts["Top speed"].text = ("%d mph" % roundi(float(measured["top"]) / 1.609344) if mph else "%d km/h" % roundi(float(measured["top"]))) if measured.get("top") is float else "not measured"
	var board := Save.board(track_id, id + car_id.trim_prefix(driven))      # in the weather that is set
	_car_facts["Best time"].text = Save.format_time(board[0]["time"]) if not board.is_empty() else "none yet"
	_car_about.text = String(info.get("description", ""))
	if current == "cars":          # not if one has left before the focus got here
		car_shown.emit(id)


func _build_colour() -> void:
	var box := _vbox(14)
	box.add_child(_label("Car colour", 40, AMBER))
	_paint_title = _label("", 24, Color(1, 1, 1, 0.8))
	box.add_child(_paint_title)
	var grid := GridContainer.new()
	_paint_grid = grid
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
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
	_add_screen("colour", box, _hsv[0], Control.PRESET_CENTER_LEFT)


## Puts out the colours for the car that is driven. The one it has is where the focus starts, as going to a colour
## already paints the car; if it has one of its own mixing, that is the first slider.
func _offer_paints() -> void:
	for b in _paint_grid.get_children():
		_paint_grid.remove_child(b)
		b.queue_free()
	var now := Save.paint_of(driven, _stock)
	_first_focus["colour"] = _hsv[0]
	for color in _paints:
		var b := Button.new()
		b.custom_minimum_size = Vector2(76, 56)
		for state: String in ["normal", "hover", "pressed"]:
			var plain := _flat(color, 8, 0)
			plain.border_color = Color(1, 1, 1, 0.35)          # or black ones cannot be told from the panel
			plain.set_border_width_all(1)
			b.add_theme_stylebox_override(state, plain)
		var focus := _flat(color, 8, 0)
		focus.border_color = Color.WHITE
		focus.set_border_width_all(5)
		b.add_theme_stylebox_override("focus", focus)
		b.pressed.connect(func() -> void: _set_paint(color))
		b.focus_entered.connect(func() -> void: _set_paint(color))
		_paint_grid.add_child(b)
		if color.to_html(false) == now.to_html(false):
			_first_focus["colour"] = b
	_show_mix(now)


func _show_mix(color: Color) -> void:
	_updating = true
	_hsv[0].value = color.h
	_hsv[1].value = color.s
	_hsv[2].value = color.v
	_updating = false


func _set_paint(color: Color) -> void:
	_show_mix(color)
	if color.to_html(false) != Save.paint_of(driven, _stock).to_html(false):
		paint_changed.emit(color)


func _hsv_changed() -> void:
	if _updating:
		return
	paint_changed.emit(Color.from_hsv(_hsv[0].value, _hsv[1].value, _hsv[2].value))


func _build_settings() -> void:
	var box := _vbox(12)
	box.add_child(_label("Settings", 40, AMBER))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	box.add_child(bar)
	var holder := MarginContainer.new()
	holder.custom_minimum_size = Vector2(700, 430)
	box.add_child(holder)
	for title: String in ["Graphics", "Display", "Game", "Audio", "Controls"]:
		var k := _tabs.size()
		var b := Button.new()
		b.text = title
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(150, 48)
		b.pressed.connect(func() -> void: _set_tab(k, true))
		bar.add_child(b)
		_tabs.append(b)
		var page := _vbox(8)
		holder.add_child(page)
		_pages.append(page)

	var gfx := _pages[0]
	_preset = _options(gfx, "Preset", ["Low", "Medium", "High", "Ultra", "Custom"], Save.matching_preset(), _pick_preset)
	_gfx_options(gfx, "Shadows", "gfx_shadows", ["Off", "Low", "Medium", "High", "Ultra"])
	_gfx_options(gfx, "Ambient occlusion", "gfx_ao", ["Off", "Medium", "High"])
	_gfx_options(gfx, "Anti-aliasing (MSAA)", "gfx_msaa", ["Off", "2x", "4x"])
	_gfx_options(gfx, "Clouds", "gfx_clouds", ["Flat", "Volumetric"])
	_gfx_options(gfx, "Plant density", "gfx_plants", ["Low", "Medium", "High", "Ultra"])
	_gfx_toggle(gfx, "Glow", "gfx_glow")
	_gfx_toggle(gfx, "Bounced light", "gfx_ssil")
	_gfx_toggle(gfx, "Traffic headlights light the road", "gfx_car_lights")
	_gfx_toggle(gfx, "Reflections on wet roads", "gfx_reflect")
	_gfx_toggle(gfx, "Mirror reflections in puddles", "gfx_mirror")
	_toggle(gfx, "Motion blur", "motion_blur")
	gfx.add_child(_label("Plant and shadow changes fully apply as you drive on.", 18, Color(1, 1, 1, 0.55)))

	var disp := _pages[1]
	_toggle(disp, "Fullscreen", "fullscreen")
	_toggle(disp, "V-sync", "vsync")
	var caps: Array = []
	for fps: int in FPS_CAPS:
		caps.append("Off" if fps == 0 else "%d fps" % fps)
	_options(disp, "Frame cap", caps, maxi(FPS_CAPS.find(int(Save.settings["max_fps"])), 0),
		func(i: int) -> void: Save.set_setting("max_fps", FPS_CAPS[i]))
	_upscaler = _options(disp, "Upscaler", ["Off", "FSR 2.2", "FSR 4"], int(Save.settings["upscaler"]), func(i: int) -> void:
		Save.set_setting("upscaler", i)
		_refresh_gfx())
	_upscaler.set_item_disabled(Save.UPSCALER_FSR4, not Save.fsr4_available())
	_slider(disp, "Resolution scale", "render_scale", 0.5, 1.0, 0.05, true)
	_upscaler_note = _label("", 18, Color(1, 1, 1, 0.55))
	disp.add_child(_upscaler_note)
	Save.settings_changed.connect(func() -> void: _upscaler_note.text = Save.upscaler_text())

	var game := _pages[2]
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
	var name_pad := _button("Keyboard", func() -> void:
		open_keyboard(name_edit.text, "settings", func(v: String) -> void:
			name_edit.text = v
			Save.settings["player_name"] = v if v != "" else "PLAYER"
			Save.save_settings()))
	name_pad.custom_minimum_size = Vector2(130, 44)
	name_line.add_child(name_pad)
	game.add_child(name_line)
	_toggle(game, "Speed in mph", "units_mph")
	_toggle(game, "Show best-time ghost", "ghost")
	_toggle(game, "Minimap and corner warnings", "minimap")
	_toggle(game, "Lightning flashes (thunder stays)", "flashes")
	_toggle(game, "Traffic", "traffic")
	_toggle(game, "Giant CAT beside the track", "giant_cat")
	_options(game, "Traffic amount", ["Light", "Normal", "Busy"], int(Save.settings["traffic_amount"]),
		func(i: int) -> void: Save.set_setting("traffic_amount", i))
	game.add_child(_spacer(6))
	_options(game, "Weather", weather_names, maxi(weather_choices.find(int(Save.settings["weather"])), 0),
		func(i: int) -> void: Save.set_setting("weather", weather_choices[i]))
	if not ground_names.is_empty():
		_options(game, "Snow on the ground", ground_names, int(Save.settings["snow_ground"]),
			func(i: int) -> void: Save.set_setting("snow_ground", i))
	_slider(game, "Wind", "wind", 0.0, 3.0, 0.1, true)
	_slider(game, "Start time", "start_time", 0.0, 23.5, 0.5, false,
		func(v: float) -> String: return "%02d:%02d" % [int(v), int(fposmod(v, 1.0) * 60.0)])
	_options(game, "Time passes", ["Frozen", "10x faster", "30x faster", "60x faster"], int(Save.settings["time_flow"]),
		func(i: int) -> void: Save.set_setting("time_flow", i))

	_slider(_pages[3], "Master volume", "master_volume", 0.0, 1.0, 0.05, true)
	_slider(_pages[3], "Engine", "engine_volume", 0.0, 1.5, 0.05, true)
	_slider(_pages[3], "Tyres, crashes and traffic", "effects_volume", 0.0, 1.5, 0.05, true)
	_slider(_pages[3], "Weather, sea and birds" if has_sea else "Weather and birds", "weather_volume", 0.0, 1.5, 0.05, true)
	_slider(_pages[3], "Menus, countdown and splits", "menu_volume", 0.0, 1.5, 0.05, true)

	var ctl := _pages[4]
	_options(ctl, "Gearbox", ["Automatic", "Manual"], 1 if Save.settings["manual_gears"] else 0,
		func(i: int) -> void: Save.set_setting("manual_gears", i == 1))
	_slider(ctl, "Stick deadzone", "stick_deadzone", 0.0, 0.4, 0.01, true)
	_slider(ctl, "Steering sensitivity", "steer_sensitivity", 0.5, 2.0, 0.05, true)
	_slider(ctl, "Rumble strength", "rumble_strength", 0.0, 2.0, 0.1, true)
	ctl.add_child(_spacer(6))
	ctl.add_child(_button("Buttons and keys...", func() -> void:
		_refresh_bindings()
		show_screen("bindings")))

	box.add_child(_label("LB / RB or Page Up / Page Down change tab", 18, Color(1, 1, 1, 0.55)))
	box.add_child(_button("Back", func() -> void: show_screen(_settings_back)))
	_add_screen("settings", box, _preset, Control.PRESET_CENTER)
	_set_tab(0, false, false)


## Shows one tab of the settings screen.
func _set_tab(i: int, focus_tab := false, focus := true) -> void:
	_tab = posmod(i, _tabs.size())
	for k in _tabs.size():
		_pages[k].visible = k == _tab
		_tabs[k].set_pressed_no_signal(k == _tab)
		# Only the open tab's button is in the up and down order; left and right on it change tab.
		_tabs[k].focus_mode = Control.FOCUS_ALL if k == _tab else Control.FOCUS_NONE
	if not focus:
		return
	var items: Array[Control] = []
	_focusables(_pages[_tab], items)
	if focus_tab or items.is_empty():
		_tabs[_tab].grab_focus()
	else:
		items[0].grab_focus()


func _pick_preset(i: int) -> void:
	if i < Save.PRESETS.size():
		Save.apply_preset(i)
		Save.apply_settings()
		Save.save_settings()
	_refresh_gfx()


## A change to one graphics option: the preset shown follows what the options add up to.
func _gfx_set(key: String, value: Variant) -> void:
	Save.settings[key] = value
	Save.settings["quality"] = Save.matching_preset()
	Save.apply_settings()
	Save.save_settings()
	_refresh_gfx()


func _refresh_gfx() -> void:
	_preset.selected = Save.matching_preset()
	_upscaler.selected = int(Save.settings["upscaler"])
	_upscaler_note.text = Save.upscaler_text()
	for key: String in _gfx:
		var c: Control = _gfx[key]
		if c is OptionButton:
			(c as OptionButton).selected = int(Save.settings[key])
		elif c is CheckButton:
			(c as CheckButton).set_pressed_no_signal(bool(Save.settings[key]))
	# FSR 4 smooths edges itself: the MSAA choice is kept, but greyed out and not shown as if it ran.
	var msaa: OptionButton = _gfx["gfx_msaa"]
	msaa.disabled = Save.fsr4_active()
	(msaa.get_parent() as Control).modulate.a = 0.45 if msaa.disabled else 1.0
	msaa.text = "By FSR 4" if msaa.disabled else msaa.get_item_text(msaa.selected)


func _gfx_options(parent: Control, text: String, key: String, items: Array) -> void:
	_gfx[key] = _options(parent, text, items, int(Save.settings[key]), func(i: int) -> void: _gfx_set(key, i))


func _gfx_toggle(parent: Control, text: String, key: String) -> void:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = bool(Save.settings[key])
	c.toggled.connect(func(on: bool) -> void:
		Sounds.ui("ui_accept")
		_gfx_set(key, on))
	parent.add_child(c)
	_gfx[key] = c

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
	ob.item_selected.connect(func(i: int) -> void:
		Sounds.ui("ui_accept")
		on_pick.call(i))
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
	_save_button = _button("Save", func() -> void: score_submitted.emit(pending_name()))
	_save_button.custom_minimum_size = Vector2(120, 52)
	_name_row.add_child(_save_button)
	var kb := _button("Keyboard", func() -> void:
		open_keyboard(_name_edit.text, "results", func(v: String) -> void:
			_name_edit.text = v
			_save_button.grab_focus.call_deferred()))
	kb.custom_minimum_size = Vector2(150, 52)
	_name_row.add_child(kb)
	left.add_child(_name_row)
	_res_splits = _label("", 20, Color(1, 1, 1, 0.85))
	left.add_child(_res_splits)
	left.add_child(_spacer(8))
	var retry := _button("Try again", func() -> void: restart_requested.emit())
	left.add_child(retry)
	left.add_child(_button("Main menu", func() -> void: menu_requested.emit()))
	row.add_child(left)
	var right := _vbox(10)
	_board_titles.append(_label("Best times", 32))
	right.add_child(_board_titles[-1])
	right.add_child(_board(true))
	row.add_child(right)
	_add_screen("results", row, retry, Control.PRESET_CENTER)


# ---------------------------------------------------------------- buttons and keys
func _build_bindings() -> void:
	var box := _vbox(6)
	box.add_child(_label("Buttons and keys", 36, AMBER))
	_bind_hint = _label("", 18, Color(1, 1, 1, 0.6))
	box.add_child(_bind_hint)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 3)
	for head: String in ["", "Keyboard", "Gamepad"]:
		grid.add_child(_label(head, 20, Color(1, 1, 1, 0.6)))
	var first: Button = null
	for pair: Array in InputSetup.ACTIONS:
		var action: String = pair[0]
		if not InputSetup.defaults.has(action):
			continue
		var l := _label(String(pair[1]), 20)
		l.custom_minimum_size.x = 250
		grid.add_child(l)
		for pad: bool in [false, true]:
			var b := Button.new()
			b.custom_minimum_size = Vector2(250, 34)
			b.add_theme_font_size_override("font_size", 20)
			for state: String in ["normal", "hover", "pressed", "focus"]:
				var box_style := (_root.theme.get_stylebox(state, "Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
				box_style.set_content_margin_all(4)
				b.add_theme_stylebox_override(state, box_style)
			b.pressed.connect(func() -> void: _begin_capture(action, pad, b))
			grid.add_child(b)
			_bind_buttons.append([action, pad, b])
			if first == null:
				first = b
	box.add_child(grid)
	box.add_child(_spacer(4))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	foot.add_child(_button("Back", func() -> void: show_screen("settings")))
	foot.add_child(_button("Back to the defaults", func() -> void:
		Save.settings["bindings"] = InputSetup.reset_bindings().duplicate(true)
		Save.save_settings()
		_refresh_bindings()))
	box.add_child(foot)
	_add_screen("bindings", box, first, Control.PRESET_CENTER)
	_refresh_bindings()


func _refresh_bindings() -> void:
	for cell: Array in _bind_buttons:
		(cell[2] as Button).text = InputSetup.pad_text(cell[0]) if cell[1] else InputSetup.key_text(cell[0])
	if _bind_hint != null:
		_bind_hint.text = "Pick one, press A or Enter, then the new key or button. Taking one that is in use swaps the two."


func _begin_capture(action: String, pad: bool, button: Button) -> void:
	Sounds.ui("ui_accept")
	_capture = {"action": action, "pad": pad, "button": button, "armed": false, "left": 6.0}
	button.text = "Press a button, stick or trigger..." if pad else "Press a key..."
	_bind_hint.text = "Waiting for the gamepad. It gives up by itself after a few seconds." if pad else "Waiting for a key. Esc leaves it as it was."


func _end_capture() -> void:
	if _capture.is_empty():
		return
	_capture = {}
	_refresh_bindings()


# ---------------------------------------------------------------- on-screen keyboard
func _build_keyboard() -> void:
	var box := _vbox(12)
	box.add_child(_label("Your name", 40, AMBER))
	_kb_text = _label("", 56)
	_kb_text.custom_minimum_size = Vector2(0, 76)
	box.add_child(_kb_text)
	var grid := GridContainer.new()
	grid.columns = 10
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	var first: Button = null
	for ch: String in "1234567890QWERTYUIOPASDFGHJKL-ZXCVBNM_.!".split(""):
		var b := Button.new()
		b.text = ch
		b.custom_minimum_size = Vector2(62, 56)
		b.pressed.connect(func() -> void: _kb_type(ch))
		grid.add_child(b)
		if ch == "Q":
			first = b
	box.add_child(grid)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for item: Array in [["Space  (Y)", " ", 200], ["Delete  (X)", "<", 200], ["Done  (Start)", "", 262]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(item[2], 56)
		var what: String = item[1]
		b.pressed.connect(func() -> void:
			if what == "":
				_kb_finish()
			else:
				_kb_type(what))
		row.add_child(b)
	box.add_child(row)
	_add_screen("keyboard", box, first, Control.PRESET_CENTER)


## Opens the on-screen keyboard on `text`; `done` gets the result when the player is finished and
## the menu goes back to the screen `back_to`.
func open_keyboard(text: String, back_to: String, done: Callable) -> void:
	_kb_value = text.strip_edges().left(12)
	_kb_back = back_to
	_kb_done = done
	_kb_show()
	show_screen("keyboard")


func _kb_show() -> void:
	_kb_text.text = _kb_value + "_"


func _kb_type(ch: String) -> void:
	if ch == "<":
		_kb_value = _kb_value.left(maxi(_kb_value.length() - 1, 0))
		Sounds.ui("ui_back")
	elif _kb_value.length() < 12:
		_kb_value += ch
		Sounds.ui("ui_accept")
	_kb_show()


func _kb_finish() -> void:
	Sounds.ui("ui_accept")
	var done := _kb_done
	show_screen(_kb_back)
	if done.is_valid():
		done.call(_kb_value.strip_edges())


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
	c.toggled.connect(func(on: bool) -> void:
		Sounds.ui("ui_accept")
		Save.set_setting(key, on))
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
		Save.set_setting(key, v)
		Sounds.ui("ui_tick"))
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
	b.pressed.connect(func() -> void:
		Sounds.ui("ui_accept")
		action.call())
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
	# A focused drop-down gets a ring, not a filled background, so its text stays white.
	for state: String in ["font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		th.set_color(state, "OptionButton", Color.WHITE)
	th.set_color("font_pressed_color", "CheckButton", Color.WHITE)
	th.set_color("font_hover_pressed_color", "CheckButton", Color.WHITE)
	for type: String in ["CheckButton", "OptionButton", "HSlider", "LineEdit"]:
		th.set_stylebox("focus", type, focus_ring)
	return th
