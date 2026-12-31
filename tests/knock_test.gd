extends Node
## Drives into a marker post, a sign, a house and a bridge rail and checks that the first two break
## without hurting the car, that the last two dent it, and that the chase camera stays above ground:
##   godot --headless --path . --fixed-fps 120 -- --knock-test

var main: Node
var _failures := 0
var _least_clear := INF
var _blocked := 0
var _ticks := 0
var _shots := ""          # --shots=<path>: pictures of a sign and a post being knocked down
var _shot_name := ""
var _car_loss := 0.0       # what striking the thing did to the car: metres a second lost beyond its ordinary coasting,
var _car_side := 0.0       # sideways speed gained, metres a second
var _car_hop := 0.0        # up or down speed gained, metres a second
var _car_turn := 0.0       # turning gained, radians a second
var _car_off := 0.0        # metres off its line at the end
var _log: Array = []       # the last run, tick by tick
var _struck := -1          # the tick at which the thing was struck in it
var _end_off := 0.0
var _watch := {}          # the post being followed through the air
var _peak := 0.0          # the highest it got above its foot, metres
var _hit_tick := -1
var _rest_tick := -1
var _end_speed := 0.0
var _on_car := false      # it was lying on the car at the end


## On a road with bends and drops a run needs a place for it. Whether the car can roll from `back` metres before
## `at` to `ahead` beyond it on ground that keeps its slope, with nothing solid in the way (but what it is to hit).
func _open(at: Vector3, dir: Vector3, back: float, ahead: float, rise := 0.9) -> bool:
	var car: Car = main.car
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	main.track_world.streamer.prime(at)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := car.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(3.6, 0.9, 2.0)
	var look := PhysicsShapeQueryParameters3D.new()
	look.shape = box
	look.collision_mask = 1
	look.exclude = [car.get_rid()]
	var last := NAN
	var slope := NAN
	var m := -back
	while m <= ahead:
		var q := at + dir * m
		var from := q.y + 4.0 if is_nan(last) else last + 2.5
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, from, q.z), Vector3(q.x, from - 7.0, q.z), Breakables.GROUND))
		if hit.is_empty():
			return false
		if not is_nan(last):
			var step := (float(hit.position.y) - last) / 2.0
			if not is_nan(slope) and absf(step - slope) > 0.12 * rise / 0.9:
				return false
			slope = step
		last = hit.position.y
		look.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3(q.x, last + 0.95, q.z))
		for other: Dictionary in space.intersect_shape(look, 16):
			if other.collider is StaticBody3D and (other.collider as StaticBody3D).collision_layer & Breakables.GROUND == 0:
				return false
		m += 2.0
	return true


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


## Taken off the car's speed (m/s) at the place of the thing in the runs without it. Far too little to feel, but a rough
## verge can make a real swerve of it, and of the touch of a post as well: such a place says nothing about the post.
const NUDGE := 0.03
var _nudge := 0.0
var _spread := [0.0, 0.0, 0.0, 0.0]      # the most such a touch did here: speed, sideways, up or down, turning


