extends SceneTree
## Takes pictures of single trees where they stand on Vršič, in the game itself; trees_before.py calls it.
##   godot --path . --offscreen --audio-driver Dummy --resolution 1440x1440 -s res://tools/plantbuilder/tree_look.gd -- --windowed --track=vrsic --free --quality=3 --weather=0 --job=<file.json>
## {"to": <folder>, "time": hour, "trees": [{"name", "foot": [x, y, z], "tall": m, "from": degrees}], "away": [heights], "own": heights}
## `own`: from there once more in the tree's own colours, with no light on it.
const FOV := 50.0
const RISE := 8.0


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var job := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--job="):
			job = JSON.parse_string(FileAccess.get_file_as_string(a.trim_prefix("--job=")))
	change_scene_to_file("res://scenes/main.tscn")
	for k in 6:
		await process_frame
	var game := current_scene
	game._testing = true
	while game._booting or game.menu == null:
		await process_frame
	game.controls.scripted = true
	game.controls.handbrake = true
	game._fixed_time = float(job["time"])
	game._reset_clock()
	game.hud.visible = false
	game.car.freeze = true
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.fov = FOV
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	game.add_child(cam)
	cam.make_current()
	for t: Dictionary in job["trees"]:
		var tall := float(t["tall"])
		var mid := Vector3(t["foot"][0], t["foot"][1] + tall * 0.5, t["foot"][2])
		var a := deg_to_rad(float(t["from"]))
		var up := deg_to_rad(RISE)
		for away: float in [job["own"]] + job["away"]:
			var own: bool = root.debug_draw == Viewport.DEBUG_DRAW_DISABLED and away == float(job["own"]) and not FileAccess.file_exists("%s/%s_own.png" % [job["to"], t["name"]])
			root.debug_draw = Viewport.DEBUG_DRAW_UNSHADED if own else Viewport.DEBUG_DRAW_DISABLED
			cam.look_at_from_position(mid + Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up)) * away * tall, mid, Vector3.UP)
			game.car.global_position = cam.global_position + Vector3(0, 40, 0)
			await create_timer(2.5).timeout          # the forest follows the car
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/%s_%s.png" % [job["to"], t["name"], "own" if own else "%.1f" % away])
			root.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	print("TREE LOOK done")
	quit()
