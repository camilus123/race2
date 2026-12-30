extends Node
## Checks the sound, the manual gearbox, the buttons-and-keys screen and the on-screen keyboard:
##   godot --headless --path . --fixed-fps 120 -- --sound-test [--car=<id>]
## Nothing here can say whether a sound is pleasant; it checks that every sound is there, loops
## where it should, and is played when and as loud as the game means it to be.

const LOOPS := ["engine_on_900", "engine_off_900", "engine_on_1300", "engine_off_1300", "engine_on_1800", "engine_off_1800",
	"engine_on_2500", "engine_off_2500", "engine_on_3400", "engine_off_3400", "engine_on_4500", "engine_off_4500",
	"engine_on_5800", "engine_off_5800", "engine_on_7000", "engine_off_7000", "engine_limiter", "turbo", "tyre_roll", "tyre_wet", "tyre_squeal",
	"tyre_skid", "tyre_loose", "air_rush", "scrape", "traffic_car", "rain_bed", "rain_drum", "rain_drops_light", "rain_drops_heavy",
	"wind_low", "wind_howl", "splash_rush", "surf", "crickets", "wind_height", "wind_trees", "stream", "tyre_sett",
	"city_hum", "city_wash", "rain_roofs", "tunnel_air"]
const SHOTS := ["blowoff", "shift", "backfire_1", "backfire_2", "backfire_3", "thump", "crash_1", "crash_2", "crash_3", "glass", "horn",
	"thunder_near_1", "thunder_near_2", "thunder_near_3", "thunder_mid_1", "thunder_mid_2", "thunder_mid_3", "thunder_far_1",
	"thunder_far_2", "thunder_far_3", "splash_hit_1", "splash_hit_2", "splash_hit_3", "gull_1", "gull_2", "gull_3", "bird_1", "bird_2",
	"bird_3", "bird_4", "ui_move", "ui_tick", "ui_accept", "ui_back", "count_beep", "count_go", "split_ahead", "split_behind",
	"split_plain", "finish", "record", "wood_1", "wood_2", "wood_3", "wood_4", "wood_5", "drum", "chough_1", "chough_2",
	"cowbell_1", "cowbell_2", "cowbell_3", "cowbell_4", "church_bell", "train_1", "train_2", "train_horn", "siren_far", "horn_far_1", "horn_far_2",
	"sparrow_1", "sparrow_2", "sparrow_3", "pigeon_1", "pigeon_2", "crow_1", "crow_2"]

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s%s" % ["ok" if ok else "FAIL", what, (": " + detail) if detail != "" else ""])


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var a: CarAudio = main.car_audio
	c.scripted = true
	var d := car.def
	var gears := d.gear_ratios.size()
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))

	# --- the files
	var short := 0
	var seconds := 0.0
	for s: String in LOOPS:
		var w: AudioStreamWAV = Sounds.stream(s, true)
		if w == null or w.loop_mode != AudioStreamWAV.LOOP_FORWARD or w.get_length() < 0.9:
			short += 1
		elif w != null:
			seconds += w.get_length()
	for s: String in SHOTS:
		var w: AudioStreamWAV = Sounds.stream(s)
		if w == null or w.get_length() < 0.03:
			short += 1
		elif w != null:
			seconds += w.get_length()
	_check("all %d sounds are there, %d of them loops" % [LOOPS.size() + SHOTS.size(), LOOPS.size()], short == 0 and Sounds.missing.is_empty(),
			"%.0f s of sound, missing %s" % [seconds, str(Sounds.missing)])
	var stereo: AudioStreamWAV = Sounds.stream("rain_bed", true)
	_check("weather is in stereo, the car in mono", stereo.stereo and not (Sounds.stream("engine_on_2500", true) as AudioStreamWAV).stereo)

	if not d.sound.is_empty():
		var folder := "engines/%s/" % d.sound["voice"]
		var wrong := 0
		var own: Array[String] = []
		for rpm in a.rpms:
			own.append(folder + "engine_on_%d" % int(rpm))
			own.append(folder + "engine_off_%d" % int(rpm))
		if not d.electric:
			own.append(folder + "engine_limiter")
		for s in own:
			var f: AudioStreamWAV = Sounds.stream(s, true)
			if f == null or f.stereo or f.loop_mode != AudioStreamWAV.LOOP_FORWARD or f.get_length() < 1.9 or f.data == (Sounds.stream("engine_on_2500", true) as AudioStreamWAV).data:
				wrong += 1
		_check("it has an engine sound of its own, %d loops" % own.size(), wrong == 0 and Sounds.missing.is_empty(), "%d wrong, missing %s" % [wrong, str(Sounds.missing)])
		_check("a turbo is heard only if it has one", a.turbo.is_empty() == not d.sound.has("turbo") and (d.boost_share == 0.0 or not a.turbo.is_empty()))

	# --- the engine
	var even := true
	var tuned := true
	for rpm in range(900, maxi(7000, int(d.redline_rpm)) + 1, 50):
		var w := CarAudio.mix_for(float(rpm), a.rpms)
		var sum := 0.0
		var most := 0
		for i in w.size():
			sum += w[i]
			if w[i] > w[most]:
				most = i
		even = even and absf(sum - 1.0) < 0.001
		var pitch: float = rpm / a.rpms[most]
		tuned = tuned and (d.electric or pitch > 0.8 and pitch < 1.25)
	_check("at every engine speed the layers add up to the same loudness, none tuned more than a fifth away", even and tuned)
	await _wait(1.0)
	var idle_db := a.engine_db
	var idle_layers := a.layers
	if d.electric:
		_check("standing still: hardly a sound from the motors", idle_db < -35.0, "%.1f dB" % idle_db)
	else:
		_check("idling: the engine is heard, quietly, coasting", idle_db > -30.0 and idle_db < -12.0 and a.load < 0.05, "%.1f dB, %d layers" % [idle_db, idle_layers])
	c.throttle = 1.0
	var most_layers := 0
	var most_boost := 0.0
	var loudest := -80.0
	var shifts_before := int(Sounds.played.get("shift", 0))
	var ran := 0
	# Slower cars need longer for two gear changes, and none is looked at in the middle of one.
	while ran < 7 * 120 or not d.sound.is_empty() and ran < 25 * 120 and (car.gear < mini(3, gears) or a.load < 0.95 or not a.turbo.is_empty() and a.boost < 0.9):
		ran += 1
		await get_tree().physics_frame
		most_layers = maxi(most_layers, a.layers)
		most_boost = maxf(most_boost, a.boost)
		loudest = maxf(loudest, a.engine_db)
	_check("flat out: louder, pulling, never more than four engine layers at once", loudest > idle_db + 6.0 and a.load > 0.9 and most_layers <= 4,
			"%.1f dB against %.1f, most layers %d" % [loudest, idle_db, most_layers])
	if a.turbo.is_empty():
		_check("no turbo is heard where there is none", most_boost == 0.0 and a._turbo == null)
	else:
		_check("the turbo spins up", most_boost > 0.85, "%.2f" % most_boost)
	if gears == 1:
		_check("one gear: no gear change is heard", int(Sounds.played.get("shift", 0)) == shifts_before and car.gear == 1)
	else:
		_check("gear changes are heard", int(Sounds.played.get("shift", 0)) - shifts_before >= 2 and car.gear >= 3, "%d by gear %d" % [int(Sounds.played.get("shift", 0)) - shifts_before, car.gear])
	_check("tyres and air are heard at speed", a.roll_db > -30.0, "roll %.1f dB at %.0f km/h" % [a.roll_db, car.speed_kmh()])
	var sighs := int(Sounds.played.get("blowoff", 0))
	c.throttle = 0.0
	await _wait(0.6)
	if a.turbo.is_empty():
		_check("lifting off lets no air go", int(Sounds.played.get("blowoff", 0)) == sighs)
	else:
		_check("lifting off with the turbo spinning lets the air go, once", int(Sounds.played.get("blowoff", 0)) == sighs + 1 and a.boost < 0.3, "boost now %.2f" % a.boost)

	# --- tyres
	c.steer = 1.0
	c.handbrake = true
	var sang := -80.0
	for i in 150:
		await get_tree().physics_frame
		sang = maxf(sang, a.squeal_db)
	_check("a handbrake turn on a dry road makes the tyres sing", sang > -25.0, "%.1f dB" % sang)
	c.steer = 0.0
	c.handbrake = false
	c.brake = 1.0
	await _wait(5.0)
	c.brake = 0.0
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))
	await _wait(0.5)
	main.weather.set_process(false)     # keeps the road as wet as this test says
	main.weather.wetness = 1.0
	c.throttle = 1.0
	await _wait(5.0)
	c.throttle = 0.0
	c.steer = 1.0
	c.handbrake = true
	var wet_sang := -80.0
	for i in 150:
		await get_tree().physics_frame
		wet_sang = maxf(wet_sang, a.squeal_db)
	_check("on a soaked road they hardly do", wet_sang < sang - 10.0, "%.1f dB" % wet_sang)
	c.steer = 0.0
	c.handbrake = false
	main.weather.wetness = 0.0
	main.weather.set_process(true)

	# --- weather
	var w: Weather = main.weather
	var got := {}
	for r: float in [0.0, 0.08, 0.45, 1.0]:
		w.rain = r
		w._sounds(0.1, car.global_position)
		got[r] = w.sound_levels.duplicate()
	_check("no rain, no rain sound", got[0.0]["bed"] <= -80.0 and got[0.0]["taps"] <= -80.0 and got[0.0]["drum"] <= -80.0)
	_check("a drizzle is single drops more than hiss", got[0.08]["taps"] > got[0.08]["bed"] and got[0.08]["drum"] <= -80.0, "drops %.0f dB, hiss %.0f dB" % [got[0.08]["taps"], got[0.08]["bed"]])
	_check("rain hisses, heavy rain also drums", got[0.45]["bed"] > got[0.08]["bed"] and got[1.0]["bed"] > got[0.45]["bed"] and got[1.0]["drum"] > -15.0 and got[0.45]["drum"] < -35.0,
			"hiss %.0f, %.0f, %.0f dB; drumming %.0f then %.0f dB" % [got[0.08]["bed"], got[0.45]["bed"], got[1.0]["bed"], got[0.45]["drum"], got[1.0]["drum"]])
	w.rain = 0.0
	var winds := {}
	for speed: float in [3.0, 12.0, 21.0]:
		w.wind.speed = speed
		# The loudest of a dozen places: wind comes in gusts, and one place may lie in a lull.
		winds[speed] = {"wind": -80.0, "howl": -80.0}
		for place in 12:
			for i in 80:
				w._sounds(0.1, Vector3(300.0, 0.3, 1900.0 - 60.0 * place))
			for part: String in winds[speed]:
				winds[speed][part] = maxf(winds[speed][part], w.sound_levels[part])
	_check("a breeze is faint, a gale roars and howls", winds[3.0]["wind"] < -30.0 and winds[21.0]["wind"] > -15.0 and winds[21.0]["howl"] > winds[12.0]["howl"] + 8.0 and winds[3.0]["howl"] < -55.0,
			"body %.0f, %.0f, %.0f dB; howl %.0f, %.0f, %.0f dB" % [winds[3.0]["wind"], winds[12.0]["wind"], winds[21.0]["wind"], winds[3.0]["howl"], winds[12.0]["howl"], winds[21.0]["howl"]])
	w.wind.speed = 3.0
	var l: Lightning = w.lightning
	var near := l.thunder_for(900.0, 0)
	var mid := l.thunder_for(3000.0, 1)
	var far := l.thunder_for(7000.0, 2)
	_check("thunder: a crack when close, a roll further off, a rumble from far away, each fainter",
			String(near[0]).begins_with("thunder_near") and String(mid[0]).begins_with("thunder_mid") and String(far[0]).begins_with("thunder_far") and near[1] > mid[1] and mid[1] > far[1],
			"%s %.1f dB, %s %.1f dB, %s %.1f dB" % [near[0], near[1], mid[0], mid[1], far[0], far[1]])

	# --- the place, the traffic, the mixer
	_check("the sea is loud by the shore and all but gone high above it", Ambience.surf_db(5.0, 3.0, 0.0) > -15.0 and Ambience.surf_db(250.0, 3.0, 0.0) < -44.0 and Ambience.surf_db(5.0, 3.0, 60.0) < Ambience.surf_db(5.0, 3.0, 0.0))
	_check("mountain wind grows with height, with bare ground and with the weather", MountainSounds.wind_db(1.0, 1.0, 3.0, 0.0) > MountainSounds.wind_db(0.1, 0.0, 3.0, 0.0) + 12.0 and MountainSounds.wind_db(1.0, 1.0, 3.0, 0.0) > MountainSounds.wind_db(1.0, 0.0, 3.0, 0.0) + 6.0 and MountainSounds.wind_db(1.0, 1.0, 19.0, 0.0) > MountainSounds.wind_db(1.0, 1.0, 3.0, 0.0) + 6.0)
	_check("the hum of a town is louder among houses and by day, and quiet under snow", CitySounds.hum_db(1.0, 1.0, 0.0, 0.0) > CitySounds.hum_db(0.0, 1.0, 0.0, 0.0) + 8.0 and CitySounds.hum_db(1.0, CitySounds.awake(12.0), 0.0, 0.0) > CitySounds.hum_db(1.0, CitySounds.awake(2.0), 0.0, 0.0) + 6.0 and CitySounds.hum_db(1.0, 1.0, 1.0, 0.0) < CitySounds.hum_db(1.0, 1.0, 0.0, 0.0) - 5.0)
	_check("a near house front answers louder than a far one, and none not at all", Echoes.answer(10.0) > Echoes.answer(20.0) * 1.5 and Echoes.answer(0.0) == 0.0 and Echoes.answer(33.0) == 0.0)
	var room := AudioServer.get_bus_index(Echoes.NAME)
	var plain := room < 0 and AudioServer.get_bus_send(AudioServer.get_bus_index("Engine")) == &"Master" and AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Weather")) == 0
	_check("echoes are in the mixer only on a track that has something to echo from", plain == (main.echoes == null))
	var coming := TrafficAudio.doppler(Vector3(0, 0, 25), Vector3(0, 0, -25), Vector3(0, 0, 100))
	var going := TrafficAudio.doppler(Vector3(0, 0, 25), Vector3(0, 0, -25), Vector3(0, 0, -100))
	_check("a car coming the other way sounds higher, then lower once past", coming > 1.1 and going < 0.9, "%.2f then %.2f of its pitch" % [coming, going])
	Save.settings["engine_volume"] = 0.5
	Save.settings["weather_volume"] = 0.0
	Save.apply_settings()
	var e_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Engine"))
	var w_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Weather"))
	_check("each volume setting moves its own part of the mix", absf(e_db + 6.02) < 0.1 and w_db < -70.0 and absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Effects"))) < 0.1, "engine %.1f dB, weather %.0f dB" % [e_db, w_db])
	Save.settings["engine_volume"] = 1.0
	Save.settings["weather_volume"] = 1.0
	Save.apply_settings()

	# --- the manual gearbox
	c.brake = 1.0
	await _wait(6.0 if d.sound.is_empty() else 12.0)
	c.brake = 0.0
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(300, 0.3, 1900)))
	car.manual = true
	Save.settings["manual_gears"] = true
	await _wait(0.5)
	c.throttle = 1.0
	await _wait(6.0)
	var first_top := car.speed_kmh()
	if d.electric:
		_check("manual: there is one gear, and nothing to run into", car.gear == 1 and a.limiting < 0.01 and a._limiter == null, "%.0f km/h" % first_top)
	else:
		_check("manual: it stays in first against the limiter", car.gear == 1 and car.rpm > car.def.redline_rpm - 150.0, "gear %d, %.0f rpm, %.0f km/h" % [car.gear, car.rpm, first_top])
	_check("and the limiter is heard" if not d.electric else "nor is a limiter heard", a.limiting > 0.99 if not d.electric else a.limiting < 0.01)
	c.shift = 1
	await _wait(0.5)
	c.shift = 1
	await _wait(3.0 if d.sound.is_empty() else 9.0)
	_check("changing up twice gives third and more speed" if gears > 1 else "asking for more gears changes nothing", car.gear == mini(3, gears) and car.speed_kmh() > first_top + 20.0, "gear %d, %.0f km/h" % [car.gear, car.speed_kmh()])
	c.shift = 1
	await _wait(0.5)
	c.shift = 1
	await _wait(6.0)
	# As fast as top gear goes; not every car has the power to stay there.
	var fast := 67.4
	if not d.figures.is_empty():
		fast = d.redline_rpm / 60.0 * TAU * d.drive_radius / d.ratio(gears) + 0.3
	car.gear = gears
	car.linear_velocity = car.linear_velocity.normalized() * fast
	var burst := 0.0
	for i in 180:
		if not d.figures.is_empty():
			car.linear_velocity = car.linear_velocity.normalized() * maxf(car.linear_velocity.length(), fast)
		await get_tree().physics_frame
		burst = maxf(burst, a.limiting) if i > 20 else 0.0
	_check("flat out in top gear the engine is held smoothly, not cut in bursts", car.gear == gears and (car.rpm > car.def.redline_rpm - 60.0 or d.electric) and burst < 0.01, "%.0f rpm, %.0f km/h" % [car.rpm, car.speed_kmh()])
	c.shift = -1
	await _wait(0.3)
	c.shift = -1
	await _wait(0.3)
	c.shift = -1
	await _wait(0.3)
	_check("a change down that would over-rev the engine is refused" if gears > 1 else "changing down does nothing at speed", car.gear >= mini(3, gears) and (gears == 1 or car.refused < 1.0) and car.rpm < car.def.redline_rpm + 50.0, "gear %d at %.0f km/h, %.0f rpm" % [car.gear, car.speed_kmh(), car.rpm])
	c.throttle = 0.0
	c.brake = 1.0
	await _wait(7.0 if d.sound.is_empty() else 14.0)
	_check("braking to a stop does not select reverse", car.gear >= 1 and absf(car.forward_speed) < 0.5, "gear %d" % car.gear)
	for i in 6 if d.sound.is_empty() else 12:
		if car.gear == -1:
			break
		c.shift = -1
		await _wait(0.3)
	c.brake = 0.0
	c.throttle = 1.0
	await _wait(2.0)
	_check("down from first at a standstill is reverse, and the throttle then backs the car up", car.gear == -1 and car.forward_speed < -3.0, "gear %d, %.1f m/s" % [car.gear, car.forward_speed])
	c.throttle = 0.0
	car.manual = false
	Save.settings["manual_gears"] = false

	# --- buttons and keys
	var before_brake := InputSetup.key_text("brake")
	InputSetup.rebind("handbrake", {"keys": ["H"]})
	var e := InputEventKey.new()
	e.physical_keycode = KEY_H
	e.pressed = true
	_check("an action can be put on another key", InputMap.event_is_action(e, "handbrake") and InputSetup.key_text("handbrake") == "H")
	var s_key := InputEventKey.new()
	s_key.physical_keycode = KEY_S
	s_key.pressed = true
	InputSetup.rebind("handbrake", InputSetup.describe(s_key))
	_check("taking a key that is in use swaps the two", InputMap.event_is_action(s_key, "handbrake") and not InputMap.event_is_action(s_key, "brake") and InputMap.event_is_action(e, "brake"),
			"handbrake on %s, brake on %s (was %s)" % [InputSetup.key_text("handbrake"), InputSetup.key_text("brake"), before_brake])
	var trig := InputEventJoypadMotion.new()
	trig.axis = JOY_AXIS_TRIGGER_LEFT
	trig.axis_value = 1.0
	InputSetup.rebind("throttle", InputSetup.describe(trig))
	_check("the same on the pad: throttle onto LT puts the brake on RT", InputSetup.pad_text("throttle") == "LT" and InputSetup.pad_text("brake") == "RT")
	var every := true
	for pair: Array in InputSetup.ACTIONS:
		every = every and InputSetup.key_text(pair[0]) != "-" and InputSetup.pad_text(pair[0]) != "-"
	_check("nothing is left without a key or a button", every)
	# Through the screen itself, as a player would.
	var menu: GameMenu = main.menu
	InputSetup.reset_bindings()
	menu.show_screen("bindings")
	await get_tree().process_frame
	for cell: Array in menu._bind_buttons:
		if cell[0] == "look_back" and not cell[1]:
			(cell[2] as Button).pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	var k := InputEventKey.new()
	k.physical_keycode = KEY_L
	k.keycode = KEY_L
	k.pressed = true
	Input.parse_input_event(k)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("the Buttons and keys screen takes the next key pressed and saves it", InputSetup.key_text("look_back") == "L" and (Save.settings["bindings"] as Dictionary).has("look_back") and menu._capture.is_empty(),
			"look back on %s" % InputSetup.key_text("look_back"))
	Save.settings["bindings"] = InputSetup.reset_bindings().duplicate(true)
	_check("and Back to the defaults undoes it all", InputSetup.key_text("look_back") == "B" and InputSetup.pad_text("throttle") == "RT")

	# --- the on-screen keyboard
	var result := [""]
	menu.open_keyboard("AB", "settings", func(v: String) -> void: result[0] = v)
	await get_tree().process_frame
	await get_tree().process_frame
	var vp := get_viewport()
	var q := vp.gui_get_focus_owner()
	var down := InputEventJoypadButton.new()
	down.button_index = JOY_BUTTON_DPAD_DOWN
	down.pressed = true
	Input.parse_input_event(down)
	await get_tree().process_frame
	await get_tree().process_frame
	var under := vp.gui_get_focus_owner()
	_check("the keyboard opens on Q, and down from it is A", q is Button and (q as Button).text == "Q" and under is Button and (under as Button).text == "A",
			"%s then %s" % [(q as Button).text if q is Button else str(q), (under as Button).text if under is Button else str(under)])
	menu._kb_type("C")
	menu._kb_type("D")
	menu._kb_type("<")
	for i in 20:
		menu._kb_type("X")
	menu._kb_finish()
	_check("typing, deleting and Done give the name back, twelve letters at most", result[0] == "ABCXXXXXXXXX" and menu.current == "settings", result[0])
	menu.show_screen("")

	print("SOUND TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