## Puts the car `back` metres before `target`, pointing at it at `speed`, and lets it roll for `seconds`.
func _charge(target: Vector3, dir: Vector3, back: float, speed: float, seconds: float, hold := 30) -> void:
	var car: Car = main.car
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	var from := target - dir * back
	if main.track_world.track.stacked:
		# The ground is kept around the car, so it goes there first.
		car.reset_to(Transform3D(Basis.looking_at(dir, Vector3.UP), from + Vector3.UP * 4.0))
	main.track_world.streamer.prime(from)
	await get_tree().physics_frame
	var space := car.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * 60.0, from + Vector3.DOWN * 60.0, Breakables.GROUND))
	if not hit.is_empty():
		from.y = hit.position.y
	car.reset_to(Transform3D(Basis.looking_at(dir, Vector3.UP), from + Vector3.UP * 0.35))
	# In one gear all the way: a change down that comes a moment sooner in one of two runs is not the post's doing.
	var gear := 1
	while gear < car.def.gear_ratios.size() and speed / (TAU * car.def.drive_radius) * 60.0 * car.def.ratio(gear) > car.def.shift_up_rpm * 0.9:
		gear += 1
	car.manual = true
	Save.settings["manual_gears"] = true
	car.gear = gear
	main.camera.snap()
	car.visual.repair()
	if _shots != "" and _shot_name != "":
		var side_cam := Camera3D.new()
		main.add_child(side_cam)
		var across := dir.cross(Vector3.UP)
		side_cam.global_position = target + across * 11.0 + dir * 4.0 + Vector3.UP * 2.2
		side_cam.look_at(target + dir * 5.0 + Vector3.UP * 1.2, Vector3.UP)
		side_cam.fov = 60.0
		side_cam.make_current()
	var log: Array = []       # each tick: speed along the line, sideways speed, vertical speed, rate of turn
	var struck := -1
	var broken_before: int = main.breakables.broken
	var across_line: Vector3 = dir.cross(Vector3.UP)
	for tick in int(seconds * 120.0):
		log.append([car.linear_velocity.dot(dir), car.linear_velocity.dot(across_line), car.linear_velocity.y, car.angular_velocity.y])
		if struck < 0 and main.breakables.broken > broken_before:
			struck = tick
		if _nudge != 0.0 and tick == int(back / speed * 120.0):
			car.linear_velocity -= dir * _nudge
			car.angular_velocity.y += _nudge * 0.1
		if tick < hold:
			car.linear_velocity = dir * speed + Vector3.UP * car.linear_velocity.y
			if hold > 30:
				car.angular_velocity.y = 0.0
		await get_tree().physics_frame
		if _shots != "" and _shot_name != "" and tick in [70, 78, 86, 96, 110, 135, 185]:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%s_%d.png" % [_shots, _shot_name, tick])
		if not _watch.is_empty() and _watch["down"] and is_instance_valid(_watch.get("loose")):
			var body: RigidBody3D = _watch["loose"]
			var foot: Vector3 = (_watch["xf"] as Transform3D).origin
			# The middle of the post, which is `h` long: lying on the ground it is a few centimetres up.
			var mid := body.global_transform * Vector3(0, float(_watch["h"]) * 0.5, 0)
			var under := space.intersect_ray(PhysicsRayQueryParameters3D.create(mid + Vector3.UP * 30.0, mid + Vector3.DOWN * 30.0, Breakables.GROUND))
			var up := mid.y - (float(under.position.y) if not under.is_empty() else foot.y)
			if _hit_tick < 0:
				_hit_tick = tick
			_peak = maxf(_peak, up)
			# Lying flat across a hollow it is down as well, though its middle is higher.
			var still := up < 0.35 or (up < 0.6 and absf(body.global_basis.y.y) < 0.3 and body.linear_velocity.length() < 0.5)
			_end_speed = body.linear_velocity.length()
			if still and _rest_tick < 0:
				_rest_tick = tick
			elif not still:
				_rest_tick = -1
			var local := car.global_transform.affine_inverse() * mid
			_on_car = absf(local.x) < 1.0 and absf(local.z) < 2.4 and up > 0.35
		var cam: Vector3 = main.camera.global_position
		# The camera must see the car with no ground in between, and not sit on the ground.
		_ticks += 1
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 1.0, cam, Breakables.GROUND)).is_empty():
			_blocked += 1
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam + Vector3.UP * 1.0, cam + Vector3.DOWN * 60.0, Breakables.GROUND))
		if not g.is_empty():
			_least_clear = minf(_least_clear, cam.y - float(g.position.y))
	_log = log
	_struck = struck
	_end_off = (car.global_position - target).dot(across_line)


## True if this place says something about the thing: runs without it, each with a touch far too light to feel, all go
## like the first one, given as its log and how far aside it ended. all: make every run, for the most they differ by.
func _quiet(target: Vector3, dir: Vector3, back: float, speed: float, seconds: float, hold: int, first: Array, first_off: float, all := false) -> bool:
	var same := true
	var most := [0.0, 0.0, 0.0, 0.0]
	_spread = [0.0, 0.0, 0.0, 0.0]
	for touch: float in ([1.0, -1.0, 2.0, -2.0, 3.0, -3.0] if main.track_world.track.stacked else [1.0]):
		_nudge = NUDGE * touch
		main.weather.wind.restart(0.0)
		await _charge(target, dir, back, speed, seconds, hold)
		_nudge = 0.0
		_struck = int(back / speed * 120.0)
		_compare(first, first_off)
		# Something beside the verge can hold the car up before it gets there.
		if float(_log[mini(_struck, _log.size() - 1)][0]) < speed * 0.6:
			return false
		same = same and _car_untroubled()
		if not same and not all:
			return false
		var now := [_car_loss, _car_side, _car_hop, _car_turn]
		for m in 4:
			most[m] = maxf(most[m], now[m])
	_spread = most
	return same


## What striking the thing did to the car: this run against the same run with the thing not there,
## over the two seconds from the blow.
func _compare(clear_log: Array, clear_off: float) -> void:
	_car_loss = 99.0
	_car_side = 99.0
	_car_hop = 99.0
	_car_turn = 99.0
	_car_off = absf(_end_off - clear_off)
	if _struck < 0:
		return
	var most := [0.0, 0.0, 0.0, 0.0]
	for k in range(_struck, mini(_struck + 240, mini(_log.size(), clear_log.size()))):
		for m in 4:
			most[m] = maxf(most[m], absf(float(_log[k][m]) - float(clear_log[k][m])))
	_car_loss = most[0]
	_car_side = most[1]
	_car_hop = most[2]
	_car_turn = most[3]


