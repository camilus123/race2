extends Node
## Records what a mountain road sounds like without the engine, in real time, with no window and nothing from
## the speakers (as sound_record.gd does), and checks how loud each place is against the others:
##   godot --display-driver headless --audio-driver WASAPI --path . --max-fps 120 -- --track=vrsic --place-record=<folder>

var main: Node
var _tap: AudioEffectRecord
var _failures := 0
var _db := {}


func _ready() -> void:
	_run.call_deferred()


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


## Loudness of a recording as a whole, in dB below full scale.
static func _loudness(wav: AudioStreamWAV) -> float:
	var data := wav.data
	var sum := 0.0
	var n := 0
	for i in range(0, data.size() - 1, 6):
		var v := data.decode_s16(i & ~1) / 32768.0
		sum += v * v
		n += 1
	return linear_to_db(sqrt(sum / maxf(n, 1.0)) + 1e-9)


func _record(what: String, folder: String, d: float, hour: float, weather: int, speed: float, seconds: float) -> void:
	var car: Car = main.car
	var t: TrackData = main.track_world.track
	main._fixed_time = hour
	main.track_world.sky.set_time(hour)
	main.weather.apply(weather)
	var i := t.index_at(d)
	car.reset_to(t.frame_at(d, 0.35))
	main.track_world.streamer.prime(car.global_position)
	car.freeze = speed <= 0.0
	await _wait(3.5 if speed <= 0.0 else 0.4)
	_tap.set_recording_active(true)
	for tick in int(seconds * Engine.physics_ticks_per_second):
		if speed > 0.0:
			# Along the road by hand, at one speed.
			i = t.nearest_index(car.global_position, i)
			var ahead := t.points[mini(i + 5, t.count() - 1)] - car.global_position
			car.linear_velocity = Vector3(ahead.x, 0, ahead.z).normalized() * speed + Vector3.UP * car.linear_velocity.y
			car.global_basis = Basis.looking_at(Vector3(ahead.x, 0, ahead.z).normalized(), Vector3.UP)
		await get_tree().physics_frame
	_tap.set_recording_active(false)
	car.freeze = false
	var wav := _tap.get_recording()
	wav.save_to_wav(folder.path_join(what + ".wav"))
	_db[what] = _loudness(wav)
	var m: MountainSounds = main.mountain_sounds
	print("  %-14s %6.1f dB  bare %.2f  %s  calls %s  cobbles %.0f (%.0f dB)" % [what, _db[what], m.bare, str(m.levels), str(m.calls), main.car_audio.cobbles, main.car_audio.sett_db])
	m.calls.clear()


func _check(what: String, ok: bool) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s" % ["ok" if ok else "FAIL", what])


func _run() -> void:
	var folder := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--place-record="):
			folder = arg.get_slice("=", 1)
	if main.mountain_sounds == null or folder == "":
		print("PLACE RECORD NOT RUN: it needs a folder and a track with a \"sounds\" block")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(folder)
	seed(1)
	main.controls.scripted = true
	Save.settings["engine_volume"] = 0.0
	Sounds.apply_volumes()
	print("  sound card: %s, master volume %.0f dB" % [AudioServer.get_driver_name(), AudioServer.get_bus_volume_db(0)])
	_tap = AudioEffectRecord.new()
	_tap.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, _tap)
	var t: TrackData = main.track_world.track
	var m: MountainSounds = main.mountain_sounds
	# The place on the road nearest to running water, one far from any, and the ones with cobbles and without.
	var wet_at := 0
	var least := INF
	var dry_at := -1
	for i in range(300, t.count() - 300, 10):
		var near := INF
		for p in m._water:
			near = minf(near, p.distance_to(t.points[i]))
		if near < least:
			least = near
			wet_at = i
		if dry_at < 0 and near > 200.0 and main.track_world.cover.at(t.points[i].x + 12.0, t.points[i].z).r > 0.8:
			dry_at = i
	var top := 0
	for i in t.count():
		if t.points[i].y > t.points[top].y:
			top = i
	var herd := Vector3.ZERO if m._herds.is_empty() else m._herds[0][0] as Vector3
	await _record("forest_day", folder, dry_at, 11.0, 0, 0.0, 12.0)
	await _record("forest_night", folder, dry_at, 23.5, 0, 0.0, 8.0)
	await _record("stream", folder, wet_at, 23.5, 0, 0.0, 8.0)
	await _record("meadow", folder, t.nearest_index(herd), 11.0, 0, 0.0, 12.0)
	var bells: bool = _db.has("meadow")
	await _record("pass_day", folder, top, 11.0, 0, 0.0, 12.0)
	await _record("pass_night", folder, top, 23.5, 0, 0.0, 8.0)
	await _record("pass_storm", folder, top, 11.0, 3, 0.0, 8.0)
	var sett: Array = t.surfaces[0] if not t.surfaces.is_empty() else ["", 0, 0]
	for s: Array in t.surfaces:
		if float(s[2]) - float(s[1]) > float(sett[2]) - float(sett[1]):
			sett = s
	await _record("cobbles", folder, float(sett[1]) + 8.0, 23.5, 0, 9.0, 5.0)
	await _record("asphalt", folder, float(sett[2]) + 30.0, 23.5, 0, 9.0, 5.0)
	_check("nothing reaches the speakers", AudioServer.get_bus_volume_db(0) < -70.0)
	_check("the pass is windier than the forest at night", _db["pass_night"] > _db["forest_night"] + 5.0)
	_check("a stream is heard over the quiet of the night", _db["stream"] > _db["forest_night"] + 6.0)
	_check("night in the forest is quieter than day", _db["forest_night"] < _db["forest_day"] - 2.0)
	_check("a storm on the pass is loud", _db["pass_storm"] > _db["pass_day"] + 8.0)
	_check("cobbles rumble", _db["cobbles"] > _db["asphalt"] + 6.0 and bells)
	print("PLACE RECORD %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
