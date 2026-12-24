extends Node
## Parks the car in the oncoming lane and checks that the traffic goes round it instead of
## driving into it, then blocks the whole road and checks that the traffic stops. Also that both lanes
## are clear of walls, rails, trees and signs all the way, and that cars can meet on every metre of the road:
##   godot --headless --path . --fixed-fps 120 -- --traffic-test --traffic-near

var main: Node
var _failures := 0


## The straightest place within 700 m of a distance, on a winding road; the distance itself elsewhere.
func _even(t: TrackData, d: float) -> float:
	if not t.stacked:
		return d
	var best := d
	var least := INF
	for at in range(int(d) - 700, int(d) + 700, 10):
		var turn := 0.0
		for i in range(t.index_at(at - 40.0), t.index_at(at + 120.0)):
			turn += t.curvature[i]
			if t.is_bridge(i):
				turn += 1.0
		if turn < least:
			least = turn
			best = at
	return best


## Puts the player beside the road, out of the way. On a mountainside it is held there.
func _wait_beside(t: TrackData, d: float, off: float) -> void:
	var car: Car = main.car
	var xf := t.frame_at(d, 0.0)
	main.track_world.streamer.prime(xf.origin)
	car.reset_to(Transform3D(xf.basis, xf.origin + xf.basis.x * off + Vector3.UP * 0.5))
	car.freeze = t.stacked


## Where a car stands that drives in a lane, as Traffic puts it.
static func _pose(t: TrackData, i: int, dir: float, lat: float) -> Transform3D:
	var along := t.tangent(i)
	var right := Vector3(along.x, 0, along.z).normalized().cross(Vector3.UP)
	return Transform3D(Basis.looking_at(along * dir, Vector3.UP).rotated(along, -t.bank[i]), t.points[i] + right * lat + Vector3.UP * (lat * tan(t.bank[i])))


## Whether two car bodies overlap, seen from above.
static func _overlap(a: Transform3D, b: Transform3D, size: Vector3) -> bool:
	if absf(a.origin.y - b.origin.y) > 1.5:
		return false
	var off := Vector2(b.origin.x - a.origin.x, b.origin.z - a.origin.z)
	for axis: Vector3 in [a.basis.x, a.basis.z, b.basis.x, b.basis.z]:
		var n := Vector2(axis.x, axis.z).normalized()
		var reach := 0.0
		for q: Transform3D in [a, b]:
			reach += absf(Vector2(q.basis.x.x, q.basis.x.z).dot(n)) * size.x * 0.5 + absf(Vector2(q.basis.z.x, q.basis.z.z).dot(n)) * size.z * 0.5
		if absf(off.dot(n)) > reach:
			return false
	return true


func _whole_road(t: TrackData, traffic: Traffic) -> void:
	var space: PhysicsDirectSpaceState3D = main.car.get_world_3d().direct_space_state
	var size := Vector3.ZERO
	for kind: Dictionary in KnockableCar.variants():
		size = size.max((kind["def"] as CarDefinition).collision_size)
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 0.9, size.z)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 1
	q.exclude = [main.car.get_rid()]
	var struck := {}
	var tight: Array = []
	var beside := 0          # the same look a little further out, which has to find what stands there
	for i in range(t.index_at(40.0), t.index_at((t.count() - 1) * t.spacing - 40.0)):
		if i % t.steps(300.0) == 0 or i == t.index_at(40.0):
			main.track_world.streamer.prime(t.points[i])
			await get_tree().physics_frame
			await get_tree().physics_frame
		var lane := traffic.lane_at(i)
		var one := _pose(t, i, 1.0, lane)
		var two := _pose(t, i, -1.0, -lane)
		if _overlap(one, two, size):
			tight.append(i * t.spacing)
		for xf: Transform3D in [one, two]:
			q.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 0.85)
			for hit: Dictionary in space.intersect_shape(q, 8):
				var who: Object = hit["collider"]
				if who is StaticBody3D and (who as StaticBody3D).collision_layer & Breakables.GROUND == 0:
					struck["%d m %s" % [i * t.spacing, "own lane" if xf == one else "other lane"]] = str((who as Node).get_path()).right(40)
		for side: float in [-1.0, 1.0]:
			var out := _pose(t, i, side, side * (t.width_at(i) * 0.5 + t.shoulder + t.verge - 0.5))
			q.transform = Transform3D(out.basis, out.origin + out.basis.y * 0.85)
			for hit: Dictionary in space.intersect_shape(q, 8):
				if hit["collider"] is StaticBody3D and (hit["collider"] as StaticBody3D).collision_layer & Breakables.GROUND == 0:
					beside += 1
					break
	_say(beside > 10, "a look just beside the road does find rails, walls or trees", "at %d places" % beside)
	_say(struck.is_empty(), "both lanes are clear of walls, rails, trees and houses all the way", "%d places%s" % [struck.size(), "" if struck.is_empty() else ": " + str(struck).left(400)])
	_say(tight.is_empty(), "two cars can meet on every metre of the road", "bodies %.2f m wide touch at %d places %s" % [size.x, tight.size(), str(tight).left(200)])


