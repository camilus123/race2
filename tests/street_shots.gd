extends Node
## Many pictures along a road from one start: --street-shots=<list.json> --track=<id>
## The list: {"out": folder, "size": [w, h], "shots": [[name, metres along, right, up, back, turned left, pitch, hour or -1], ...]}

var main: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var list: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(main._args["street-shots"])))
	DirAccess.make_dir_recursive_absolute(list["out"])
	main.controls.scripted = true
	main.controls.handbrake = true
	main.hud.visible = false
	main.car.visual.visible = false
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.fov = float(list.get("fov", 60.0))
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	main.add_child(cam)
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	for s: Array in list["shots"]:
		var xf: Transform3D = main.track_world.transform_at(float(s[1]))
		main.car.reset_to(xf)
		main.track_world.streamer.prime(xf.origin)
		if float(s[7]) >= 0.0:
			main._fixed_time = float(s[7])
			main.track_world.sky.set_time(float(s[7]))
		cam.global_position = xf.origin + xf.basis.x * float(s[2]) + Vector3.UP * float(s[3]) + xf.basis.z * float(s[4])
		cam.global_rotation = Vector3(deg_to_rad(float(s[6])), xf.basis.get_euler().y + deg_to_rad(float(s[5])), 0)
		for i in int(list.get("wait", 14)):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(String(list["out"]).path_join(String(s[0]) + ".jpg"), 0.9)
	print("STREET SHOTS done: %d" % (list["shots"] as Array).size())
	get_tree().quit()
