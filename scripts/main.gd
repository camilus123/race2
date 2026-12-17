extends Node3D
## Milestone 1 entry point: one car on the test plane with cameras, a debug HUD, pause and restart.
## Command line (after "--"):  --autotest   scripted drive that checks the physics and exits
##                             --screenshot=<file.png>  save a frame after 3 s and exit

const CAR_ID := "saloon_t4"

var world: Node3D
var plane: TestPlane
var car: Car
var controls: CarInput
var camera: ChaseCamera

var _info: Label
var _speed: Label
var _pause_panel: Label
var _autotest: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	plane = TestPlane.new()
	world.add_child(plane)

	controls = CarInput.new()
	world.add_child(controls)
	car = Car.new()
	world.add_child(car)
	car.setup(CarDefinition.load_car(CAR_ID), controls)
	car.reset_to(plane.spawn_transform())

	var rumble := Rumble.new()
	rumble.car = car
	world.add_child(rumble)

	camera = ChaseCamera.new()
	world.add_child(camera)
	camera.setup(car, Data.load_json("cameras/default.json"))
	camera.make_current()

	_build_hud()

	for arg in OS.get_cmdline_user_args():
		if arg == "--autotest":
			_autotest = load("res://tests/autotest.gd").new()
			_autotest.main = self
			add_child(_autotest)
		elif arg.begins_with("--screenshot="):
			_screenshot(arg.trim_prefix("--screenshot="))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_set_paused(not get_tree().paused)
	elif event.is_action_pressed("restart"):
		_set_paused(false)
		car.reset_to(plane.spawn_transform())
		camera.snap()
	elif event.is_action_pressed("camera_next") and not get_tree().paused:
		camera.next_mode()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F11:
			var w := get_window()
			w.mode = Window.MODE_WINDOWED if w.mode != Window.MODE_WINDOWED else Window.MODE_FULLSCREEN
		elif event.physical_keycode == KEY_Q and get_tree().paused:
			get_tree().quit()
	elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X and get_tree().paused:
		get_tree().quit()


func _process(_dt: float) -> void:
	camera.look_back = Input.is_action_pressed("look_back")
	var gear_txt := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	_speed.text = "%d km/h\n%s   %d rpm" % [roundi(car.speed_kmh()), gear_txt, roundi(car.rpm / 10.0) * 10]
	_info.text = "%s   |   camera: %s   |   %d fps\n%s" % [
		car.def.display_name, camera.mode_name(), Engine.get_frames_per_second(),
		"Pad: stick steer, RT throttle, LT brake/reverse, A handbrake, B look back, Y camera, Start pause, Back restart\n"
		+ "Keys: W/S/A/D, Space handbrake, B look back, C camera, R restart, Esc pause, F11 window"]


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
	controls.throttle = 1.0
	controls.steer = 0.15
	await get_tree().create_timer(3.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()
