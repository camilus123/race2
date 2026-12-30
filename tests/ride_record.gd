extends Node
## Records what a track sounds like, standing beside the road and driving, to one WAV file for each place, and checks
## how loud the parts are against each other. Any track will do; tunnels, bells and trains are recorded where there are any.
## No sound card is needed and nothing is played: the mixer runs in step with the frames of a film nobody looks at.
## --only=bell,train makes only the recordings with that in their names.
##   godot --offscreen --audio-driver Dummy --write-movie <file>.avi --fixed-fps 60 --path . -- --track=ljubljana --ride-record=<folder>
## The film is black and can be deleted. The recording is taken before the master volume.

const PACE := 28.0              # metres a second through a tunnel

var main: Node
var _folder := ""
var _only := ""
var _tap: AudioEffectRecord
var _failures := 0
var _db := {}                   # recording -> loudness in dB below full scale
var _top := {}                  # recording -> its loudest sample, in dB
var _parts := {}                # recording -> loudness of each tenth of it


func _ready() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _measure(what: String, wav: AudioStreamWAV) -> void:
	var data := wav.data
	var sum := 0.0
	var n := 0
	var top := 0.0
	var parts := PackedFloat32Array()
	var part := 0.0
	var m := 0
	var each := int(data.size() / 60)
	for i in range(0, data.size() - 1, 6):
		var v := data.decode_s16(i & ~1) / 32768.0
		sum += v * v
		n += 1
		top = maxf(top, absf(v))
		part += v * v
		m += 1
		if m >= each:
			parts.append(linear_to_db(sqrt(part / m) + 1e-9))
			part = 0.0
			m = 0
	_db[what] = linear_to_db(sqrt(sum / maxf(n, 1.0)) + 1e-9)
	_top[what] = linear_to_db(top + 1e-9)
	_parts[what] = parts


func _volumes(engine: float, effects: float, weather: float) -> void:
	Save.settings["engine_volume"] = engine
	Save.settings["effects_volume"] = effects
	Save.settings["weather_volume"] = weather
	Save.settings["master_volume"] = 0.0
	Sounds.apply_volumes()


## Stands at `d` metres of the road, or drives on from there at `speed`, and records.
func _record(what: String, d: float, hour: float, weather: int, speed: float, seconds: float, throttle := 0.0) -> void:
	if _only != "" and not Array(_only.split(",")).any(func(part: String) -> bool: return part in what):
		_db[what] = NAN
		return
	var car: Car = main.car
	var t: TrackData = main.track_world.track
	main._fixed_time = hour
	main.track_world.sky.set_time(hour)
	main.weather.apply(weather)
	var i := t.index_at(d)
	car.freeze = false
	car.reset_to(t.frame_at(d, 0.35))
	main.track_world.streamer.prime(car.global_position)
	main.camera.snap()
	car.freeze = speed <= 0.0
	if speed > 0.0:
		car.linear_velocity = -car.global_basis.z * speed
	main.controls.throttle = throttle
	for tick in int((4.0 if speed <= 0.0 else 1.5) * Engine.physics_ticks_per_second):
		i = _push(i, speed)
		await get_tree().physics_frame
	_tap.set_recording_active(true)
	for tick in int(seconds * Engine.physics_ticks_per_second):
		i = _push(i, speed)
		await get_tree().physics_frame
	_tap.set_recording_active(false)
	main.controls.throttle = 0.0
	car.freeze = false
	var wav := _tap.get_recording()
	wav.save_to_wav(_folder.path_join(what + ".wav"))
	_measure(what, wav)
	var place := {}
	for from: Node in [main.city_sounds, main.mountain_sounds, main.ambience]:
		if from != null:
			place = from.levels
	var now := []
	for k: String in place:
		now.append("%s %.0f" % [k, place[k]])
	print("  %-16s %6.1f dB, top %5.1f  at %5.0f m, %3.0f km/h, %4.0f rpm  %s" % [what, _db[what], _top[what], i * t.spacing, car.speed_kmh(), car.rpm, ", ".join(now)])


