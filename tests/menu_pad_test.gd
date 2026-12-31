extends Node
## Checks that a gamepad can move through the main menu straight after the game starts, without
## the keyboard or mouse having been touched first:
##   godot --path . -- --menu-pad-test

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _press(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _run() -> void:
	for k in 20:
		await get_tree().process_frame
	var vp := get_viewport()
	var first := vp.gui_get_focus_owner()
	_check("something is focused at start", first != null, str(first))
	await _press(JOY_BUTTON_DPAD_DOWN)
	var second := vp.gui_get_focus_owner()
	_check("d-pad down moves the focus", second != null and second != first, "%s -> %s" % [first, second])
	await _press(JOY_BUTTON_DPAD_UP)
	_check("d-pad up moves it back", vp.gui_get_focus_owner() == first, str(vp.gui_get_focus_owner()))
	await _press(JOY_BUTTON_DPAD_UP)
	var last := vp.gui_get_focus_owner()
	_check("up from the first item wraps to the last", last != null and last != first and last != second, str(last))
	# With nothing focused (as after a mouse click on empty space), the pad must still get in.
	vp.gui_release_focus()
	await _press(JOY_BUTTON_DPAD_DOWN)
	_check("d-pad focuses the menu when nothing is focused", vp.gui_get_focus_owner() != null, str(vp.gui_get_focus_owner()))
	# The left stick: pushed down and held (a stream of values), it must move exactly one item.
	vp.gui_release_focus()
	await _press(JOY_BUTTON_DPAD_DOWN)
	var before := vp.gui_get_focus_owner()
	for value: float in [0.6, 0.8, 1.0, 1.0, 0.9, 0.1, 0.0]:
		var m := InputEventJoypadMotion.new()
		m.device = 0
		m.axis = JOY_AXIS_LEFT_Y
		m.axis_value = value
		Input.parse_input_event(m)
		await get_tree().process_frame
	var after := vp.gui_get_focus_owner()
	await _press(JOY_BUTTON_DPAD_UP)
	_check("one push of the stick moves one item", after != before and vp.gui_get_focus_owner() == before, "%s -> %s" % [before, after])
	# The race against others: into its screen, down through everything on it, and back.
	for k in 12:
		var f := vp.gui_get_focus_owner()
		if f is Button and (f as Button).text.begins_with("Race against"):
			break
		await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_A)
	for k in 4:
		await get_tree().process_frame
	var found := {}
	for k in 12:
		await _press(JOY_BUTTON_DPAD_DOWN)
		found[vp.gui_get_focus_owner()] = true
	_check("the race screen opens and all of it can be reached", main.menu.current == "against" and found.size() == 5, "%s, %d items" % [main.menu.current, found.size()])
	await _press(JOY_BUTTON_B)
	_check("B leads back from it", main.menu.current == "main", main.menu.current)
	main.menu.open_settings("main")
	for k in 4:
		await get_tree().process_frame
	var seen := {}
	for k in 40:
		await _press(JOY_BUTTON_DPAD_DOWN)
		seen[vp.gui_get_focus_owner()] = true
	_check("d-pad reaches every item on the Graphics tab", seen.size() >= 10 and not seen.has(null), "%d items" % seen.size())
	var tabs_seen := {}
	for k in 5:
		await _press(JOY_BUTTON_RIGHT_SHOULDER)
		tabs_seen[main.menu._tab] = vp.gui_get_focus_owner()
	_check("RB goes through all five tabs and focuses each", tabs_seen.size() == 5 and not tabs_seen.values().has(null), str(tabs_seen.keys()))
	# Changing one option turns the preset into Custom, and picking a preset sets the options.
	main.menu._gfx_set("gfx_msaa", 0)
	var custom: bool = main.menu._preset.selected == 4
	main.menu._pick_preset(3)
	_check("presets and single options follow each other", custom and int(Save.settings["gfx_msaa"]) == 2 and main.menu._preset.selected == 3,
		"custom=%s msaa=%s preset=%s" % [custom, Save.settings["gfx_msaa"], main.menu._preset.selected])
	print("MENU PAD TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