## Cars that drive by themselves for a while where the road is at its most twisting.
func _meetings(t: TrackData, traffic: Traffic) -> void:
	var most := 0.0
	var at := 2600.0
	for d in range(1500, int(t.length) - 1500, 100):
		var turn := 0.0
		for i in range(t.index_at(d - 150.0), t.index_at(d + 150.0)):
			turn += t.curvature[i]
		if turn > most:
			most = turn
			at = d
	_wait_beside(t, at, 9.0)
	traffic.reset()
	var met := {}
	var touching := {}
	var crashed := false
	var least := INF
	for tick in 120 * 60:
		await get_tree().physics_frame
		for a in traffic.drivers:
			crashed = crashed or (a.active and a.car.crashed)
			for b in traffic.drivers:
				if a.dir > 0 or b == a or not a.active or not b.active or not a.car.visible or not b.car.visible:
					continue
				if absf(a.d - b.d) < 30.0 and b.dir > 0:
					met[[a.slot, b.slot, int(a.d / 200.0)]] = true
				if absf(a.d - b.d) < 8.0:
					least = minf(least, a.car.global_position.distance_to(b.car.global_position))
					if _overlap(a.car.global_transform, b.car.global_transform, a.car.def.collision_size.max(b.car.def.collision_size)):
						touching[int(a.d)] = true
	_say(met.size() > 0 and touching.is_empty() and not crashed, "cars meeting where the road twists most, at %.0f m" % at, "%d meetings in 60 s, middles %.1f m apart at least, bodies overlap at %s, crash=%s" % [met.size(), least, touching.keys(), crashed])


func _say(ok: bool, what: String, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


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
		var d0 := _even(t, case[1])
		var xf := t.frame_at(d0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		var start := xf.origin - xf.basis.x * traffic.lane_at(t.index_at(d0)) + Vector3.UP * 0.5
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
	var d2 := _even(t, 9800.0)
	_wait_beside(t, d2, 7.5)
	traffic.reset()
	var victim: Traffic.Driver = null
	var wrecked_at := 0.0
	var hazards_seen := false
	var any_other_crash := false
	for tick in 120 * 40:
		await get_tree().physics_frame
		if victim == null:
			for dr in traffic.drivers:
				if dr.dir < 0 and dr.active and dr.car.visible and dr.d - d2 < 45.0 and dr.d - d2 > 25.0:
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
	var straight := victim != null and absf(victim.lat + traffic.lane_at(t.index_at(maxf(victim.d, 0.0)))) < 0.6 and victim.recover <= 0.0
	var ok3 := drove and straight and hazards_seen and not any_other_crash
	if not ok3:
		_failures += 1
	print("  [%s] knocked askew, then drives off: hazards=%s, drove %.0f m, back in lane=%s, others crashed=%s" % [
		"ok" if ok3 else "FAIL", hazards_seen, (wrecked_at - victim.d) if victim != null else 0.0, straight, any_other_crash])
	# Slower cars going the player's way exist and keep to the player's lane.
	var same := 0
	for dr in traffic.drivers:
		if dr.dir > 0 and dr.active and absf(dr.lat - traffic.lane_at(t.index_at(maxf(dr.d, 0.0)))) < 0.5 and dr.cruise < 19.0:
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
		_wait_beside(t, _even(t, 2600.0), 7.0)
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
	if t.stacked:           # on the coast the cars that are only drawn have always been able to pass through each other
		await _meetings(t, traffic)
	car.freeze = false
	await _whole_road(t, traffic)

	print("TRAFFIC TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
