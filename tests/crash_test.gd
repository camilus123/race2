extends Node
## Drives the car into a parked car and into an oncoming one and checks that both are pushed like
## cars, that speed is lost, and that nothing is thrown into the air:
##   godot --headless --path . --fixed-fps 120 -- --crash-test
## --other=<name> takes another of the vehicles in data/traffic instead of the saloon.
## --hits only hits each kind of vehicle from many sides at many speeds (with --tell every blow is listed) and checks that none
## is thrown higher or faster than such a blow can throw it.

var main: Node
var _failures := 0
var _spot := 2600.0             # metres along the road where it is straight enough to crash
var _spot2 := 6400.0
var _shots := ""


func _ready() -> void:
	_run.call_deferred()


## Where the road strays least from a straight line over so many metres, well away from `not_at`.
func _straightest(t: TrackData, length: float, not_at: float) -> float:
	var best := 0.0
	var least := INF
	var d := t.start_dist
	while d + length < t.finish_dist:
		if not_at < 0.0 or absf(d - not_at) > length * 2.0:
			var a := t.points[t.index_at(d)]
			var along := t.tangent(t.index_at(d + 10.0))
			var across := along.cross(Vector3.UP).normalized()
			var off := 0.0
			for m in range(0, int(length), 10):
				off = maxf(off, absf((t.points[t.index_at(d + m)] - a).dot(across)))
			if off < least:
				least = off
				best = d
		d += 5.0
	return best


## Blow after blow: each kind of vehicle, standing, driving ahead, coming the other way and crossing, struck in the middle
## and at a corner, at four speeds.
func _hits() -> void:
	var car: Car = main.car
	var t: TrackData = main.track_world.track
	var tell := OS.get_cmdline_user_args().has("--tell")
	var spot := _straightest(t, 300.0, -1.0)
	var road := t.frame_at(spot, 0.0)
	main.track_world.streamer.prime(road.origin)
	var there := t.frame_at(spot + 40.0, 0.0)
	var ahead := (there.origin - road.origin).normalized()       # along the slope of the road
	main.controls.scripted = true
	main.controls.throttle = 0.0
	main.controls.steer = 0.0
	print("  at %.0f m, the player's car weighs %.0f kg" % [spot, car.mass])
	var blows := 0
	var missed := 0
	var bad: Array = []
	var highest := 0.0
	var fastest := 0.0
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--other="):
			only = arg.get_slice("=", 1)
	var kinds: Array = []
	for v: Dictionary in Data.load_json("traffic/vehicles.json")["vehicles"]:
		if only == "" or v["model"] == only:
			kinds.append(v["model"])
	for kind: String in kinds:
		var def: CarDefinition = KnockableCar.named(kind)["def"]
		# [what, its speed, how far it is turned from the way the player drives]
		for how: Array in [["standing", 0.0, 0.0], ["ahead", 12.0, 0.0], ["oncoming", 14.0, PI], ["crossing", 9.0, PI * 0.5], ["aslant", 9.0, PI * 0.25]]:
			for speed: float in [10.0, 20.0, 35.0, 55.0]:
				if speed < float(how[1]) + 3.0 and float(how[2]) == 0.0:
					continue
				for side: float in [0.0, 0.5, 0.85]:
					var moving := float(how[1]) > 0.0
					var other := KnockableCar.create(def, Color(0.2, 0.3, 0.6), moving)
					if moving:
						other.raise_belly(0.22)
					main.add_child(other)
					var at := there.origin + Vector3.UP * (0.04 if moving else 0.0)
					var way := ahead.rotated(Vector3.UP, float(how[2]))
					var wide := (def.collision_size.x * absf(cos(float(how[2]))) + def.collision_size.z * absf(sin(float(how[2])))) * 0.5 + 0.85
					at += ahead.cross(Vector3.UP).normalized() * wide * side
					var cruise := way * float(how[1])
					var long := minf(0.5, 26.0 / maxf((ahead * speed - cruise).dot(ahead), 1.0))     # seconds until they meet, roughly
					other.global_transform = Transform3D(Basis.looking_at(way, Vector3.UP), at)
					other.reset_physics_interpolation()
					var reach := 2.2 + def.collision_size.z * 0.5
					car.visual.repair()
					car.reset_to(Transform3D(road.basis, at - ahead * (reach + (ahead * speed - cruise).dot(ahead) * long) - ahead.cross(Vector3.UP).normalized() * wide * side + Vector3.UP * 0.35))
					car.linear_velocity = ahead * speed
					other.cruise = cruise
					var foot := 0.0
					var hit := -1
					var high := 0.0
					var fast := 0.0
					var up := 0.0
					var spin := 0.0
					var closing := 0.0
					var mine := 0.0
					for tick in 420:
						if hit < 0:
							closing = (ahead * speed - cruise).length()
							foot = other.global_position.y
							if tick < 30:
								car.linear_velocity = Vector3(ahead.x * speed, car.linear_velocity.y, ahead.z * speed)
							if other.live and moving:
								other.cruise = cruise
							if not other.live and moving:
								other.global_position += cruise / 120.0
						await get_tree().physics_frame
						if hit < 0 and other.crashed:
							hit = tick
						if hit >= 0:
							high = maxf(high, other.global_position.y - foot)
							up = maxf(up, other.linear_velocity.y)
							if tick < hit + 15:         # later the ground has slowed it too
								fast = maxf(fast, (other.linear_velocity - cruise).length())
							if tick > hit + 2:          # the blow itself may give it any spin, for one step
								spin = maxf(spin, other.angular_velocity.length())
							mine = maxf(mine, car.linear_velocity.y)
							if tick > hit + 240:
								break
						elif tick > 200:
							break
					other.queue_free()
					await get_tree().physics_frame
					if hit < 0:
						missed += 1
						continue
					blows += 1
					# What two bodies that do not spring apart at all, and a little more for those that do, can come to.
					var fair := closing * car.mass / (car.mass + def.mass) * 1.25 + 1.5
					var line := "%s %s, %.0f m/s, %.2f aside: closing %.0f m/s, it changed by %.1f (fair %.1f), up %.1f m/s, %.2f m high, spin %.1f, the player up %.1f m/s" % [kind, how[0], speed, side, closing, fast, fair, up, high, spin, mine]
					highest = maxf(highest, high)
					fastest = maxf(fastest, fast / fair)
					# One that was driving may also come to a stop, and a tall one rises as it lies down on its side.
					var wrong := high > 1.0 + 0.5 * maxf(def.collision_size.y - 1.5, 0.0) or up > 3.5 or spin > 9.0 or fast > Vector2(fair, cruise.length()).length()
					if tell:
						print("    %s %s" % ["!!" if wrong else "  ", line])
					if wrong:
						bad.append(line)
	_failures += bad.size()
	for line: String in bad:
		if not tell:
			print("    " + line)
	print("  [%s] nobody is thrown too far: %d blows, %d missed, %d wrong, highest %.2f m, at most %.2f of what is fair" % ["ok" if bad.is_empty() and blows > 20 else "FAIL", blows, missed, bad.size(), highest, fastest])


