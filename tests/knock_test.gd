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


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


## Puts the car `back` metres before `target`, pointing at it at `speed`, and lets it roll for `seconds`.
func _charge(target: Vector3, dir: Vector3, back: float, speed: float, seconds: float) -> void:
	var car: Car = main.car
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	var from := target - dir * back
	main.track_world.streamer.prime(from)
	await get_tree().physics_frame
	var space := car.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from + Vector3.UP * 60.0, from + Vector3.DOWN * 60.0, Breakables.GROUND))
	if not hit.is_empty():
		from.y = hit.position.y
	car.reset_to(Transform3D(Basis.looking_at(dir, Vector3.UP), from + Vector3.UP * 0.35))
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
	for tick in int(seconds * 120.0):
		if tick < 30:
			car.linear_velocity = dir * speed + Vector3.UP * car.linear_velocity.y
		await get_tree().physics_frame
		if _shots != "" and _shot_name != "" and tick in [70, 78, 86, 96, 110, 135, 185]:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s_%s_%d.png" % [_shots, _shot_name, tick])
		var cam: Vector3 = main.camera.global_position
		# The camera must see the car with no ground in between, and not sit on the ground.
		_ticks += 1
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 1.0, cam, Breakables.GROUND)).is_empty():
			_blocked += 1
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam + Vector3.UP * 1.0, cam + Vector3.DOWN * 60.0, Breakables.GROUND))
		if not g.is_empty():
			_least_clear = minf(_least_clear, cam.y - float(g.position.y))


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var b: Breakables = main.breakables
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.get_slice("=", 1)
	c.scripted = true
	c.throttle = 0.0
	c.steer = 0.0
	var post := {}
	var sign := {}
	for it: Dictionary in RoadFurniture.breakable:
		var d := t.nearest_index((it["xf"] as Transform3D).origin) * t.spacing
		if d < 1500.0:
			continue
		if it.has("mm") and post.is_empty():
			post = it
		if it.has("node") and sign.is_empty():
			sign = it
	for case: Array in [["marker post", post], ["sign", sign]]:
		var it: Dictionary = case[1]
		var at: Vector3 = (it["xf"] as Transform3D).origin
		var along := t.tangent(t.nearest_index(at))
		var before := b.broken
		_shot_name = String(case[0]).replace(" ", "_")
		await _charge(at, along, 14.0, 22.0, 3.0)
		_shot_name = ""
		var moved := 0.0
		var node: Node3D = it.get("fly_node")
		if node != null:
			moved = node.global_position.distance_to(at)
		_check("%s breaks" % case[0], b.broken > before and it["down"] and not car.visual.damaged and car.linear_velocity.length() > 12.0 and moved > 1.0,
			"down=%s, car damaged=%s, speed after %.0f km/h, thrown %.1f m" % [it["down"], car.visual.damaged, car.linear_velocity.length() * 3.6, moved])
	if _shots != "":
		get_tree().quit(0)
		return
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
	await _charge(house, house - road, reach + 12.0, 16.0, 2.5)
	_check("house dents the car", car.visual.damaged and car.linear_velocity.length() < 8.0, "damaged=%s, speed after %.0f km/h" % [car.visual.damaged, car.linear_velocity.length() * 3.6])

	# The rail of a bridge, at an angle.
	if not t.bridges.is_empty():
		var span: Array = t.bridges[0]
		var xf := t.frame_at((float(span[0]) + float(span[1])) * 0.5, 0.0)
		var dir := (-xf.basis.z).rotated(Vector3.UP, -0.6)
		await _charge(xf.origin + dir * 6.0, dir, 6.0, 16.0, 2.0)
		_check("bridge rail dents the car", car.visual.damaged, "damaged=%s, speed after %.0f km/h" % [car.visual.damaged, car.linear_velocity.length() * 3.6])

	# Down a steep bank off the road, in reverse, as in the picture that showed the bug.
	# A step or two with the car out of view, while it lands, is let through.
	# Off the road on both sides at several places, nose first and in reverse (the picture that
	# showed the bug was a car reversing down a bank).
	for d: float in [400.0, 3000.0, 7950.0, 12000.0, 19300.0]:
		var i := t.index_at(t.start_dist + d)
		if t.is_bridge(i):
			continue
		var side := t.tangent(i).cross(Vector3.UP).normalized()
		for s: float in [-1.0, 1.0]:
			for speed: float in [-7.0, 7.0]:
				await _charge(t.points[i] + side * s * 9.0, side * s * signf(speed), 0.0, speed, 2.5)
	_check("camera stays above the ground", _least_clear > 0.3 and _blocked * 200 < _ticks, "least clearance %.2f m, ground between camera and car in %d of %d steps" % [_least_clear, _blocked, _ticks])
	print("KNOCK TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
