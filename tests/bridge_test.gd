extends Node
## Lets the car slide along the walls and banks under the bridges over the road, both ways and at three speeds, and drives it
## up the banks there at a slant:
##   godot --headless --path . --fixed-fps 120 -- --city-test --bridges --track=ljubljana
## It must come out at the other end or stay on the road: never behind a wall, stuck or thrown up. Tells the hardest jolt.

const SPEEDS := [16.0, 33.0, 50.0]
const BEFORE := 22.0        # metres before the bridge where it starts
const TILT := [0.04, 0.12, 0.5]        # how far it is turned towards the side

var main: Node
var _car: Car
var _track: TrackData
var _runs: Array[Dictionary] = []
var _k := -1
var _t := 0.0
var _last := Vector3.ZERO
var _worst := 0.0
var _worst_at := ""
var _up := 0.0
var _thrown := 0.0
var _lean := 0.0
var _still := 0.0
var _failures := 0
var _behind := 0.0
var _by := {}


func _ready() -> void:
	_car = main.car
	_track = main.track_world.track
	main.controls.scripted = true
	process_physics_priority = -20
	await get_tree().physics_frame
	await get_tree().physics_frame
	if main.traffic != null:                # no other cars in its way
		main.traffic.process_mode = Node.PROCESS_MODE_DISABLED
		for b: Node in main.traffic.find_children("*", "CollisionObject3D", true, false):
			(b as CollisionObject3D).collision_layer = 0
			(b as CollisionObject3D).collision_mask = 0
	var only := String(main._args.get("bridges", ""))
	for q: Array in _track.info.get("covered", []):
		if String(q[2]) != "under" or (only.is_valid_int() and int(only) != int(q[0])):
			continue
		for ahead: float in [1.0, -1.0]:
			for side: float in [-1.0, 1.0]:
				for tilt: float in TILT:
					for v: float in SPEEDS:
						# At a slant it is aimed at four places along the bridge, or it would always hit the same.
						for part in (4 if tilt > 0.3 else 1):
							_runs.append({"q": q, "ahead": ahead, "side": side, "v": v, "tilt": tilt, "part": part})
	print("BRIDGE TEST %d runs" % _runs.size())
	_next()


func _next() -> void:
	if _k >= 0:
		var r := _runs[_k]
		var bad := ""
		if _still > 3.0:
			bad += "  STUCK"
		if _behind > 0.0:
			bad += "  BEHIND THE WALL by %.1f m" % _behind
		if _thrown > 2.5:
			bad += "  THROWN UP %.1f m" % _thrown
		_failures += int(bad != "")
		var hard := "%5.1f g %-22s" % [_worst, _worst_at]
		print("  %s %5d %s %s tilt %.2f %3.0f km/h part %d  jolt %s up %.1f m/s, lean %2.0f%s" % ["FAIL" if bad != "" else "ok  ", int(r["q"][0]), "with   " if r["ahead"] > 0.0 else "against", "left " if r["side"] < 0.0 else "right", r["tilt"], float(r["v"]) * 3.6, r["part"], hard, _up, _lean, bad])
		var key := "%d tilt %.2f" % [int(r["q"][0]), r["tilt"]]
		_by[key] = maxf(_by.get(key, 0.0), _worst)
	_k += 1
	if _k >= _runs.size():
		print("BRIDGE TEST %d runs, %d wrong, hardest %s" % [_runs.size(), _failures, _by])
		get_tree().quit(1 if _failures > 0 else 0)
		return
	_t = 0.0
	_worst = 0.0
	_worst_at = ""
	_up = 0.0
	_thrown = 0.0
	_lean = 0.0
	_still = 0.0
	_behind = 0.0
	var r := _runs[_k]
	var a := float(r["q"][0])
	var b := float(r["q"][1])
	var m := a - BEFORE if r["ahead"] > 0.0 else b + BEFORE
	var off := _track.width_at(_track.index_at(m)) * 0.5 - 1.3
	if float(r["tilt"]) > 0.3:
		m = lerpf(a, b, (float(r["part"]) + 0.3) / 4.0) - float(r["ahead"]) * 9.0
		off = 2.0
	var i := _track.index_at(m)
	var way := _track.tangent(i) * float(r["ahead"])
	var right := _track.tangent(i).cross(Vector3.UP).normalized() * float(r["side"])
	way = (way * cos(float(r["tilt"])) + right * sin(float(r["tilt"]))).normalized()
	_car.reset_to(Transform3D(Basis.looking_at(way, Vector3.UP), _track.points[i] + right * off + Vector3.UP * 0.35))
	_car.linear_velocity = way * float(r["v"])
	_last = _car.linear_velocity