## Into the traffic of the track itself, again and again (--rampage=<times>, with --with-traffic): who is thrown how far, and
## by what.
func _rampage(times: int) -> void:
	var car: Car = main.car
	var t: TrackData = main.track_world.track
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	main.controls.scripted = true
	main.controls.throttle = 0.0
	main.controls.steer = 0.0
	var thrown := 0
	var struck := 0
	var alone := 0
	var most := [0.0, 0.0, 0.0]
	for turn in times:
		var d := dice.randf_range(t.start_dist + 200.0, t.finish_dist - 300.0)
		car.reset_to(t.frame_at(d, 0.0).translated(Vector3.UP * 0.5))
		main.track_world.streamer.prime(car.global_position)
		for wait in 90:
			await get_tree().physics_frame
		var aim: KnockableCar = null
		for other in KnockableCar.all:
			var far := other.global_position.distance_to(car.global_position)
			if other.visible and other.cruise != Vector3.ZERO and not other.crashed and far > 15.0 and far < 400.0 and (aim == null or far < aim.global_position.distance_to(car.global_position)):
				aim = other
		if aim == null:
			alone += 1
			continue
		var speed: float = [14.0, 25.0, 40.0, 55.0][turn % 4]
		var from := aim.cruise.normalized().rotated(Vector3.UP, [0.0, PI, PI * 0.25, PI * 0.5, PI * 0.8][turn % 5])
		var long := 0.45
		var start := aim.global_position + aim.cruise * long - from * (speed * long) + from.cross(Vector3.UP) * dice.randf_range(-0.9, 0.9)
		car.visual.repair()
		car.reset_to(Transform3D(Basis.looking_at(Vector3(from.x, 0.0, from.z).normalized(), Vector3.UP), start + Vector3.UP * 0.5))
		car.linear_velocity = Vector3(from.x, 0.0, from.z).normalized() * speed
		var before := {}         # its velocity in the step before
		var foot := {}
		var told := {}
		var were := 0
		for other in KnockableCar.all:
			were += int(other.crashed)
		for tick in 480:
			await get_tree().physics_frame
			for other in KnockableCar.all:
				if not other.crashed:
					before.erase(other)
					continue
				var v := other.linear_velocity
				if not before.has(other):
					before[other] = v
					foot[other] = other.global_position.y
				var jump: float = (v - before[other]).length()
				before[other] = v
				var high: float = other.global_position.y - foot[other]
				most = [maxf(most[0], v.y), maxf(most[1], other.angular_velocity.length()), maxf(most[2], high)]
				if (jump > 25.0 or v.y > 4.0 or (other.angular_velocity.length() > 9.0 and jump < 5.0) or high > 1.2) and not told.has(other):
					told[other] = true
					thrown += 1
					var near := []
					for them in KnockableCar.all:
						var gap := them.global_position.distance_to(other.global_position)
						if them != other and them.visible and gap < 9.0:
							near.append("%s %.1f m %s %.0f m/s" % [them.def.model.get_slice("/", 1), gap, "wreck" if them.crashed else ("body" if them.live else "FROZEN"), them.linear_velocity.length() if them.live else them.cruise.length()])
					print("    %d at %.0f m, aimed at %.0f m/s, tick %d: %s jump %.1f, v %s, spin %.1f, %.2f m high, %.1f m from the player (%.0f m/s), near: %s" % [turn, d, speed, tick, other.def.model.get_slice("/", 1), jump, v.snappedf(0.1), other.angular_velocity.length(), high, other.global_position.distance_to(car.global_position), car.linear_velocity.length(), near])
		struck += before.size() - were          # a parked one stays as it was left, all the while
		if before.size() - were > 6:
			print("    %d at %.0f m, aimed at %.0f m/s: %d wrecks" % [turn, d, speed, before.size() - were])
	print("  rampage: %d times nobody near, %d struck, %d thrown; fastest up %.1f m/s, most spin %.1f, highest %.2f m" % [alone, struck, thrown, most[0], most[1], most[2]])


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rampage="):
			await _rampage(int(arg.get_slice("=", 1)))
			get_tree().quit(0)
			return
	if OS.get_cmdline_user_args().has("--hits"):
		await _hits()
		print("CRASH TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
		get_tree().quit(1 if _failures > 0 else 0)
		return
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var def: CarDefinition = KnockableCar.named("saloon")["def"]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--other="):
			def = KnockableCar.named(arg.get_slice("=", 1))["def"]
	c.scripted = true
	if t.stacked or t.info.has("streets"):
		_spot = _straightest(t, 300.0, -1.0)
		_spot2 = _straightest(t, 200.0, _spot)
		print("  straight enough at %.0f m and %.0f m" % [_spot, _spot2])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.get_slice("=", 1)
	# [name, start distance, other car's speed towards the player, sideways offset of the other car]
	for case: Array in [["parked, square on", _spot, 0.0, 0.0], ["parked, corner", _spot2, 0.0, 1.1],
			["oncoming, square on", _spot, 18.0, 0.0], ["oncoming, glancing", _spot2, 18.0, 1.1]]:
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
		# Slow cars start with some way on them and fast ones hold back, so that all of them hit about as hard.
		var rolling := 11.0 if not car.def.figures.is_empty() else 0.0
		var start := oxf.origin
		var shown_before := CrashFx.instance.hits if CrashFx.instance != null else 0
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
			var aim := t.points[mini(idx + t.steps(24.0), t.count() - 1)]
			var local := car.global_transform.affine_inverse() * aim
			c.steer = clampf(atan2(local.x, -local.z) * 2.0, -1.0, 1.0) if hit_tick < 0 else 0.0
			c.throttle = 1.0 if hit_tick < 0 else 0.0
			if rolling > 0.0:
				if ticks < 24:
					car.linear_velocity = -car.global_basis.z * rolling + Vector3.UP * car.linear_velocity.y
				elif car.linear_velocity.length() > 26.0:
					c.throttle = 0.0
			if not other.live and float(case[2]) > 0.0:
				if t.stacked:       # up and down with the road
					var there := d0 + 70.0 - ticks * float(case[2]) / 120.0
					var oncoming := t.frame_at(there, 0.0)
					other.global_transform = Transform3D(oncoming.basis.rotated(oncoming.basis.y.normalized(), PI), oncoming.origin + oncoming.basis.x * float(case[3]))
					other.cruise = -t.tangent(t.index_at(there)) * float(case[2])
				else:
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
				max_lift = maxf(max_lift, maxf(car.global_position.y - road_y, other.global_position.y - t.points[t.nearest_index(other.global_position)].y))
				min_up = minf(min_up, minf(car.global_transform.basis.y.y, other.global_transform.basis.y.y))
				if ticks > hit_tick + 120 * 3:
					break
		var moved := other.global_position.distance_to(start)
		var shown_now := (CrashFx.instance.hits if CrashFx.instance != null else 0) - shown_before
		var ok := hit_tick > 0 and shown_now > 0 and moved > 1.0 and speed_after < peak_speed * 0.95 and max_lift < 2.0 and min_up > 0.3
		if not ok:
			_failures += 1
		print("  [%s] %s: hit=%s, speed %.0f -> %.0f km/h, other car moved %.1f m, highest %.2f m, least upright %.2f, hits shown %d" % [
			"ok" if ok else "FAIL", case[0], hit_tick > 0, peak_speed * 3.6, speed_after * 3.6, moved, max_lift, min_up, shown_now])
		other.queue_free()
		await get_tree().physics_frame
	# Sliding with the handbrake on must leave marks on the road.
	var sxf := t.frame_at(_spot, 0.0)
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
		if t.stacked and not sliding:       # along the road, which is not quite straight here, and no faster than suits it
			var ahead := t.points[t.index_at(t.nearest_index(car.global_position) * t.spacing + 16.0)]
			var to := car.global_transform.affine_inverse() * ahead
			c.steer += clampf(atan2(to.x, -to.z), -0.4, 0.4)
			c.throttle = clampf((14.0 - car.forward_speed) * 0.4, 0.0, 1.0)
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
		var rxf := t.frame_at(_spot, 0.0)
		var along := t.tangent(t.index_at(_spot))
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
	await _brushes(t, car, def)
	await _bits_on_a_hill(t, car, fx)
	await _camera_on_a_hill(t, car)
	await _bits_on_the_edge(t, car, fx)
	print("CRASH TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


## Corner to corner with an oncoming car, at many speeds and by a hand's breadth or less: some of these are over
## within one step of the physics, and then nothing is told of the contact. Each has to show all the same.
func _brushes(t: TrackData, car: Car, def: CarDefinition) -> void:
	var c: CarInput = main.controls
	c.throttle = 0.0
	c.steer = 0.0
	c.handbrake = false
	var xf := t.frame_at(_spot, 0.0)
	var along := -xf.basis.z.normalized()
	main.track_world.streamer.prime(xf.origin)
	var met := 0
	var unseen: Array[String] = []
	var tried := 0
	# The cars close by up to half a metre a step, so where within a step they meet matters too: it changes from start to start.
	for speed: float in [22.0, 40.0, 50.0, 60.0]:
		for n in 120:
			var deep := 0.01 + 0.001 * n
			tried += 1
			var side := (car.def.collision_size.x + def.collision_size.x) * 0.5 - deep
			car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.05))
			var other := KnockableCar.create(def, Color(0.2, 0.3, 0.6), true)
			var at := xf.origin + along * (16.0 + 0.13 * (n % 4) + 0.017 * (n % 7))          # straight ahead, though the road may bend
			at.y = t.frame_at(_spot + 16.0, 0.0).origin.y
			main.add_child(other)
			other.global_transform = Transform3D(xf.basis.rotated(Vector3.UP, PI), at + xf.basis.x * side)
			other.player = car
			other.cruise = -along * 18.0
			var before := CrashFx.instance.hits
			for i in int(16.6 / (speed + 18.0) * 120.0) + 14:
				if not other.crashed:
					car.linear_velocity = along * speed
					car.angular_velocity = Vector3.ZERO
				await get_tree().physics_frame
			if other.crashed:
				met += 1
				if CrashFx.instance.hits == before:
					unseen.append("%.0f km/h, %.1f cm" % [speed * 3.6, deep * 100.0])
			other.queue_free()
			await get_tree().physics_frame
	var ok := met >= 200 and unseen.is_empty()
	if not ok:
		_failures += 1
	print("  [%s] brushing past an oncoming car shows every time: %d of %d touched, %d of them unseen %s" % ["ok" if ok else "FAIL", met, tried, unseen.size(), str(unseen)])
	car.visual.repair()
	# A parked car whose first touch is a mere scrape, too slow to count, and which is then knocked away: that has
	# to show a moment later. A scrape and nothing more must not.
	for knock: float in [0.0, 5.0]:
		car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.05))
		var parked := KnockableCar.create(def, Color(0.2, 0.3, 0.6), false)
		main.add_child(parked)
		parked.global_transform = Transform3D(xf.basis, xf.origin + along * ((car.def.collision_size.z + def.collision_size.z) * 0.5 + 0.4))
		parked.player = car
		for i in 12:
			await get_tree().physics_frame
		car.linear_velocity = Vector3.ZERO
		parked.linear_velocity = Vector3.ZERO
		var before := CrashFx.instance.hits
		parked._on_hit(car)
		await get_tree().physics_frame
		parked.linear_velocity += along * knock
		for i in 14:
			await get_tree().physics_frame
		var shown := CrashFx.instance.hits - before
		var right := shown == (1 if knock > 0.0 else 0)
		if not right:
			_failures += 1
		print("  [%s] a parked car scraped and then %s: %d hits shown" % ["ok" if right else "FAIL", "knocked away" if knock > 0.0 else "left alone", shown])
		parked.queue_free()
		await get_tree().physics_frame


