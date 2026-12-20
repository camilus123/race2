extends Node
## Builds the InputMap from data/input/default_bindings.json so bindings are data, not project
## settings, and lays the player's own choices (Settings > Controls > Buttons and keys) over them.

const JOY_BUTTONS := {
	"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y,
	"back": JOY_BUTTON_BACK, "start": JOY_BUTTON_START,
	"lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER,
	"ls": JOY_BUTTON_LEFT_STICK, "rs": JOY_BUTTON_RIGHT_STICK,
	"dpad_up": JOY_BUTTON_DPAD_UP, "dpad_down": JOY_BUTTON_DPAD_DOWN,
	"dpad_left": JOY_BUTTON_DPAD_LEFT, "dpad_right": JOY_BUTTON_DPAD_RIGHT,
}
const JOY_AXES := {
	"left_x": JOY_AXIS_LEFT_X, "left_y": JOY_AXIS_LEFT_Y,
	"right_x": JOY_AXIS_RIGHT_X, "right_y": JOY_AXIS_RIGHT_Y,
	"lt": JOY_AXIS_TRIGGER_LEFT, "rt": JOY_AXIS_TRIGGER_RIGHT,
}
const BUTTON_TEXT := {"a": "A", "b": "B", "x": "X", "y": "Y", "back": "Back", "start": "Start", "lb": "LB", "rb": "RB",
	"ls": "Left stick click", "rs": "Right stick click", "dpad_up": "D-pad up", "dpad_down": "D-pad down",
	"dpad_left": "D-pad left", "dpad_right": "D-pad right"}
const AXIS_TEXT := {"left_x": ["Left stick left", "Left stick right"], "left_y": ["Left stick up", "Left stick down"],
	"right_x": ["Right stick left", "Right stick right"], "right_y": ["Right stick up", "Right stick down"],
	"lt": ["LT", "LT"], "rt": ["RT", "RT"]}
## The actions the player can rebind, in the order the settings show them, each with its name there.
const ACTIONS := [["steer_left", "Steer left"], ["steer_right", "Steer right"], ["throttle", "Throttle"], ["brake", "Brake / reverse"],
	["handbrake", "Handbrake"], ["gear_up", "Gear up (manual)"], ["gear_down", "Gear down (manual)"], ["look_back", "Look back"],
	["camera_next", "Change camera"], ["reset_to_road", "Back to road"], ["restart", "Restart"], ["pause", "Pause"]]

var settings: Dictionary = {}
var defaults: Dictionary = {}       # action -> {analog, keys, joy_buttons, joy_axes} from the data file
var overrides: Dictionary = {}      # action -> {"keys": [...]} and / or {"joy_buttons": [...], "joy_axes": [...]}


func _ready() -> void:
	apply(Data.load_json("input/default_bindings.json"))
	# Menus: A confirms and B goes back on any gamepad.
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var e := InputEventJoypadButton.new()
		e.button_index = pair[1]
		e.device = -1
		if not InputMap.action_has_event(pair[0], e):
			InputMap.action_add_event(pair[0], e)


func apply(cfg: Dictionary) -> void:
	settings = cfg.get("settings", {})
	defaults = cfg.get("actions", {})
	rebuild()


## The player's own bindings, as stored in the settings file. Anything not in it stays as the data file has it.
func set_overrides(o: Dictionary) -> void:
	overrides = o.duplicate(true)
	rebuild()


## What an action is bound to just now: {keys, joy_buttons, joy_axes}.
func binding(action: String) -> Dictionary:
	var d: Dictionary = defaults.get(action, {})
	var o: Dictionary = overrides.get(action, {})
	return {
		"keys": o.get("keys", d.get("keys", [])),
		"joy_buttons": o.get("joy_buttons", d.get("joy_buttons", [])) if o.has("joy_buttons") or o.has("joy_axes") else d.get("joy_buttons", []),
		"joy_axes": o.get("joy_axes", d.get("joy_axes", [])) if o.has("joy_buttons") or o.has("joy_axes") else d.get("joy_axes", []),
	}


func rebuild() -> void:
	for action: String in defaults:
		var b := binding(action)
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action, 0.02 if (defaults[action] as Dictionary).get("analog", false) else 0.5)
		for key_name: String in b["keys"]:
			var key := OS.find_keycode_from_string(key_name)
			if key == KEY_NONE:
				push_warning("InputSetup: unknown key '%s'" % key_name)
				continue
			var ek := InputEventKey.new()
			ek.physical_keycode = key
			InputMap.action_add_event(action, ek)
		for btn: String in b["joy_buttons"]:
			if not JOY_BUTTONS.has(btn):
				push_warning("InputSetup: unknown button '%s'" % btn)
				continue
			var eb := InputEventJoypadButton.new()
			eb.button_index = JOY_BUTTONS[btn]
			InputMap.action_add_event(action, eb)
		for axis: Array in b["joy_axes"]:
			if not JOY_AXES.has(axis[0]):
				push_warning("InputSetup: unknown axis '%s'" % str(axis[0]))
				continue
			var ea := InputEventJoypadMotion.new()
			ea.axis = JOY_AXES[axis[0]]
			ea.axis_value = float(axis[1])
			InputMap.action_add_event(action, ea)


