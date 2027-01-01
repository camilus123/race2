extends Node
## Many pictures along a road from one start: --street-shots=<list.json> --track=<id>
## The list: {"out": folder, "size": [w, h], "shots": [[name, metres along, right, up, back, turned left, pitch, hour or -1], ...]}
## A ninth number in a shot: the second at which the traffic lights' cycle stands for it; below zero: that many seconds later than the shot before.
## "people": [[name, metres along, what they do (People.WALK ...), which one of those nearest to there, metres from them, turned round them, height, hour], ...]
## With "cost": true it also measures at each place what the graphics card spends on parts of the picture, by leaving one out at a time.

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
		if s.size() > 8 and StreetThings.instance != null:
			if float(s[8]) >= 0.0:
				StreetThings.instance.clock = float(s[8])
			else:
				await get_tree().create_timer(-float(s[8])).timeout
		for i in int(list.get("wait", 14)):
			await get_tree().process_frame
		if list.get("cost", false):
			await _costs(String(s[0]))
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(String(list["out"]).path_join(String(s[0]) + ".jpg"), 0.9)
	for s: Array in list.get("people", []):
		var xf: Transform3D = main.track_world.transform_at(float(s[1]))
		main.car.reset_to(xf)
		main.track_world.streamer.prime(xf.origin)
		main._fixed_time = float(s[7])
		main.track_world.sky.set_time(float(s[7]))
		cam.global_position = xf.origin + Vector3.UP * 3.0
		await get_tree().create_timer(0.6).timeout
		var some: Array = main.track_world.people.all.filter(func(p: People.Person) -> bool: return p.does == int(s[2]) and p.there)
		some.sort_custom(func(a: People.Person, b: People.Person) -> bool: return a.place.distance_squared_to(xf.origin) < b.place.distance_squared_to(xf.origin))
		if some.size() <= int(s[3]):
			continue
		var who: People.Person = some[int(s[3])]
		for i in int(list.get("wait", 14)):
			var a := who.facing + deg_to_rad(float(s[5]))
			cam.global_position = who.place + Vector3(sin(a) * float(s[4]), float(s[6]), cos(a) * float(s[4]))
			cam.look_at(who.place + Vector3.UP * 0.95)
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(String(list["out"]).path_join(String(s[0]) + ".jpg"), 0.9)
	print("STREET SHOTS done: %d" % (list["shots"] as Array).size())
	get_tree().quit()


func _costs(place: String) -> void:
	var w: Variant = main.track_world
	var env: Environment = w.sky.environment
	var rs := RenderingServer
	var look := func(on: bool) -> void:
		for m: ShaderMaterial in _materials(w):
			for what: Array in [["close_place", 3], ["close_range", 3]]:
				var v: Variant = m.get_shader_parameter(what[0])
				if v is Vector4:
					v.w = 1.0 if on else 0.0
					m.set_shader_parameter(what[0], v)
	var show := func(n: Variant, on: bool) -> void:
		if n != null:
			n.visible = on
	var parts := {
		"corner shade": func(on: bool) -> void: env.ssao_enabled = on,
		"corner shade half size": func(on: bool) -> void: rs.environment_set_ssao_quality(rs.ENV_SSAO_QUALITY_HIGH, not on, 0.5, 2, 50.0, 300.0),
		"bounced light": func(on: bool) -> void: env.ssil_enabled = on,
		"sun shadow": func(on: bool) -> void: w.sky.sun.shadow_enabled = on,
		"glow": func(on: bool) -> void: env.glow_enabled = on,
		"clouds": func(on: bool) -> void: w.sky.clouds.enabled = on,
		"wear and relief": look,
		"plants": func(on: bool) -> void: show.call(w.forest, on),
		"things": func(on: bool) -> void: show.call(w.things, on),
		"city": func(on: bool) -> void: show.call(w.city, on),
		"ground": func(on: bool) -> void:
			show.call(w.streamer, on)
			show.call(w.blocks, on),
	}
	for of: Node in [w, main]:                # and everything that hangs there by itself
		for n: Node in of.get_children():
			if (n is Node3D or n is CanvasLayer) and n.visible and n != w and n != w.sky and not n is Camera3D:
				parts["%s %s" % [n.name, n.get_class()]] = func(on: bool) -> void: show.call(n, on)
	if env.ssr_enabled:
		parts["reflections"] = func(on: bool) -> void: env.ssr_enabled = on
	var vp := get_viewport().get_viewport_rid()
	rs.viewport_set_measure_render_time(vp, true)
	var line := PackedStringArray()
	for name: String in parts:
		var with := 0.0
		var without := 0.0
		for turn in 3:
			with += await _spent(vp)
			parts[name].call(false)
			without += await _spent(vp)
			parts[name].call(true)
		line.append("%s %.2f" % [name, (with - without) / 3.0])
		if line.size() == 1:
			line.insert(0, "all %.2f ms" % (with / 3.0))
	print("COST %s  %s" % [place, ", ".join(line)])


func _spent(vp: RID) -> float:
	for i in 12:
		await get_tree().process_frame
	var t := 0.0
	for i in 40:
		await get_tree().process_frame
		t += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	return t / 40.0


func _materials(n: Node) -> Array:
	var out := {}
	for g: GeometryInstance3D in n.find_children("*", "GeometryInstance3D", true, false):
		if g.material_override is ShaderMaterial:
			out[g.material_override] = true
		var mesh: Mesh = g.mesh if g is MeshInstance3D else g.multimesh.mesh if g is MultiMeshInstance3D and g.multimesh != null else null
		if mesh != null:
			for i in mesh.get_surface_count():
				if mesh.surface_get_material(i) is ShaderMaterial:
					out[mesh.surface_get_material(i)] = true
	return out.keys()
