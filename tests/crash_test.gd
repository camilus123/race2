extends Node
## Drives the car into a parked car and into an oncoming one and checks that both are pushed like
## cars, that speed is lost, and that nothing is thrown into the air:
##   godot --headless --path . --fixed-fps 120 -- --crash-test

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var def := CarDefinition.load_car("saloon_t4")
	c.scripted = true
	# [name, start distance, other car's speed towards the player, sideways offset of the other car]
	for case: Array in [["parked, square on", 2600.0, 0.0, 0.0], ["parked, corner", 6400.0, 0.0, 1.1],
			["oncoming, square on", 2600.0, 18.0, 0.0], ["oncoming, glancing", 6400.0, 18.0, 1.3]]:
		var d0: float = case[1]
		var xf := t.frame_at(d0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.5))
		var other := KnockableCar.create(def, Color(0.2, 0.3, 0.6), float(case[2]) > 0.0)
		var oxf := t.frame_at(d0 + 70.0, 0.0)
		oxf.origin += oxf.basis.x * float(case[3])
		oxf.basis = oxf.basis.rotated(Vector3.UP, PI)
		main.add_child(other)
		other.global_transform = oxf
		other.cruise = -t.tangent(t.index_at(d0 + 70.0)) * float(case[2])
		var start := oxf.origin
		var idx := -1
		var peak_speed := 0.0
		var speed_after := INF
		var max_lift := 0.0
		var min_up := 1.0
		var hit_tick := -1
		var ticks := 0
		while ticks < 120 * 9:
			await get_tree().physics_frame
			ticks += 1
			idx = t.nearest_index(car.global_position, idx)
			var aim := t.points[mini(idx + 12, t.count() - 1)]
			var local := car.global_transform.affine_inverse() * aim
			c.steer = clampf(atan2(local.x, -local.z) * 2.0, -1.0, 1.0) if hit_tick < 0 else 0.0
			c.throttle = 1.0 if hit_tick < 0 else 0.0
			if not other.live and float(case[2]) > 0.0:
				other.global_position += other.cruise / 120.0
			if hit_tick < 0:
				peak_speed = maxf(peak_speed, car.linear_velocity.length())
				if other.crashed:
					hit_tick = ticks
			else:
				if ticks == hit_tick + 12:
					speed_after = car.linear_velocity.length()
				var road_y := t.points[t.nearest_index(car.global_position, idx)].y
				max_lift = maxf(max_lift, maxf(car.global_position.y - road_y, other.global_position.y - road_y))
				min_up = minf(min_up, minf(car.global_transform.basis.y.y, other.global_transform.basis.y.y))
				if ticks > hit_tick + 120 * 3:
					break
		var moved := other.global_position.distance_to(start)
		var ok := hit_tick > 0 and moved > 1.0 and speed_after < peak_speed * 0.95 and max_lift < 2.0 and min_up > 0.3
		if not ok:
			_failures += 1
		print("  [%s] %s: hit=%s, speed %.0f -> %.0f km/h, other car moved %.1f m, highest %.2f m, least upright %.2f" % [
			"ok" if ok else "FAIL", case[0], hit_tick > 0, peak_speed * 3.6, speed_after * 3.6, moved, max_lift, min_up])
		other.queue_free()
		await get_tree().physics_frame
	print("CRASH TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
