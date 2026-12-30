extends Node
## Chooses cars in the main menu with a gamepad, the keyboard and the mouse, paints them, sets times with them in
## all sorts of order, and checks that nothing is mixed up, that a save from before there was a choice is left as it
## was, and that a car changed in the menu is in everything the same as one the game was started with:
##   godot --headless --path . --fixed-fps 60 -- --car-choice-test
## With --offscreen instead of --headless it also says how long each change took and held up the picture, and looks at the
## smoothing (MSAA) of every view with a world in it. --only-pick stops after that.
## It lives beside the game's scene, because that scene is loaded again for each track.

const OLD_PAINT := "#12b5c9"
const ORDER := [0, 5, 2, 7, 1, 4, 3, 6]

var _failures := 0
var _drawn := DisplayServer.get_name() != "headless"
var _args := {}
var _dropped := 0.0               # and how far it has moved up or down since
var _first_y := 0.0               # how high the car stood in the first picture it was there


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _main() -> Node:
	return get_tree().current_scene


func _focus() -> Button:
	return get_viewport().gui_get_focus_owner() as Button


func _frames(n: int) -> void:
	for k in n:
		await get_tree().process_frame


func _send(e: InputEvent) -> void:
	Input.parse_input_event(e)
	await _frames(2)


func _press(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = down
		await _send(e)


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		await _send(e)


func _mouse(b: Control, click: bool) -> void:
	var at := get_viewport().get_screen_transform() * b.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	move.relative = Vector2(3, 0)
	await _send(move)
	for down: bool in ([true, false] if click else []):
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		await _send(e)


## Walks down until the focused button says this.
func _go_to(text: String, key := false) -> bool:
	for k in 24:
		if _focus() != null and _focus().text.begins_with(text):
			return true
		if key:
			await _key(KEY_DOWN)
		else:
			await _press(JOY_BUTTON_DPAD_DOWN)
	return false


func _in_file() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(Save.dir + "settings.json"))


## Waits until that car stands behind the menu. The longest picture and the whole wait, in milliseconds.
func _seen(id: String) -> Array:
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0.0
	while _main().car.def.id != id and Time.get_ticks_usec() - t0 < 20e6:
		await get_tree().process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
		last = Time.get_ticks_usec()
	var took := (last - t0) / 1000.0
	_first_y = _main().car.global_position.y
	_dropped = 0.0
	for k in 6:                       # drawing it for the first time comes after
		await get_tree().process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - last) / 1000.0)
		last = Time.get_ticks_usec()
		_dropped = maxf(_dropped, absf(_main().car.global_position.y - _first_y))
	return [worst, took]


func _engines() -> int:
	return _main().world.get_children().filter(func(n: Node) -> bool: return n is CarAudio and not n.is_queued_for_deletion()).size()


## Names of the cars whose models are in memory besides this one.
func _still_read(but: String) -> PackedStringArray:
	var out := PackedStringArray()
	for info: Dictionary in _main().garage.cars:
		if info["id"] != but and CarModel.is_known(Data.resolve("cars/%s/body.glb" % info["id"])):
			out.append(info["id"])
	return out


func _is_whole(car: Car) -> String:
	if car.visual.get_parent() != car or car.wheels.size() != 4:
		return "parts missing"
	for k in 4:
		if car.wheels[k].node != car.visual.wheel_nodes[k] or not car.wheels[k].node.is_inside_tree():
			return "a wheel of another car"
	var bodies := 0
	for child in car.get_children():
		bodies += 1 if child is CarVisual else 0
	return "" if bodies == 1 else "%d bodies" % bodies


