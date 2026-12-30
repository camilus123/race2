extends Node
## Whether the game keeps up with a car at 412 km/h, and stays in one piece when it hits something:
##   godot --headless --path . --max-fps 120 -- --fast-test --track=<id> --car=velebit_burja
## In real time, so that the ground is made as in the game, beside it, and not waited for.
## The car is led along the whole road at that speed (no car could take the bends); then it is let go,
## into a parked car, an oncoming one, and off the road.

const SPEED := 412.0 / 3.6
# How far anything may fly up, in metres; more would mean that something gave the car a push of its own. Not above the
# ground below it, which falls away beside a mountain road: off the road it counts from where the car left it, and the slopes
# are ramps at this speed (44 m has been seen); after a hit it counts from the road beside it, which may run downhill.
const HIGHEST := 60.0
const HIGHEST_STRUCK := 25.0

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail := "") -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _tick() -> void:
	await get_tree().physics_frame


func _ground(p: Vector3) -> float:
	var hit := (main.car as Car).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p + Vector3.DOWN * 60.0, Breakables.GROUND))
	return float(hit.position.y) if not hit.is_empty() else NAN


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	c.scripted = true
	if main.traffic != null:
		main.traffic.enabled = false
	main.camera.mode_index = 0
	var d := t.start_dist
	car.reset_to(t.frame_at(d, 0.0))
	main.track_world.streamer.prime(car.global_position)
	main.camera.snap()
	await _tick()
	var ticks := 0
	var holes := 0
	var beside := 0
	var low := INF
	var far := 0.0
	var began := Time.get_ticks_msec()
	var only_hits := OS.get_cmdline_user_args().has("--only=hits")        # without the drive along the road
	while d < t.finish_dist - 5.0 and not only_hits:
		d += SPEED / 120.0
		ticks += 1
		var xf := t.frame_at(d, 0.0)
		car.global_transform = xf
		car.linear_velocity = -xf.basis.z * SPEED
		car.angular_velocity = Vector3.ZERO
		await _tick()
		if ticks % 4 == 0:
			if is_nan(_ground(xf.origin)):
				holes += 1
			# And where it could get to within a second if it left the road.
			var off := xf.origin - xf.basis.z * SPEED * 0.8 + xf.basis.x * 12.0
			var there := car.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(off + Vector3.UP * 200.0, off + Vector3.DOWN * 300.0, Breakables.GROUND))
			if there.is_empty():
				beside += 1
			var cam: Vector3 = main.camera.global_position
			far = maxf(far, cam.distance_to(car.global_position))
			var under := _ground(cam)
			if not is_nan(under):
				low = minf(low, cam.y - under)
	var took := (Time.get_ticks_msec() - began) / 1000.0
	print("  %.1f km of road at %.0f km/h in %.0f s (%.0f s by the clock)" % [(d - t.start_dist) / 1000.0, SPEED * 3.6, ticks / 120.0, took])
	if not only_hits:
		_check("there is always road under the car", holes == 0, "%d of %d looks found none" % [holes, ticks / 4])
		_check("and ground beside it, 90 m ahead", beside == 0, "%d of %d looks found none" % [beside, ticks / 4])
		_check("the camera keeps up and stays above the ground", far < 16.0 and low > 0.2, "at most %.1f m from the car, at least %.2f m up" % [far, low])

		await _with_traffic(car, t)

	var straight := _straightest(t, 120.0)
	for case: Array in [["a parked car", 0.0], ["an oncoming car", 20.0]]:
		car.reset_to(t.frame_at(straight, 0.05))
		main.track_world.streamer.prime(car.global_position)
		main.camera.snap()
		for i in 30:
			await _tick()
		var other := KnockableCar.create(KnockableCar.named("saloon")["def"], Color(0.2, 0.3, 0.6), float(case[1]) > 0.0)
		var at := t.frame_at(straight + 65.0, 0.0)
		other.global_transform = Transform3D(at.basis.rotated(Vector3.UP, PI), at.origin)
		main.add_child(other)
		other.global_transform = Transform3D(at.basis.rotated(Vector3.UP, PI), at.origin)
		other.cruise = at.basis.z.normalized() * float(case[1])
		other.player = car
		var way := (at.origin - car.global_position).normalized()
		car.global_basis = Basis.looking_at(way, Vector3.UP)
		car.linear_velocity = way * SPEED
		var hits: int = CrashFx.instance.hits if CrashFx.instance != null else 0
		await _let_go(car, t, "into %s at %.0f km/h" % [case[0], SPEED * 3.6], other)
		_check("  they have met, and it shows", other.crashed and CrashFx.instance.hits > hits and car.visual.damaged, "%d hits shown, crashed: %s, damaged: %s, other car at %.0f km/h" % [CrashFx.instance.hits - hits, other.crashed, car.visual.damaged, other.linear_velocity.length() * 3.6])
		_check("  the other car is above the ground too", _above(other.global_position), str(other.global_position))
		other.queue_free()
		car.visual.repair()
	for side: float in [-1.0, 1.0]:
		car.reset_to(t.frame_at(straight, 0.05))
		main.track_world.streamer.prime(car.global_position)
		main.camera.snap()
		for i in 30:
			await _tick()
		var xf := t.frame_at(straight, 0.0)
		car.global_basis = xf.basis.rotated(Vector3.UP, side * 0.35)
		car.linear_velocity = -car.global_basis.z * SPEED
		await _let_go(car, t, "off the road to the %s at %.0f km/h" % ["left" if side > 0.0 else "right", SPEED * 3.6])
		car.visual.repair()
	print("FAST TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


## Four kilometres among busy traffic, led along just above it: nobody may be put on the road in plain sight.
func _with_traffic(car: Car, t: TrackData) -> void:
	var tr: Traffic = main.traffic
	if tr == null:
		tr = LaneTraffic.suited(t)
		main.add_child(tr)
		tr.setup(t, car, main.sky)
	tr.amount = 2
	tr.enabled = true
	tr.reset()
	var was := {}
	var moved := 0
	var nearest := INF
	var fine := true
	var met := {}
	var d := t.start_dist + 200.0
	while d < minf(t.start_dist + 4200.0, t.finish_dist - 800.0):
		d += SPEED / 120.0
		var xf := t.frame_at(d, 0.0)
		car.global_transform = xf.translated(Vector3.UP * 3.5)
		car.linear_velocity = -xf.basis.z * SPEED
		car.angular_velocity = Vector3.ZERO
		await _tick()
		for dr in tr.drivers:
			if not dr.active:
				continue
			fine = fine and dr.car.global_position.is_finite() and (dr.d < 0.0 or tr is LaneTraffic or absf(dr.car.global_position.distance_to(t.points[t.index_at(dr.d)])) < 12.0)
			if absf(dr.d - d) < 10.0:
				met[dr] = int(met.get(dr, 0)) + 1
			if was.has(dr) and absf(dr.d - float(was[dr])) > 40.0:
				moved += 1
				nearest = minf(nearest, dr.car.global_position.distance_to(car.global_position))
			was[dr] = dr.d
	tr.enabled = false
	_check("traffic at that speed: cars passed are put back on the road far ahead", fine and moved > 0 and not met.is_empty() and nearest > 180.0, "%d put back, the nearest %.0f m away, %d drivers met" % [moved, nearest, met.size()])


func _above(p: Vector3) -> bool:
	var hit := (main.car as Car).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 400.0, p + Vector3.DOWN * 400.0, Breakables.GROUND))
	return not hit.is_empty() and (main.car as Car).get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.6, p + Vector3.DOWN * 400.0, Breakables.GROUND)).is_empty() == false


