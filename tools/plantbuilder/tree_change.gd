extends SceneTree
## Follows single trees metre by metre over the stretch where the model gives way to its picture, in the game itself.
##   godot --path . --offscreen --audio-driver Dummy --resolution 720x720 -s res://tools/plantbuilder/tree_change.gd -- --windowed --track=ljubljana --free --quality=3 --weather=0 --job=<file.json>
## {"to": <folder>, "hour": h, "steps": metres to both sides, "fov": degrees, "low": share of the height to look at, "both": bool,
##  "trees": [{"name", "foot": [x, y, z], "tall": m, "from": degrees, "picture_from": heights}]}
## "debug": with `both`, also by these ways of Viewport.DebugDraw (1 the colours alone, 2 the light alone).
## `both`: in the middle of the stretch once as model alone and once as picture alone.

var _all: GDScript                # TreeModels: by name it would be read before the game's own names are there
var _found := 1.0                 # the setting's tree_detail


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var job := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--job="):
			job = JSON.parse_string(FileAccess.get_file_as_string(a.trim_prefix("--job=")))
	DirAccess.make_dir_recursive_absolute(job["to"])
	change_scene_to_file("res://scenes/main.tscn")
	for k in 6:
		await process_frame
	_all = load("res://scripts/track/tree_models.gd")
	var game := current_scene
	game._testing = true
	while game._booting or game.menu == null:
		await process_frame
	game.controls.scripted = true
	game.controls.handbrake = true
	game.hud.visible = false
	game.car.freeze = true
	game._fixed_time = float(job["hour"])
	game._reset_clock()
	_look_for_detail(game.track_world)
	print("tree_detail ", _found)
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.fov = float(job.get("fov", 50.0))
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	game.add_child(cam)
	cam.make_current()
	for t: Dictionary in job["trees"]:
		var tall := float(t["tall"])
		var foot := Vector3(t["foot"][0], t["foot"][1], t["foot"][2])
		var look := foot + Vector3.UP * tall * float(job.get("low", 0.5))
		var a := deg_to_rad(float(t["from"]))
		var out := Vector3(cos(a), 0.0, sin(a))
		# The very sum of tree_away(): the picture takes over where it says `picture_from`.
		var middle: float = float(t["picture_from"]) * tall * _all.own_size(foot.x, foot.z) / _detail()
		var steps := int(job["steps"])
		await _see(game, cam, foot, look, out * middle, 2.5)
		if job.get("both", false):
			for which: Array in [["model", 4.0], ["picture", 0.02]]:
				_shift(which[1])
				await create_timer(0.4).timeout
				await _save("%s/%s_%s.png" % [job["to"], t["name"], which[0]])
				for how: float in job.get("debug", []):
					root.debug_draw = int(how) as Viewport.DebugDraw
					await create_timer(0.2).timeout
					await _save("%s/%s_%s%d.png" % [job["to"], t["name"], which[0], int(how)])
				root.debug_draw = Viewport.DEBUG_DRAW_DISABLED
			_shift(1.0)
		for k in range(steps, -steps - 1, -1):
			await _see(game, cam, foot, look, out * (middle + k), 0.0)
			for f in 12:
				await process_frame
			await _save("%s/%s_%02d.png" % [job["to"], t["name"], steps - k])
	print("TREE CHANGE done")
	quit()


func _see(game: Node, cam: Camera3D, foot: Vector3, look: Vector3, off: Vector3, wait: float) -> void:
	var eye := foot + off + Vector3.UP * 1.6
	eye.y = maxf(eye.y, float(game.track_world.ground_height(eye.x, eye.z)) + 1.2) if game.track_world.has_method("ground_height") else eye.y
	cam.look_at_from_position(eye, look, Vector3.UP)
	game.car.global_position = cam.global_position + Vector3(0, 40, 0)
	if wait > 0.0:
		await create_timer(wait).timeout


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)


func _detail() -> float:
	return _found


func _look_for_detail(n: Node) -> void:
	if n.get("_detail") is float and n.get("_detail") > 0.0:
		_found = n._detail
	for c in n.get_children():
		_look_for_detail(c)


## All of them change over so many times further off.
func _shift(by: float) -> void:
	for models: RefCounted in _all._known.values():
		for m: ShaderMaterial in models.materials + [models.far_material]:
			if m.get_shader_parameter("fixed_keep") != null:
				continue
			if not m.has_meta("own_from"):
				m.set_meta("own_from", m.get_shader_parameter("picture_from"))
			var v: Variant = m.get_meta("own_from")
			if v is PackedFloat32Array:
				var all: PackedFloat32Array = v.duplicate()
				for i in all.size():
					all[i] *= by
				m.set_shader_parameter("picture_from", all)
			else:
				m.set_shader_parameter("picture_from", float(v) * by)