## Everything about a car that has a plain value, to compare two.
func _values(car: Car) -> Dictionary:
	var out := {}
	for p: Dictionary in car.get_property_list():
		if p["name"] in ["global_position", "position", "global_transform", "transform", "rotation", "rotation_degrees", "global_rotation",
				"global_rotation_degrees", "quaternion", "basis", "global_basis", "linear_velocity", "angular_velocity", "forward_speed", "rpm", "name", "scale", "impact", "refused", "slip_intensity", "unique_name_in_owner"]:
			continue
		if p["type"] in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR3]:
			out[p["name"]] = car.get(p["name"])
	for k in car.wheels.size():
		out["wheel %d" % k] = [car.wheels[k].front, car.wheels[k].origin]
	out["box"] = [(car._shape.shape as BoxShape3D).size, car._shape.position, car.get_shape_owners().size()]
	out["friction"] = [car.physics_material_override.friction, car.physics_material_override.bounce]
	out["power"] = car._peak_power()
	return out


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		_args[arg.trim_prefix("--").get_slice("=", 0)] = arg.get_slice("=", 1)
	await _frames(20)
	await _picking()
	await _from_nothing()
	if _drawn:
		await _smoothing()
	if not _args.has("only-pick"):
		await _same_as_new()
		await _colours()
		await _times()
		if _args.has("car"):
			print("  not looked at with --car, which goes before what was saved: old saves, and choices that are gone")
		else:
			await _old_save()
			await _strange_cars()
	print("CAR CHOICE TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _picking() -> void:
	var m := _main()
	for k in 240:                     # the car the game starts with drops onto its wheels first, as it always has
		await get_tree().physics_frame
	var cars := Data.cars()
	_check("all eight cars are there", cars.size() >= 8, ", ".join(cars.map(func(c: Dictionary) -> String: return c["id"])))
	var started: String = _args.get("car", Save.FIRST_CAR)
	_check("the game starts with the right car", m.car_id == started and m.car.def.id == started, m.car.def.id)
	_check("--car is not remembered", Save.settings["car"] == Save.FIRST_CAR, Save.settings["car"])
	_check("no other car is read before anyone asks", m.garage.looks.size() == 1, "%d" % m.garage.looks.size())
	var found := await _go_to("Car:")
	await _press(JOY_BUTTON_A)
	_check("the Car screen opens with the pad", found and m.menu.current == "cars", m.menu.current)
	_check("it opens on the car one has", _focus() != null and _focus().text == m.car.def.display_name, str(_focus()))
	# Down through all of them, as fast as they come.
	var place := 0
	for k in cars.size():
		if cars[k]["id"] == started:
			place = k
	for k in cars.size() + 1:
		if k > 0:
			await _press(JOY_BUTTON_DPAD_DOWN)
			if _focus() != null and _focus().text == "Back":
				await _press(JOY_BUTTON_DPAD_DOWN)
		var info: Dictionary = cars[(place + k) % cars.size()]
		var id: String = info["id"]
		var said: Array = await _seen(id)
		var facts: Dictionary = m.menu._car_facts
		var measured: Dictionary = info["measured"]
		var told: bool = m.menu._car_name.text == info["name"] and m.menu._car_class.text.begins_with(info["class"]) \
				and facts["Power"].text.to_int() == roundi(CarDefinition.most_power(m.garage.definition(id).torque_curve)) \
				and facts["Weight"].text.to_int() == roundi(m.car.mass) and facts["Drive"].text != "" \
				and absf(facts["0-100 km/h"].text.to_float() - float(measured["zero_100"])) < 0.06 \
				and facts["Top speed"].text.to_int() == roundi(measured["top"])
		_check("%s stands behind the menu with its figures" % id, m.car.def.id == id and _is_whole(m.car) == "" and told,
				"%s; %s, %s, %s, %s, %s" % [_is_whole(m.car), facts["Power"].text, facts["Weight"].text, facts["Drive"].text, facts["0-100 km/h"].text, facts["Top speed"].text])
		print("CHANGE %s: seen after %.0f ms, longest picture %.1f ms" % [id, said[1], said[0]])
		var moved := _dropped
		for j in 30:
			await get_tree().physics_frame
			moved = maxf(moved, absf(m.car.global_position.y - _first_y))
		_check("%s stands still" % id, moved < (0.012 if m.track_world.track.id == "cormorant_coast" else 0.015), "moves %.1f mm" % (moved * 1000.0))
	_check("looking does not choose", m.car_id == started and Save.settings["car"] == Save.FIRST_CAR, Save.settings["car"])
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_DPAD_DOWN)
	await _press(JOY_BUTTON_B)
	await _seen(started)
	_check("B goes back, and to the car one had", m.menu.current == "main" and m.car.def.id == started and m.car_id == started, m.car.def.id)
	# Quicker than they can be read, and then into a race.
	await _go_to("Car:")
	await _press(JOY_BUTTON_A)
	await _go_to("Halden RS")
	await _press(JOY_BUTTON_A)
	await _seen("halden_rs")
	_check("A chooses it", m.menu.current == "main" and m.car_id == "halden_rs" and m.car.def.id == "halden_rs", "%s, %s" % [m.menu.current, m.car_id])
	_check("the choice is written down", _in_file().get("car") == "halden_rs", str(_in_file().get("car")))
	_check("the menu says so", m.menu._car_button.text.ends_with("Halden RS") and m.menu._subtitle.text.ends_with("Halden RS"), m.menu._subtitle.text)
	await _go_to("Car:", true)
	await _key(KEY_ENTER)
	_check("the Car screen opens with the keyboard", m.menu.current == "cars", m.menu.current)
	found = await _go_to("Falkner", true)
	await _key(KEY_ENTER)
	await _seen("falkner_turbo")
	_check("and Enter chooses", found and m.car_id == "falkner_turbo" and _in_file().get("car") == "falkner_turbo", m.car_id)
	await _mouse(m.menu._car_button, true)
	_check("the Car screen opens with the mouse", m.menu.current == "cars", m.menu.current)
	for k in cars.size():
		if cars[k]["id"] == "corsaire_16s":
			await _mouse(m.menu._car_buttons[k], false)
			await _seen("corsaire_16s")
			_check("the car under the mouse is shown", m.car.def.id == "corsaire_16s" and m.car_id == "falkner_turbo", m.car.def.id)
			_check("and lit, with its figures", _focus() == m.menu._car_buttons[k] and m.menu._car_name.text == cars[k]["name"], "%s, %s" % [_focus().text if _focus() != null else "nothing", m.menu._car_name.text])
			await _press(JOY_BUTTON_DPAD_DOWN)
			_check("the pad goes on from there while the mouse rests", _focus() != m.menu._car_buttons[k] and m.menu._car_name.text == cars[(k + 1) % cars.size()]["name"] and _focus().text == m.menu._car_name.text, "%s, %s" % [_focus().text, m.menu._car_name.text])
			await _mouse(m.menu._car_buttons[k], false)
			await _press(JOY_BUTTON_A)
			_check("A takes the car the mouse was moved to", m.car_id == "corsaire_16s", m.car_id)
			m.change_car("falkner_turbo")
			await _seen("falkner_turbo")
			await _mouse(m.menu._car_button, true)
			await _mouse(m.menu._car_buttons[k], true)
	await _seen("corsaire_16s")
	_check("and a click chooses", m.car_id == "corsaire_16s" and _in_file().get("car") == "corsaire_16s", m.car_id)
	m.start_race()
	await _frames(3)
	_check("the race is run in it", m.car.def.id == "corsaire_16s" and m.ghost.of_car == "corsaire_16s" and m.car_audio.of_car == "corsaire_16s"
			and _is_whole(m.car) == "", "%s, ghost %s, sound %s" % [m.car.def.id, m.ghost.of_car, m.car_audio.of_car])
	_check("the others are put away", m.garage.looks.size() == 1 and _still_read("corsaire_16s").is_empty(), "%d, still read: %s" % [m.garage.looks.size(), ", ".join(_still_read("corsaire_16s"))])
	_check("one engine is heard", _engines() == 1, "%d" % _engines())
	m._to_menu()
	await _frames(3)
	# A dented car is whole again when one comes back to it, and none is dented by another's knocks.
	m.car.visual.dent(Vector3(0.8, 0.6, 0.0), Vector3(-1, 0, 0), 0.2)
	var dented: bool = m.car.visual.damaged
	for id: String in ["halden_1600", "corsaire_16s"]:
		m.show_car(id)
		await _seen(id)
		_check("%s is whole after a change" % id, dented and not m.car.visual.damaged, "dented first: %s, now: %s" % [dented, m.car.visual.damaged])
	# The same on the list of tracks.
	m.menu.show_screen("tracks")
	await _frames(3)
	for k in m.menu._track_buttons.size():
		await _mouse(m.menu._track_buttons[k], false)
		_check("the track under the mouse is lit and described", _focus() == m.menu._track_buttons[k] and m.menu._track_name.text == _focus().text, m.menu._track_name.text)
	m.menu.show_screen("main")
	await _frames(3)


