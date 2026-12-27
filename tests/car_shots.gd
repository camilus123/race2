extends Node
## Pictures of the player's car from places around it, for judging a model in the game's own light:
##   godot --offscreen --path . -- --car-shots=<folder> --car=<id> --at=2600 --time=11
##         --shots=front:3.6,1.35,-5.2,0,0.55,-0.1,35;menu
## Each shot is a name, where the camera stands (right, up, back), what it looks at, and its angle of view.
## Without --shots a usual set is taken. --brake, --blink, --dents and --ghost show the car that way,
## --dents=-1,0.5,0,0.38;1,0.5,0.3,0.2 other knocks instead: left (-1) to right (1), height, place along the car, depth;
## in the sides, or in the nose or tail where the place is there.
## --paint=1b3a8c in another colour.
## --vehicle=<name> puts one of the other vehicles on the road (see data/traffic/vehicles.json) in the car's place,
## --boat=<number> goes to one of the boats at sea; both as they are in the game. --lights lights its lamps.
## cam0, cam1, cam2 and their backwards twins cam0b ... are the game's own cameras.

const USUAL := "front:3.4,1.35,-4.9,0,0.55,-0.1,38;rear:3.3,1.5,4.9,0,0.55,0.1,38;side:6.5,1.0,0,0,0.65,0,38;left:-3.4,1.2,-4.9,0,0.55,-0.1,38"
var main: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: Dictionary = main._args
	var folder := String(args["car-shots"])
	var car: Car = main.car
	main.controls.scripted = true
	main.controls.handbrake = true
	main.hud.visible = false
	await get_tree().create_timer(3.0).timeout
	if args.has("brake"):
		main.controls.brake = 1.0
	if args.has("blink"):
		car.visual.set_blink(true, true)
	if args.has("paint"):
		car.visual.set_paint(Color.html(String(args["paint"])))
	if args.has("dents") and String(args["dents"]).contains(",") and not args.has("vehicle"):
		_knock(car.visual, args["dents"])
		await get_tree().create_timer(1.0).timeout
	elif args.has("dents"):
		for d: Array in [[Vector3(0.5, 0.6, -2.3), Vector3(-0.1, -0.15, 1), 0.3], [Vector3(0.86, 0.6, 0.3), Vector3(-1, -0.15, 0), 0.16], [Vector3(-0.6, 0.6, 2.3), Vector3(0, -0.1, -1), 0.2]]:
			var t := Time.get_ticks_usec()
			car.visual.dent(d[0], d[1], d[2])
			print("DENT call %.2f ms" % ((Time.get_ticks_usec() - t) / 1000.0))
		car.visual.set_cracked(true)
		var worst := 0.0
		for k in 90:
			var t := Time.get_ticks_usec()
			await get_tree().process_frame
			worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		print("DENT longest frame after it %.1f ms" % worst)
	if args.has("ghost"):
		main.ghost.visible = true
		main.ghost.set_fade(1.0)
		main.ghost.global_transform = car.global_transform.translated_local(Vector3(2.4, 0, 0))
		main.set_process(false)
	var it: Node3D = car
	if args.has("vehicle"):
		it = _vehicle(String(args["vehicle"]), args)
	elif args.has("boat"):
		it = main.track_world.find_children("*", "AmbientLife", true, false)[0]._boats[int(args["boat"])][0]
		it.get_parent().set_process(false)
	var cam := Camera3D.new()
	cam.far = 30000.0
	cam.near = 0.05
	add_child(cam)
	for shot in String(args.get("shots", USUAL)).split(";", false):
		var name_ := shot.get_slice(":", 0)
		if name_.begins_with("cam"):
			main.camera.mode_index = int(name_.substr(3, 1))
			if name_.ends_with("b"):
				args["look-back"] = ""
			else:
				args.erase("look-back")
			await get_tree().process_frame
			main.camera.make_current()
			main.camera.snap()
		else:
			var v := shot.get_slice(":", 1).split_floats(",")
			var xf := it.global_transform
			cam.fov = v[6] if v.size() > 6 else 40.0
			cam.global_position = xf * Vector3(v[0], v[1], v[2])
			cam.look_at(xf * Vector3(v[3], v[4], v[5]), Vector3.UP)
			cam.make_current()
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(folder.path_join("%s.jpg" % name_), 0.93)
		print("SHOT ", name_)
	get_tree().quit()


func _knock(visual: CarVisual, list: String) -> void:
	for one in list.split(";", false):
		var v := one.split_floats(",")
		var end := absf(v[2]) > visual._hl - 0.35
		visual.dent(Vector3(v[0] * visual._hw, v[1], v[2]), Vector3(0, 0, -signf(v[2])) if end else Vector3(-v[0], 0, 0), v[3])


## One of the other vehicles, standing where the player's car stood.
func _vehicle(which: String, args: Dictionary) -> Node3D:
	for kind: Dictionary in KnockableCar.variants():
		if kind.get("name", kind["style"]) != which:
			continue
		var at: Transform3D = main.car.global_transform
		at.origin.y -= main.car.def.wheel_radius - main.car.def.mount_height + main.car.def.susp_travel * 0.55
		main.car.global_position += at.basis.x * 60.0
		main.car.freeze = true
		var paint := Color.html(String(args.get("paint", "7a1512")))
		var other := KnockableCar.create(kind["def"], paint, true, kind["style"])
		main.add_child(other)
		other.global_transform = at
		other.visual.set_lights(args.has("lights"))
		other.visual.set_braking(args.has("brake"))
		other.visual.set_blink(args.has("blink"), args.has("blink"))
		if args.has("dents") and String(args["dents"]).contains(","):
			_knock(other.visual, args["dents"])
		elif args.has("dents"):
			other.visual.dent(Vector3(0.5, 0.6, -2.0), Vector3(-0.1, -0.15, 1), 0.3)
			other.visual.dent(Vector3(0.86, 0.6, 0.3), Vector3(-1, -0.15, 0), 0.16)
			other.visual.set_cracked(true)
		return other
	push_error("no vehicle called " + which)
	return main.car
