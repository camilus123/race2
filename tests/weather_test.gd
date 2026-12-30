extends Node
## Checks what the weather does to driving:
##   godot --headless --path . --fixed-fps 120 -- --weather-test
## Braking and cornering are measured on the flat test plane in every kind of weather. For any car: --car=<id>

var main: Node
var _fails := 0
var _dry_board := ""          # the leaderboard of this car on a dry road


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


## Puts the car down facing `basis` and drives it straight up to a speed. A car that spins instead never gets there:
## that is a failure, and not a test without an end.
func _bring_to(kmh: float, basis := Basis.IDENTITY) -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	c.steer = 0.0
	c.brake = 0.0
	c.throttle = 0.0
	car.reset_to(Transform3D(basis, Vector3(300, 0.3, 1900)))
	await _wait(0.3)
	c.throttle = 1.0
	for i in 60 * Engine.physics_ticks_per_second:
		if car.speed_kmh() >= kmh:
			return
		await get_tree().physics_frame
	_check(false, "the car gets to %.0f km/h" % kmh)


## Waits until the car has come down to a speed, in m/s, and not for ever.
func _stopped(under: float) -> void:
	for i in 30 * Engine.physics_ticks_per_second:
		if main.car.linear_velocity.length() <= under:
			return
		await get_tree().physics_frame
	_check(false, "the car stops")


## Metres needed to stop from 100 km/h.
func _stop_distance() -> float:
	var car: Car = main.car
	var c: CarInput = main.controls
	await _bring_to(100.0)
	c.throttle = 0.0
	c.brake = 1.0
	var from := car.global_position
	await _stopped(0.5)
	c.brake = 0.0
	return from.distance_to(car.global_position)