## Bits thrown off where the road is steepest must come down on the ground, downhill and uphill.
func _bits_on_a_hill(t: TrackData, car: Car, fx: CrashFx) -> void:
	var best := t.start_dist + 50.0
	var steepest := 0.0
	var d := best
	while d + 50.0 < t.finish_dist:
		var climb := absf(t.points[t.index_at(d + 20.0)].y - t.points[t.index_at(d)].y) / 20.0
		if climb > steepest:
			steepest = climb
			best = d
		d += 10.0
	for way: float in [1.0, -1.0]:
		fx.clear()
		var xf := t.frame_at(best + 10.0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.5))
		for k in 30:
			await get_tree().physics_frame
		car.linear_velocity = -xf.basis.z * 16.0 * way
		fx.hit(xf.origin + Vector3.UP * 0.6, 9.0, car, null)
		car.linear_velocity = Vector3.ZERO
		for k in 720:
			await get_tree().physics_frame
		var bits := fx.bits()
		var off := 0
		var worst := 0.0
		var far := 0.0
		for p in bits:
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 20.0, p + Vector3.DOWN * 60.0, Breakables.GROUND)
			var ground := car.get_world_3d().direct_space_state.intersect_ray(q)
			var gap: float = absf(p.y - ground.position.y) if not ground.is_empty() else 99.0
			worst = maxf(worst, gap)
			far = maxf(far, p.distance_to(xf.origin))
			if gap > 0.08:
				off += 1
		var ok := bits.size() >= 20 and off == 0
		if not ok:
			_failures += 1
		print("  [%s] bits on a %.0f %% slope at %.0f m, thrown %s: %d lying, up to %.0f m away, %d off the ground, worst %.2f m" % [
			"ok" if ok else "FAIL", steepest * 100.0, best, "on along the road" if way > 0.0 else "back", bits.size(), far, off, worst])


