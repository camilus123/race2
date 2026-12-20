class_name Rumble
extends Node
## Gamepad vibration from tyre slip (weak motor) and landings (strong motor).

var car: Car
var wind_push := 0.0      # m/s2 the wind is shoving the car sideways: a gust is felt as a low shudder
var splash := 0.0         # 0..1: the wheels are going through standing water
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
	var weak := clampf(car.slip_intensity * 2.0 + car.impact + splash * 0.3, 0.0, 1.0) * strength
	var gust := smoothstep(0.4, 1.6, absf(wind_push)) * 0.35
	var strong := clampf(car.slip_intensity * 0.9 + car.impact * 1.5 + gust, 0.0, 1.0) * strength
	if weak > 0.04 or strong > 0.04:
		Input.start_joy_vibration(pads[0], weak, strong, 0.1)
