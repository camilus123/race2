extends Node
## Drops the car beside the road at several places, on both sides, and checks it can drive back on
## without getting stuck on the edge or being thrown around:
##   godot --headless --path . --fixed-fps 120 -- --rejoin-test

const SPOTS := [600.0, 2500.0, 6000.0, 9500.0, 14500.0, 17500.0]

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	c.scripted = true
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
