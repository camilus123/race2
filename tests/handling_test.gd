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
var _woke := false            # it has noticed the slide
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
	if car.def.measured.has(key):
		var shown := float(car.def.measured[key])
		_check(what + " as the menu says", absf(got / shown - 1.0) <= 0.01, "%.2f %s, in the menu %.2f" % [got, unit, shown])
	var real := float(car.def.figures.get(key, 0.0))
	if real <= 0.0:
		print("  %s: %.2f %s" % [what, got, unit])
		return
	_check(what, absf(got / real - 1.0) <= NEAR, "%.2f %s, the real car %.2f (%+.0f %%)" % [got, unit, real, (got / real - 1.0) * 100.0])


func _run() -> void:
	car = main.car
	c = main.controls
	c.scripted = true
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.get_slice("=", 1)
		if a.begins_with("--try="):             # --try=overrun_slip:0.2,yaw_damping:1500  other values for this run
			for pair in a.get_slice("=", 1).split(","):
				car.def.set(pair.get_slice(":", 0), float(pair.get_slice(":", 1)))
	print("HANDLING OF %s" % car.def.id)
	if only != "":
		if only == "lift":
			await _lift_offs(await _corner())
		if only == "away":
			await _pull_away()
		if only == "back":
			await _backwards()
			await _backwards_steered()
		print("HANDLING TEST, PARTS: %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
		get_tree().quit(0 if _failures == 0 else 1)
		return
	await _pull()
	await _stop()
	await _wake()
	var grip := await _corner()
	await _throttle_in_bend(grip)
	await _handbrake_turn()
	await _tail_out()
	await _lift_offs(grip)
	await _pull_away()
	await _backwards()
	await _backwards_steered()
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


## Somebody with a keyboard, or in a fright: sees the car `late` seconds late and then gives all the stick there is.
func _late_catch(late: float, notice := 0.14) -> void:
	_seen.append([_slide() if car.forward_speed > 0.5 else signf(_slide()) * 1.6, car.angular_velocity.y])
	if _seen.size() <= int(late * 120.0):
		return
	var s: Array = _seen.pop_front()
	if absf(float(s[0])) > notice:
		_woke = true
	if not _woke:
		return
	var want := (float(s[0]) + float(s[1]) * 0.2) / (deg_to_rad(car.def.steer_max_deg) * 0.6)
	c.steer = _stick(c.steer, 0.0 if absf(float(s[0])) < 0.14 else (signf(want) if absf(want) > 0.75 else want))      # and lets go once it looks straight


## The weather's grip without the weather: a dry road (0), rain (1), or heavy rain (2).
func _road(kind: int) -> void:
	car.surface_grip = [1.0, 0.84, 0.74][kind]
	car.surface_slide = [1.0, 0.92, 0.86][kind]


## The throttle shut near the limit, in tight and in fast bends, on a dry and on a wet road, and answered late or never.
func _lift_offs(grip: float) -> void:
	var worst := {0.3: 0.0, 0.5: 0.0}
	var after := {0.3: 0.0, 0.5: 0.0}
	var wavering := 0.0
	var first := 0.0
	for wet: bool in [false, true]:
		for radius: float in [30.0, 60.0, 100.0, 150.0, 300.0]:
			var line := ""
			for case in 8:         # below its limit, and just short of it
				var late: float = [9.0, 0.17, 0.3, 0.5][case % 4]
				var share := 0.82 if case < 4 else 0.94
				await _place(sqrt(grip * (0.74 if wet else 1.0) * share * radius))
				_road(2 if wet else 0)
				var middle := car.global_position + Vector3(radius, 0, 0)
				var speed := car.linear_velocity.length()
				for i in 120 * 4:
					_steer_round(middle, radius)
					c.throttle = clampf((speed - car.linear_velocity.length()) * 0.8 + 0.25, 0.0, 1.0)
					await _tick()
				c.throttle = 0.0
				_seen.clear()
				_woke = false
				var most := 0.0
				var end := 0.0
				for i in 120 * 5:
					_late_catch(late)
					await _tick()
					if car.linear_velocity.length() > 3.0:
						var now := rad_to_deg(absf(_slide())) if car.forward_speed > 0.0 else 180.0
						most = maxf(most, now)
						if i >= 480:
							end = maxf(end, now)
				if late < 1.0 and late > 0.2:
					worst[late] = maxf(worst[late], most)
					if wet:
						wavering = maxf(wavering, end)         # at 190 km/h in heavy rain it takes longer
					else:
						after[late] = maxf(after[late], end)
				elif late > 1.0 and not wet and radius >= 100.0:
					first = maxf(first, most)
				line += ("   |" if case == 4 else "") + "  %3.0f (%.0f)" % [most, end]
			print("  lift-off, %s, %3.0f m, %3.0f km/h: slide at most (after 4 s) if left alone, answered after 0.17, 0.3, 0.5 s; at 82 %% of its grip, and at 94 %%: %s" % ["wet" if wet else "dry", radius, sqrt(grip * (0.74 if wet else 1.0) * 0.94 * radius) * 3.6, line])
	_road(0)
	if car.def.character.has("lift_off_tail"):
		# It used to be 18 degrees at 97 km/h. But whatever steps out by more than about 7 throws a driver who answers late, with
		# all the stick, off the coast road eight times and more in one drive: staying on the road matters more. So it is
		# a step in fast bends that can be felt and seen, and comes back by itself.
		_check("lifting off in a fast bend makes the tail step out", first > 4.0 and first < 12.0, "%.0f degrees" % first)
	if not car.def.character.is_empty():
		for late: float in [0.3, 0.5]:
			_check("whoever answers a lift-off slide %.1f s late catches it" % late, worst[late] < 40.0 and after[late] < 12.0 and wavering < 25.0, "at most %.0f degrees, %.0f after 4 s, %.0f in heavy rain" % [worst[late], after[late], wavering])


## Full throttle from a standstill with the stick a little over, as on a keyboard, and nothing else done for half a second.
func _pull_away() -> void:
	var worst := 0.0
	var caught := 0.0
	for kind in 3:
		var line := ""
		for stick: float in [0.03, 0.1, 0.25]:
			for late: float in [99.0, 0.3, 0.5]:
				await _place(0.0)
				_road(kind)
				c.steer = stick
				c.throttle = 1.0
				_seen.clear()
				_woke = false
				var most := 0.0
				for i in 120 * 10:         # some only swing after five seconds, at 60 km/h
					if late < 1.0 and car.linear_velocity.length() > 5.0:
						_late_catch(late, 0.21)        # not the small twitch as it sets off
					await _tick()
					if car.linear_velocity.length() > 2.0:
						most = maxf(most, rad_to_deg(absf(_slide())) if car.forward_speed > 0.0 else 180.0)
				line += "  %3.0f" % most
				if late > 1.0:
					worst = maxf(worst, most)
				else:
					caught = maxf(caught, most)
		print("  full throttle from rest, %s: slide at most with the stick 3 %% over, held, answered after 0.3 and after 0.5 s; 10 %%; 25 %%: %s" % [["dry", "rain", "heavy rain"][kind], line])
	_road(0)
	await _pull_away_steered()
	if not car.def.character.is_empty():
		_check("pulling away at full throttle never turns it round", worst < 30.0 and caught < 30.0, "at most %.0f degrees, %.0f if answered" % [worst, caught])


## The same with more of the wheel, and on roads between dry and wet, as weather that changes makes them.
func _pull_away_steered() -> void:
	var worst := 0.0
	var caught := 0.0
	var dry := 0.0              # there a car with much power may slide wide if it is held
	var where := ""
	for grip: float in [1.0, 0.95, 0.91, 0.87, 0.84, 0.74]:
		car.surface_grip = grip
		car.surface_slide = 1.0 - (1.0 - grip) * 0.52
		var line := ""
		for stick: float in [0.1, 0.25, 0.35, 0.45]:
			for late: float in [99.0, 0.5]:
				var most := 0.0
				var grips := [car.surface_grip, car.surface_slide]
				await _place(0.0)
				car.surface_grip = grips[0]
				car.surface_slide = grips[1]
				c.steer = stick
				c.throttle = 1.0
				_seen.clear()
				_woke = false
				for i in 120 * 10:
					if late < 1.0 and car.linear_velocity.length() > 5.0:
						_late_catch(late, 0.21)
					await _tick()
					if car.linear_velocity.length() > 2.0:
						most = maxf(most, rad_to_deg(absf(_slide())) if car.forward_speed > 0.0 else 180.0)
				line += " %3.0f" % most
				if grip == 1.0 and late > 1.0:
					dry = maxf(dry, most)
				elif late > 1.0:
					if most > worst:
						where = "grip %.2f, stick %.2f" % [grip, stick]
					worst = maxf(worst, most)
				else:
					caught = maxf(caught, most)
		print("  full throttle from rest, grip %.2f: slide at most with the stick 10 %% over, held and answered after 0.5 s; 25 %%; 35 %%; 45 %%: %s" % [grip, line])
	_road(0)
	if not car.def.character.is_empty():
		_check("nor does it on a damp road or with more of the wheel", worst < 30.0 and dry < 60.0 and caught < 30.0, "at most %.0f degrees (%s), %.0f in the dry, %.0f if answered" % [worst, where, dry, caught])


## Straight back with the wheel held straight: from rest, slowing down out of it, and thrown back by a knock.
func _backwards() -> void:
	var worst := 0.0
	var where := ""
	for kind in 3:
		var line := ""
		for case: String in ["whole pedal", "40 % pedal", "and braked", "thrown back at 6 m/s", "at 12 m/s"]:
			await _place(0.0)
			_road(kind)
			if case.contains("m/s"):
				car.linear_velocity = Vector3(0, 0, 6.0 if case.contains("6") else 12.0)
			else:
				c.brake = 0.4 if case == "40 % pedal" else 1.0
			var most := 0.0
			var fastest := 0.0
			for i in 120 * 5:
				if case == "and braked" and i == 120 * 2:
					c.brake = 0.0
					c.throttle = 1.0
				await _tick()
				fastest = minf(fastest, car.forward_speed)
				most = maxf(most, rad_to_deg(absf(wrapf(car.global_rotation.y, -PI, PI))))
			line += "  %s %.0f km/h, turned %.1f" % [case, -fastest * 3.6, most]
			if most > worst:
				worst = most
				where = "%s, %s" % [["dry", "rain", "heavy rain"][kind], case]
			c.brake = 0.0
			c.throttle = 0.0
		print("  backwards, %s: %s" % [["dry", "rain", "heavy rain"][kind], line])
	_road(0)
	_check("it goes straight back with the wheel straight", worst < 3.0, "turned by %.1f degrees at most%s" % [worst, "" if where == "" else " (%s)" % where])


## The whole pedal in reverse with a little steering, and with the wheel straight on a road that leans to the side:
## the car goes round its bend, or drifts down, but does not swing round.
func _backwards_steered() -> void:
	var worst := 0.0
	var where := ""
	for kind in 3:
		var line := ""
		for case: Array in [[0.05, 0.0], [0.1, 0.0], [0.2, 0.0], [0.4, 0.0], [0.0, 0.03], [0.0, 0.06]]:
			await _place(0.0)
			_road(kind)
			car.constant_force = Vector3(case[1] * car.mass * 9.81, 0.0, 0.0)        # what such a slope pulls with
			c.brake = 1.0
			c.steer = case[0]
			var most := 0.0
			for i in 120 * 8:
				await _tick()
				var v := car.linear_velocity
				if v.length() > 2.0:
					most = maxf(most, rad_to_deg(absf(atan2(v.dot(car.global_transform.basis.x), v.dot(car.global_transform.basis.z)))))
			var what := "stick %.2f" % case[0] if case[1] == 0.0 else "%.0f %% slope" % (case[1] * 100.0)
			line += "  %s %.1f" % [what, most]
			if most > worst:
				worst = most
				where = "%s, %s" % [["dry", "rain", "heavy rain"][kind], what]
			car.constant_force = Vector3.ZERO
			c.brake = 0.0
			c.steer = 0.0
		print("  backwards and steered, %s: slides by degrees%s" % [["dry", "rain", "heavy rain"][kind], line])
	_road(0)
	_check("it does not swing round when steered in reverse", worst < 12.0, "slides by %.1f degrees at most (%s)" % [worst, where])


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
