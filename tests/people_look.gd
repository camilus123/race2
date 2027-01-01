extends Node
## All people side by side: --people-look=<list.json> --track=<id>
## The list: {"out": folder, "size": [w, h], "rows": [[people], ...] by number, "moves": [...], "at": metres, "off": metres to the right, "shots": [[name, right, up, back, yaw, pitch, hour, fov], ...]}
var main: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var list: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(main._args["people-look"])))
	DirAccess.make_dir_recursive_absolute(list["out"])
	main.controls.scripted = true
	main.controls.handbrake = true
	main.hud.visible = false
	main.car.visual.visible = false
	PeopleModels.begin()
	PeopleModels.finish()
	var road: Transform3D = main.track_world.transform_at(float(list["at"]))
	main.car.reset_to(road)
	main.track_world.streamer.prime(road.origin)
	var root := Node3D.new()
	main.add_child(root)
	var space: PhysicsDirectSpaceState3D = main.get_viewport().world_3d.direct_space_state
	await get_tree().create_timer(1.0).timeout
	var first := Vector3.ZERO
	for r in (list["rows"] as Array).size():
		var row: Array = list["rows"][r]
		for c in row.size():
			var q := row[c] as Array                 # [person, movement, level, turned]
			var m := PeopleModels.all[int(q[0])]
			var clip: Array = m.clips[q[1]]
			var at := road.origin + road.basis.x * float(list["off"]) + road.basis.x * r * 1.6 + road.basis.z * (c * float(list.get("gap", 1.1)) - row.size() * 0.5)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 4.0, at - Vector3.UP * 4.0, 1))
			if not hit.is_empty():
				at.y = (hit["position"] as Vector3).y
			if first == Vector3.ZERO:
				first = at
			var riding := String(q[1]).begins_with("ride")
			for part in (2 if riding else 1):
				var it := MeshInstance3D.new()
				it.mesh = m.meshes[int(q[2])] if part == 0 else PeopleModels.bikes[0]
				it.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
				root.add_child(it)
				it.global_transform = Transform3D(Basis(Vector3.UP, road.basis.get_euler().y - PI * 0.5 + deg_to_rad(float(q[3]))), at)
				it.set_instance_shader_parameter("state", Vector4(1.0 + clip[0], c * 7.0, 0, -10))
				it.set_instance_shader_parameter("own_look", Vector4(0.10, 0.16, 0.25, 3.0 if riding else 1.0))
	var cam := Camera3D.new()
	cam.far = 30000.0
	main.add_child(cam)
	cam.make_current()
	for s: Array in list["shots"]:
		main._fixed_time = float(s[6])
		main.track_world.sky.set_time(float(s[6]))
		cam.fov = float(s[7])
		cam.global_position = Vector3(road.origin.x, first.y, road.origin.z) + road.basis.x * float(s[1]) + Vector3.UP * float(s[2]) + road.basis.z * float(s[3])
		cam.global_rotation = Vector3(deg_to_rad(float(s[5])), road.basis.get_euler().y + deg_to_rad(float(s[4])), 0)
		for i in 40:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(String(list["out"]).path_join(String(s[0]) + ".jpg"), 0.92)
	print("PEOPLE LOOK done")
	get_tree().quit()

