extends Node
## --people-test: the people of a track by themselves for some minutes: do they stay where there is room, on the ground, on their
## feet and out of each other, do they cross with green only, and do they get out of a car's way?  --people-test=<seconds>

var main: Node
var bad := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	bad += 0 if ok else 1


func _run() -> void:
	main.controls.scripted = true
	main.controls.handbrake = true
	var people: People = main.track_world.people
	_check(people != null and people.all.size() > 100, "there are people: %d" % (people.all.size() if people != null else 0))
	if people == null:
		get_tree().quit(1)
		return
	var long := float(str(main._args["people-test"])) if str(main._args["people-test"]).is_valid_float() else 90.0
	var road: Transform3D = main.track_world.transform_at(12400.0)
	main.car.reset_to(road)
	main.track_world.streamer.prime(road.origin)
	people.set_process(false)
	var eye := Camera3D.new()
	main.add_child(eye)
	eye.global_position = road.origin + Vector3.UP * 30.0
	eye.make_current()
	await get_tree().physics_frame
	var things := StreetThings.instance
	var step := 1.0 / 30.0
	var far_off := 0
	var in_air := 0
	var looked := 0
	var red := 0
	var close := 0
	var moved := 0.0
	var before := {}
	var stuck := {}
	var worst := ""
	var space: PhysicsDirectSpaceState3D = main.get_viewport().world_3d.direct_space_state
	for k in int(long / step):
		things.clock += step
		var was := {}
		for p in people.all:
			was[p] = p.way
		people._process(step)
		for p in people.all:
			if p.way != null and was[p] != p.way and p.way.cross >= 0 and things.colour_at(things.walks, p.way.cross, things.clock) != "green":
				red += 1
		if k % 30 != 0:
			continue
		for p in people.all:
			if p.way != null:
				var t := people._target(p, 0.0)
				if Vector2(t.x - p.place.x, t.z - p.place.z).length() > (1.6 if p.bike != null else 0.9):
					far_off += 1
					if OS.get_cmdline_user_args().has("--tell") and far_off % 40 == 1:
						print("    off: %d does %d at %.1f, %.1f, by %.2f m; way %d of %.1f m, cross %d, u %.2f, lane %.2f aim %.2f, next cross %d" % [p.number, p.does, p.place.x, p.place.z, Vector2(t.x - p.place.x, t.z - p.place.z).length(), people.ways.find(p.way), p.way.long, p.way.cross, p.u, p.lane, p.aim, p.next.cross])
				if before.has(p):
					var on: float = (before[p] as Vector3).distance_to(p.place)
					moved += on
					stuck[p] = 0 if on > 0.05 or p.does == People.WAIT else int(stuck.get(p, 0)) + 1
				before[p] = p.place
			looked += 1
			for o in people.all:
				if o.number < p.number and o.place.distance_squared_to(p.place) < 0.09:
					close += 1
					if OS.get_cmdline_user_args().has("--tell") and close % 50 == 1:
						print("    close: %d does %d and %d does %d at %s, ways %d and %d, back %s %s, lane %.2f %.2f" % [p.number, p.does, o.number, o.does, p.place, people.ways.find(p.way), people.ways.find(o.way), p.back, o.back, p.lane, o.lane])
			if k % 300 == 0 and Vector2(p.place.x - road.origin.x, p.place.z - road.origin.z).length() < 150.0:
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p.place + Vector3.UP * 1.2, p.place - Vector3.UP * 1.5, 1))
				if hit.is_empty() or absf(hit["position"].y - p.place.y) > 0.13:
					in_air += 1
					if OS.get_cmdline_user_args().has("--tell") and not hit.is_empty():
						print("    ground: %d does %d at %s, ground %.2f higher, %s %s" % [p.number, p.does, p.place, hit["position"].y - p.place.y, hit["collider"].name, hit["collider"].get_parent().name])
					worst = "%s does %d at %s, ground %s" % [p.number, p.does, p.place, hit.get("position", "none")]
		if k % 300 == 0:
			await get_tree().physics_frame
	var held := 0
	for p in stuck:
		held += 1 if stuck[p] > 8 else 0
		if stuck[p] > 8 and OS.get_cmdline_user_args().has("--tell"):
			print("    stuck: %d does %d for %d s at %s, way %d of %.1f m, u %.2f, lane %.2f, clip %s, next cross %d, with %s" % [p.number, p.does, stuck[p], p.place, people.ways.find(p.way), p.way.long, p.u, p.lane, p.clip, p.next.cross, p.way.on.map(func(o: People.Person) -> String: return "%d %d %.2f %s" % [o.number, o.does, o.u, o.back])])
	print("  %d walk or ride, %.0f m in all, %d went over with green, %d without a light" % [before.size(), moved, people.crossed[0], people.crossed[1]])
	_check(moved / before.size() > long * 0.5, "they get on")
	_check(far_off < looked * 0.01, "off their way: %d of %d" % [far_off, looked])
	_check(in_air < 4, "not on the ground: %d  %s" % [in_air, worst])
	_check(red == 0, "over the road without green: %d" % red)
	_check(close < looked * 0.01, "in each other: %d of %d" % [close, looked])
	_check(held == 0, "stuck: %d" % held)
	_check(people.crossed[0] > 3, "some cross")
	# A car at 60 km/h straight at each of them in turn.
	var hit_by := 0
	for p in people.all:
		if not p.there:
			continue
		var goes := Vector3(sin(p.number), 0.0, cos(p.number)) * 16.0
		eye.global_position = p.place + Vector3.UP * 3.0
		var car := p.place - goes * 1.5
		while (car - p.place).dot(goes) < 60.0:
			car += goes * step
			people._danger = Vector3(car.x, p.place.y, car.z)
			people._danger_goes = goes
			people._step(p, step, 5.0)
			var to := p.place - car
			if absf(to.dot(goes.normalized())) < 2.3 and Vector2(to.x, to.z).cross(Vector2(goes.x, goes.z).normalized()) ** 2 < 0.9 ** 2:
				hit_by += 1
				break
	_check(hit_by == 0, "run over: %d" % hit_by)
	print("PEOPLE TEST %s" % ("passed" if bad == 0 else "FAILED: %d" % bad))
	get_tree().quit(1 if bad else 0)