func _physics_process(dt: float) -> void:
	if _k < 0 or _k >= _runs.size():
		return
	var r := _runs[_k]
	_t += dt
	var p := _car.global_position
	var i := _track.nearest_index(p)
	var right := _track.tangent(i).cross(Vector3.UP).normalized() * float(r["side"])
	var off := (p - _track.points[i]).dot(right)
	main.controls.throttle = 1.0
	# It keeps leaning against the side: the wheel is turned towards it, a little.
	var towards := asin(clampf((-_car.global_basis.z).dot(right), -1.0, 1.0))
	main.controls.steer = clampf((0.05 - towards) * 2.0, -0.6, 0.6) * float(r["side"]) * float(r["ahead"])
	var v := _car.linear_velocity
	var a := (v - _last) / dt / 9.81
	_last = v
	if _t > 0.25:
		# Only what it loses along the road counts: whoever drives into a wall at a slant is turned away from it.
		var lost := absf(a.dot(_track.tangent(i)))
		if lost > _worst:
			_worst = lost
			_worst_at = "at %d, %.1f m%s" % [i, off, _touching(i, right)]
		_up = maxf(_up, v.y)
		_thrown = maxf(_thrown, p.y - _track.points[i].y - maxf(absf(off) - 7.0, 0.0) * 0.6)
		_lean = maxf(_lean, rad_to_deg(_car.global_basis.y.angle_to(Vector3.UP)))
	_still = _still + dt if v.length() < 0.5 else 0.0
	# Is there a wall between it and the road?
	var c := _car.to_global(_car.def.collision_center)
	var over := _track.points[i] + Vector3.UP * (c.y - _track.points[i].y + 0.3)
	var ray := PhysicsRayQueryParameters3D.create(over, c, 1, [_car.get_rid()])
	ray.hit_back_faces = false
	var hit := _car.get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and hit["collider"] is StaticBody3D and absf((hit["normal"] as Vector3).y) < 0.2 and i > int(r["q"][0]) and i < int(r["q"][1]):
		_behind = maxf(_behind, (hit["position"] as Vector3).distance_to(c))
	var along := float(i) if r["ahead"] > 0.0 else -float(i)
	var end := float(r["q"][1]) + 15.0 if r["ahead"] > 0.0 else -float(r["q"][0]) + 15.0
	if along > end or _t > 9.0 or _still > 3.1:
		_next()


## What the car touches: metre, metres from the middle, height above the road and where the surface looks (along, out, up).
func _touching(i: int, right: Vector3) -> String:
	var state := PhysicsServer3D.body_get_direct_state(_car.get_rid())
	var out := ""
	for k in mini(state.get_contact_count(), 6):
		var p := state.get_contact_collider_position(k)
		var n := state.get_contact_local_normal(k)
		var m := _track.nearest_index(p)
		out += " [%.1f, %.1f, %.2f: %.2f %.2f %.2f]" % [m + (p - _track.points[m]).dot(_track.tangent(m)), (p - _track.points[m]).dot(right), p.y - _track.points[m].y, n.dot(_track.tangent(i)), n.dot(right), n.y]
	return out