func _push(i: int, speed: float) -> int:
	if speed <= 0.0:
		return i
	var car: Car = main.car
	var t: TrackData = main.track_world.track
	i = t.nearest_index(car.global_position, i)
	var ahead := t.points[mini(i + 5, t.count() - 1)] - car.global_position
	car.linear_velocity = Vector3(ahead.x, 0, ahead.z).normalized() * speed + Vector3.UP * car.linear_velocity.y
	car.global_basis = Basis.looking_at(ahead.normalized(), Vector3.UP)
	return i


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s" % ["ok" if ok else "FAIL", what])


func _louder(a: String, b: String, by: float) -> bool:
	return is_nan(_db[a]) or is_nan(_db[b]) or _db[a] > _db[b] + by


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ride-record="):
			_folder = arg.get_slice("=", 1)
		elif arg.begins_with("--only="):
			_only = arg.get_slice("=", 1)
	if _folder == "" or main.track_world == null or not OS.has_feature("movie"):
		print("RIDE RECORD NOT RUN: it needs a folder, a track and --write-movie, see tests/ride_record.gd")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_folder)
	seed(1)
	get_viewport().disable_3d = true        # nobody looks
	main.controls.scripted = true
	if main.traffic != null:                # it would drown what is to be measured, and never twice the same
		main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
		main.traffic.visible = false
		main.traffic_audio.process_mode = Node.PROCESS_MODE_DISABLED
	_tap = AudioEffectRecord.new()
	_tap.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, _tap)
	var t: TrackData = main.track_world.track
	var city: CitySounds = main.city_sounds
	var echoes: Echoes = main.echoes
	var stand := t.count() * t.spacing * 0.3
	var wild := t.count() * t.spacing * 0.6
	if city != null:
		var most := 0.0
		for k in (city._rows["town"] as PackedFloat32Array).size():
			var m := k * city._step
			if city._row("town", k) * 0.98 > most and m < t.info["finish_dist"]:
				most = city._row("town", k)
				stand = m
		most = 0.0
		for k in (city._rows["woods"] as PackedFloat32Array).size():
			var m := k * city._step
			var free := true
			for q: Dictionary in t.info.get("tunnels", []):
				free = free and not (q["ours"] and m > float(q["from"]) - 80.0 and m < float(q["to"]) + 80.0)
			if free and city._row("woods", k) * city._row("fast", k) > most:
				most = city._row("woods", k) * city._row("fast", k)
				wild = m
	# The place alone, then with the engine idling, then driving with everything.
	_volumes(0.0, 0.0, 1.0)
	await _record("street_day", stand, 11.0, 0, 0.0, 20.0)
	await _record("street_night", stand, 23.5, 0, 0.0, 14.0)
	var snowy: Weather = main.weather
	for k in snowy.choices():
		if float(snowy.kinds[k].get("snow_lies", 0.0)) > 0.0 and not _db.has("street_snow"):
			await _record("street_snow", stand, 11.0, k, 0.0, 10.0)
	await _record("wild_day", wild, 11.0, 0, 0.0, 20.0)
	await _record("wild_night", wild, 23.5, 0, 0.0, 10.0)
	await _record("street_rain", stand, 11.0, 3, 0.0, 10.0)      # last, as its thunder rolls on
	_volumes(1.0, 1.0, 0.0)
	await _record("engine_idle", stand, 11.0, 0, 0.0, 4.0)
	await _record("car_street", stand, 11.0, 0, 14.0, 10.0, 0.3)
	_volumes(1.0, 1.0, 1.0)
	await _record("all_street", stand, 11.0, 0, 14.0, 10.0, 0.3)
	if city != null:              # by the sea it is otherwise: surf is louder than an idling engine, by night too
		_check("the place is quieter than the car's own idling engine", _louder("engine_idle", "street_day", 0.0) and _louder("engine_idle", "wild_day", 0.0))
		_check("night is quieter than day", _louder("street_day", "street_night", 1.5))
	_check("rain is heard", _louder("street_rain", "street_day", 6.0))

	for q: Dictionary in t.info.get("tunnels", []):
		if not q["ours"] or echoes == null:
			continue
		var name := String(q["name"]).to_lower().replace(" ", "_")
		var from := maxf(float(q["from"]) - 120.0, 40.0)
		var seconds := (float(q["to"]) + 120.0 - from) / PACE
		_volumes(1.0, 1.0, 0.0)
		await _record(name + "_car", from, 11.0, 0, PACE, seconds, 0.35)
		_volumes(0.0, 0.0, 1.0)
		await _record(name + "_rain", from, 11.0, 3, PACE, seconds, 0.35)
		if is_nan(_db[name + "_car"]) or is_nan(_db[name + "_rain"]):
			continue
		var car_now: PackedFloat32Array = _parts[name + "_car"]
		var rain_now: PackedFloat32Array = _parts[name + "_rain"]
		_check("%s: the car sounds fuller inside, by %.1f dB, and the rain stays out: %.0f dB less" % [q["name"], car_now[5] - car_now[0], rain_now[0] - rain_now[5]],
				car_now[5] > car_now[0] + 1.5 and car_now[5] < car_now[0] + 8.0 and rain_now[5] < rain_now[0] - 30.0 and rain_now[9] > rain_now[0] - 8.0)
	if echoes != null and not echoes._over.is_empty():
		_volumes(1.0, 1.0, 0.0)
		var o: Array = echoes._over[0]
		await _record("bridge", float(o[0]) - 90.0, 11.0, 0, PACE, (float(o[1]) - float(o[0]) + 180.0) / PACE, 0.35)
	if echoes != null and not (echoes._front[0] as PackedFloat32Array).is_empty():
		# The hundred metres with the nearest fronts on both sides, with their echo and without.
		var best := 0.0
		var close := 0.0
		var rows: Array = echoes._front
		var many := int(100.0 / echoes._front_step)
		for k in range(0, (rows[0] as PackedFloat32Array).size() - many, 4):
			var sum := 0.0
			for j in many:
				sum += Echoes.answer(rows[0][k + j]) + Echoes.answer(rows[1][k + j])
			if sum > best:
				best = sum
				close = k * echoes._front_step
		_volumes(1.0, 1.0, 0.0)
		await _record("fronts", close, 11.0, 0, 14.0, 6.0, 0.3)
		echoes._front = [PackedFloat32Array(), PackedFloat32Array()]
		await _record("fronts_without", close, 11.0, 0, 14.0, 6.0, 0.3)
		echoes._front = rows
		if not is_nan(_db["fronts"]) and not is_nan(_db["fronts_without"]):
			var more: float = _db["fronts"] - _db["fronts_without"]
			_check("house fronts answer, softly: %.1f dB more" % more, more > 0.05 and more < 2.5)
	if city != null:
		_volumes(0.0, 0.0, 1.0)
		if not (city._place.get("bells", []) as Array).is_empty():
			var b: Array = city._place["bells"][0]
			var near := t.nearest_index(Vector3(b[0], b[1], b[2])) * t.spacing
			city._bells_rest = 3.0
			city._rung.clear()
			city.calls.clear()
			await _record("bell", near, 11.3, 0, 0.0, 16.0)
			_check("a church bell strikes: %d strokes" % int(city.calls.get("bell", 0)), int(city.calls.get("bell", 0)) >= 2 or _only != "")
		if not (city._place.get("rails", []) as Array).is_empty():
			var r: Array = city._place["rails"][0]
			var at := t.nearest_index(Vector3(r[-1][0], r[-1][1], r[-1][2])) * t.spacing - 700.0
			city._next_train = 3.0
			city.calls.clear()
			await _record("train", at, 11.3, 0, 0.0, 22.0)
			_check("a train is heard: %d" % int(city.calls.get("train", 0)), int(city.calls.get("train", 0)) >= 1 or _only != "")
	var room := AudioServer.get_bus_index(Echoes.NAME)
	_check("the mixer has echoes only where the track has something to echo from", (room == 1) == (echoes != null) and AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Weather")) == (2 if echoes != null else 0))
	if city != null and echoes != null:
		var t0 := Time.get_ticks_usec()
		for k in 1000:
			city._process(0.001)
			echoes._process(0.001)
		print("  the sounds of the place and the echoes take %.3f ms a frame, the mixer's own work not counted" % ((Time.get_ticks_usec() - t0) / 1e6))
	var peak := -99.0
	for k: String in _top:
		peak = maxf(peak, _top[k])
	_check("nothing is clipped: the loudest sample is at %.1f dB" % peak, peak < -0.2)
	print("RIDE RECORD %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