## True when striking the thing left the car as good as undisturbed: no more than the limits beyond what a light touch
## comes to at this place anyway.
func _car_untroubled() -> bool:
	return _car_loss < 0.3 + _spread[0] and _car_side < 0.15 + _spread[1] and _car_hop < 0.15 + _spread[2] and _car_turn < 0.03 + _spread[3] and _car_off < 0.3


func _car_report() -> String:
	return "against the same run without it, the car's speed differed by at most %.2f m/s, sideways %.2f m/s, up or down %.2f m/s, turning %.3f rad/s, and it ended %.2f m to one side" % [_car_loss, _car_side, _car_hop, _car_turn, _car_off]


## Splashes: a wheel in a puddle throws water, a wheel beside it on the wet road does not, and
## nothing does on a dry day.
func _splashes() -> void:
	var w: Weather = main.weather
	var storm := 3
	var p: Puddles = main.puddles
	var t: TrackData = main.track_world.track
	var car: Car = main.car
	main.weather.apply(storm)
	await get_tree().physics_frame
	# A stretch of wheel track under water for 25 m, and a spot of road with none.
	var deep := -1.0
	var deep_across := 0.0
	var bare := Vector2(-1, -1)
	for off: float in [-0.75, 0.75]:
		var run := 0
		for d in range(1500, 9000):
			var wide := t.width_at(t.index_at(float(d)))
			var across := wide * 0.75 + off
			var here := Puddles.water(across, float(d), wide, w.puddles)
			run = run + 1 if here > 0.7 else 0
			if run >= 25 and deep < 0.0:
				deep = float(d - 24)
				deep_across = wide * 0.25 + off
			if here == 0.0 and Puddles.water(wide * 0.5, float(d), wide, w.puddles) == 0.0 and bare.x < 0.0:
				bare = Vector2(0.0, float(d))
	_say(deep > 0.0 and bare.x >= 0.0, "heavy rain: puddles are %.0f %% full; a wheel track is under water from %.0f m, the middle of the road at %.0f m is not" % [w.puddles * 100.0, deep, bare.y])
	if deep < 0.0:
		return
	var spot := func(across: float, along: float) -> Vector3:
		var f := t.frame_at(along, 0.0)
		return f.origin + t.tangent(t.index_at(along)).cross(Vector3.UP).normalized() * across
	var in_it: float = p.water_at(spot.call(deep_across, deep + 12.0))[0]
	var beside: float = p.water_at(spot.call(bare.x, bare.y))[0]
	_say(in_it > 0.6 and p.splash(in_it, 25.0) > 0.3, "a wheel in that puddle at 90 km/h throws a splash (water %.2f, splash %.2f of the largest)" % [in_it, p.splash(in_it, 25.0)])
	_say(beside == 0.0 and p.splash(beside, 25.0) == 0.0 and w.wetness > 0.9, "a wheel on the wet road beside the puddles throws none")
	_say(p.splash(in_it, 1.0) == 0.0 and p.splash(in_it, 8.0) < p.splash(in_it, 25.0) and p.splash(in_it, 60.0) <= 1.0, "none at a crawl, more with speed (%.2f at 29 km/h, %.2f at 90, %.2f at 216)" % [p.splash(in_it, 8.0), p.splash(in_it, 25.0), p.splash(in_it, 60.0)])
	# Driven: the right-hand wheels down that track for a second and a half.
	var runs: Array = []
	for kind: int in [storm, 0]:
		main.weather.apply(kind)
		for wait in 300:      # the rush of the last puddle dies away
			await get_tree().physics_frame
		var f := t.frame_at(deep - 5.0, 0.0)
		var side := t.tangent(t.index_at(deep)).cross(Vector3.UP).normalized()
		main.track_world.streamer.prime(f.origin)
		await get_tree().physics_frame
		car.reset_to(Transform3D(f.basis, f.origin + side * (deep_across - car.def.half_track) + Vector3.UP * 0.4))
		main.controls.scripted = true
		main.controls.throttle = 0.0
		main.controls.steer = 0.0
		var before := p.thrown
		var slaps := p.hits
		var most_tug := 0.0
		var most_wet := 0.0
		for tick in 180:
			if tick < 20:
				car.linear_velocity = -f.basis.z * 25.0 + Vector3.UP * car.linear_velocity.y
			elif t.stacked:
				# This road bends too much to roll along by itself, so the car is led along the wheel track.
				var i := t.nearest_index(car.global_position, t.index_at(deep))
				var ahead := t.tangent(i)
				var out := (car.global_position - t.points[i]).dot(ahead.cross(Vector3.UP).normalized())
				var way := (ahead + ahead.cross(Vector3.UP).normalized() * (deep_across - car.def.half_track - out) * 0.2).normalized()
				car.linear_velocity = Vector3(way.x, 0, way.z) * 25.0 + Vector3.UP * car.linear_velocity.y
				car.angular_velocity.y = 0.0
				car.global_basis = Basis.looking_at(Vector3(ahead.x, car.linear_velocity.y / 25.0, ahead.z), Vector3.UP)
			await get_tree().physics_frame
			most_tug = maxf(most_tug, p.tug)
			most_wet = maxf(most_wet, p.in_water)
		runs.append([p.thrown - before, most_tug, most_wet, p.hits - slaps])
	_say(runs[0][0] > 50 and runs[0][2] > 0.3, "driven down it at 90 km/h in heavy rain: %d drops and sheets of water thrown up in 1.5 s" % runs[0][0])
	_say(runs[0][1] > 0.0 and runs[0][1] <= p.drag + 1e-6 and p.drag <= 2.0, "the water holds the car back a little: %.2f m/s2 at most here, never more than %.1f" % [runs[0][1], p.drag])
	_say(runs[0][3] >= 1 and runs[1][3] == 0, "and it is heard: %d slap of water as the wheels go in, none on the dry day" % runs[0][3])
	_say(runs[1][0] == 0 and runs[1][1] == 0.0 and runs[1][2] < 0.001, "the same drive on a dry day: no splash, nothing holding the car back")
	main.weather.apply(0)


