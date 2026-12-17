class_name Rumble
extends Node
## Gamepad vibration from tyre slip (weak motor) and landings (strong motor).

var car: Car
var _t := 0.0


func _physics_process(dt: float) -> void:
	_t += dt
	if _t < 0.05 or car == null:
		return
	_t = 0.0
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var strength: float = InputSetup.settings.get("rumble_strength", 1.0)
	var weak := clampf(car.slip_intensity * 2.0 + car.impact, 0.0, 1.0) * strength
	var strong := clampf(car.slip_intensity * 0.9 + car.impact * 1.5, 0.0, 1.0) * strength
	if weak > 0.04 or strong > 0.04:
		Input.start_joy_vibration(pads[0], weak, strong, 0.1)
