extends Node
## Drops the car beside the road at several places, on both sides, and checks it can drive back on
## without getting stuck on the edge or being thrown around:
##   godot --headless --path . --fixed-fps 120 -- --rejoin-test
## With --strip it drives over the raised strip between two directions instead, where the track has one: at 60 and 150 km/h,
## slanting over to the other side. The car has to get across without a wall, a leap or a roll.

const STRIP_SPOTS := {60.0: [6238.0, 7300.0, 8190.0, 14838.0, 15585.0], 150.0: [6250.0, 7300.0, 8190.0, 14868.0, 15473.0]}          # between two lamps
const SPOTS := [600.0, 2500.0, 6000.0, 9500.0, 14500.0, 17500.0]

var main: Node
var _failures := 0
var _top := 0.0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	c.scripted = true
	if OS.get_cmdline_user_args().has("--strip"):
		await _strip(car, c, t)
		return
	# On a narrow verge the whole car has to fit beside the road without standing on the guard rail.
	var clear := t.shoulder + t.verge - Roadside.RAIL_INSET - 0.2 - car.def.half_track
	# Eight seconds for a car that does 0-100 in 5.2; a slower one gets as much longer.
	var patience := 8.0 * maxf(1.0, float(car.def.figures.get("zero_100", 5.2)) / 5.2)
	for d: float in SPOTS:
		if d > t.finish_dist:
			continue
		for side: float in [-1.0, 1.0]:
			var xf := t.frame_at(d, 0.0)
			var offset: float = side * (t.width_at(t.index_at(d)) * 0.5 + minf(5.0, clear))   # out on the verge ramp
			var start := xf.origin + xf.basis.x * offset
			main.track_world.streamer.prime(start)
			# Find the ground under the start point so the car is placed on it, not inside it.
			var q := PhysicsRayQueryParameters3D.create(start + Vector3.UP * 30.0, start - Vector3.UP * 60.0)
			q.exclude = [car.get_rid()]
			var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
			if hit.is_empty():
				print("  [skip] %.0f m side %+.0f: no ground" % [d, side])
				continue
			car.reset_to(Transform3D(xf.basis, hit.position + Vector3.UP * 0.4))
			var idx := -1
			var worst_spin := 0.0
			var min_up := 1.0
			var back := false
			var ticks := 0
			while ticks < 120 * patience:
				await get_tree().physics_frame
				ticks += 1
				idx = t.nearest_index(car.global_position, idx)
				var target := t.points[mini(idx + t.steps(24.0 if not t.stacked else 9.0), t.count() - 1)]
				var local := car.global_transform.affine_inverse() * target
				c.steer = clampf(atan2(local.x, -local.z) * 2.0, -1.0, 1.0)
				# As anyone would, with more throttle the steeper it goes up.
				c.throttle = clampf(0.6 - car.global_basis.z.y * 3.0, 0.6, 1.0)
				worst_spin = maxf(worst_spin, car.angular_velocity.length())
				min_up = minf(min_up, car.global_transform.basis.y.y)
				var err := Vector2(car.global_position.x - t.points[idx].x, car.global_position.z - t.points[idx].z).length()
				if err < 2.0 and car.forward_speed > 5.0:
					back = true
					break
			var ok := back and min_up > 0.8 and worst_spin < 2.5
			if not ok:
				_failures += 1
			print("  [%s] %5.0f m side %+.0f: back on road=%s in %.1f s, min up %.2f, peak spin %.1f rad/s" % [
				"ok" if ok else "FAIL", d, side, back, ticks / 120.0, min_up, worst_spin])
	print("REJOIN TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _strip(car: Car, c: CarInput, t: TrackData) -> void:
	for kmh: float in STRIP_SPOTS:
		for d: float in STRIP_SPOTS[kmh]:
			for to_left: bool in [true, false]:
				var turn := deg_to_rad(18.0 if kmh < 100.0 else 9.0) * (1.0 if to_left else -1.0)
				var xf := t.frame_at(d, 0.0)
				var start := xf.origin + xf.basis.x * (0.0 if to_left else -9.0)
				main.track_world.streamer.prime(start)
				await get_tree().physics_frame
				var q := PhysicsRayQueryParameters3D.create(start + Vector3.UP * 5.0, start - Vector3.UP * 10.0)
				q.exclude = [car.get_rid()]
				var hit := car.get_world_3d().direct_space_state.intersect_ray(q)
				if hit.is_empty():
					_failures += 1
					print("  [FAIL] %.0f m: no ground" % d)
					continue
				var way := Basis(Vector3.UP, turn) * xf.basis
				car.reset_to(Transform3D(way, hit.position + Vector3.UP * 0.35))
				for k in 30:
					await get_tree().physics_frame
				car.linear_velocity = -way.z * kmh / 3.6
				var idx := -1
				var up := 0.0
				var high := 0.0
				var min_up := 1.0
				var spin := 0.0
				var before := 0.0
				var ticks := 0
				var lat := 0.0
				while ticks < 360:
					await get_tree().physics_frame
					ticks += 1
					idx = t.nearest_index(car.global_position, idx)
					var side := car.global_position - t.points[idx]
					lat = side.dot(t.frame_at(d, 0.0).basis.x)
					c.steer = 0.0
					c.throttle = 0.35
					if ticks == 20:
						before = car.linear_velocity.length()
						high = side.y
					if ticks > 20:
						up = maxf(up, car.linear_velocity.y)
						min_up = minf(min_up, car.global_basis.y.y)
						spin = maxf(spin, car.angular_velocity.length())
						_top = maxf(_top, side.y - high)
					if to_left and lat < -7.5 or not to_left and lat > -0.5:
						break
				var over := lat < -7.5 if to_left else lat > -0.5
				var after := car.linear_velocity.length()
				var ok := over and min_up > 0.9 and _top < 0.6 and up < 3.0 and after > before * 0.75
				if not over:                       # what stands there: a lamp is no fault of the strip
					var near := [99.0, ""]
					for kind: String in main.track_world.things.places:
						for at: Transform3D in main.track_world.things.places[kind]:
							if at.origin.distance_to(car.global_position) < near[0]:
								near = [at.origin.distance_to(car.global_position), kind]
					print("  stopped at %.0f m, %.1f m to the right, %.1f m from: %s" % [t.distance_at(car.global_position, idx), lat, near[0], near[1]])
				if not ok:
					_failures += 1
				print("  [%s] %5.0f m, %3.0f km/h to the %s: over=%s in %.1f s, %3.0f to %3.0f km/h, body rises %.2f m at most, %.1f m/s upwards, min up %.2f, spin %.1f rad/s" % [
					"ok" if ok else "FAIL", d, kmh, "left" if to_left else "right", over, ticks / 120.0, before * 3.6, after * 3.6, _top, up, min_up, spin])
				_top = 0.0
	print("STRIP TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
