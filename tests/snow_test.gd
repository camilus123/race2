extends Node
## The snow on the road: ruts where the wheels went, none where they did not, and what deep snow does to the car:
##   godot --headless --path . --fixed-fps 120 -- --snow-test --track=vrsic

var main: Node
var car: Car
var bed: SnowBed
var track: TrackData
var _fails := 0
var _place := 0.0             # metres along the road where a straight, fairly level piece begins


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _pick(weather: int, lying: int) -> void:
	Save.set_setting("weather", weather)
	Save.set_setting("snow_ground", lying)
	await _wait(0.1)


## The straightest piece of so many metres that is not steep.
func _straight(long: float) -> float:
	var best := INF
	var at := 0.0
	var d := 300.0
	while d < track.finish_dist - long - 100.0:
		var t := track.tangent(track.index_at(d))
		var bend := absf(track.points[track.index_at(d + long)].y - track.points[track.index_at(d)].y) / long
		for k in range(1, 9):
			bend = maxf(bend, 1.0 - t.dot(track.tangent(track.index_at(d + long * k / 8.0))))
		for k in 9:                          # and lies under the open sky
			if not bed._open.is_empty() and bed._open[track.index_at(d + long * k / 8.0)] < 1.0:
				bend = INF
		if bend < best:
			best = bend
			at = d
		d += 20.0
	print("    the piece at %.0f m, bend %.3f" % [at, best])
	return at


func _put(aside: float, fresh := true) -> void:
	var c: CarInput = main.controls
	c.steer = 0.0
	c.throttle = 0.0
	c.brake = 0.0
	c.handbrake = false
	var xf := track.frame_at(_place, 0.0)
	main.track_world.streamer.prime(xf.origin)
	car.reset_to(Transform3D(xf.basis, xf.origin + xf.basis.x * aside + Vector3.UP * 0.4))
	if fresh:
		bed.renew()
	await _wait(0.5)


## Drives along the piece, `aside` metres right of the middle. Returns the speed at its end, in km/h.
func _drive(long: float, aside: float, gas := 1.0) -> float:
	var c: CarInput = main.controls
	var i := track.index_at(_place)
	for n in 120 * 40:
		i = track.nearest_index(car.global_position, i)
		if i * track.spacing > _place + long:
			break
		var to := track.frame_at(i * track.spacing + 12.0, 0.0)
		var local := car.global_transform.affine_inverse() * (to.origin + to.basis.x * aside)
		c.steer = clampf(atan2(local.x, -local.z) * 1.6, -1.0, 1.0)
		c.throttle = gas
		await get_tree().physics_frame
	c.throttle = 0.0
	return car.speed_kmh()


## Metres rolled from a speed with no foot on anything, and with the brake if asked.
func _roll(kmh: float, aside: float, brake: float, seconds: float) -> Vector2:
	var c: CarInput = main.controls
	car.linear_velocity = -car.global_transform.basis.z * kmh / 3.6
	var from := car.global_position
	c.brake = brake
	for n in int(120 * seconds):
		var i := track.nearest_index(car.global_position)
		var to := track.frame_at(i * track.spacing + 14.0, 0.0)
		var local := car.global_transform.affine_inverse() * (to.origin + to.basis.x * aside)
		c.steer = clampf(atan2(local.x, -local.z) * 1.6, -1.0, 1.0)
		await get_tree().physics_frame
		if car.linear_velocity.length() < 0.5:
			break
	c.brake = 0.0
	return Vector2(from.distance_to(car.global_position), car.speed_kmh())