## Each car straight after the others have been put away: how long until it is seen, and how long the start of a race
## then takes with its sound and its ghost, against one more start without a change.
func _from_nothing() -> void:
	var m := _main()
	for info: Dictionary in m.garage.cars:
		var id: String = info["id"]
		m.garage.let_go(m.car.def.id)
		if m.car.def.id == id:
			m._put_in("saloon_t4" if id != "saloon_t4" else "halden_rs")
			m.garage.let_go(m.car.def.id)
		await _frames(10)
		m.show_car(id)
		var said: Array = await _seen(id)
		m.change_car(id)
		await _frames(10)
		var t := Time.get_ticks_usec()
		m.start_race()
		var first := (Time.get_ticks_usec() - t) / 1000.0
		await _frames(10)
		m._to_menu()
		await _frames(10)
		t = Time.get_ticks_usec()
		m.start_race()
		print("FRESH %s: seen after %.0f ms, longest picture %.1f ms; the race starts in %.0f ms, the next in %.0f ms" % [id, said[1], said[0], first, (Time.get_ticks_usec() - t) / 1000.0])
		_check("%s is there within a second" % id, said[1] < 1000.0 and first < 1000.0, "%.0f and %.0f ms" % [said[1], first])
		m._to_menu()
		await _frames(3)


