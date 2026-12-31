extends Node
## Puts the car back on the road under every bridge and in every tunnel, and here and there in the open, with every
## camera, looking ahead and back: no camera may stand on the other side of a roof, and none may have to find its way:
##   godot --headless --path . --fixed-fps 120 -- --camera-test --track=ljubljana [--places=<file to write them to>]

const EVERY := 6.0            # metres between two places near a roof,
const OPEN := 250.0           # and in the open
const BESIDE := 24.0          # metres before and behind a roof that count with it
const FRAMES := 60

var main: Node
var _at := -1.0
var _said := PackedStringArray()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var track: TrackData = main.track_world.track
	main.controls.scripted = true
	main.controls.handbrake = true
	if main.traffic != null:
		main.traffic.enabled = false
	await get_tree().create_timer(0.5).timeout
	var places := {}                    # metres along -> under which roof
	for q: Array in track.info.get("covered", []):
		_add(places, float(q[0]) - BESIDE, float(q[1]) + BESIDE, String(q[3]) if q.size() > 3 else "a bridge")
	for q: Dictionary in track.info.get("tunnels", []):
		if q.get("ours", false):
			for d: float in [q["from"], q["to"]]:
				_add(places, d - BESIDE, d + BESIDE, String(q.get("name", "a tunnel")))
			_add(places, (float(q["from"]) + float(q["to"])) * 0.5, (float(q["from"]) + float(q["to"])) * 0.5 + 12.0, String(q.get("name", "a tunnel")))
	var d := OPEN
	while d < track.finish_dist:
		if not places.has(d):
			places[d] = ""
		d += OPEN
	var bad := {}
	var tried := 0
	for at: float in places:
		if at < 5.0 or at > track.finish_dist:
			continue
		for lat: float in [0.0, 3.5]:
			for back: bool in [false, true]:
				for mode in main.camera.modes.size():
					tried += 1
					var wrong := await _one(at, lat, back, mode)
					if wrong != "":
						var where: String = places[at] if places[at] != "" else "the open"
						bad[where] = int(bad.get(where, 0)) + 1
						if bad[where] <= 6:
							print("  FAIL  %s at %.0f m, %.1f m aside, camera %s%s: %s" % [where, at, lat, main.camera.mode_name(), " looking back" if back else "", wrong])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--places="):
			FileAccess.open(a.get_slice("=", 1), FileAccess.WRITE).store_string("\n".join(_said))
	var n := 0
	for where: String in bad:
		n += bad[where]
		print("  %d wrong at %s" % [bad[where], where])
	print("CAMERA TEST %s (%d tried, %d failed)" % ["PASSED" if n == 0 else "FAILED", tried, n])
	get_tree().quit(1 if n > 0 else 0)


func _add(places: Dictionary, from: float, to: float, what: String) -> void:
	var d := from
	while d <= to:
		places[roundf(d)] = what
		d += EVERY


func _one(at: float, lat: float, back: bool, mode: int) -> String:
	var track: TrackData = main.track_world.track
	if back:
		main._args["look-back"] = ""
	else:
		main._args.erase("look-back")
	main.camera.look_back = back
	main.camera.mode_index = mode
	var xf: Transform3D = main.track_world.transform_at(at)
	if at != _at:
		# The ground of a place far away has to be there first, as it is when one drives.
		_at = at
		main.car.reset_to(xf)
		main.track_world.streamer.prime(xf.origin)
		for i in 6:
			await get_tree().physics_frame
	main._back_on_the_road()
	if lat != 0.0:
		xf.origin += xf.basis.x * lat
		main.car.reset_to(xf)
		main.camera.snap()
	var space: PhysicsDirectSpaceState3D = main.camera.get_world_3d().direct_space_state
	var lowest := INF
	var highest := -INF
	var hidden := 0
	for k in FRAMES:
		await get_tree().process_frame
		var cam: Vector3 = main.camera.global_position
		var car: Vector3 = main.car.global_position + Vector3.UP * 1.1
		lowest = minf(lowest, cam.y - car.y)
		highest = maxf(highest, cam.y - car.y)
		if main.camera.modes[mode].get("type", "chase") != "fixed" and not space.intersect_ray(PhysicsRayQueryParameters3D.create(car, cam, Breakables.GROUND)).is_empty():
			hidden += 1
		if k in [0, FRAMES - 1]:
			_said.append("%.0f %.1f %d %d %d %.2f %.2f %.2f" % [at, lat, mode, int(back), k, cam.x - car.x, cam.y - car.y, cam.z - car.z])
	if hidden > 0:
		return "the car is out of sight in %d of %d pictures, camera up to %.1f m above it" % [hidden, FRAMES, highest]
	if highest - lowest > 1.5:
		return "the camera moves %.1f m up or down" % (highest - lowest)
	return ""
