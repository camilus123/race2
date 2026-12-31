extends Node
## Pictures of the CAT from places around it:
##   godot --offscreen --audio-driver Dummy --path . -- --track=vrsic --cat --cat-shots=<folder> --time=17.5
##         --shots=near:-14,3,-14,0,3,-1,45;far:-60,4,-60,0,3,0,40
## Each shot: a name, where the camera stands beside it (metres to its right, up, back; it looks towards -back), the
## place it looks at in the same measure, and the angle of view. --look=<left>,<up> holds the head that many degrees
## round; without it the head does as it likes. --cat-at=<metres>,<side>,<turn> puts it elsewhere.
## --tour=<metres>,<side>,<turn>;... instead of --shots: puts it at each of these places in turn and takes a picture
## from the driver's height on the road, --back=<metres> before it.
var main: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = main._args
	main.controls.scripted = true
	main.controls.handbrake = true
	main.hud.visible = false
	while Cat.here == null or not Cat.here.ready_to_show:
		await get_tree().process_frame
	var cat := Cat.here
	if args.has("look"):
		var v := String(args["look"]).split_floats(",")
		cat.hold = true
		cat.held = Vector2(deg_to_rad(v[0]), deg_to_rad(v[1]))
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.near = 0.1
	add_child(cam)
	cam.make_current()
	var base := Transform3D(cat.global_basis.orthonormalized(), cat.global_position)
	if main.track_world != null:
		main.track_world.focus = cam
	if args.has("tour"):
		var t: TrackData = main.track_world.track
		for stop in String(args["tour"]).split(";", false):
			var v := stop.split_floats(",")
			for old in cat.get_children():
				if old is StaticBody3D:
					old.queue_free()
			cat.stand(main, {"at": v[0], "side": v[1], "turn": v[2]})
			cam.fov = float(args.get("angle", 50.0))
			var f := t.frame_at(v[0] - float(args.get("back", 40.0)))
			cam.global_position = f.origin + Vector3.UP * 1.7
			cam.look_at(cat.global_position + Vector3.UP * 2.2)
			await get_tree().create_timer(float(args.get("shot-after", 6.0))).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg(String(args["cat-shots"]).path_join("tour_%s_%d.jpg" % [t.id, int(v[0])]), 0.9)
			print("CAT tour %d" % int(v[0]))
		get_tree().quit()
		return
	for shot in String(args.get("shots", "near:-9,2.2,-10,0,3,-1,45")).split(";", false):
		var v := shot.get_slice(":", 1).split_floats(",")
		cam.fov = v[6]
		cam.global_position = base * Vector3(v[0], v[1], v[2])
		cam.look_at(base * Vector3(v[3], v[4], v[5]))
		await get_tree().create_timer(float(args.get("shot-after", 1.5))).timeout
		var t := 0.0
		for k in 30:
			await get_tree().process_frame
			t += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()) / 30.0
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(String(args["cat-shots"]).path_join(shot.get_slice(":", 0) + ".png"))
		print("CAT %s: %.1f m, hairs %.0f %%, card %.2f ms" % [shot.get_slice(":", 0), cam.global_position.distance_to(cat.global_position), cat.share * 100.0, t])
	get_tree().quit()