## Every view that has the world in it must smooth its edges as the main one does, or everything in it is made ready
## twice, and the game stands still for that when it is first seen.
func _smoothing() -> void:
	var m := _main()
	Save.settings["upscaler"] = 0          # FSR 4 smooths by itself and turns this off
	var seen := {}
	for step in 3:
		Save.settings["gfx_msaa"] = step
		Save.settings["gfx_mirror"] = true
		Save.settings["weather"] = 3
		Save.apply_settings()
		Save.settings_changed.emit()
		m.menu.show_screen("cars")
		await _frames(12)
		var views := get_tree().root.find_children("*", "SubViewport", true, false)
		var wrong := PackedStringArray()
		var worlds := 0
		for v: SubViewport in views:
			if v.disable_3d or v.render_target_update_mode == SubViewport.UPDATE_DISABLED:
				continue
			worlds += 1
			if v.msaa_3d != get_tree().root.msaa_3d:
				wrong.append("%s has %d" % [v.get_path(), v.msaa_3d])
		seen[get_tree().root.msaa_3d] = true
		_check("views of the world smooth alike, setting %d" % step, wrong.is_empty() and worlds > 0, "%d views besides the main one, %d there. %s" % [worlds, get_tree().root.msaa_3d, ", ".join(wrong)])
	_check("the setting does something here", seen.size() == 3, str(seen.keys()))
	Save.settings["upscaler"] = Save.DEFAULTS["upscaler"]
	Save.settings["weather"] = 0
	Save.settings["gfx_mirror"] = false
	Save.apply_settings()
	Save.settings_changed.emit()
	m.menu.show_screen("main")
	await _frames(3)


## A car that was changed into, by way of all the others, against one straight from its file.
func _same_as_new() -> void:
	var m := _main()
	for info: Dictionary in m.garage.cars:
		for other: Dictionary in m.garage.cars:
			if other["id"] != info["id"]:
				m._put_in(other["id"])
		m._put_in(info["id"])
		var fresh := Car.new()
		m.world.add_child(fresh)
		fresh.setup(CarDefinition.load_car(info["id"]), m.controls)
		fresh.global_position = Vector3(0, -500, 0)
		fresh.reset_to(fresh.global_transform)
		m.car.reset_to(m.car.global_transform)
		var a := _values(m.car)
		var b := _values(fresh)
		var differs := PackedStringArray()
		for key: String in b:
			if a[key] != b[key]:
				differs.append("%s %s, new %s" % [key, a[key], b[key]])
		_check("%s is as it would be new" % info["id"], differs.is_empty() and b.size() > 40, "%d values. %s" % [b.size(), "; ".join(differs)])
		fresh.queue_free()
	m._put_in(m.car_id)
	await _frames(3)


