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
	if traffic == null:
		print("TRAFFIC TEST NOT RUN: this track has no traffic")
		get_tree().quit(2)
		return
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
			for dr in traffic.drivers:
				if dr.dir > 0 or not dr.active:
					continue
				var entry: Array = [dr.car, dr.d, dr.speed, 0.0, dr.lat]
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
	# A car that has been knocked askew but is still on its wheels: it must put its hazard lights
	# on, then straighten up and drive off, without anyone running into it.
	var xf2 := t.frame_at(9800.0, 0.0)
	main.track_world.streamer.prime(xf2.origin)
	car.reset_to(Transform3D(xf2.basis, xf2.origin + xf2.basis.x * 7.5 + Vector3.UP * 0.5))   # the player waits off the road
	traffic.reset()
	var victim: Traffic.Driver = null
	var wrecked_at := 0.0
	var hazards_seen := false
	var any_other_crash := false
	for tick in 120 * 40:
		await get_tree().physics_frame
		if victim == null:
			for dr in traffic.drivers:
				if dr.dir < 0 and dr.active and dr.car.visible and dr.d - 9800.0 < 45.0 and dr.d - 9800.0 > 25.0:
					victim = dr
					wrecked_at = dr.d
					dr.car.global_transform = Transform3D(dr.car.global_transform.basis.rotated(Vector3.UP, 1.2), dr.car.global_position)
					dr.car._wreck()
					break
			continue
		if victim.car.crashed and victim.car.visual._blink_l and victim.car.visual._blink_r:
			hazards_seen = true
		for dr in traffic.drivers:
			if dr != victim and dr.car.crashed:
				any_other_crash = true
	var drove := victim != null and not victim.car.crashed and wrecked_at - victim.d > 40.0
	var straight := victim != null and absf(victim.lat + Traffic.LANE) < 0.6 and victim.recover <= 0.0
	var ok3 := drove and straight and hazards_seen and not any_other_crash
	if not ok3:
		_failures += 1
	print("  [%s] knocked askew, then drives off: hazards=%s, drove %.0f m, back in lane=%s, others crashed=%s" % [
		"ok" if ok3 else "FAIL", hazards_seen, (wrecked_at - victim.d) if victim != null else 0.0, straight, any_other_crash])
	# Slower cars going the player's way exist and keep to the player's lane.
	var same := 0
	for dr in traffic.drivers:
		if dr.dir > 0 and dr.active and absf(dr.lat - Traffic.LANE) < 0.5 and dr.cruise < 19.0:
			same += 1
	if same < 2:
		_failures += 1
	print("  [%s] slower traffic in the player's lane: %d cars" % ["ok" if same >= 2 else "FAIL", same])
	# Splashes: with the player standing by the road, passing cars throw up water from the puddles
	# in heavy rain, and none on a dry day.
	var p: Puddles = main.puddles
	var thrown: Array = []
	for kind: int in [3, 0]:
		main.weather.apply(kind)
		var xf := t.frame_at(2600.0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		car.reset_to(Transform3D(xf.basis, xf.origin + xf.basis.x * 7.0 + Vector3.UP * 0.5))
		traffic.reset()
		for tick in 120 * 3:
			await get_tree().physics_frame
		var before := p.thrown
		for tick in 120 * 25:
			await get_tree().physics_frame
		thrown.append(p.thrown - before)
	var wet_ok: bool = thrown[0] > 20 and thrown[1] == 0
	if not wet_ok:
		_failures += 1
	print("  [%s] passing cars in 25 s: %d drops and sheets of water thrown up in heavy rain, %d on a dry day" % ["ok" if wet_ok else "FAIL", thrown[0], thrown[1]])
	main.weather.apply(0)

	print("TRAFFIC TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
