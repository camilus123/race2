extends Node
## Pictures of the CAT from places around it:
##   godot --offscreen --audio-driver Dummy --path . -- --track=vrsic --cat --cat-shots=<folder> --time=17.5
##         --shots=near:-14,3,-14,0,3,-1,45;far:-60,4,-60,0,3,0,40
## Each shot: a name, where the camera stands beside it (metres to its right, up, back; it looks towards -back), the
## place it looks at in the same measure, and the angle of view. --look=<left>,<up> holds the head that many degrees
## round; without it the head does as it likes. --cat-at=<metres>,<side>,<turn> puts it elsewhere.
## --cost instead of pictures: what each of the shots costs the card with it and without it.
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
	var began := Time.get_ticks_msec()
	while Cat.here == null or not Cat.here.ready_to_show:
		if Time.get_ticks_msec() - began > 90000:
			push_error("CAT: it did not come within 90 s; has the track a place in data/cat/places.json?")
			get_tree().quit(1)
			return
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
	if args.has("cost"):           # what each of the shots costs the card with it and without it, ms, in turns
		var port := get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(port, true)
		for shot in String(args["shots"]).split(";", false):
			var v := shot.get_slice(":", 1).split_floats(",")
			cam.fov = v[6]
			cam.global_position = base * Vector3(v[0], v[1], v[2])
			cam.look_at(base * Vector3(v[3], v[4], v[5]))
			await get_tree().create_timer(3.0).timeout
			var sum := [0.0, 0.0]
			for turn in 6:
				cat.visible = turn % 2 == 1
				for k in 60:
					await get_tree().process_frame
				for k in 120:
					await get_tree().process_frame
					sum[turn % 2] += RenderingServer.viewport_get_measured_render_time_gpu(port) / 360.0
			print("CAT cost %s: %.2f ms without, %.2f ms with it (%.0f and %.0f a second), hairs %.0f %%, graphics memory %d MB" % [shot.get_slice(":", 0), sum[0], sum[1], 1000.0 / sum[0], 1000.0 / sum[1], cat.share * 100.0, int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)])
		get_tree().quit()
		return
	if args.has("parts"):          # pictures and times with more and fewer hairs and corners
		await _parts(cat, cam, base, args)
		get_tree().quit()
		return
	if args.has("film"):           # --film=<pictures>,<seconds between them>: the first of the shots again and again, as it lives
		var v := String(args.get("shots", "near:-9,2.2,-10,0,3,-1,45")).get_slice(";", 0).get_slice(":", 1).split_floats(",")
		var many := String(args["film"]).split_floats(",")
		cam.fov = v[6]
		cam.global_position = base * Vector3(v[0], v[1], v[2])
		cam.look_at(base * Vector3(v[3], v[4], v[5]))
		await get_tree().create_timer(3.0).timeout
		for k in int(many[0]):
			await get_tree().create_timer(many[1]).timeout
			if args.has("along"):      # the camera goes with it
				base = Transform3D(Basis(Vector3.UP, cat.walk.yaw), cat.global_position)
				cam.global_position = base * Vector3(v[0], v[1], v[2])
				cam.look_at(base * Vector3(v[3], v[4], v[5]))
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg(String(args["cat-shots"]).path_join("film_%02d.jpg" % k), 0.92)
		print("CAT film done")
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


## Each of the shots with the coat drawn in several ways, the CAT held still: a picture of each and what it costs the card.
## --parts=name:hairs,lengths;... ; "plain" draws everything with the most corners. The first is asked for twice, to tell noise.
func _parts(cat: Cat, cam: Camera3D, base: Transform3D, args: Dictionary) -> void:
	var port := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(port, true)
	if Mirror.view_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(Mirror.view_rid, true)
	var kinds := String(args["parts"]).split(";", false)
	await get_tree().create_timer(float(args.get("after", 0.1))).timeout       # in the middle of what it does
	cat.set_process(false)
	base = Transform3D(cat.global_basis.orthonormalized(), cat.global_position)
	for shot in String(args["shots"]).split(";", false):
		var v := shot.get_slice(":", 1).split_floats(",")
		var called := shot.get_slice(":", 0)
		cam.fov = v[6]
		cam.global_position = base * Vector3(v[0], v[1], v[2])
		cam.look_at(base * Vector3(v[3], v[4], v[5]))
		await get_tree().create_timer(3.0).timeout
		var all := {}
		for turn in 5:
			for kind in kinds:
				var name := kind.get_slice(":", 0)
				cat.visible = name != "none"
				cat.plain = name.begins_with("plain")
				cat.fewer = Vector2.ONE
				if kind.contains(":"):
					var f := kind.get_slice(":", 1).split_floats(",")
					cat.fewer = Vector2(f[0], f[1])
				cat._process(0.0)
				var b0 := Time.get_ticks_usec()
				for k in 64:
					cat._choose(cam)
				var us := int((Time.get_ticks_usec() - b0) / 64.0)
				for k in 50:
					await get_tree().process_frame
				if turn == 0:
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(String(args["cat-shots"]).path_join("%s_%s.png" % [called, name]))
					if Mirror.active:
						var seen := (main.mirror._view as SubViewport).get_texture().get_image()
						seen.convert(Image.FORMAT_RGBAF)
						seen.save_exr(String(args["cat-shots"]).path_join("mirror_%s_%s.exr" % [called, name]))
					continue
				for k in 40:
					await get_tree().process_frame
					all.get_or_add(name, []).append(RenderingServer.viewport_get_measured_render_time_gpu(port) + (RenderingServer.viewport_get_measured_render_time_gpu(Mirror.view_rid) if Mirror.active else 0.0))
				var seven := 0
				var five := 0
				for s in cat._coat.size():
					var n := cat._coat[s].multimesh.visible_instance_count if cat._coat[s].visible else 0
					seven += n if cat._strand[s] == 0 else 0
					five += n if cat._strand[s] == 1 else 0
				all[name + " info"] = "hairs %.0f %%, patches %d drawn, thousands with 7 corners %d, with 5 %d, mirror %s, choosing %d us, main thread drawing %.2f ms" % [cat.share * 100.0, RenderingServer.viewport_get_render_info(port, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME), seven * 64 / 1000, five * 64 / 1000, Mirror.active, us, RenderingServer.viewport_get_measured_render_time_cpu(port)]
		for kind in kinds:
			var name := kind.get_slice(":", 0)
			var row: Array = all[name]
			row.sort()
			print("CAT part %-7s %-8s %.2f ms  %s" % [called, name, row[row.size() / 2], all[name + " info"]])