func _paint_of(car: Car) -> String:
	return car.visual.paint_material.albedo_color.to_html(false)


func _colours() -> void:
	var m := _main()
	var picked := {}
	for info: Dictionary in m.garage.cars:
		m.change_car(info["id"])
		await _seen(info["id"])
		_check("%s comes in its own paint" % info["id"], _paint_of(m.car) == Color(info["paint"]).to_html(false), _paint_of(m.car))
		m.menu.show_screen("colour")
		await _frames(3)
		_check("opening its colours changes nothing", _paint_of(m.car) == Color(info["paint"]).to_html(false) and not Save.settings["paints"].has(info["id"]), str(Save.settings["paints"].get(info["id"])))
		_check("its colours are offered", m.menu._paint_grid.get_child_count() >= 8 and _focus() != null and _focus().get_parent() == m.menu._paint_grid, "%d" % m.menu._paint_grid.get_child_count())
		for k in 1 + picked.size() % 4:
			await _press(JOY_BUTTON_DPAD_RIGHT)
		picked[info["id"]] = _paint_of(m.car)
		_check("one of them is put on", picked[info["id"]] != Color(info["paint"]).to_html(false), picked[info["id"]])
		await _press(JOY_BUTTON_B)
	m.menu.show_screen("cars")
	await _frames(3)
	for info: Dictionary in m.garage.cars:
		m.show_car(info["id"])
		await _seen(info["id"])
		_check("%s keeps its colour" % info["id"], _paint_of(m.car) == picked[info["id"]] and _in_file()["paints"].get(info["id"]) == "#" + picked[info["id"]], "%s, %s in the file" % [_paint_of(m.car), _in_file()["paints"].get(info["id"])])
	m.menu.show_screen("main")
	_check("an older game finds the first car's", _in_file()["paint"] == "#" + picked[Save.FIRST_CAR], _in_file()["paint"])


## Times and ghosts with every car, in every kind of weather, on two tracks: first set in one order, then looked at
## in another.
func _times() -> void:
	var here: String = _main().track_world.track.id
	var there := "vrsic" if here != "vrsic" else "cormorant_coast"
	var set_with := {}
	var n := 0
	for track: String in [here, there]:
		await _go_track(track)
		for k: int in ORDER:
			for w: int in ([0, 3, 4] if k % 2 == 0 else [4, 0, 2]):
				var m := _main()
				var id: String = m.garage.cars[k]["id"]
				# The weather before the car, or after it.
				if n % 2 == 0:
					Save.set_setting("weather", w)
				m.change_car(id)
				Save.set_setting("weather", w)
				m.start_race()
				var fits: bool = m.race.reference_time <= 0.0 and m.ghost.frame_count() == 0
				_check("no time of another's before the first: %s, %s, weather %d" % [track, id, w], fits, "%.1f s, %d frames" % [m.race.reference_time, m.ghost.frame_count()])
				n += 1
				m.race.state = RaceSession.State.FINISHED
				m.race.time = 600.0 + n
				var run := PackedFloat32Array()
				for j in 30:
					run.append_array([float(n), 0.0, float(j), 0.0, 0.0, 0.0, 1.0])
				m.race.ghost_frames = run
				m._result_saved = false
				m._to_menu()
				set_with["%s %s %s" % [track, id, m.weather.board()]] = [n, _paint_of(m.car), w]
	_check("so many times were set", set_with.size() == 48 and Save.scores.size() == 48, "%d, %d in the file" % [set_with.size(), Save.scores.size()])
	var wrong := PackedStringArray()
	for track: String in [here, there]:
		await _go_track(track)
		for w: int in [3, 0, 4]:
			for k in 8:
				var m := _main()
				var id: String = m.garage.cars[(k * 3 + w) % 8]["id"]
				if k % 2 == 0:
					m.change_car(id)
					Save.set_setting("weather", w)
				else:
					Save.set_setting("weather", w)
					m.change_car(id)
				var its: Array = set_with["%s %s %s" % [track, id, m.weather.board()]]
				await _frames(2)
				var shown: String = (m.menu._boards[0].get_child(2) as Label).text if m.menu._boards[0].get_child_count() == 3 else "%d things" % m.menu._boards[0].get_child_count()
				m.start_race()
				var hue: float = m.ghost.tint.h - Color(its[1]).h
				var good: bool = shown == Save.format_time(600.0 + its[0]) and m.race.reference_time == 600.0 + its[0] and m.ghost.frame_count() == 30 \
						and m.ghost.frames[0] == float(its[0]) and m.ghost.of_car == id and m.car.def.id == id and (absf(hue) < 0.02 or Color(its[1]).s < 0.05)
				if not good:
					wrong.append("%s %s %d: menu %s, best %.0f, ghost %s of %s, for %d" % [track, id, w, shown, m.race.reference_time, m.ghost.frames[0] if m.ghost.frame_count() > 0 else -1.0, m.ghost.of_car, 600 + its[0]])
				m._to_menu()
	_check("each has its own time and ghost, with its body and colour", wrong.is_empty(), "48 looked at. " + "; ".join(wrong))