## A bit that comes to rest on the very edge of the road lies on the road, not in the air beside it. On the steepest stretch,
## where the edge leans the most.
func _bits_on_the_edge(t: TrackData, car: Car, fx: CrashFx) -> void:
	var space := car.get_world_3d().direct_space_state
	var lying := 0
	var off := 0
	var worst := 0.0
	for place: Array in _edges(t):
		var i: int = place[0]
		var out: Vector3 = t.tangent(i).cross(Vector3.UP).normalized() * float(place[1])
		var spot := t.points[i] + out * t.edges_at(i, place[1]).z
		main.track_world.streamer.prime(spot)
		# So high up that it is still falling when the bits are counted: where it comes down it throws bits of its own.
		car.reset_to(Transform3D(Basis.IDENTITY, spot + Vector3.UP * 100.0))
		car.angular_velocity = Vector3.UP * 0.5        # a car that never turns at all makes the camera's sums complain
		for k in 3:
			await get_tree().physics_frame
		var top := space.intersect_ray(PhysicsRayQueryParameters3D.create(spot - out * 0.15 + Vector3.UP * 5.0, spot - out * 0.15 + Vector3.DOWN * 20.0, Breakables.GROUND))
		if top.is_empty():
			continue
		spot.y = top.position.y
		fx.clear()
		fx.hit(spot + Vector3.UP * 0.5, 9.0, car, null)
		fx.hit(spot + Vector3.UP * 0.5, 9.0, car, null)
		var n := 0
		for k in fx._d_pos.size():
			if fx._d_life[k] > 0.0:
				# Two millimetres apart, from the road out over its edge, and let fall.
				var over := spot + out * (n * 0.002 - 0.15) + t.tangent(i) * (n % 5) * 0.2
				var under := space.intersect_ray(PhysicsRayQueryParameters3D.create(over + Vector3.UP * 5.0, over + Vector3.DOWN * 60.0, Breakables.GROUND))
				fx._d_pos[k] = (over if under.is_empty() else under.position as Vector3) + Vector3.UP * 0.3
				fx._d_vel[k] = Vector3.ZERO
				n += 1
		for k in 360:
			await get_tree().physics_frame
		for k in fx._d_pos.size():
			if fx._d_up[k] == Vector3.ZERO or fx._d_life[k] <= 1.0:
				continue        # still on its way
			var p := fx._d_pos[k]
			lying += 1
			var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.DOWN * 60.0, Breakables.GROUND))
			var gap: float = absf(p.y - ground.position.y) if not ground.is_empty() else 99.0
			worst = maxf(worst, gap)
			off += int(gap > 0.08)
	fx.clear()
	var ok := lying >= 100 and off == 0
	if not ok:
		_failures += 1
	print("  [%s] bits dropped along the edge of the road: %d lying, %d off the ground, worst %.2f m" % ["ok" if ok else "FAIL", lying, off, worst])