## Sideways grip in g: the hardest the car turns at 90 km/h with the wheel held over.
func _corner_grip() -> float:
	var car: Car = main.car
	var c: CarInput = main.controls
	await _bring_to(90.0)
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
	Save.set_setting("weather", 0)
	await _wait(0.2)
	_dry_board = main._board_id()
	_check(w.kinds.size() >= 3, "weather kinds loaded from the data file (%d)" % w.kinds.size())
	var stops := {}
	var grips := {}
	var dry := 0
	var wettest := 0
	var moving := -1
	for k in w.kinds.size():
		if bool((w.kinds[k] as Dictionary).get("changing", false)):
			moving = k
			continue
		Save.set_setting("weather", k)
		await _wait(0.2)
		_check(w.kind == k, "weather changes to %s" % w.names()[k])
		stops[k] = await _stop_distance()
		grips[k] = await _corner_grip()
		if w.wetness > float((w.kinds[wettest] as Dictionary).get("wetness", 0.0)):
			wettest = k
		print("    %-10s  stop from 100 km/h in %.1f m, cornering %.2f g, board '%s'" % [w.names()[k], stops[k], grips[k], w.board()])
	_check(absf(stops[1] - stops[dry]) < 1.0, "an overcast sky does not change the grip")
	_check(stops[wettest] > stops[dry] * 1.15, "braking takes longer in heavy rain (%.1f m against %.1f m)" % [stops[wettest], stops[dry]])
	_check(stops[wettest] < stops[dry] * 1.8, "but the car still stops in reasonable distance")
	_check(grips[wettest] < grips[dry] * 0.9, "less cornering grip in heavy rain (%.2f g against %.2f g)" % [grips[wettest], grips[dry]])
	if stops.size() >= 4:
		_check(stops[2] > stops[dry] * 1.05 and stops[2] < stops[3], "rain sits between dry and heavy rain")
	await _snow(w, wettest, stops, grips)
	Save.set_setting("weather", wettest)
	await _wait(0.2)
	var wet_board: String = main._board_id()
	_check(wet_board != _dry_board, "wet runs go on their own leaderboard (%s)" % wet_board)
	Save.set_setting("weather", 0)
	await _wait(0.2)
	_check(main._board_id() == _dry_board and is_equal_approx(main.car.surface_grip, 1.0), "clear weather restores the grip and the dry leaderboard")

	await _wind(w, wettest)
	_lightning(w)

	# ---- Weather that changes during a run.
	_check(moving >= 0, "there is a changing kind of weather")
	if moving >= 0:
		await _changing(w, moving, wet_board, stops[dry], stops[wettest])
	Save.set_setting("weather", 0)
	print("WEATHER TEST %s (%d failed)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
	get_tree().quit(_fails)


## Falling snow alone makes the road wet. What lies is a setting of its own, slipperier than any rain, and leaves
## nothing behind. The flakes hang still in the world.
func _snow(w: Weather, wettest: int, stops: Dictionary, grips: Dictionary) -> void:
	var kinds: Array[int] = []
	for k: int in w.choices():
		if float((w.kinds[k] as Dictionary).get("snow", 0.0)) > 0.0:
			kinds.append(k)
	_check(kinds.size() == 3, "there are three kinds of snowfall (%d)" % kinds.size())
	_check(w.grounds.size() == 4, "and four amounts of snow on the ground (%d)" % w.grounds.size())
	if kinds.size() != 3 or w.grounds.size() != 4:
		return
	var hard := 0.0
	for k in kinds:
		var falls := float((w.kinds[k] as Dictionary)["snow"])
		_check(falls > hard and stops[k] > stops[0] and stops[k] < stops[wettest], "%s: more than the one before, and on bare ground the road is only wet (%.1f m)" % [w.names()[k], stops[k]])
		hard = falls
	var light := kinds[0]
	var storm := kinds[2]
	Save.set_setting("weather", 0)
	var last: float = stops[wettest]
	var boards := {}
	for g in range(1, 4):
		Save.set_setting("snow_ground", g)
		await _wait(0.2)
		_check(w.kind == 0 and w.ground == g and w.snowing == 0.0 and w.snow_lies > 0.0, "snow lies under a clear sky (%s)" % w.ground_names()[g])
		var stop := await _stop_distance()
		var grip := await _corner_grip()
		boards[main._board_id()] = true
		print("    %-10s  stop from 100 km/h in %.1f m, cornering %.2f g, board '%s'" % [w.ground_names()[g], stop, grip, w.board()])
		_check(stop > last * 1.02 and stop < stops[0] * 2.4, "the more of it, the longer the way to stop")
		_check(grip < grips[wettest] * 0.95, "less cornering grip than in heavy rain (%.2f g against %.2f)" % [grip, grips[wettest]])
		last = stop
		var alone: String = main._board_id()
		Save.set_setting("weather", storm)
		await _wait(0.2)
		_check(main._board_id() == alone and w.snowing > 0.9 and is_equal_approx(w.wetness, 0.0), "what falls on it does not change the leaderboard")
		Save.set_setting("weather", 0)
	_check(boards.size() == 3 and not boards.has(_dry_board), "each amount has a leaderboard of its own (%s)" % ", ".join(boards.keys()))
	Save.set_setting("snow_ground", 0)
	Save.set_setting("weather", wettest)
	await _wait(0.2)
	_check(w.snow_lies == 0.0 and w.snowing == 0.0, "no snow lies in heavy rain")
	Save.set_setting("weather", light)
	await _wait(0.2)
	_check(w.snowing > 0.0 and w.snow_lies == 0.0 and w.wetness > 0.0 and w.rain == 0.0, "snow can fall on a bare road, which it wets")
	var day := SkyEnv.new()        # the test plane has no sky
	day.sun_elevation = 40.0
	var before := day.lamps_needed()
	day.snowing = w.snowing
	_check(not before and day.lamps_needed(), "lamps are on in a snowfall by day")
	day.free()
	Save.set_setting("weather", storm)
	Save.set_setting("snow_ground", 3)
	await _wait(0.2)
	# A flake stays where it is in the world when the camera moves on, also far from the start of a track.
	var worst := 0.0
	for from: Vector3 in [Vector3.ZERO, Vector3(9000.0, 400.0, -14000.0)]:
		for step: Vector3 in [Vector3(0.7, 0.0, 0.3), Vector3(3.0, 1.0, -2.0), Vector3(-45.0, 22.0, 61.0)]:
			var a := from + Snowflakes.slide(Vector3.ZERO, from)
			var b := from + step + Snowflakes.slide(Vector3.ZERO, from + step)
			var off := (b - a) / Snowflakes.BLOCK
			worst = maxf(worst, (off - off.round()).length())
	_check(worst < 0.001, "flakes stay put in the world as the camera moves (%.5f of a block)" % worst)
	var m := StandardMaterial3D.new()
	SnowCaps.on(m)
	_check(m.next_pass != null, "snow lies on a rock put down in a snowstorm")
	Save.set_setting("weather", 0)
	Save.set_setting("snow_ground", 0)
	await _wait(0.2)
	_check(m.next_pass == null and w.snow_lies == 0.0 and SnowCaps.coated() == 0, "and is gone in clear weather")


## A storm of five minutes on its own, without the clock: [the strikes, brightest flash, brightest flash as drawn].
func _storm(l: Lightning, rain: float, seed_value: int) -> Array:
	l.restart(seed_value)
	l.rain = rain
	var top := 0.0
	var drawn := 0.0
	for i in 300 * 20:
		l.advance(0.05)
		top = maxf(top, l.flash)
		drawn = maxf(drawn, l.shown())
	return [l.strikes.duplicate(true), top, drawn]


## Lightning: only in heavy rain, the same storm every run, thunder late by the distance, and a
## switch that takes the flashes away but leaves the thunder.
func _lightning(w: Weather) -> void:
	var l := w.lightning
	var was := l.flashes
	l.flashes = true
	_check((_storm(l, 0.0, 5)[0] as Array).is_empty(), "no lightning in clear weather")
	var far_only: Array = _storm(l, 0.45, 5)[0]
	var all_far := true
	for h: Array in far_only:
		all_far = all_far and float(h[1]) >= l.far_beyond
	_check(not far_only.is_empty() and all_far, "ordinary rain: only far-off lightning (%d strikes in five minutes, all beyond %.0f km)" % [far_only.size(), l.far_beyond / 1000.0])
	_check((_storm(l, 0.2, 5)[0] as Array).is_empty(), "none in a drizzle")
	var storm := _storm(l, 1.0, 5)
	var hits: Array = storm[0]
	_check(hits.size() >= 300.0 / l.every.y - 1.0 and hits.size() <= 300.0 / l.every.x + 1.0,
			"heavy rain: %d strikes in five minutes (one every %.0f to %.0f s)" % [hits.size(), l.every.x, l.every.y])
	var sane := true
	var bolts := 0
	var nearest := INF
	var farthest := 0.0
	for h: Array in hits:
		sane = sane and float(h[1]) >= l.nearest and float(h[1]) <= l.farthest and absf(float(h[4]) - float(h[1]) / 343.0) < 0.001
		bolts += 1 if bool(h[3]) else 0
		nearest = minf(nearest, float(h[1]))
		farthest = maxf(farthest, float(h[1]))
	_check(sane, "every strike is %.0f to %.0f m away and its thunder comes after distance / 343 s (%.1f to %.1f s here)" % [l.nearest, l.farthest, nearest / 343.0, farthest / 343.0])
	_check(far_only.size() < hits.size() and float((hits[0] as Array)[0]) <= l.first_after + 0.1, "heavy rain has more of it than ordinary rain, and its first strike comes %.0f s after it begins" % float((hits[0] as Array)[0]))
	_check(bolts > 0 and bolts < hits.size(), "some strikes show a bolt (%d of %d)" % [bolts, hits.size()])
	_check(float(storm[1]) > 0.3 and float(storm[1]) <= 1.0, "the flash is seen and never over full brightness (%.2f)" % float(storm[1]))
	l.rain = 0.0
	for i in 40 * 20:
		l.advance(0.05)
	_check(l.thunders == hits.size() and l.flash == 0.0, "every strike is heard once (%d) and the sky is dark again afterwards" % l.thunders)
	_check(_storm(l, 1.0, 5)[0] == hits, "the same storm on every run")
	_check(_storm(l, 1.0, 6)[0] != hits, "another seed gives another storm")
	l.flashes = false
	var quiet := _storm(l, 1.0, 5)
	l.rain = 0.0
	for i in 40 * 20:
		l.advance(0.05)
	_check(float(quiet[2]) == 0.0 and quiet[0] == hits and l.thunders == hits.size(), "flashes switched off: nothing is lit, the thunder is all still there")
	l.flashes = was
	w.restart()


## The push of the wind on a car crossing it at 40 m/s for two minutes: [largest, smallest] in m/s2.
func _gusts(w: Weather) -> Array:
	var wind := w.wind
	var across := wind.dir3().cross(Vector3.UP)
	var area := Weather.side_area(main.car.def)
	var pushes: Array = []
	wind.restart(123.0)
	for i in 120 * 20:
		wind.advance(0.05)
		pushes.append(wind.side_push(across * (40.0 * 0.05 * i), wind.dir3(), area, main.car.mass, 40.0))
	return pushes


## Wind: nothing on the cars in a calm, a firm but limited push in a gale, the same every run.
func _wind(w: Weather, storm: int) -> void:
	var wind := w.wind
	var area := Weather.side_area(main.car.def)
	Save.set_setting("weather", 0)
	await _wait(0.2)
	var calm := _gusts(w)
	_check(wind.speed < wind.push_from and absf(float(calm.max())) < 1e-6 and absf(float(calm.min())) < 1e-6,
			"clear weather: a breeze of %.0f m/s does not push the car at all" % wind.speed)
	for k in w.kinds.size():
		var id := String((w.kinds[k] as Dictionary).get("id", ""))
		if id == "overcast" or id == "rain":
			Save.set_setting("weather", k)
			await _wait(0.2)
			_check(float(_gusts(w).max()) < 0.25, "%s: wind of %.0f m/s is hardly felt (strongest push %.2f m/s2)" % [id, wind.speed, float(_gusts(w).max())])
	# The Wind setting brings every weather to the same storm, and it pushes the cars alike in all of them.
	var pushes: Array = []
	for k in w.kinds.size():
		var kind: Dictionary = w.kinds[k]
		if kind.has("next") or not kind.has("wind"):
			continue
		var own := float(kind["wind"])
		Save.set_setting("weather", k)
		var got: Array = []
		for s: float in [0.5, 1.0, 2.0, 3.0]:
			Save.set_setting("wind", s)
			await _wait(0.2)
			got.append(wind.speed)
		var push := float(_gusts(w).max())
		pushes.append(push)
		var apart: String = main._board_id()
		Save.set_setting("wind", 0.5)
		await _wait(0.1)
		var weaker: String = main._board_id()
		Save.set_setting("wind", 1.0)
		await _wait(0.1)
		_check(apart != main._board_id() and weaker == main._board_id(), "%s: times at 300 %% go on a board of their own (%s), those up to 100 %% stay on %s" % [kind.get("id", "?"), apart, weaker])
		_check(absf(got[0] - own * 0.5) < 1e-3 and absf(got[1] - own) < 1e-3 and got[2] > got[1] and absf(got[3] - wind.strongest) < 1e-3,
				"%s: the Wind setting takes %.1f m/s at 100 %% to %.1f at 200 %% and %.1f at 300 %%" % [kind.get("id", "?"), got[1], got[2], got[3]])
	_check(pushes.size() > 2 and float(pushes.min()) > 0.8 and float(pushes.max()) - float(pushes.min()) < 0.01,
			"at 300 %% a car is pushed as hard under a clear sky as in heavy rain (up to %.2f to %.2f m/s2)" % [float(pushes.min()), float(pushes.max())])
	Save.set_setting("weather", storm)
	await _wait(0.2)
	var gale := _gusts(w)
	var top := float(gale.max())
	_check(top > 0.5, "heavy rain: a gale of %.0f m/s pushes the car sideways in the gusts (up to %.2f m/s2)" % [wind.speed, top])
	_check(top <= wind.push_limit + 1e-6 and top < 2.0, "the push never exceeds the limit of %.1f m/s2 (a sixth of the wet grip)" % wind.push_limit)
	_check(float(gale.min()) >= 0.0 and float(gale.min()) < top * 0.5, "it comes and goes with the gusts (weakest %.2f m/s2)" % float(gale.min()))
	_check(_gusts(w) == gale, "the gusts are the same on every run")
	# The Wind setting: nothing at 0, more above 100 %, never past the cap.
	var storm_wind := wind.speed
	Save.set_setting("wind", 0.0)
	await _wait(0.2)
	var none := _gusts(w)
	_check(wind.speed == 0.0 and wind.speed_at(Vector3(30, 0, 70)) == 0.0 and float(none.max()) == 0.0 and float(none.min()) == 0.0,
			"Wind at 0 %%: no wind in heavy rain (%.1f m/s for the plants, the rain and the sound), no push at all" % wind.speed)
	var tops: Array = []
	for pc: float in [0.5, 1.0, 2.0, 3.0]:
		Save.set_setting("wind", pc)
		await _wait(0.2)
		tops.append([pc, wind.speed, float(_gusts(w).max()), wind.push_cap()])
	var rising := true
	var capped := true
	var told := ""
	for k in tops.size():
		if k > 0 and (tops[k][2] < tops[k - 1][2] - 1e-6 or tops[k][1] <= tops[k - 1][1]):
			rising = false
		if tops[k][2] > tops[k][3] + 1e-6:
			capped = false
		told += "%s%.0f %%: %.0f m/s, push up to %.2f" % ["" if k == 0 else "; ", tops[k][0] * 100.0, tops[k][1], tops[k][2]]
	_check(rising and tops[3][2] > tops[1][2] * 1.2 and absf(tops[1][1] - storm_wind) < 1e-4, "Wind setting: wind and push rise with it (%s m/s2)" % told)
	_check(capped and wind.push_cap() <= 2.5, "at 300 %% the push stays under its cap of %.1f m/s2 (a third of the wet grip)" % wind.push_cap())
	Save.set_setting("wind", 1.0)
	await _wait(0.2)
	_check(absf(wind.side_push(Vector3.ZERO, wind.dir3(), area, main.car.mass, 0.0)) < 1e-6, "a standing car is not pushed")
	_check(absf(wind.side_push(Vector3.ZERO, wind.dir3().cross(Vector3.UP), area, main.car.mass, 40.0)) < 1e-6, "a car heading straight into the wind is not pushed sideways")
	var heavy := wind.side_push(Vector3(50, 0, 0), wind.dir3(), area, main.car.mass * 2.0, 40.0)
	var big := wind.side_push(Vector3(50, 0, 0), wind.dir3(), area * 1.5, main.car.mass, 40.0)
	var plain := wind.side_push(Vector3(50, 0, 0), wind.dir3(), area, main.car.mass, 40.0)
	_check(plain <= 0.0 or (heavy < plain and big >= plain), "a heavier car is pushed less, one with a bigger side more")

	# Driven: hands off at 100 km/h across the gale for six seconds.
	var car: Car = main.car
	var c: CarInput = main.controls
	var across := wind.dir3().cross(Vector3.UP)
	w.restart()
	await _bring_to(100.0, Basis.looking_at(-across, Vector3.UP))    # northwards, like the braking runs
	c.throttle = 0.4
	var from := car.global_position
	var felt := 0.0
	for i in 6 * Engine.physics_ticks_per_second:
		await get_tree().physics_frame
		felt = maxf(felt, absf(w.push))
	var off := (car.global_position - from).dot(wind.dir3())
	var upright := car.global_transform.basis.y.y
	c.throttle = 0.0
	c.brake = 1.0
	await _stopped(0.5)
	c.brake = 0.0
	_check(felt > 0.2, "driving across the gale the car feels the gusts (up to %.2f m/s2)" % felt)
	# The light cars with their weight over the front wheels are blown furthest, and nobody drives hands off in a gale:
	# what counts is that a light hand holds each of them.
	_check(off > 0.05 and off < (8.0 if car.def.figures.is_empty() else 20.0), "left alone for 6 s it is blown %.1f m off its line, downwind" % off)
	w.restart()
	await _bring_to(100.0, Basis.looking_at(-across, Vector3.UP))
	c.throttle = 0.4
	from = car.global_position
	var most := 0.0
	var stick := 0.0
	for i in 6 * Engine.physics_ticks_per_second:
		await get_tree().physics_frame
		var aside := (car.global_position - from).dot(wind.dir3())
		var going := car.linear_velocity.dot(wind.dir3())
		c.steer = clampf((aside * 0.04 + going * 0.06) * signf(car.global_basis.x.dot(-wind.dir3())), -0.15, 0.15)
		most = maxf(most, absf(aside))
		stick = maxf(stick, absf(c.steer))
	c.steer = 0.0
	_check(most < 0.8, "a light hand on the stick, %.0f %% of its way at most, keeps it within %.1f m of its line" % [stick * 100.0, most])
	_check(upright > 0.95, "and stays on its wheels (%.2f)" % upright)
	Save.set_setting("weather", 0)
	await _wait(0.2)
	_check(absf(w.push) < 1e-6, "back in clear weather the push is gone")

	# A storm under a clear sky, asked for with the setting: the car is blown about, and a light hand still holds it.
	Save.set_setting("wind", 3.0)
	await _wait(0.2)
	w.restart()
	await _bring_to(100.0, Basis.looking_at(-across, Vector3.UP))
	c.throttle = 0.4
	from = car.global_position
	most = 0.0
	felt = 0.0
	for i in 6 * Engine.physics_ticks_per_second:
		await get_tree().physics_frame
		felt = maxf(felt, absf(w.push))
		var aside := (car.global_position - from).dot(wind.dir3())
		var going := car.linear_velocity.dot(wind.dir3())
		c.steer = clampf((aside * 0.04 + going * 0.06) * signf(car.global_basis.x.dot(-wind.dir3())), -0.25, 0.25)
		most = maxf(most, absf(aside))
	c.steer = 0.0
	c.throttle = 0.0
	_check(felt > 0.6 and most < 1.5 and car.global_basis.y.y > 0.95, "clear at 300 %%: the car is pushed by up to %.2f m/s2, and steering keeps it within %.1f m of its line" % [felt, most])
	Save.set_setting("wind", 1.0)
	await _wait(0.2)


## Runs the sequence on its own, without the clock: [time, overcast, rain, wetness, puddles, grip] every quarter second.
func _play(w: Weather, seconds: float) -> Array:
	w.restart()
	var rows: Array = []
	while w.clock < seconds:
		w._step(Weather.STEP, false)
		w._road_effects()
		rows.append([w.clock, w.overcast, w.rain, w.wetness, w.puddles, main.car.surface_grip])
	return rows


func _changing(w: Weather, k: int, wet_board: String, dry_stop: float, wet_stop: float) -> void:
	w.speed = 0.0      # the test moves the weather itself
	Save.set_setting("weather", k)
	await _wait(0.2)
	_check(w.changing and w.kind == k, "weather changes to %s" % w.names()[k])
	var board: String = main._board_id()
	_check(board != _dry_board and board != wet_board, "changing weather has its own leaderboard (%s), apart from dry and wet" % board)
	Save.add_score("weather_test", board, "TEST", 100.0, [])
	_check(Save.board("weather_test", board).size() == 1 and Save.board("weather_test", _dry_board).is_empty() and Save.board("weather_test", wet_board).is_empty(),
			"a time set in changing weather shows on that board only")
	Save.save_ghost("weather_test", board, PackedFloat32Array([1.0, 2.0]))
	_check(Save.load_ghost("weather_test", board).size() == 2 and Save.load_ghost("weather_test", _dry_board).is_empty() and Save.load_ghost("weather_test", wet_board).is_empty(),
			"and its ghost is kept apart too")
	_check(w.board_name() != "" and w.board_name() != w.board(), "the board has a name to show (%s)" % w.board_name())

	var span := 900.0
	var rows := _play(w, span)
	var order := ""
	for st: Dictionary in w.plan:
		if float(st["at"]) < span:
			order += "%s %d s, " % [st["id"], roundi(float(st["len"]))]
	print("    sequence: %s..." % order)
	if OS.has_environment("R2_SEEDS"):
		var keep: String = w.seed_text
		var keep_seed: int = w._sequence.get("seed", 1)
		w.seed_text = main.DEFAULT_TRACK
		for sd in 24:
			w._sequence["seed"] = sd
			w.restart()
			w._sky_at(600.0)
			var line := "seed %d: " % sd
			for st: Dictionary in w.plan:
				line += "%s %d, " % [st["id"], roundi(float(st["at"]))]
			print(line)
		w.seed_text = keep
		w._sequence["seed"] = keep_seed
	var jump_grip := 0.0
	var jump_sky := 0.0
	var jump_road := 0.0
	var rise := 0.0
	var fall := 0.0
	var grip_low := 1.0
	var grip_high := 0.0
	var first_rain := -1.0
	var first_turn := -1.0
	var wet_without_rain := false
	var puddles_stay := true
	var t_wettest := 0.0
	var t_half := -1.0
	for i in range(1, rows.size()):
		var a: Array = rows[i - 1]
		var b: Array = rows[i]
		jump_grip = maxf(jump_grip, absf(b[5] - a[5]))
		jump_sky = maxf(jump_sky, maxf(absf(b[1] - a[1]), absf(b[2] - a[2])))
		jump_road = maxf(jump_road, maxf(absf(b[3] - a[3]), absf(b[4] - a[4])))
		rise = maxf(rise, b[3] - a[3])
		fall = maxf(fall, a[3] - b[3])
		if b[5] < grip_low:
			grip_low = b[5]
			t_wettest = b[0]
		grip_high = maxf(grip_high, b[5])
		if first_rain < 0.0 and b[2] > 0.3:
			first_rain = b[0]
		if first_turn < 0.0 and (absf(b[1] - rows[0][1]) > 0.3 or absf(b[2] - rows[0][2]) > 0.3):
			first_turn = b[0]
		if b[2] <= 0.0 and b[5] < 0.95:
			wet_without_rain = true
		if b[2] <= 0.0 and b[4] > 0.0 and b[3] > 0.0 and (a[4] - b[4]) > (a[3] - b[3]) + 1e-6:
			puddles_stay = false
	for row: Array in rows:
		if t_half < 0.0 and row[0] < t_wettest and absf(row[5] - (1.0 + grip_low) * 0.5) < 0.01:
			t_half = row[0]
	var per_s := 1.0 / Weather.STEP
	_check(jump_sky < 0.03, "sky and rain never jump (largest step %.3f in %.2f s)" % [jump_sky, Weather.STEP])
	_check(jump_road < 0.012, "road wetness and puddles never jump (largest step %.4f)" % jump_road)
	_check(jump_grip < 0.005, "grip never jumps (largest step %.4f, that is %.1f%% a second)" % [jump_grip, jump_grip * per_s * 100.0])
	_check(grip_high > 0.999 and grip_low < 0.86, "grip moves all the way between dry (%.2f) and wet (%.2f)" % [grip_high, grip_low])
	_check(first_turn > 0.0 and first_turn < 150.0, "the weather has clearly turned %.0f s into the run" % first_turn)
	_check(first_rain > 0.0 and first_rain < 300.0, "rain is falling %.0f s into the run" % first_rain)
	_check(rise > fall * 3.0, "the road gets wet much faster than it dries (%.1f%% against %.2f%% a second)" % [rise * per_s * 100.0, fall * per_s * 100.0])
	_check(wet_without_rain, "after the rain stops the road is still slippery: grip follows the road, not the sky")
	_check(puddles_stay, "puddles go more slowly than the rest of the road dries")
	var again := _play(w, span)
	_check(again == rows, "a restart plays the same weather again")
	w.seed_extra = 77
	var other := _play(w, span)
	w.seed_extra = 0
	_check(other != rows, "another seed gives other weather")

	# Braking at three moments of the sequence: dry, half way to wet, wettest.
	var said: Array = []
	var note := func(text: String) -> void: said.append(text)
	w.turning.connect(note)
	w.pinned = 0.001
	w.restart()
	var at_start := await _stop_distance()
	_check(absf(at_start - dry_stop) < 1.0, "at the start of the run the car brakes as on a dry road (%.1f m)" % at_start)
	if t_half > 0.0:
		w.pinned = t_half
		w.restart()
		var half := await _stop_distance()
		_check(half > at_start + 0.5 and half < wet_stop - 0.5, "half way to wet it brakes in between (%.1f m, %.0f s in)" % [half, t_half])
	else:
		_check(false, "a moment half way between dry and wet grip was found")
	w.pinned = t_wettest
	w.restart()
	var soaked := await _stop_distance()
	_check(soaked > at_start * 1.08, "at its wettest it takes longer (%.1f m, %.0f s in)" % [soaked, t_wettest])

	# Driving through it with the clock running fast: the grip under the car must move smoothly.
	w.pinned = -1.0
	w.restart()
	w.speed = 20.0
	var car: Car = main.car
	var last := car.surface_grip
	var biggest := 0.0
	var lowest := 1.0
	for i in int(t_wettest / w.speed * Engine.physics_ticks_per_second) + 60:
		await get_tree().physics_frame
		biggest = maxf(biggest, absf(car.surface_grip - last))
		last = car.surface_grip
		lowest = minf(lowest, last)
	w.speed = 0.0
	w.turning.disconnect(note)
	_check(biggest < 0.01 and lowest < 0.9, "while driving, grip slides from dry to %.2f with no jump (largest step %.4f)" % [lowest, biggest])
	_check(not said.is_empty(), "the driver is told when the weather turns (%s)" % ", ".join(said))
	w.speed = 1.0
