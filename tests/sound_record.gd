extends Node
## Records what the player hears, as the mixer puts it out, to listen to or to measure:
##   godot --display-driver headless --audio-driver WASAPI --path . --max-fps 120 -- --sound-record=<folder>
## In real time and without a window. The speakers stay silent: the recording is taken before the
## master volume, which is at nothing. Plain --headless is no use here: its stand-in for a sound
## card works in steps of about a tenth of a second, so quick changes come out wrong.
## Writes a .wav and a .csv (time, rpm, km/h, gear, throttle, how far the engine
## layers are out of step in engine cycles, how many of them sound) for each of:
##   limiter    first gear, manual, held against the rev limiter, then lifted off
##   top_speed  the highest gear it reaches it in, flat out, up to the most the car will do and held there
##   gears      from a standstill up through the gears
##   lift       then off the throttle, on it for two seconds, and off again

var main: Node
var folder := ""
var _tap: AudioEffectRecord
var _log: PackedStringArray = []
var _clock := 0.0
var _on := false
var _worst := 0.0


func _ready() -> void:
	_run.call_deferred()


func _process(dt: float) -> void:
	if _on:
		var car: Car = main.car
		_worst = maxf(_worst, main.car_audio.out_of_step)
		_clock += dt
		_log.append("%.4f,%.1f,%.1f,%d,%.2f,%.3f,%d" % [_clock, car.rpm, car.speed_kmh(), car.gear, car.throttle_now, main.car_audio.out_of_step, main.car_audio.layers])


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _start() -> void:
	_log = ["t,rpm,kmh,gear,throttle,step,layers"]
	_clock = 0.0
	_on = true
	_tap.set_recording_active(true)


func _stop(what: String) -> void:
	_on = false
	_tap.set_recording_active(false)
	var wav := _tap.get_recording()
	var err := wav.save_to_wav(folder.path_join(what + ".wav"))
	var f := FileAccess.open(folder.path_join(what + ".csv"), FileAccess.WRITE)
	f.store_string("\n".join(_log) + "\n")
	print("  %s: %.1f s, %s" % [what, wav.get_length(), error_string(err)])


## Puts the car down at the start of the plane, moving at `speed` m/s in `gear`.
func _place(speed: float, gear: int, manual: bool) -> void:
	var car: Car = main.car
	Save.settings["manual_gears"] = manual
	car.manual = manual
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))
	await _wait(0.5)
	car.linear_velocity = Vector3(0, 0, -speed)
	car.gear = gear


func _run() -> void:
	var c: CarInput = main.controls
	c.scripted = true
	DirAccess.make_dir_recursive_absolute(folder)
	seed(1)
	print("  sound card: %s, master volume %.0f dB" % [AudioServer.get_driver_name(), AudioServer.get_bus_volume_db(0)])
	_tap = AudioEffectRecord.new()
	_tap.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, _tap)      # last on the Master bus: after the limiter
	await _wait(1.0)

	await _place(0.0, 1, true)
	_start()
	c.throttle = 1.0
	await _wait(6.0)
	c.throttle = 0.0
	await _wait(1.0)
	_stop("limiter")

	var d: CarDefinition = main.car.def
	if d.figures.is_empty():
		await _place(64.0, 5, true)
	else:
		# Another car: from a little under its own top speed, in the gear its gearbox would be in there.
		var fast := float(d.figures["top"]) / 3.6 * 0.95
		var g := 1
		while g < d.gear_ratios.size() and fast / (TAU * d.drive_radius) * 60.0 * d.ratio(g) > d.shift_up_rpm:
			g += 1
		await _place(fast, g, true)
	c.throttle = 1.0
	_start()
	await _wait(14.0)
	_stop("top_speed")

	await _place(0.0, 1, false)
	c.throttle = 0.0
	await _wait(0.5)
	_start()
	c.throttle = 1.0
	await _wait(14.0)
	_stop("gears")
	_start()
	c.throttle = 0.0
	await _wait(3.0)
	c.throttle = 1.0
	await _wait(2.0)
	c.throttle = 0.0
	await _wait(2.0)
	_stop("lift")
	# Out of step the layers cancel parts of each other. Only real time can tell, so it is checked here.
	var ok: bool = _worst < 0.06 or main.car.def.electric      # motors have no cycle to be in step with
	print("  [%s] the engine layers keep in step: at worst %.3f of an engine cycle apart" % ["ok" if ok else "FAIL", _worst])
	get_tree().quit(0 if ok else 1)