## Points on the outer edge of what is built beside the road, on its twelve steepest stretches: [place on the road, side].
func _edges(t: TrackData) -> Array:
	var steep: Array = []
	var d := t.start_dist + 50.0
	while d + 50.0 < t.finish_dist:
		steep.append([absf(t.tangent(t.index_at(d)).y), d])
		d += 40.0
	steep.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var out: Array = []
	for k in mini(12, steep.size()):
		out.append_array([[t.index_at(steep[k][1]), -1.0], [t.index_at(steep[k][1]), 1.0]])
	return out


## The chase camera looks at the car from the same angle on a hill as on a level road.
func _camera_on_a_hill(t: TrackData, car: Car) -> void:
	var spots := {"level": 0.0, "steepest down": 0.0, "steepest up": 0.0}
	var least := INF
	var low := INF
	var high := -INF
	var d := t.start_dist + 30.0
	while d + 60.0 < t.finish_dist:
		var i := t.index_at(d)
		var climb := t.tangent(i).y
		if t.tangent(t.index_at(d - 12.0)).dot(t.tangent(t.index_at(d + 12.0))) > 0.995:
			if absf(climb) < least:
				least = absf(climb)
				spots["level"] = d
			if climb < low:
				low = climb
				spots["steepest down"] = d
			if climb > high:
				high = climb
				spots["steepest up"] = d
		d += 5.0
	var level := 0.0
	for what: String in spots:
		var at: float = spots[what]
		var xf := t.frame_at(at, 0.0)
		main.track_world.streamer.prime(xf.origin)
		car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.5))
		main.controls.handbrake = true
		main.camera.snap()
		for k in 360:
			await get_tree().physics_frame
		var along := t.tangent(t.index_at(at))
		var seen: float = rad_to_deg(asin(clampf(-(-main.camera.global_transform.basis.z).dot(car.global_transform.basis.y), -1.0, 1.0)))
		if what == "level":
			level = seen
		var ok := absf(seen - level) < 1.5
		if not ok:
			_failures += 1
		print("  [%s] camera on the %s stretch, %.0f m, %.0f %%: looks down on the car by %.1f degrees (level road %.1f)" % ["ok" if ok else "FAIL", what, at, along.y * 100.0, seen, level])
	main.controls.handbrake = false
