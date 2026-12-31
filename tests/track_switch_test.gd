extends Node
## Changes the track in the main menu with a gamepad, races on the new one for a moment, and goes back:
##   godot --headless --path . --fixed-fps 120 -- --track-switch-test
## It lives beside the game's scene, because that scene is loaded again for each track.

var _failures := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _press(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = 0
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame
		await get_tree().process_frame


func _main() -> Node:
	return get_tree().current_scene


func _frames(n: int) -> void:
	for k in n:
		await get_tree().process_frame


## Walks down with the d-pad until the focused button says this.
func _go_to(text: String) -> bool:
	for k in 20:
		var f := get_viewport().gui_get_focus_owner()
		if f is Button and (f as Button).text.begins_with(text):
			return true
		await _press(JOY_BUTTON_DPAD_DOWN)
	return false


func _pick(info: Dictionary) -> void:
	var before := _main()
	var found := await _go_to("Track")
	await _press(JOY_BUTTON_A)
	_check("the Track screen opens", found and _main().menu.current == "tracks", str(_main().menu.current))
	found = await _go_to(info["name"])
	_check("the track can be reached with the pad", found, info["name"])
	_check("its map data is credited there", not (info["attribution"] as Array).is_empty()
			and _main().menu._track_credits.text.contains(info["attribution"][0]), _main().menu._track_credits.text.left(60).replace("\n", " "))
	await _press(JOY_BUTTON_A)
	for k in 600:
		await get_tree().process_frame
		if _main() != null and _main() != before and _main().menu != null:
			break
	await _frames(20)


func _run() -> void:
	await _frames(20)
	var first: String = _main().track_world.track.id
	var tracks := Data.tracks()
	_check("there is more than one track", tracks.size() >= 2, "%d" % tracks.size())
	var other: Dictionary
	var home: Dictionary
	for info in tracks:
		if info["id"] == first:
			home = info
		elif other.is_empty():
			other = info
	var nodes := 0
	var snow_at := 5
	for round_no in 2:
		# The second time round with snow in the settings, which only some tracks have.
		Save.set_setting("weather", 0 if round_no == 0 else snow_at)
		Save.set_setting("snow_ground", 0 if round_no == 0 else 3)
		for info: Dictionary in [other, home]:
			await _pick(info)
			var m := _main()
			var t: TrackData = m.track_world.track
			_check("the other track is there", t.id == info["id"] and m.mode == m.Mode.MENU and m.menu.current == "main", "%s, menu '%s'" % [t.id, m.menu.current])
			_check("the choice is remembered", Save.settings["track"] == info["id"]
					and String(JSON.parse_string(FileAccess.get_file_as_string(Save.dir + "settings.json")).get("track", "")) == info["id"], str(Save.settings["track"]))
			_check("the menu has something focused", get_viewport().gui_get_focus_owner() != null, str(get_viewport().gui_get_focus_owner()))
			var strangers := 0
			for thing: Dictionary in RoadFurniture.breakable:
				if not is_instance_valid(thing.get("node")) and thing.has("node"):
					strangers += 1
			_check("nothing is left over from the track before", strangers == 0 and KnockableCar.player == m.car, "%d gone nodes" % strangers)
			_check("sea, boats and traffic follow the track", (m.track_world.sea != null) == m.track_world.has_sea()
					and (m.traffic != null) == (t.scenery("traffic", true) is Dictionary or t.scenery("traffic", true) == true), "sea %s, traffic %s" % [m.track_world.sea != null, m.traffic != null])
			if round_no == 1:
				var snows: bool = t.info.get("snow", false)
				_check("it snows only where a track has snow", (m.weather.snow_lies > 0.0) == snows and m.weather.kind == (snow_at if snows else 0)
						and m.menu.weather_choices.has(snow_at) == snows and m.menu.weather_names.size() == m.weather.choices().size(), "%s: %s" % [t.id, ", ".join(m.menu.weather_names)])
				_check("and the setting is kept", int(Save.settings["weather"]) == snow_at, str(Save.settings["weather"]))
			await _go_to("Start")
			m.start_race()
			for k in 120 * 5:
				await get_tree().physics_frame
			var on_road := absf(m.car.global_position.y - t.points[t.index_at(t.start_dist)].y) < 2.0
			_check("a race starts on it", m.race.state == RaceSession.State.RACING and m.race.track == t and on_road, "clock %.2f s" % m.race.time)
			m._to_menu()
			await _frames(5)
			var count := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			if round_no == 0:
				nodes = count
			elif info == home:
				_check("no nodes pile up", count < nodes * 1.05 + 50, "%d, then %d" % [nodes, count])
	Save.set_setting("weather", 0)
	Save.set_setting("snow_ground", 0)
	print("TRACK SWITCH TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
