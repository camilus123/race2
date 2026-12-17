extends Node
## Builds the InputMap from data/input/default_bindings.json so bindings are data, not project settings.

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

var settings: Dictionary = {}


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
	var actions: Dictionary = cfg.get("actions", {})
	for action: String in actions:
		var b: Dictionary = actions[action]
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action, 0.02 if b.get("analog", false) else 0.5)
		for key_name: String in b.get("keys", []):
			var key := OS.find_keycode_from_string(key_name)
			if key == KEY_NONE:
				push_warning("InputSetup: unknown key '%s'" % key_name)
				continue
			var ek := InputEventKey.new()
			ek.physical_keycode = key
			InputMap.action_add_event(action, ek)
		for btn: String in b.get("joy_buttons", []):
			if not JOY_BUTTONS.has(btn):
				push_warning("InputSetup: unknown button '%s'" % btn)
				continue
			var eb := InputEventJoypadButton.new()
			eb.button_index = JOY_BUTTONS[btn]
			InputMap.action_add_event(action, eb)
		for axis: Array in b.get("joy_axes", []):
			if not JOY_AXES.has(axis[0]):
				push_warning("InputSetup: unknown axis '%s'" % str(axis[0]))
				continue
			var ea := InputEventJoypadMotion.new()
			ea.axis = JOY_AXES[axis[0]]
			ea.axis_value = float(axis[1])
			InputMap.action_add_event(action, ea)