# ---------------------------------------------------------------- rebinding
## The key an action is on, in words ("W", "Space"); "-" if none.
func key_text(action: String) -> String:
	var keys: Array = binding(action)["keys"]
	return " / ".join(PackedStringArray(keys)) if not keys.is_empty() else "-"


## The pad button or stick an action is on, in words ("RT", "Left stick left"); "-" if none.
func pad_text(action: String) -> String:
	var b := binding(action)
	var parts := PackedStringArray()
	for btn: String in b["joy_buttons"]:
		parts.append(String(BUTTON_TEXT.get(btn, btn)))
	for axis: Array in b["joy_axes"]:
		var names: Array = AXIS_TEXT.get(axis[0], [str(axis[0]), str(axis[0])])
		parts.append(String(names[0 if float(axis[1]) < 0.0 else 1]))
	return " / ".join(parts) if not parts.is_empty() else "-"


## What an input event would be stored as: {"keys": [name]} for a key, {"joy_buttons": [...],
## "joy_axes": [...]} for the pad, or {} if it is not something that can be bound.
func describe(event: InputEvent) -> Dictionary:
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		var name := OS.get_keycode_string(code)
		if name == "" or OS.find_keycode_from_string(name) == KEY_NONE:
			return {}
		return {"keys": [name]}
	if event is InputEventJoypadButton and event.pressed:
		var found: Variant = JOY_BUTTONS.find_key(event.button_index)
		return {"joy_buttons": [found], "joy_axes": []} if found != null else {}
	if event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		var found: Variant = JOY_AXES.find_key(event.axis)
		if found == null:
			return {}
		return {"joy_buttons": [], "joy_axes": [[found, 1 if event.axis_value > 0.0 else -1]]}
	return {}


static func _same(a: Dictionary, b: Dictionary, pad: bool) -> bool:
	if pad:
		return str(a.get("joy_buttons", [])) == str(b.get("joy_buttons", [])) and str(a.get("joy_axes", [])) == str(b.get("joy_axes", []))
	return str(a.get("keys", [])) == str(b.get("keys", []))


## Binds an action to what `describe` returned. If another action already had that key or button,
## the two swap, so nothing is ever left sharing or without one. Returns the changed overrides.
func rebind(action: String, to: Dictionary) -> Dictionary:
	if to.is_empty() or not defaults.has(action):
		return overrides
	var pad := to.has("joy_buttons")
	var had := binding(action)
	for pair: Array in ACTIONS:
		var other: String = pair[0]
		if other == action or not defaults.has(other):
			continue
		var theirs := binding(other)
		var clash := false
		if pad:
			for b: Variant in to["joy_buttons"]:
				clash = clash or (theirs["joy_buttons"] as Array).has(b)
			for a: Array in to["joy_axes"]:
				for t: Array in theirs["joy_axes"]:
					clash = clash or (str(a[0]) == str(t[0]) and signf(float(a[1])) == signf(float(t[1])))
		else:
			clash = (theirs["keys"] as Array).has(to["keys"][0])
		if clash:
			var o: Dictionary = overrides.get(other, {}).duplicate(true)
			if pad:
				o["joy_buttons"] = (had["joy_buttons"] as Array).duplicate()
				o["joy_axes"] = (had["joy_axes"] as Array).duplicate(true)
			else:
				o["keys"] = (had["keys"] as Array).slice(0, 1)
			overrides[other] = o
	var mine: Dictionary = overrides.get(action, {}).duplicate(true)
	for k: String in to:
		mine[k] = to[k]
	overrides[action] = mine
	rebuild()
	return overrides


func reset_bindings() -> Dictionary:
	overrides = {}
	rebuild()
	return overrides


## One line for the on-screen help: what the main controls are on just now.
func help_line(pad: bool) -> String:
	var parts := PackedStringArray()
	# Short: the first key or button of each, and steering as one entry.
	var first := func(action: String) -> String:
		return (pad_text(action) if pad else key_text(action)).split(" / ")[0]
	var left: String = first.call("steer_left")
	var right: String = first.call("steer_right")
	if left.ends_with(" left") and right.ends_with(" right"):
		parts.append("%s steer" % left.trim_suffix(" left").to_lower())
	else:
		parts.append("%s/%s steer" % [left, right])
	for pair: Array in [["throttle", "throttle"], ["brake", "brake/reverse"], ["handbrake", "handbrake"],
			["look_back", "look back"], ["camera_next", "camera"], ["reset_to_road", "back to road"], ["restart", "restart"], ["pause", "pause"]]:
		if defaults.has(pair[0]):
			parts.append("%s %s" % [first.call(pair[0]), pair[1]])
	return ("Pad: " if pad else "Keys: ") + ", ".join(parts)
