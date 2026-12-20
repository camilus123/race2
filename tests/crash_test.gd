extends Node
## Drives the car into a parked car and into an oncoming one and checks that both are pushed like
## cars, that speed is lost, and that nothing is thrown into the air:
##   godot --headless --path . --fixed-fps 120 -- --crash-test

var main: Node
var _failures := 0
var _shots := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var def := CarDefinition.load_car("saloon_t4")
	c.scripted = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.get_slice("=", 1)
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
				if _shots != "":
					# --shots=<path>: pictures of the crash, for looking at the sparks, dents and marks.
					c.handbrake = true
					c.steer = 0.5
					if ticks == hit_tick + 14 or ticks == hit_tick + 330:
						await RenderingServer.frame_post_draw
						get_viewport().get_texture().get_image().save_png("%s_%s.png" % [_shots, "a" if ticks == hit_tick + 14 else "b"])
						if ticks == hit_tick + 330:
							get_tree().quit(0)
							return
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
	# Sliding with the handbrake on must leave marks on the road.
	var sxf := t.frame_at(2600.0, 0.0)
	main.track_world.streamer.prime(sxf.origin)
	car.reset_to(Transform3D(sxf.basis, sxf.origin + Vector3.UP * 0.5))
	# Ordinary driving, weaving gently from side to side, must not.
	var weave_from := 0
	var weave_marks := 0
	var weave_speed := 0.0
	var before := 0
	for tick in 120 * 9:
		await get_tree().physics_frame
		var sliding := tick >= 840
		c.throttle = 0.0 if sliding else (1.0 if tick < 360 else 0.5)
		c.handbrake = sliding
		c.steer = 0.6 if sliding else (0.0 if tick < 360 else 0.22 * sin(tick * 0.03))
		if tick == 360:
			weave_from = main.tyre_fx.marks
		if tick == 839:
			weave_marks = main.tyre_fx.marks - weave_from
			before = main.tyre_fx.marks
			weave_speed = car.linear_velocity.length() * 3.6
	if weave_marks > 0:
		_failures += 1
	print("  [%s] gentle weaving at %.0f km/h leaves no marks: %d pieces" % ["ok" if weave_marks == 0 else "FAIL", weave_speed, weave_marks])
	c.handbrake = false
	c.steer = 0.0
	var laid: int = main.tyre_fx.marks - before
	if laid < 20:
		_failures += 1
	print("  [%s] handbrake slide leaves tyre marks: %d pieces" % ["ok" if laid >= 20 else "FAIL", laid])
	# A car thrown into a roll must not tumble and slide on for ever: sideways along the road at
	# speed, already turning over, it has to be at rest within a few seconds.
	# [speed, how far over it starts (in half turns), seconds allowed, metres allowed, what]
	for case: Array in [[22.0, 0.55, 4.0, 45.0, "thrown onto its side, rolling"], [42.0, 0.55, 6.0, 130.0, "thrown onto its side, rolling"],
			[22.0, 1.0, 4.0, 45.0, "sliding on its roof"], [42.0, 1.0, 6.0, 130.0, "sliding on its roof"]]:
		var v: float = case[0]
		var rxf := t.frame_at(2600.0, 0.0)
		var along := t.tangent(t.index_at(2600.0))
		main.track_world.streamer.prime(rxf.origin)
		await get_tree().physics_frame
		# Sideways to the road and already over, a metre and a bit up.
		car.reset_to(Transform3D(rxf.basis.rotated(Vector3.UP, PI * 0.5).rotated(Vector3.UP.cross(along).normalized(), PI * float(case[1])), rxf.origin + Vector3.UP * 1.3))
		c.throttle = 0.0
		c.steer = 0.0
		c.handbrake = true      # so that, back on its wheels, it does not coast on down the road
		await get_tree().physics_frame
		car.linear_velocity = along * v
		car.angular_velocity = Vector3.UP.cross(along).normalized() * 6.0
		var from := car.global_position
		var still := 0
		var rest_tick := -1
		var highest := 0.0
		var turned := 0.0
		for tick in 120 * 30:
			await get_tree().physics_frame
			turned += car.angular_velocity.length() / 120.0
			var road_y := t.points[t.nearest_index(car.global_position)].y
			highest = maxf(highest, car.global_position.y - road_y)
			if car.linear_velocity.length() < 0.5 and car.angular_velocity.length() < 0.3:
				still += 1
				if still >= 60:
					rest_tick = tick - 59
					break
			else:
				still = 0
		var took := rest_tick / 120.0 if rest_tick >= 0 else 99.0
		var went := car.global_position.distance_to(from)
		var ok_roll: bool = took < float(case[2]) and went < float(case[3])
		if not ok_roll:
			_failures += 1
		print("  [%s] %s at %.0f km/h: at rest after %.1f s and %.0f m, %.1f turns, highest %.1f m above the road, ends %s (wanted under %.0f s and %.0f m)" % [
			"ok" if ok_roll else "FAIL", case[4], v * 3.6, took, went, turned / TAU, highest,
			"on its wheels" if car.global_transform.basis.y.y > 0.7 else ("on its roof" if car.global_transform.basis.y.y < -0.7 else "on its side"), case[2], case[3]])
	c.handbrake = false
	# Every one of those hits must have thrown sparks and debris, dented the player's car, and be
	# undone by a repair.
	var fx: CrashFx = CrashFx.instance
	var shown: bool = fx != null and fx.hits >= 4 and main.car.visual.damaged
	main.car.visual.repair()
	shown = shown and not main.car.visual.damaged
	if not shown:
		_failures += 1
	print("  [%s] crash effects: %d hits shown, player's car dented and repaired=%s" % ["ok" if shown else "FAIL", fx.hits if fx != null else -1, shown])
	print("CRASH TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
