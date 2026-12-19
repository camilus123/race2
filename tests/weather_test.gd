extends Node
## Checks what the weather does to driving:
##   godot --headless --path . --fixed-fps 120 -- --weather-test
## Braking and cornering are measured on the flat test plane in every kind of weather.

var main: Node
var _fails := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


## Metres needed to stop from 100 km/h.
func _stop_distance() -> float:
	var car: Car = main.car
	var c: CarInput = main.controls
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))
	c.steer = 0.0
	c.brake = 0.0
	c.throttle = 1.0
	while car.speed_kmh() < 100.0:
		await get_tree().physics_frame
	c.throttle = 0.0
	c.brake = 1.0
	var from := car.global_position
	while car.forward_speed > 0.5:
		await get_tree().physics_frame
	c.brake = 0.0
	return from.distance_to(car.global_position)


## Sideways grip in g: the hardest the car turns at 90 km/h with the wheel held over.
func _corner_grip() -> float:
	var car: Car = main.car
	var c: CarInput = main.controls
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))
	c.steer = 0.0
	c.brake = 0.0
	c.throttle = 1.0
	while car.speed_kmh() < 90.0:
		await get_tree().physics_frame
	c.throttle = 0.35
	c.steer = 0.6
	var best := 0.0
	for i in 240:
		await get_tree().physics_frame
		var yaw := absf(car.angular_velocity.y)
		best = maxf(best, yaw * car.linear_velocity.length() / 9.81)
	c.steer = 0.0
	c.throttle = 0.0
	return best


func _run() -> void:
	var w: Weather = main.weather
	main.controls.scripted = true
	_check(w.kinds.size() >= 3, "weather kinds loaded from the data file (%d)" % w.kinds.size())
	var stops: Array[float] = []
	var grips: Array[float] = []
	for k in w.kinds.size():
		Save.set_setting("weather", k)
		await _wait(0.2)
		_check(w.kind == k, "weather changes to %s" % w.names()[k])
		stops.append(await _stop_distance())
		grips.append(await _corner_grip())
		print("    %-10s  stop from 100 km/h in %.1f m, cornering %.2f g, board '%s'" % [w.names()[k], stops[k], grips[k], w.board()])
	var dry := 0
	var wettest := w.kinds.size() - 1
	_check(absf(stops[1] - stops[dry]) < 1.0, "an overcast sky does not change the grip")
	_check(stops[wettest] > stops[dry] * 1.15, "braking takes longer in heavy rain (%.1f m against %.1f m)" % [stops[wettest], stops[dry]])
	_check(stops[wettest] < stops[dry] * 1.8, "but the car still stops in reasonable distance")
	_check(grips[wettest] < grips[dry] * 0.9, "less cornering grip in heavy rain (%.2f g against %.2f g)" % [grips[wettest], grips[dry]])
	if w.kinds.size() >= 4:
		_check(stops[2] > stops[dry] * 1.05 and stops[2] < stops[3], "rain sits between dry and heavy rain")
	_check(main._board_id() != main.CAR_ID, "wet runs go on their own leaderboard (%s)" % main._board_id())
	Save.set_setting("weather", 0)
	await _wait(0.2)
	_check(main._board_id() == main.CAR_ID and is_equal_approx(main.car.surface_grip, 1.0), "clear weather restores the grip and the dry leaderboard")
	print("WEATHER TEST %s (%d failed)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
	get_tree().quit(_fails)