## Loads the track again, as the menu does.
func _go_track(id: String) -> void:
	var before := _main()
	if before.track_world.track.id == id:
		return
	var car: String = before.car_id
	Save.settings["car"] = "halden_1600" if car != "halden_1600" else "halden_rs"      # as after a start with --car
	before.change_track(id)
	await _new_scene(before)
	Save.settings["car"] = car
	_check("the car comes along to the other track", _main().car_id == car and _main().car.def.id == car, _main().car_id)


func _new_scene(before: Node) -> void:
	for k in 1200:
		await get_tree().process_frame
		if is_instance_valid(_main()) and _main() != before and _main().get("menu") != null and _main().menu.current != "":
			break
	await _frames(20)


## The whole game again, with whatever is in the save folder now.
func _again() -> void:
	var before := _main()
	Save.settings = Save.DEFAULTS.duplicate(true)
	Save.scores = {}
	Save.load_all()
	before._next_car = ""
	before._next_track = before.track_world.track.id
	get_tree().reload_current_scene.call_deferred()
	await _new_scene(before)


func _old_save() -> void:
	# As the game wrote it before there was a choice of car.
	Save.use_test_dir()
	var track: String = _main().track_world.track.id
	var old := {"player_name": "MADEUP", "track": track, "paint": OLD_PAINT, "fullscreen": false, "vsync": false, "max_fps": 120, "quality": 2,
			"gfx_shadows": 2, "gfx_car_lights": true, "gfx_reflect": true, "weather": 0, "start_time": 17.5, "wind": 0.4, "ghost": true, "units_mph": true, "manual_gears": true}
	_write("settings.json", JSON.stringify(old))
	var boards := {track + "|saloon_t4": [{"name": "MADEUP", "time": 521.5, "splits": [100.0, 200.0], "date": "2026-12-01"}],
			track + "|saloon_t4_wet": [{"name": "MADEUP", "time": 577.25, "splits": [], "date": "2026-12-02"}]}
	_write("scores.json", JSON.stringify({"version": 1, "boards": boards}))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Save.dir + "ghosts"))
	var files := {}
	for name_: String in ["saloon_t4", "saloon_t4_wet"]:
		var run := PackedFloat32Array()
		for j in 40:
			run.append_array([7.0, 0.0, float(j), 0.0, 0.0, 0.0, 1.0])
		var path := Save.dir + "ghosts/%s_%s.ghost" % [track, name_]
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_var(run)
		f.close()
		files[path] = FileAccess.get_md5(path)
	await _again()
	var m := _main()
	_check("an old save starts with the first car in its colour", m.car.def.id == Save.FIRST_CAR and _paint_of(m.car) == OLD_PAINT.trim_prefix("#"), "%s, %s" % [m.car.def.id, _paint_of(m.car)])
	m.start_race()
	_check("its time and ghost are there, the ghost as pale blue as ever", m.race.reference_time == 521.5 and m.ghost.frame_count() == 40 and m.ghost.tint == GhostCar.PALE, "%.1f, %d frames, %s" % [m.race.reference_time, m.ghost.frame_count(), m.ghost.tint])
	m._to_menu()
	# Other cars are painted and raced, and then all is loaded once more.
	for id: String in ["vesari_quaranta", "corsaire_mistral"]:
		m.change_car(id)
		await _seen(id)
		m.menu.show_screen("colour")
		await _frames(3)
		await _press(JOY_BUTTON_DPAD_RIGHT)
		await _press(JOY_BUTTON_B)
		m.start_race()
		m.race.state = RaceSession.State.FINISHED
		m.race.time = 500.0
		m.menu._name_edit.text = "MADEUP"
		m.race.ghost_frames = PackedFloat32Array([1, 2, 3, 0, 0, 0, 1])
		m._result_saved = false
		m._to_menu()
	m.change_car("vesari_quaranta")
	await _again()
	m = _main()
	_check("the chosen car is there at the next start", m.car.def.id == "vesari_quaranta" and m.car_id == "vesari_quaranta" and m.menu._car_button.text.ends_with("Vesari Quaranta"), m.car.def.id)
	_check("in the colour it was given", _paint_of(m.car) != m.car.def.paint.to_html(false), _paint_of(m.car))
	m.change_car(Save.FIRST_CAR)
	await _seen(Save.FIRST_CAR)
	_check("the first car still has its colour", _paint_of(m.car) == OLD_PAINT.trim_prefix("#") and Color(_in_file()["paint"]) == Color(OLD_PAINT), _paint_of(m.car))
	var changed := PackedStringArray()
	for key: String in old:
		if _in_file().get(key) != old[key] and not (old[key] is int and float(_in_file().get(key, -1)) == float(old[key])):
			changed.append("%s %s" % [key, _in_file().get(key)])
	for key: String in boards:
		if JSON.stringify(Save.scores.get(key)) != JSON.stringify(JSON.parse_string(JSON.stringify(boards[key]))):
			changed.append(key)
	for path: String in files:
		if FileAccess.get_md5(path) != files[path]:
			changed.append(path)
	_check("no old setting, time or ghost has changed", changed.is_empty(), "%d settings, %d boards, %d ghosts. %s" % [old.size(), boards.size(), files.size(), ", ".join(changed)])
	# Nonsense in the file.
	var bad: Dictionary = _in_file()
	bad["paints"] = {"saloon_t4": "#00ff00", "halden_rs": "mauve", "falkner_turbo": 7}
	_write("settings.json", JSON.stringify(bad))
	await _again()
	m = _main()
	_check("colours that are none are left out", Save.settings["paints"].size() == 1 and _paint_of(m.car) == "00ff00", str(Save.settings["paints"]))
	# Off at once in a car that has not been read yet.
	_check("only the car that is driven has been read", m.garage.looks.size() == 1, "%d" % m.garage.looks.size())
	m.change_car("velebit_burja")
	m.start_race()
	_check("one can start before the car has been seen", m.car.def.id == "velebit_burja" and m.ghost.of_car == "velebit_burja" and _is_whole(m.car) == "", m.car.def.id)
	m._to_menu()