func _let_go(car: Car, t: TrackData, what: String, other: Node3D = null) -> void:
	var from := car.global_position
	var spin := 0.0
	var high := 0.0
	var near := t.nearest_index(from)
	var other_near := near
	var struck := 0.0
	var fine := true
	var aiming := other != null
	for i in 120 * 6:
		if aiming:
			# Held on its aim until just before they meet: on a banked mountain road it drifts two metres in this
			# half second with nobody steering, and slips past the other car.
			var to := other.global_position - car.global_position
			aiming = to.length() > 14.0
			var flat := Vector3(to.x, 0.0, to.z).normalized()
			var v := car.linear_velocity
			var level := Vector2(v.x, v.z).length()
			car.linear_velocity = Vector3(flat.x * level, v.y, flat.z * level)
			car.angular_velocity.y = wrapf(atan2(-flat.x, -flat.z) - car.global_rotation.y, -PI, PI) * 20.0
		await _tick()
		var p := car.global_position
		fine = fine and p.is_finite() and car.linear_velocity.is_finite() and car.linear_velocity.length() < SPEED * 1.3
		spin = maxf(spin, car.angular_velocity.length())
		if other == null:
			high = maxf(high, p.y - from.y)
		else:
			near = t.nearest_index(p, near)
			other_near = t.nearest_index(other.global_position, other_near)
			high = maxf(high, p.y - t.points[near].y)
			struck = maxf(struck, other.global_position.y - t.points[other_near].y)
	_check(what, fine and high < (HIGHEST_STRUCK if other != null else HIGHEST) and struck < HIGHEST_STRUCK and _above(car.global_position), "%.0f m on after 6 s, %.0f km/h left, rose by %.1f m at most%s, ends above the ground" % [from.distance_to(car.global_position), car.linear_velocity.length() * 3.6, high, "" if other == null else ", the other by %.1f m" % struck])


func _straightest(t: TrackData, length: float) -> float:
	var best := t.start_dist
	var least := INF
	var d := t.start_dist
	while d + length < t.finish_dist:
		var a := t.points[t.index_at(d)]
		var across := t.tangent(t.index_at(d + 10.0)).cross(Vector3.UP).normalized()
		var off := 0.0
		for m in range(0, int(length), 10):
			off = maxf(off, absf((t.points[t.index_at(d + m)] - a).dot(across)))
		if off < least:
			least = off
			best = d
		d += 5.0
	return best
