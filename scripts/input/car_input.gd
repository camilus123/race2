class_name CarInput
extends Node
## Turns raw actions into shaped driving inputs. The car reads steer / throttle / brake / handbrake.
## Set `scripted = true` to drive the values from code (tests, ghosts, AI later).

var steer := 0.0
var throttle := 0.0
var brake := 0.0
var handbrake := false
var scripted := false
var locked := false     # hold the car still (menus, countdown, after the finish)
var shift := 0          # a gear change asked for and not yet taken: +1 up, -1 down (manual gearbox)

var _keyboard_steering := false
var _kb_steer := 0.0


func _init() -> void:
	process_physics_priority = -10


func _input(event: InputEvent) -> void:
	if event is InputEventKey and (event.is_action("steer_left") or event.is_action("steer_right")):
		_keyboard_steering = true
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.3 \
			and (event.is_action("steer_left") or event.is_action("steer_right")):
		_keyboard_steering = false


## The gear change the driver has asked for since the last call, if any.
func take_shift() -> int:
	var s := shift
	shift = 0
	return s


func _unhandled_input(event: InputEvent) -> void:
	if scripted or locked:
		return
	if InputMap.has_action("gear_up") and event.is_action_pressed("gear_up"):
		shift = 1
	elif InputMap.has_action("gear_down") and event.is_action_pressed("gear_down"):
		shift = -1


func _physics_process(dt: float) -> void:
	if locked:
		shift = 0
		steer = 0.0
		throttle = 0.0
		brake = 0.0
		handbrake = true
		_kb_steer = 0.0
		return
	if scripted:
		return
	var s: Dictionary = InputSetup.settings
	var raw := Input.get_action_raw_strength("steer_right") - Input.get_action_raw_strength("steer_left")
	if _keyboard_steering:
		var rate: float = s.get("keyboard_steer_rate", 3.5) if absf(raw) > 0.01 else s.get("keyboard_return_rate", 6.0)
		if raw != 0.0 and signf(raw) != signf(_kb_steer):
			rate = float(s.get("keyboard_return_rate", 6.0)) * 1.5
		_kb_steer = move_toward(_kb_steer, raw, rate * dt)
		steer = _kb_steer
	else:
		_kb_steer = 0.0
		var dz: float = s.get("stick_deadzone", 0.12)
		var mag := clampf((absf(raw) - dz) / (1.0 - dz), 0.0, 1.0)
		mag = pow(mag, float(s.get("steer_gamma", 1.5)))
		steer = clampf(signf(raw) * mag * float(s.get("steer_sensitivity", 1.0)), -1.0, 1.0)
	var tdz: float = s.get("trigger_deadzone", 0.04)
	throttle = _trigger(Input.get_action_raw_strength("throttle"), tdz)
	brake = _trigger(Input.get_action_raw_strength("brake"), tdz)
	handbrake = Input.is_action_pressed("handbrake")


func _trigger(v: float, dz: float) -> float:
	return clampf((v - dz) / (1.0 - dz), 0.0, 1.0)
