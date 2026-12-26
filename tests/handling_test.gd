extends Node
## Measures how a car drives, on the flat test plane, and holds it against the real car's figures and
## against how it is meant to behave (`figures` and `character` in its car.json):
##   godot --headless --path . --fixed-fps 120 -- --handling-test --car=<id>
## A car without them is only measured. The driver here has a pad's shortcomings: it sees what the car
## does a sixth of a second late, and the stick takes a seventh of a second from the middle to the side.

const LATE := 20              # ticks between something happening and the driver answering it
const STICK := 7.0            # of the stick's way, per second
const NEAR := 0.10            # share of the real figure a measured one may be off by

var main: Node
var car: Car
var c: CarInput
var _failures := 0
var _seen: Array = []         # what the driver has yet to notice: [slide angle, rate of turn]


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _tick() -> void:
	await get_tree().physics_frame


func _wait(seconds: float) -> void:
	for i in int(seconds * 120.0):
		await _tick()


## How far the car points away from where it is going, in radians: above 0 the tail is out to the right.
func _slide() -> float:
	var x := car.linear_velocity.dot(car.global_transform.basis.x)
	return atan2(x, maxf(car.forward_speed, 0.5))


## Puts the car down in the open, pointing north at `speed` m/s, settled and in the right gear.
func _place(speed: float, at := Vector3(900, 0.02, 600)) -> void:
	c.steer = 0.0
	c.brake = 0.0
	c.throttle = 0.0
	c.handbrake = false
	car.reset_to(Transform3D(Basis.IDENTITY, at))
	await _wait(0.6)
	car.linear_velocity = Vector3(0, 0, -speed)
	var g := 1
	while g < car.def.gear_ratios.size() and speed / (TAU * car.def.drive_radius) * 60.0 * car.def.ratio(g) > car.def.shift_up_rpm * 0.97:
		g += 1
	car.gear = g
	_seen.clear()


func _figure(what: String, key: String, got: float, unit: String) -> void:
	var real := float(car.def.figures.get(key, 0.0))
	if real <= 0.0:
		print("  %s: %.2f %s" % [what, got, unit])
		return
	_check(what, absf(got / real - 1.0) <= NEAR, "%.2f %s, the real car %.2f (%+.0f %%)" % [got, unit, real, (got / real - 1.0) * 100.0])