func _say(ok: bool, text: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s" % ["ok" if ok else "FAIL", text])


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var b: Breakables = main.breakables
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.get_slice("=", 1)
	if Roadside.house_spots.is_empty() or main.track_world.scatter.trunks.is_empty():
		print("KNOCK TEST NOT RUN: it needs signs, a house and trees, and this track has none")
		get_tree().quit(2)
		return
	c.scripted = true
	c.throttle = 0.0
	c.steer = 0.0
	var calmest := {}          # there are few signs: if none stands on even ground, the best of them is taken
	var post := {}
	var sign := {}
	for it: Dictionary in RoadFurniture.breakable:
		var d := t.nearest_index((it["xf"] as Transform3D).origin) * t.spacing
		if d < 1500.0 or (it.has("mm") and not post.is_empty()) or (it.has("node") and not sign.is_empty()):
			continue
		var there: Vector3 = (it["xf"] as Transform3D).origin
		if t.stacked:
			var on := t.tangent(t.nearest_index(there))
			if not await _open(there, on, 14.0, 36.0):
				continue
			# As with the posts further down: runs without the thing have to agree there.
			it["down"] = true
			main.weather.wind.restart(0.0)
			await _charge(there, on, 14.0, 22.0, 3.0)
			var one := _log
			var one_off := _end_off
			var quiet := await _quiet(there, on, 14.0, 22.0, 3.0, 30, one, one_off, it.has("node"))
			it["down"] = false
			it["spread"] = _spread
			var free := not car.visual.damaged and car.linear_velocity.length() >= 13.0
			if free and not quiet and it.has("node") and (calmest.is_empty() or _spread[3] < calmest["spread"][3]):
				calmest = it
			if not quiet or not free:
				print("  a run past %.0f m is not smooth or free even without the thing: another place is taken" % d)
				continue
		if it.has("mm") and post.is_empty():
			post = it
		if it.has("node") and sign.is_empty():
			sign = it
	if sign.is_empty():
		sign = calmest
		print("  no sign stands on even ground; the calmest is taken, where a light touch comes to %s" % str(sign["spread"]))
	for case: Array in [["marker post", post], ["sign", sign]]:
		var it: Dictionary = case[1]
		var at: Vector3 = (it["xf"] as Transform3D).origin
		var along := t.tangent(t.nearest_index(at))
		var before := b.broken
		_spread = it.get("spread", [0.0, 0.0, 0.0, 0.0])
		# First the same run with the thing left out, to compare the car's path with.
		it["down"] = true
		main.weather.wind.restart(0.0)
		await _charge(at, along, 14.0, 22.0, 3.0)
		var clear_log := _log
		var clear_off := _end_off
		it["down"] = false
		main.weather.wind.restart(0.0)
		_shot_name = String(case[0]).replace(" ", "_")
		await _charge(at, along, 14.0, 22.0, 3.0)
		_compare(clear_log, clear_off)
		_shot_name = ""
		var moved := 0.0
		var lies := false
		var node: Node3D = it.get("fly_node")
		if node != null:
			moved = node.global_position.distance_to(at)
			# A sign folds over its foot. On a slope it may stay right there, so what counts is that it lies down.
			if t.stacked and case[0] == "sign" and absf(node.global_basis.y.normalized().y) < 0.6:
				lies = true
		_check("%s breaks" % case[0], b.broken > before and it["down"] and not car.visual.damaged and car.linear_velocity.length() > 12.0 and (moved > 1.0 or lies),
			"down=%s, car damaged=%s, speed after %.0f km/h, thrown %.1f m" % [it["down"], car.visual.damaged, car.linear_velocity.length() * 3.6, moved])
		_check("%s does not upset the car at 79 km/h" % case[0], _car_untroubled(), _car_report())
	if _shots != "":
		get_tree().quit(0)
		return
	# A post must go down low and fast: never up over the car, on the ground within about a second,
	# and not left lying on the car. Slow and fast, in still air and in the heavy-rain gale.
	var posts: Array = []
	for it: Dictionary in RoadFurniture.breakable:
		var d := t.nearest_index((it["xf"] as Transform3D).origin) * t.spacing
		if it.has("mm") and d > 1600.0 and not it["down"] and it != post:
			var there: Vector3 = (it["xf"] as Transform3D).origin
			if t.stacked and (posts.size() >= 18 or not await _open(there, t.tangent(t.nearest_index(there)), 16.0, 44.0)):
				continue
			posts.append(it)
	# Nobody does 160 km/h beside this kind of road, and there is no place for it.
	var speeds: Array = [8.0, 15.0, 22.0] if t.stacked else [8.0, 22.0, 45.0]
	if t.stacked:
		_check("posts with room to run at them", posts.size() >= 6, "%d" % posts.size())
	var n := 0
	var moved := 0
	# A corner is 8 cm in from the side, whatever the car's width; --corner=<metres> tries another place.
	var corner: float = main.car.def.collision_size.x * 0.5 - 0.08
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--corner="):
			corner = a.trim_prefix("--corner=").to_float()
	for gale: bool in [false, true]:
		main.weather.apply(3 if gale else 0)
		for speed: float in speeds:
			for side: float in ([-0.62, 0.0, 0.62] if t.stacked else [-corner, 0.0, corner]):
				var it: Dictionary = posts[(n if t.stacked else n * 7) % posts.size()]
				n += 1
				if it["down"]:
					b.restore()
				var at: Vector3 = (it["xf"] as Transform3D).origin
				var along := t.tangent(t.nearest_index(at))
				# The edge of a mountain road leans and would turn the car aside: it is held straight until just before.
				var hold := maxi(int((maxf(speed * 0.6, 8.0) - 3.5) / speed * 120.0), 31) if t.stacked else 30
				it["down"] = true
				main.weather.wind.restart(0.0)
				await _charge(at + along.cross(Vector3.UP) * side, along, maxf(speed * 0.6, 8.0), speed, 3.2, hold)
				var clear_log := _log
				var clear_off := _end_off
				# Rough ground can throw the car differently each time all by itself. Such a place says nothing
				# about the post, so runs without it have to agree there.
				for again in 18:
					if await _quiet(at + along.cross(Vector3.UP) * side, along, maxf(speed * 0.6, 8.0), speed, 3.2, hold, clear_log, clear_off):
						break
					it["down"] = false
					it = posts[(n if t.stacked else n * 7) % posts.size()]
					n += 1
					moved += 1
					if it["down"]:
						b.restore()
					at = (it["xf"] as Transform3D).origin
					along = t.tangent(t.nearest_index(at))
					it["down"] = true
					main.weather.wind.restart(0.0)
					await _charge(at + along.cross(Vector3.UP) * side, along, maxf(speed * 0.6, 8.0), speed, 3.2, hold)
					clear_log = _log
					clear_off = _end_off
				it["down"] = false
				main.weather.wind.restart(0.0)
				_watch = it
				_peak = 0.0
				_hit_tick = -1
				_rest_tick = -1
				_on_car = false
				await _charge(at + along.cross(Vector3.UP) * side, along, maxf(speed * 0.6, 8.0), speed, 3.2, hold)
				var took := (_rest_tick - _hit_tick) / 120.0 if _rest_tick >= 0 else 99.0
				_check("post at %.0f km/h, %s, struck %s" % [speed * 3.6, "gale" if gale else "calm", "square on" if side == 0.0 else ("with the left corner" if side > 0.0 else "with the right corner")],
					it["down"] and _peak < 1.2 and took < 1.3 and _end_speed < 3.0 and not _on_car,
					"at %.0f m, highest %.2f m, down on the ground after %.2f s, speed 3 s later %.1f m/s, on the car at the end: %s" % [t.nearest_index(at) * t.spacing, _peak, took, _end_speed, _on_car])
				_compare(clear_log, clear_off)
				_check("  and the car is not upset", _car_untroubled(), _car_report())
				_watch = {}
	# One that comes to stand on its foot or its head must tip over: some stood there for most of a second.
	_watch = {}
	main.weather.apply(0)
	var upright := ""
	var longest := 0.0
	for k in 12:
		b.restore()
		var it: Dictionary = posts[(k * 5 + 3) % posts.size()]
		var i := t.nearest_index((it["xf"] as Transform3D).origin)
		car.reset_to(t.frame_at(i * t.spacing + 40.0, 0.35))
		b._knock_down(b._items.find(it))
		var fresh: Array = b._flying.back()
		var body: RigidBody3D = fresh[0]
		fresh[1] = Breakables.CLEAR_AFTER
		var lean := Basis(Vector3.RIGHT.rotated(Vector3.UP, k * 1.3), deg_to_rad(1.0) + (PI if k % 2 == 1 else 0.0))
		body.global_transform = Transform3D(lean, t.points[i] + Vector3.UP * (1.05 if k % 2 == 1 else 0.05))
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		var ticks := 0
		while ticks < 360 and absf(body.global_transform.basis.y.y) > 0.5:
			await get_tree().physics_frame
			ticks += 1
		longest = maxf(longest, ticks / 120.0)
		if ticks > 120:
			upright += "; %.0f m, on its %s: %.2f s" % [i * t.spacing, "head" if k % 2 == 1 else "foot", ticks / 120.0]
	_check("a post left standing on its foot or its head tips over", upright == "", "12 tried, the slowest after %.2f s (wanted under 1)%s" % [longest, upright])
	main.weather.apply(0)
	if moved > 0:
		print("  %d times the ground was too rough to tell, and another post was taken" % moved)
	b.restore()
	_check("everything stands again at a restart", b.broken == 0 and not post["down"] and (sign["node"] as Node3D).global_transform.is_equal_approx(sign["xf"]), "broken=%d" % b.broken)

	# A house, from the side the road is on.
	# One that stands about level with the road, so that the car does not fly over it.
	var spot: Array = Roadside.house_spots[0]
	for s: Array in Roadside.house_spots:
		var o: Vector3 = (s[0] as Transform3D).origin
		if absf(o.y - t.points[t.nearest_index(o)].y) < 0.6:
			spot = s
			break
	var house: Vector3 = (spot[0] as Transform3D).origin
	var road := t.points[t.nearest_index(house)]
	var reach := maxf((spot[1] as Vector3).x, (spot[1] as Vector3).z) * 0.5
	var way := house - road
	if t.stacked:
		# Whichever house has the most even ground before it, on any side.
		var found := false
		for s: Array in Roadside.house_spots:
			var o: Vector3 = (s[0] as Transform3D).origin
			var r := maxf((s[1] as Vector3).x, (s[1] as Vector3).z) * 0.5
			for k in 12:
				var dir := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 12.0)
				if not found and await _open(o - dir * (r + 7.0), dir, 7.0, 3.0, 1.5):
					found = true
					house = o
					way = dir
					reach = r
		_check("a house with room before it", found, "at %.0f m" % (t.nearest_index(house) * t.spacing))
	await _charge(house, way, reach + 12.0, 16.0, 2.5)
	_check("house dents the car", car.visual.damaged and car.linear_velocity.length() < 8.0, "damaged=%s, speed after %.0f km/h" % [car.visual.damaged, car.linear_velocity.length() * 3.6])

	# A tree: the trunk is solid. One with level ground to run up over.
	var sc: Scatter = main.track_world.scatter
	var best_tree := Vector3.ZERO
	var best_dir := Vector3.FORWARD
	var best_rise := INF
	var raster: TerrainRaster = main.track_world.streamer.raster
	for trunk in sc.trunks:
		for k in 8:
			var dir := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 8.0)
			var rise := 0.0
			for m: float in [4.0, 8.0, 12.0, 16.0]:
				var q := trunk - dir * m
				rise = maxf(rise, absf(raster.height_at(q.x, q.z) - trunk.y))
				if sc.blocked(q.x, q.z):
					rise = INF
			for other in sc.trunks:
				var rel := other - trunk
				if other != trunk and absf(rel.cross(dir).y) < 2.5 and rel.dot(dir) < 3.0 and rel.dot(dir) > -20.0:
					rise = INF
					break
			if rise < best_rise:
				best_rise = rise
				best_tree = trunk
				best_dir = dir
	_check("trees have solid trunks", sc.solid_count > 0 and best_rise < 1.5, "%d trunks and big rocks made solid, run-up to the chosen tree rises %.2f m" % [sc.solid_count, best_rise])
	await _charge(best_tree, best_dir, 14.0, 16.0, 2.5)
	var past := (car.global_position - best_tree).dot(best_dir)
	_check("tree stops and dents the car", car.visual.damaged and car.linear_velocity.length() < 8.0 and past < 1.0,
		"damaged=%s, speed after %.0f km/h, car's middle %.1f m short of the trunk" % [car.visual.damaged, car.linear_velocity.length() * 3.6, -past])

	await _splashes()
	car.visual.repair()

	await _parked_cars_stand()

	# No glass or cabin trim may stick out of a car's cabin, on any vehicle of the traffic, whole or dented.
	var stray: Array = []
	var kinds := KnockableCar.variants()
	for kind: Dictionary in kinds:
		var one := KnockableCar.of_kind(kind, false, 1, [Color(0.4, 0.4, 0.45)])
		main.add_child(one)
		for line: String in one.visual.stray_points():
			stray.append("%s: %s" % [kind["name"], line])
		one.visual.dent(Vector3(-0.6, 1.3, -0.4), Vector3(1, -0.3, 0).normalized(), 0.12)
		for line: String in one.visual.stray_points():
			stray.append("%s, dented: %s" % [kind["name"], line])
		one.queue_free()
	for line: String in car.visual.stray_points():
		stray.append("player's car: %s" % line)
	_check("no glass sticks out of any car", stray.is_empty(), "%d vehicles of the traffic, whole and dented, and the player's car%s" % [kinds.size(), "" if stray.is_empty() else ": " + "; ".join(stray.slice(0, 4))])

	# No camera may sit inside the car's body, looking forward or back.
	var inside := ""
	var nearest := INF
	var keep: int = main.camera.mode_index
	for m in main.camera.modes.size():
		for back: bool in [false, true]:
			main.camera.mode_index = m
			main.camera.look_back = back
			main.camera.snap()
			var cam_at: Vector3 = main.camera.global_position
			var lc: Vector3 = car.global_transform.affine_inverse() * cam_at - car.def.collision_center
			var half: Vector3 = car.def.collision_size * 0.5
			# How far outside the body's box, counting the picture's near edge (0.1 m ahead of the camera, and wide).
			var out := maxf(absf(lc.x) - half.x, maxf(absf(lc.z) - half.z, absf(lc.y) - half.y - 0.45))
			nearest = minf(nearest, out)
			if out < 0.15:
				inside += " %s%s (%.2f m)" % [main.camera.modes[m].get("name", "?"), " looking back" if back else "", out]
	main.camera.mode_index = keep
	main.camera.look_back = false
	main.camera.snap()
	_check("no camera is inside the car", inside == "", "closest to the body: %.2f m%s" % [nearest, ("; inside:" + inside) if inside != "" else ""])

	# The rail of a bridge, at an angle.
	if not t.bridges.is_empty():
		var span: Array = t.bridges[0]
		if t.stacked:
			for other: Array in t.bridges:
				if float(other[1]) - float(other[0]) > float(span[1]) - float(span[0]):
					span = other
		var xf := t.frame_at((float(span[0]) + float(span[1])) * 0.5, 0.0)
		var dir := (-xf.basis.z).rotated(Vector3.UP, -0.85 if t.stacked else -0.6)
		var from := xf.origin
		if t.stacked:       # a narrow one: from its other side, so that the car rolls freely before it strikes
			from -= t.tangent(t.nearest_index(from)).cross(Vector3.UP).normalized() * 1.5
		await _charge(from + dir * 6.0, dir, 6.0, 16.0, 2.0)
		if t.stacked:
			# Struck this squarely it often only scrapes: the first light touch keeps the blow behind it from counting.
			var i := t.nearest_index(car.global_position)
			var off := absf((car.global_position - t.points[i]).dot(t.tangent(i).cross(Vector3.UP).normalized()))
			_check("bridge rail holds the car", t.is_bridge(i) and off < t.width_at(i) * 0.5 + 0.6 and car.linear_velocity.length() < 10.0, "%.1f m from the middle of a bridge %.1f m wide, damaged=%s, speed after %.0f km/h" % [off, t.width_at(i), car.visual.damaged, car.linear_velocity.length() * 3.6])
		else:
			_check("bridge rail dents the car", car.visual.damaged, "damaged=%s, speed after %.0f km/h" % [car.visual.damaged, car.linear_velocity.length() * 3.6])

	# Down a steep bank off the road, in reverse, as in the picture that showed the bug.
	# A step or two with the car out of view, while it lands, is let through.
	# Off the road on both sides at several places, nose first and in reverse (the picture that
	# showed the bug was a car reversing down a bank).
	var buried := 0.0
	var stood := 0
	for d: float in ([400.0, 3000.0, 7950.0, 12000.0, 14500.0] if t.stacked else [400.0, 3000.0, 7950.0, 12000.0, 19300.0]):
		var i := t.index_at(t.start_dist + d)
		if t.is_bridge(i):
			continue
		var side := t.tangent(i).cross(Vector3.UP).normalized()
		for s: float in [-1.0, 1.0]:
			if t.stacked:
				# Where there is a place for the car to stand: put down across a rock face it would start inside it.
				var stands := false
				for step in 400:
					i = t.index_at(t.start_dist + d + step)
					side = t.tangent(i).cross(Vector3.UP).normalized()
					var stand := t.points[i] + side * s * 9.0
					var least := INF
					var most := -INF
					for k in 9:
						var q := stand + side * (k % 3 - 1) * 2.8 + t.tangent(i) * (k / 3 - 1) * 1.6
						least = minf(least, t.near.height_at(q.x, q.z))
						most = maxf(most, t.near.height_at(q.x, q.z))
					stands = most - least < 1.3 and not t.is_bridge(i)
					if stands:
						break
				if not stands:
					continue
				stood += 1
			for speed: float in [-7.0, 7.0]:
				# Held at its speed against a rock face a car would be pressed into it, so there it only gets a push.
				await _charge(t.points[i] + side * s * 9.0, side * s * signf(speed), 0.0, speed, 2.5, 2 if t.stacked else 30)
				if t.stacked:
					buried = maxf(buried, t.near.height_at(car.global_position.x, car.global_position.z) - car.global_position.y)
	if t.stacked:
		# Full tilt into the steepest banks beside the road: the car stops at them and does not go in.
		var banks: Array = []
		for i in range(t.index_at(300.0), t.index_at(t.length - 300.0), t.steps(20.0)):
			for s: float in [-1.0, 1.0]:
				var out := t.tangent(i).cross(Vector3.UP).normalized() * s
				var near := t.points[i] + out * (t.edges_at(i, s).y + 0.5)
				var far := near + out * 4.0
				banks.append([t.near.height_at(far.x, far.z) - t.near.height_at(near.x, near.z), i, s])
		banks.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var steepest := float(banks[0][0])
		for k in 12:
			var i := int(banks[k][1])
			var out := t.tangent(i).cross(Vector3.UP).normalized() * float(banks[k][2])
			await _charge(t.points[i], out, 0.0, 25.0, 1.5, 6)
			buried = maxf(buried, t.near.height_at(car.global_position.x, car.global_position.z) - car.global_position.y)
		_check("no bank swallows the car at 90 km/h", buried < 0.5, "12 banks and %d places to stand beside the road; the steepest bank rising %.1f m in 4 m; the car's foot at most %.2f m under the ground's own shape" % [stood, steepest, buried])
	_check("camera stays above the ground", _least_clear > 0.3 and _blocked * 200 < _ticks, "least clearance %.2f m, ground between camera and car in %d of %d steps" % [_least_clear, _blocked, _ticks])
	print("KNOCK TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)


## Cars standing by the road and by the houses have all four wheels on the ground, on a slope too.
func _parked_cars_stand() -> void:
	var seen := 0
	var worst := 0.0
	var where := ""
	var car: Car = main.car
	var space := car.get_world_3d().direct_space_state
	for one: KnockableCar in KnockableCar.all.duplicate():
		if one.cruise != Vector3.ZERO or one.crashed or one.live:
			continue
		main.track_world.streamer.prime(one.global_position)
		for i in 3:
			await get_tree().physics_frame
		var lie: float = one.global_position.y - main.track_world.track.near.height_at(one.global_position.x, one.global_position.z)
		for x: float in [-1.0, 1.0]:
			for front: bool in [true, false]:
				var p := one.global_transform * Vector3(x * one.def.half_track, 0.0, one.def.front_z if front else one.def.rear_z)
				var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.0, p + Vector3.DOWN * 5.0, Breakables.GROUND))
				if lie > 0.15 and one.get_parent() is StaticBody3D:
					continue        # on the pad of a viewpoint, which is level
				# Away from the road the ground is only there to be seen.
				var high: float = main.track_world.track.near.height_at(p.x, p.z) if ground.is_empty() else (ground.position as Vector3).y
				seen += 1
				var off := absf(p.y - high)
				if off > worst:
					worst = off
					where = str(one.global_position)
	_check("parked cars stand on the ground", seen > 0 and worst < 0.12, "%d wheels looked at, at most %.2f m off it, at %s" % [seen, worst, where])
