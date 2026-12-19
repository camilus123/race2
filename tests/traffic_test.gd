extends Node
## Parks the car in the oncoming lane and checks that the traffic goes round it instead of
## driving into it, then blocks the whole road and checks that the traffic stops:
##   godot --headless --path . --fixed-fps 120 -- --traffic-test --traffic-near

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var traffic: Traffic = main.traffic
	var def := CarDefinition.load_car("saloon_t4")
	c.scripted = true
	c.handbrake = true
	for case: Array in [["parked in the oncoming lane", 2600.0, false], ["road fully blocked", 6400.0, true]]:
		var d0: float = case[1]
		var xf := t.frame_at(d0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		var start := xf.origin - xf.basis.x * Traffic.LANE + Vector3.UP * 0.5
		car.reset_to(Transform3D(xf.basis, start))
		traffic.reset()
		var blockers: Array[KnockableCar] = []
		if case[2]:
			# Two more cars across the other lane and the shoulder, already knocked about.
			for offset: float in [0.2, 2.6, -4.9]:
				var b := KnockableCar.create(def, Color(0.3, 0.3, 0.3), false)
				main.add_child(b)
				b.global_transform = Transform3D(xf.basis.rotated(Vector3.UP, 0.6), xf.origin + xf.basis.x * offset)
				b.crashed = true
				blockers.append(b)
		var passed := 0
		var hit := false
		var closest := INF
		var moving := 0
		var worst_slip := 0.0     # largest angle between where a car points and where it moves
		var last := {}
		for tick in 120 * 30:
			await get_tree().physics_frame
			var now_past := 0
			moving = 0
			for entry: Array in traffic._cars:
				var k: KnockableCar = entry[0]
				if k.crashed and not hit:
					hit = true
					print("    crash at %.1f s: car %.0f m ahead, %.1f m right of centre, %.0f km/h" % [tick / 120.0, float(entry[1]) - d0, entry[4], float(entry[2]) * 3.6])
				if k.visible and last.has(k) and float(entry[2]) > 4.0:
					var step: Vector3 = k.global_position - last[k]
					step.y = 0.0
					var nose := -k.global_transform.basis.z
					nose.y = 0.0
					if step.length() > 0.02 and step.length() < 1.0:
						worst_slip = maxf(worst_slip, rad_to_deg(nose.normalized().angle_to(step.normalized())))
				last[k] = k.global_position
				if k.visible:
					closest = minf(closest, k.global_position.distance_to(car.global_position))
					if float(entry[2]) > 1.0:
						moving += 1
				if float(entry[1]) < d0 - 25.0 and float(entry[1]) > 0.0:
					now_past += 1
			passed = maxi(passed, now_past)
		var drift := Vector2(car.global_position.x - start.x, car.global_position.z - start.z).length()
		var ok := not hit and drift < 1.5 and worst_slip < 4.0
		if case[2]:
			ok = ok and passed == 0 and moving == 0
		else:
			ok = ok and passed >= 2
		if not ok:
			_failures += 1
		print("  [%s] %s: cars past %d, still moving %d, any crash=%s, closest %.1f m, player moved %.2f m, worst sideways slip %.1f deg" % [
			"ok" if ok else "FAIL", case[0], passed, moving, hit, closest, drift, worst_slip])
		for b in blockers:
			b.queue_free()
		await get_tree().physics_frame
	print("TRAFFIC TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