func _run() -> void:
	car = main.car
	c = main.controls
	c.scripted = true
	print("HANDLING OF %s" % car.def.id)
	await _pull()
	await _stop()
	await _wake()
	var grip := await _corner()
	await _throttle_in_bend(grip)
	await _handbrake_turn()
	await _tail_out()
	print("HANDLING TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _pull() -> void:
	await _place(0.0, Vector3(300, 0.02, 1950))
	c.throttle = 1.0
	var t := 0.0
	var at := {}
	var last := 0.0
	var held := 0.0
	while t < 60.0 and held < 2.0 and car.global_position.z > -1950.0:
		await _tick()
		t += 1.0 / 120.0
		var v := car.speed_kmh()
		for mark: float in [50.0, 100.0, 180.0, 200.0, 300.0]:
			if not at.has(mark) and v >= mark:
				at[mark] = t
		held = held + 1.0 / 120.0 if v - last < 0.0003 and t > 4.0 and not car.shifting else 0.0
		last = v
	if at.has(100.0):
		_figure("0 to 100 km/h", "zero_100", at[100.0], "s")
	if at.has(180.0):
		_figure("0 to 180 km/h", "zero_180", at[180.0], "s")
	if at.has(200.0):
		_figure("0 to 200 km/h", "zero_200", at[200.0], "s")
	if at.has(300.0):
		_figure("0 to 300 km/h", "zero_300", at[300.0], "s")
	_figure("top speed", "top", last, "km/h")
	print("    at %.0f rpm in gear %d of %d, after %.0f s and %.0f m, drift to the side %.2f m" % [car.rpm, car.gear, car.def.gear_ratios.size(), t, 1950.0 - car.global_position.z, car.global_position.x - 300.0])
	_check("it runs straight", absf(car.global_position.x - 300.0) < 1.0, "%.2f m to the side" % (car.global_position.x - 300.0))


func _stop() -> void:
	await _place(100.0 / 3.6 + 1.0)
	c.throttle = 0.5
	await _wait(0.5)
	c.throttle = 0.0
	c.brake = 1.0
	var from := Vector3.INF
	var to := Vector3.ZERO
	for i in 1200:
		await _tick()
		if from == Vector3.INF and car.speed_kmh() <= 100.0:
			from = car.global_position
		if car.forward_speed < 0.3:
			to = car.global_position
			break
	_figure("braking from 100 km/h", "stop_100", from.distance_to(to), "m")


## From the overrun in the middle of the revs to full throttle: how long until the car really pulls.
func _wake() -> void:
	var d := car.def
	var g := mini(3, d.gear_ratios.size())
	await _place(d.redline_rpm * 0.5 / d.ratio(g) / 60.0 * TAU * d.drive_radius)
	Save.settings["manual_gears"] = true
	car.manual = true
	car.gear = g
	await _wait(0.8)
	c.throttle = 1.0
	var pulls: PackedFloat32Array = []
	var last := car.forward_speed
	for i in 300:
		await _tick()
		pulls.append((car.forward_speed - last) * 120.0)
		last = car.forward_speed
	Save.settings["manual_gears"] = false
	car.manual = false
	var most := 0.0
	for p in pulls:
		most = maxf(most, p)
	var after := 0
	while pulls[after] < most * 0.8:
		after += 1
	var lag := (after + 1) / 120.0
	print("  full throttle from %.0f rpm in gear %d: 80 %% of its pull after %.2f s (%.1f m/s2 at most)" % [d.redline_rpm * 0.5, g, lag, most])
	if d.character.has("lag"):
		_check("the turbo makes one wait", lag > 0.3 and lag < 1.6, "%.2f s" % lag)
	elif not d.character.is_empty():
		_check("it answers at once", lag < 0.15, "%.2f s" % lag)
	if d.electric:
		_check("one gear, forwards, always", car.gear == 1 and d.gear_ratios.size() == 1)


## The most the car holds sideways: a bend of 60 m taken ever faster, until it no longer follows it.
func _corner() -> float:
	await _place(14.0)
	var middle := car.global_position + Vector3(60, 0, 0)
	var best := 0.0
	var speed := 14.0
	for i in 120 * 25:
		speed += 0.9 / 120.0
		_steer_round(middle, 60.0)
		c.throttle = clampf((speed - car.linear_velocity.length()) * 0.8 + 0.25, 0.0, 1.0)
		await _tick()
		var r := Vector2(car.global_position.x - middle.x, car.global_position.z - middle.z).length()
		if i > 240:
			if r > 64.0 or absf(_slide()) > 0.6:
				break
			best = maxf(best, car.linear_velocity.length_squared() / r)
	print("  in a bend of 60 m it holds %.2f g, at %.0f km/h; then the %s" % [best / 9.81, sqrt(best * 60.0) * 3.6, "tail goes" if absf(_slide()) > 0.25 else "nose runs wide"])
	return best


func _steer_round(middle: Vector3, radius: float) -> void:
	var out := car.global_position - middle
	out.y = 0.0
	var r := out.length()
	var ahead := out.normalized().rotated(Vector3.UP, -maxf(car.linear_velocity.length() * 0.55, 6.0) / radius) * radius + middle
	var local := car.global_transform.affine_inverse() * ahead
	c.steer = _stick(c.steer, 1.6 * atan2(local.x, -local.z) + (r - radius) * 0.02)


func _stick(now: float, want: float) -> float:
	return move_toward(now, clampf(want, -1.0, 1.0), STICK / 120.0)


## In the middle of a bend, near its limit, with the wheel held still: what the throttle does to the line.
## `Pull` is how hard it is pulled into the bend a quarter to three quarters of a second later, against
## before: with the same wheel, that is what the driver feels as running wide or tucking in.
func _throttle_in_bend(grip: float) -> void:
	var out := {}
	for case: String in ["power", "lift", "lift, caught", "lift from power"]:
		await _place(sqrt(grip * 0.93 * 60.0))
		var middle := car.global_position + Vector3(60, 0, 0)
		var speed := car.linear_velocity.length()
		for i in 120 * 4:
			_steer_round(middle, 60.0)
			c.throttle = clampf((speed - car.linear_velocity.length()) * 0.8 + 0.25, 0.0, 1.0)
			await _tick()
		if case == "lift from power":
			c.throttle = 1.0
			await _wait(0.7)
		var before := absf(car.angular_velocity.y) / car.linear_velocity.length()
		var from := absf(_slide())
		c.throttle = 1.0 if case == "power" else 0.0
		var side := absf(car.angular_velocity.y) * car.linear_velocity.length()
		var pull := 0.0
		var bend := 0.0
		var n := 0
		var most := 0.0
		var after := 0.0
		_seen.clear()
		for i in 120 * 3:
			if case == "lift, caught" and most > 0.1:       # once it can be felt going
				_catch(0.0)
			await _tick()
			most = maxf(most, absf(_slide()))
			if i >= 30 and i < 90:
				pull += absf(car.angular_velocity.y) * car.linear_velocity.length() / side / 60.0
			if i >= 60 and i < 144:
				bend += absf(car.angular_velocity.y) / maxf(car.linear_velocity.length(), 1.0)
				n += 1
			after = absf(_slide())
		out[case] = {"pull": pull, "bend": bend / n / before, "most": rad_to_deg(most), "after": rad_to_deg(after), "from": rad_to_deg(from)}
		print("  %s in a bend at %.0f km/h: pulled in %.2f times as hard, turning %.2f times as sharply; slide %.0f degrees before, %.0f at most, %.0f after 3 s" % [case, speed * 3.6, pull, bend / n / before, rad_to_deg(from), rad_to_deg(most), rad_to_deg(after)])
	var ch := car.def.character
	if ch.has("pulls_wide"):
		_check("under power it runs wide", out["power"]["pull"] < 0.93 and out["power"]["most"] < 15.0, "%.2f" % out["power"]["pull"])
	if ch.has("tucks_in"):
		_check("lifting off tucks the nose in, without a spin", out["lift from power"]["pull"] > 1.07 and out["lift from power"]["most"] < 25.0, "%.2f, at most %.0f degrees" % [out["lift from power"]["pull"], out["lift from power"]["most"]])
	if ch.has("lift_off_tail"):
		_check("lifting off brings the tail round", out["lift"]["most"] > 18.0, "%.0f degrees" % out["lift"]["most"])
		_check("and a pad catches it", out["lift, caught"]["most"] < 40.0 and out["lift, caught"]["after"] < 8.0, "at most %.0f degrees, %.0f after 3 s" % [out["lift, caught"]["most"], out["lift, caught"]["after"]])
	elif not ch.is_empty():
		_check("lifting off in a bend does not spin it", out["lift"]["most"] < 25.0, "at most %.0f degrees" % out["lift"]["most"])
	if ch.has("gentle"):
		_check("full throttle in a bend does not upset it", out["power"]["most"] < 12.0, "at most %.0f degrees" % out["power"]["most"])


## A driver on a pad, late and with a slow stick, steering for a slide of `want` radians.
func _catch(want: float) -> void:
	_seen.append([_slide(), car.angular_velocity.y])
	if _seen.size() <= LATE:
		return
	var s: Array = _seen.pop_front()
	var lock := deg_to_rad(car.def.steer_max_deg) * 0.6
	# Where the slide is off to, from how fast the car is turning.
	c.steer = _stick(c.steer, (float(s[0]) - want + float(s[1]) * 0.22) / lock)


func _handbrake_turn() -> void:
	await _place(20.0)
	c.throttle = 0.3
	c.steer = 1.0
	await _wait(0.35)
	c.handbrake = true
	var most := 0.0
	var side := 0.0
	for i in 150:
		await _tick()
		most = maxf(most, absf(_slide()))
		side = maxf(side, absf(car.linear_velocity.dot(car.global_transform.basis.x)))
	c.handbrake = false
	print("  handbrake at 72 km/h: slide %.0f degrees, %.1f m/s sideways" % [rad_to_deg(most), side])
	if not car.def.character.is_empty():
		_check("the handbrake brings the tail round", most > deg_to_rad(20.0) and side > 3.0, "%.0f degrees" % rad_to_deg(most))
	_check("it stays on its wheels", car.global_transform.basis.y.y > 0.9, "")


## Second gear, the tail kicked out, and then held out on the throttle for as long as it will stay there.
func _tail_out() -> void:
	await _place(15.0)
	c.steer = 1.0
	c.throttle = 1.0
	await _wait(0.35)
	c.handbrake = true
	await _wait(0.3)
	c.handbrake = false
	var held := 0.0
	var most := 0.0
	var sum := 0.0
	var n := 0
	for i in 120 * 6:
		_catch(_side() * deg_to_rad(20.0))
		c.throttle = clampf(1.0 - (absf(_slide()) - deg_to_rad(28.0)) * 4.0, 0.3, 1.0)
		await _tick()
		var s := rad_to_deg(absf(_slide()))
		most = maxf(most, s)
		if i > 120:
			sum += s
			n += 1
			if s > 9.0 and s < 50.0:
				held += 1.0 / 120.0
	print("  held out on the throttle: %.1f of 5 s between 9 and 50 degrees, %.0f on average, %.0f at most, %.0f km/h at the end" % [held, sum / n, most, car.speed_kmh()])
	if car.def.character.has("power_slide"):
		_check("it slides on the throttle and can be held there", held > 3.0 and most < 75.0, "%.1f of 5 s" % held)
	if car.def.character.has("gentle") or car.def.character.has("pulls_wide"):
		_check("it does not slide on the throttle", held < 2.5 and most < 60.0, "%.1f of 5 s" % held)


func _side() -> float:
	return signf(_slide())