## In the tightest bends the wheels' places and what is painted on the road have to agree, or tracks break there.
func _bends() -> void:
	var by_turn: Array = []
	for i in range(int(track.start_dist / track.spacing), int(track.finish_dist / track.spacing)):
		by_turn.append([track.tangent(i).angle_to(track.tangent(i + 1)), i])
	by_turn.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var off := Vector2.ZERO          # the worst for the wheels: along and across
	var torn := 0.0                  # and how far off its place a spot of the picture on the road is
	for k in 12:
		var i: int = by_turn[k][1]
		for s: float in [-3.0, -1.5, 0.0, 1.5, 3.0]:
			for part: float in [0.1, 0.5, 0.9]:
				var a := track.points[i] + track.tangent(i).cross(Vector3.UP).normalized() * s
				var b := track.points[i + 1] + track.tangent(i + 1).cross(Vector3.UP).normalized() * s
				var p := bed.place(a.lerp(b, part), i)
				off = off.max(Vector2(absf(p[0] - (i + part) * track.spacing), absf(p[1] - s)))
	for body: Node in main.track_world.find_child("Road", true, false).get_children():
		var mi := body.get_child(0) as MeshInstance3D if body.get_child_count() > 0 else null
		if mi == null or mi.mesh == null or not mi.mesh is ArrayMesh:
			continue
		var data := mi.mesh.surface_get_arrays(0)
		if data[Mesh.ARRAY_TEX_UV] == null or data[Mesh.ARRAY_TEX_UV2] == null:
			continue
		var at: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
		var wide: PackedVector2Array = data[Mesh.ARRAY_TEX_UV2]
		var idx: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		for k in 12:
			var i: int = by_turn[k][1]
			var mid := (i + 0.5) * track.spacing
			if uv[0].y > mid or uv[uv.size() - 1].y < mid:
				continue
			for t in range(0, idx.size(), 3):
				var u := (uv[idx[t]] + uv[idx[t + 1]] + uv[idx[t + 2]]) / 3.0
				var w := (wide[idx[t]].x + wide[idx[t + 1]].x + wide[idx[t + 2]].x) / 3.0
				if absf(u.y - mid) > 0.5 * track.spacing or u.x < 0.0 or u.x > w:
					continue
				var s := u.x - w * 0.5
				var a := track.points[i] + track.tangent(i).cross(Vector3.UP).normalized() * s
				var b := track.points[i + 1] + track.tangent(i + 1).cross(Vector3.UP).normalized() * s
				var off_it := a.lerp(b, u.y / track.spacing - i) - (at[idx[t]] + at[idx[t + 1]] + at[idx[t + 2]]) / 3.0
				torn = maxf(torn, Vector2(off_it.x, off_it.z).length())
	_check(off.x < 0.03 and off.y < 0.02, "in the tightest bends the wheels' places are right to %.1f cm along and %.1f across" % [off.x * 100.0, off.y * 100.0])
	_check(torn > 0.0 and torn < 0.04, "and the picture on the road to %.1f cm" % (torn * 100.0))


## Under a tunnel's or a bridge's roof lies none, and outside it does.
func _roofs() -> void:
	var under: Array = track.info.get("covered", []) + (track.info.get("tunnels", []) as Array).filter(func(q: Dictionary) -> bool: return q["ours"]).map(func(q: Dictionary) -> Array: return [q["from"], q["to"]])
	for q: Array in under:
		var middle := (float(q[0]) + float(q[1])) * 0.5
		var held := []
		var dry := []
		for d: float in [middle, float(q[0]) - 6.0, float(q[1]) + 6.0]:
			var at := track.frame_at(d, 0.05).origin
			car.global_position = at + Vector3.UP * 0.5
			bed.renew()
			held.append(bed.grasp(at, 0.2, 10.0))
			dry.append(Tunnels.shelter(at))
		_check(held[0] == Vector3(0.0, 0.0, 1.0) and dry[0] == 1.0, "no snow holds a wheel under the roof at %.0f m, and it is dry there" % middle)
		_check(held[1].x > 0.05 and held[2].x > 0.05 and dry[1] == 0.0 and dry[2] == 0.0, "and before and behind it there is snow (%.2f, %.2f)" % [held[1].x, held[2].x])