func _write(file: String, text: String) -> void:
	var f := FileAccess.open(Save.dir + file, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Cars from the mods folder, good and bad, and a choice that is no longer there.
func _strange_cars() -> void:
	Data.mods_at = ProjectSettings.globalize_path(Save.dir + "mods")
	var good: Dictionary = Data.load_json("cars/halden_1600/car.json")
	good["name"] = "Made-up Mod"
	good["paint"] = "#336699"
	good.erase("measured")
	good.erase("class")
	var broken := good.duplicate(true)
	broken["engine"] = "none"
	var wrong_sort := good.duplicate(true)
	wrong_sort["body"]["mass"] = "heavy"
	for pair: Array in [["mod_car", JSON.stringify(good)], ["mod_wet", JSON.stringify(good)], ["mod_text", "this is no car {"], ["mod_engine", JSON.stringify(broken)], ["mod_mass", JSON.stringify(wrong_sort)]]:
		_write_car(pair[0], pair[1])
	await _again()
	var m := _main()
	var ids: Array = m.garage.cars.map(func(c: Dictionary) -> String: return c["id"])
	_check("a mod's car is on the list and the broken ones are not", ids.size() == 9 and ids.has("mod_car"), ", ".join(ids))
	await _go_to("Car:")
	await _press(JOY_BUTTON_A)
	var found := await _go_to("Made-up Mod")
	await _seen("mod_car")
	_check("it is shown, and says what is not known", found and m.car.def.id == "mod_car" and _is_whole(m.car) == "" and m.menu._car_facts["Top speed"].text == "not measured", m.menu._car_facts["Top speed"].text)
	await _press(JOY_BUTTON_A)
	m.start_race()
	await _frames(5)
	_check("and can be raced", m.car.def.id == "mod_car" and m.ghost.of_car == "mod_car", m.car.def.id)
	m._to_menu()
	for gone: String in ["mod_gone", "mod_engine", "mod_mass", "mod_wet", "", "../saloon_t4", "a|b"]:
		Save.settings["car"] = gone
		Save.save_settings()
		await _again()
		m = _main()
		_check("\"%s\" gives the first car, and is left in the file" % gone, m.car.def.id == Save.FIRST_CAR and m.car_id == Save.FIRST_CAR and _in_file()["car"] == gone, "%s, %s" % [m.car.def.id, _in_file()["car"]])
	# Values a car cannot have, and a faulty file for one of the game's own cars: its own is used then.
	for wrong: Array in [["wheels", "radius", 0.0], ["body", "mass", -900.0], ["gearbox", "ratios", []], ["gearbox", "final_drive", 0.0]]:
		var bad := good.duplicate(true)
		bad[wrong[0]][wrong[1]] = wrong[2]
		_write_car("mod_car", JSON.stringify(bad))
		_check("a car with %s.%s %s is left out, and the log says why" % wrong, Data.car("mod_car").is_empty() and str(Data._told).contains("%s.%s" % [wrong[0], wrong[1]]), str(Data._told.values()))
	var own := Data.data_dir().path_join("cars/saloon_t4/car.json")
	var first: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(own))
	var faulty := first.duplicate(true)
	faulty["name"] = "Faulty"
	faulty["gearbox"]["ratios"] = []
	Save.settings["car"] = Save.FIRST_CAR
	Save.save_settings()
	for text: String in [JSON.stringify(faulty), "this is no car {"]:
		_write_car(Save.FIRST_CAR, text)
		await _again()
		m = _main()
		ids = m.garage.cars.map(func(c: Dictionary) -> String: return c["id"])
		_check("a faulty file for the first car is passed over", ids.has(Save.FIRST_CAR) and m.car.def.id == Save.FIRST_CAR and m.car.def.display_name == first["name"] and m.car.def.gear_ratios.size() == first["gearbox"]["ratios"].size(), "%s, %d gears" % [m.car.def.display_name, m.car.def.gear_ratios.size()])
		m.menu.show_screen("cars")
		await _frames(3)
		m.show_car("halden_rs")
		await _seen("halden_rs")
		m.menu.show_screen("main")
		await _seen(Save.FIRST_CAR)
		_check("and one comes back to it from the list", m.car.def.id == Save.FIRST_CAR and _is_whole(m.car) == "", m.car.def.id)
	_remove(Data.mods_at)
	Data.mods_at = ""


func _write_car(id: String, text: String) -> void:
	var folder := Data.mods_at.path_join("cars").path_join(id)
	DirAccess.make_dir_recursive_absolute(folder)
	var f := FileAccess.open(folder.path_join("car.json"), FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _remove(folder: String) -> void:
	for d in DirAccess.get_directories_at(folder):
		_remove(folder.path_join(d))
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	DirAccess.remove_absolute(folder)
