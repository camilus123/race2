extends Node3D
## Entry point: one car in a world (a real-data track, or the flat test plane), cameras, debug HUD.
## Command line (after "--"):
##   --track=<id>       track folder under data/tracks, or "test" for the flat test plane
##   --at=<metres>      spawn this far along the track
##   --autotest         scripted physics checks on the test plane, then exit
##   --drive-test       an automatic driver runs the whole track, then exit
##   --screenshot=<png> save a frame after 3 s and exit

const CAR_ID := "saloon_t4"
const DEFAULT_TRACK := "cormorant_coast"

var world: Node3D
var level: Node3D          # TestPlane or TrackWorld
var track_world: TrackWorld
var car: Car
var controls: CarInput
var camera: ChaseCamera

var _info: Label
var _speed: Label
var _pause_panel: Label
var _road_index := -1
var _testing := false
var _run_time := 0.0
var _run_state := 0   # 0 before the start line, 1 running, 2 finished


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	var track_id: String = args.get("track", DEFAULT_TRACK)
	if args.has("autotest"):
		track_id = "test"
	var headless_test := args.has("drive-test") or args.has("rejoin-test")

	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	if track_id != "test":
		track_world = TrackWorld.new()
		world.add_child(track_world)
		if track_world.setup(track_id, headless_test):
			level = track_world
		else:
			push_error("Track '%s' not found, using the test plane" % track_id)
			track_world.queue_free()
			track_world = null
	if level == null:
		level = TestPlane.new()
		world.add_child(level)

	controls = CarInput.new()
	world.add_child(controls)
	car = Car.new()
	world.add_child(car)
	car.setup(CarDefinition.load_car(CAR_ID), controls)
	var spawn: Transform3D = level.spawn_transform()
	if track_world != null and args.has("at"):
		spawn = track_world.transform_at(float(args["at"]))
		track_world.streamer.prime(spawn.origin)
	car.reset_to(spawn)

	var rumble := Rumble.new()
	rumble.car = car
	world.add_child(rumble)

	camera = ChaseCamera.new()
	world.add_child(camera)
	camera.setup(car, Data.load_json("cameras/default.json"))
	camera.make_current()
	if track_world != null:
		track_world.focus = car

	_build_hud()

	if args.has("autotest"):
		_add_test("res://tests/autotest.gd")
	elif args.has("drive-test"):
		_add_test("res://tests/track_autotest.gd")
	elif args.has("rejoin-test"):
		_add_test("res://tests/rejoin_test.gd")
	elif args.has("screenshot"):
		_testing = true
		_screenshot(args["screenshot"])


func _notification(what: int) -> void:
	# Pause when the window loses focus (alt-tab, screenshot tool, etc.). Tests keep running.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _pause_panel != null and not _testing and not get_tree().paused:
		_set_paused(true)


func _save_screenshot() -> void:
	var dir := ProjectSettings.globalize_path("res://screenshots") if OS.has_feature("editor") \
			else OS.get_executable_path().get_base_dir().path_join("screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("race2_%s.png" % Time.get_datetime_string_from_system().replace(":", "-"))
	get_viewport().get_texture().get_image().save_png(path)
	print("Screenshot saved: ", path)


func _add_test(path: String) -> void:
	_testing = true
	var t: Node = load(path).new()
	t.main = self
	add_child(t)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F12:
		_save_screenshot()
	elif event.is_action_pressed("pause"):
		_set_paused(not get_tree().paused)
	elif event.is_action_pressed("restart"):
		_set_paused(false)
		car.reset_to(level.spawn_transform())
		camera.snap()
		_run_state = 0
		_run_time = 0.0
		_road_index = -1
	elif get_tree().paused:
		if (event is InputEventKey and event.pressed and event.physical_keycode == KEY_Q) \
				or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X):
			get_tree().quit()
	elif event.is_action_pressed("camera_next"):
		camera.next_mode()
	elif event.is_action_pressed("reset_to_road") and track_world != null:
		car.reset_to(track_world.road_transform_near(car.global_position))
		camera.snap()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		var w := get_window()
		w.mode = Window.MODE_WINDOWED if w.mode != Window.MODE_WINDOWED else Window.MODE_FULLSCREEN


func _process(_dt: float) -> void:
	camera.look_back = Input.is_action_pressed("look_back")
	var gear_txt := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	_speed.text = "%d km/h\n%s   %d rpm" % [roundi(car.speed_kmh()), gear_txt, roundi(car.rpm / 10.0) * 10]
	var where := "Test plane"
	if track_world != null:
		var t := track_world.track
		_road_index = t.nearest_index(car.global_position, _road_index)
		var along := clampf(_road_index * t.spacing - t.start_dist, 0.0, t.length)
		# Simple run timer by distance along the road, so the finish counts wherever you cross it.
		var dist := _road_index * t.spacing
		if _run_state == 0 and dist >= t.start_dist and dist < t.start_dist + 200.0:
			_run_state = 1
			_run_time = 0.0
		elif _run_state == 1 and dist >= t.finish_dist:
			_run_state = 2
		elif _run_state == 1 and not get_tree().paused:
			_run_time += _dt
		var clock := "%d:%06.3f" % [int(_run_time) / 60, fmod(_run_time, 60.0)]
		where = "%s   %.1f / %.1f km (%d%%)   %s%s" % [t.display_name, along / 1000.0, t.length / 1000.0,
				roundi(along / t.length * 100.0), clock, "   FINISHED" if _run_state == 2 else ""]
	_info.text = "%s   |   %s   |   camera: %s   |   %d fps\n%s" % [
		where, car.def.display_name, camera.mode_name(), Engine.get_frames_per_second(),
		"Pad: stick steer, RT throttle, LT brake/reverse, A handbrake, B look back, Y camera, X back to road, Start pause, Back restart\n"
		+ "Keys: W/S/A/D, Space handbrake, B look back, C camera, T back to road, R restart, Esc pause, F11 window, F12 screenshot"]


func _set_paused(p: bool) -> void:
	get_tree().paused = p
	_pause_panel.visible = p


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_info = Label.new()
	_info.position = Vector2(24, 16)
	_info.add_theme_font_size_override("font_size", 16)
	_info.add_theme_color_override("font_outline_color", Color.BLACK)
	_info.add_theme_constant_override("outline_size", 4)
	layer.add_child(_info)

	_speed = Label.new()
	_speed.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_speed.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_speed.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_speed.offset_right = -40
	_speed.offset_bottom = -30
	_speed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed.add_theme_font_size_override("font_size", 44)
	_speed.add_theme_color_override("font_outline_color", Color.BLACK)
	_speed.add_theme_constant_override("outline_size", 8)
	layer.add_child(_speed)

	_pause_panel = Label.new()
	_pause_panel.text = "PAUSED\n\nEsc / Start: resume\nR / Back: restart\nQ / X: quit"
	_pause_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_panel.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_panel.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pause_panel.add_theme_font_size_override("font_size", 40)
	_pause_panel.add_theme_color_override("font_outline_color", Color.BLACK)
	_pause_panel.add_theme_constant_override("outline_size", 10)
	_pause_panel.visible = false
	layer.add_child(_pause_panel)


func _screenshot(path: String) -> void:
	controls.scripted = true
	controls.throttle = 0.6
	await get_tree().create_timer(3.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()