func _run() -> void:
	car = main.car
	bed = main.snow_bed
	track = main.track_world.track
	main.controls.scripted = true
	if main.traffic != null:
		main.traffic.queue_free()
		main.traffic = null
	_check(bed != null, "the track has snow on its road")
	if bed == null:
		get_tree().quit(1)
		return
	_place = _straight(130.0)
	var w: Weather = main.weather
	var names := w.ground_names()
	var ends := {}
	for g in names.size():
		await _pick(1, g)
		_check(w.ground == g and is_equal_approx(bed.depth, w.snow_depth), "%s: %.0f cm on the road" % [names[g], w.snow_depth * 100.0])
		await _put(0.0)
		var made := bed.presses
		var end := await _drive(120.0, 0.0)
		await _put(0.0)
		var rolled := await _roll(60.0, 0.0, 0.0, 3.0)
		await _put(0.0)
		var stop := await _roll(60.0, 0.0, 1.0, 20.0)
		ends[g] = [end, rolled.y, stop.x]
		print("    %-8s  %.0f km/h after 120 m, 60 km/h falls to %.0f in 3 s of rolling, stops from 60 in %.1f m" % [names[g], end, rolled.y, stop.x])
		_check((bed.presses > made) == (g > 0), "the wheels leave tracks only where snow lies")
	_check(ends[3][0] < ends[2][0] and ends[2][0] < ends[1][0] and ends[1][0] < ends[0][0], "the more snow, the slower the car gets away")
	_check(ends[3][1] < ends[2][1] and ends[2][1] < ends[1][1] + 0.1, "and the sooner it rolls out")
	_check(ends[3][0] > 25.0, "but it gets going in the deepest")

	# ---- The ruts: under the wheels, and nowhere else.
	await _pick(0, 3)
	await _put(0.0)
	var fresh := await _drive(60.0, 0.0, 0.6)
	var at := _place + 40.0
	var half: float = car.def.half_track
	_check(bed.height_at(at, half) < 0.1 and bed.height_at(at, -half) < 0.1, "a rut where each wheel went (%.2f, %.2f)" % [bed.height_at(at, half), bed.height_at(at, -half)])
	_check(bed.height_at(at, 0.0) > 0.9 and bed.height_at(at, half + 0.22) > 0.99, "snow between the wheels, and a ridge beside the rut (%.2f)" % bed.height_at(at, half + 0.17))
	_check(bed.grasp(track.frame_at(at, 0.0).origin, 0.2, 10.0).x > 2.0 * bed.grasp(track.frame_at(at, 0.0).origin + track.frame_at(at, 0.0).basis.x * half, 0.2, 10.0).x, "a rut holds a tyre back far less than fresh snow")
	await _put(0.0, false)
	_check(bed.height_at(at, half) < 0.1, "the ruts are still there on coming back")
	var again := await _drive(60.0, 0.0, 0.6)
	_check(again > fresh + 0.5, "it is easier in one's own ruts (%.1f km/h against %.1f)" % [again, fresh])
	bed.renew()
	_check(bed.height_at(at, 0.0) > 0.99 and bed.height_at(at, half) > 0.4, "a new start finds new snow")

	# ---- A rut leads the wheels: from beside its middle the car is pushed back to it.
	var frame := track.frame_at(_place + 1.0, 0.0)
	await _put(0.0)
	await _drive(60.0, 0.0, 0.6)
	var middle := track.frame_at(at, 0.0)
	var to_right := bed.grasp(middle.origin + middle.basis.x * (half - 0.10), 0.2, 10.0).y
	var to_left := bed.grasp(middle.origin + middle.basis.x * (half + 0.10), 0.2, 10.0).y
	_check(to_right > 0.0 and to_left < 0.0, "the sides of a rut push the wheel back into it (%.3f, %.3f)" % [to_right, to_left])

	_bends()
	_roofs()

	# ---- Standing still in it, the snow does nothing.
	await _put(1.0)
	await _wait(2.0)
	var stood := car.global_position
	main.controls.handbrake = true
	await _wait(3.0)
	_check(stood.distance_to(car.global_position) < 0.05, "a car on its handbrake stays put in deep snow (%.3f m)" % stood.distance_to(car.global_position))
	main.controls.handbrake = false

	# ---- And without snow nothing is left of all this.
	await _pick(0, 0)
	_check(bed.depth == 0.0 and not bed.visible and bed.grasp(frame.origin, 0.2, 20.0) == Vector3(0.0, 0.0, 1.0), "no snow, no force, no mesh")
	_check(is_equal_approx(car.surface_grip, 1.0) and w.wetness == 0.0, "and the dry road is what it was")
	print("SNOW TEST %s (%d failed)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
	get_tree().quit(_fails)
