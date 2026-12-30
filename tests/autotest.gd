extends Node
## Scripted drive used as a smoke test:
##   godot --headless --path . -- --autotest
## Exits with code 0 when every check passes, 1 otherwise. A car with `figures` in its car.json has to come
## within a tenth of them (--handling-test measures more); the first car has none and keeps its fixed limits.

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	c.scripted = true
	# Start at the far edge of the plane, clear of the props, for a long straight run.
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))

	await _wait(1.0)
	_check("settles on its wheels", car.grounded_wheels == 4 and absf(car.global_position.y) < 0.08,
			"y=%.3f wheels=%d" % [car.global_position.y, car.grounded_wheels])
	_check("stays still with no input", car.linear_velocity.length() < 0.05, "v=%.3f" % car.linear_velocity.length())

	c.throttle = 1.0
	var t0 := Time.get_ticks_msec()
	var t100 := -1.0
	var elapsed := 0.0
	while elapsed < 30.0 and car.speed_kmh() < 200.0:
		await get_tree().physics_frame
		elapsed += 1.0 / Engine.physics_ticks_per_second
		if t100 < 0.0 and car.speed_kmh() >= 100.0:
			t100 = elapsed
	print("  0-100 km/h: %.2f s, 0-200 km/h: %.2f s, gear %d (wall %d ms)" % [t100, elapsed, car.gear, Time.get_ticks_msec() - t0])
	var real := car.def.figures
	if real.is_empty():
		_check("reaches 100 km/h in 3-9 s", t100 > 3.0 and t100 < 9.0, "%.2f s" % t100)
		_check("reaches 200 km/h", car.speed_kmh() >= 200.0, "%.0f km/h" % car.speed_kmh())
	else:
		_near("reaches 100 km/h as the real car does", t100, real["zero_100"], "s")
		if real.has("zero_200"):
			_near("reaches 200 km/h as the real car does", elapsed, real["zero_200"], "s")
	_check("drives straight", absf(car.global_position.x - 300.0) < 1.0, "x=%.2f" % car.global_position.x)

	# Top speed.
	await _wait(25.0)
	var top := car.speed_kmh()
	print("  top speed: %.0f km/h in gear %d" % [top, car.gear])
	if real.is_empty():
		_check("top speed 215-260 km/h", top > 215.0 and top < 260.0, "%.0f" % top)
	else:
		_near("top speed of the real car", top, real["top"], "km/h")

	# Braking from speed.
	c.throttle = 0.0
	c.brake = 1.0
	var p0 := car.global_position
	var bt := 0.0
	while car.forward_speed > 1.0 and bt < 15.0:
		await get_tree().physics_frame
		bt += 1.0 / Engine.physics_ticks_per_second
	print("  braking from %.0f km/h: %.1f m in %.2f s" % [top, p0.distance_to(car.global_position), bt])
	_check("stops in under 8 s", bt < maxf(8.0, top / 3.6 / 8.0), "%.2f s" % bt)

	# Reverse.
	await _wait(2.0)
	_check("selects reverse and backs up", car.gear == -1 and car.forward_speed < -3.0,
			"gear=%d v=%.1f" % [car.gear, car.forward_speed])
	c.brake = 0.0
	c.throttle = 1.0
	await _wait(3.0)
	_check("returns to forward gear", car.gear >= 1 and car.forward_speed > 5.0, "gear=%d v=%.1f" % [car.gear, car.forward_speed])

	# Cornering at moderate speed: should turn right and stay upright.
	main.car.reset_to(main.level.spawn_transform().translated(Vector3(200, 0, 0)))
	c.throttle = 1.0
	c.brake = 0.0
	await _wait(4.0)
	c.steer = 0.6
	c.throttle = 0.5
	var yaw0 := car.global_rotation.y
	await _wait(2.0)
	var dyaw := wrapf(car.global_rotation.y - yaw0, -PI, PI)
	var lat_g := car.forward_speed * absf(car.angular_velocity.y) / 9.81
	print("  cornering: yaw change %.0f deg, %.2f g at %.0f km/h" % [rad_to_deg(dyaw), lat_g, car.speed_kmh()])
	_check("turns right when steering right", dyaw < -0.3, "%.2f rad" % dyaw)
	_check("stays upright in a corner", car.global_transform.basis.y.y > 0.9, "up.y=%.2f" % car.global_transform.basis.y.y)

	# Handbrake should swing the tail out. The slower cars have not got up the speed for it yet.
	if not real.is_empty() and car.linear_velocity.length() < 20.0:
		car.linear_velocity = car.linear_velocity.normalized() * 20.0
	c.handbrake = true
	c.steer = 1.0
	var max_slide := 0.0
	var ht := 0.0
	while ht < 1.5:
		await get_tree().physics_frame
		ht += 1.0 / Engine.physics_ticks_per_second
		var side := absf(car.linear_velocity.dot(car.global_transform.basis.x))
		max_slide = maxf(max_slide, side)
	print("  handbrake: peak side slip %.1f m/s" % max_slide)
	_check("handbrake makes the car slide", max_slide > 3.0, "%.1f m/s" % max_slide)
	_check("stays upright after the slide", car.global_transform.basis.y.y > 0.85, "up.y=%.2f" % car.global_transform.basis.y.y)
	c.handbrake = false

	# Cameras cycle through every mode.
	var names: Array[String] = []
	for i in main.camera.modes.size():
		names.append(main.camera.mode_name())
		main.camera.next_mode()
	print("  cameras: ", ", ".join(names))
	_check("three camera modes", names.size() == 3, str(names))

	# Input map built from data.
	for action: String in ["steer_left", "steer_right", "throttle", "brake", "handbrake", "look_back", "camera_next", "pause", "restart"]:
		_check("action '%s' has key and pad bindings" % action, InputMap.has_action(action) and InputMap.action_get_events(action).size() >= 2, "")

	print("AUTOTEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _wait(seconds: float) -> void:
	var n := int(seconds * Engine.physics_ticks_per_second)
	for i in n:
		await get_tree().physics_frame


func _near(what: String, got: float, real: float, unit: String) -> void:
	_check(what, absf(got / real - 1.0) <= 0.10, "%.2f %s, the real car %.2f" % [got, unit, real])


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s %s" % ["ok" if ok else "FAIL", what, detail])
