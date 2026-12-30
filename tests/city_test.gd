extends Node
## Throws the car at walls of houses beside the road and checks that it stays outside:
##   godot --headless --path . --fixed-fps 120 -- --city-test --track=ljubljana

const SPEEDS := [70.0, 40.0, 70.0, 15.0]
const EVERY := 120.0        # metres of road between two walls
const RUN := 9.0            # metres it starts before the wall
const REACH := 45.0         # so far from the middle of the road a wall is looked for

var main: Node
var _car: Car
var _walls: Array[Dictionary] = []
var _k := -1
var _t := 0.0
var _deepest := -1e9
var _touched := false
var _failures := 0
var _hits := 0
var _crossed := ""
var _through := false


func _ready() -> void:
	_car = main.car
	main.controls.scripted = true
	process_physics_priority = -20
	await get_tree().physics_frame
	await get_tree().physics_frame
	var t: TrackData = main.track_world.track
	var space: PhysicsDirectSpaceState3D = _car.get_world_3d().direct_space_state
	var at := 200.0
	while at < t.length - 200.0:
		var i := t.index_at(at)
		for side: float in [-1.0, 1.0]:
			var right := t.tangent(i).cross(Vector3.UP).normalized() * side
			var from := t.points[i] + Vector3.UP * 1.0
			var ray := PhysicsRayQueryParameters3D.create(from, from + right * REACH, 1, [_car.get_rid()])
			var hit: Dictionary = space.intersect_ray(ray)
			if not hit.is_empty() and hit["collider"].get_parent() is City and absf(hit["normal"].y) < 0.1 and right.dot(hit["normal"]) < -0.8:
				_walls.append({"at": at, "p": hit["position"], "n": hit["normal"], "v": SPEEDS[_walls.size() % SPEEDS.size()]})
		at += EVERY
	print("CITY TEST %d walls" % _walls.size())
	_next()


func _next() -> void:
	if _k >= 0:
		var w := _walls[_k]
		var ok := not _through
		_hits += int(_touched)
		_failures += int(not ok)
		print("  %s  %5.0f m  %3.0f km/h  middle of the car at most %.2f m past the wall%s" % ["ok  " if ok else "FAIL", w["at"], float(w["v"]) * 3.6, _deepest, ("  " + _crossed) if _crossed != "" else "" if _touched else "  (never reached it)"])
	_k += 1
	_t = 0.0
	_deepest = -1e9
	_touched = false
	_crossed = ""
	_through = false
	if _k >= _walls.size():
		print("CITY TEST %d walls reached, %d let the car through" % [_hits, _failures])
		get_tree().quit(1 if _failures > 0 or _hits == 0 else 0)
		return
	var wall := _walls[_k]
	var n: Vector3 = wall["n"]
	var start: Vector3 = wall["p"] + n * RUN
	start.y = maxf(main.track_world.track.near.height_at(start.x, start.z), float(wall["p"].y) - 1.0) + 0.4
	_car.reset_to(Transform3D(Basis.looking_at(-n, Vector3.UP), start))
	_car.linear_velocity = -n * float(wall["v"])


func _physics_process(dt: float) -> void:
	if _k < 0 or _k >= _walls.size():
		return
	main.controls.throttle = 1.0
	_t += dt
	var past := -(_car.global_position - Vector3(_walls[_k]["p"])).dot(_walls[_k]["n"])
	if past > 0.0 and _deepest <= 0.0:
		var d: Vector3 = _car.global_position - Vector3(_walls[_k]["p"])
		var side: Vector3 = Vector3(_walls[_k]["n"]).cross(Vector3.UP)
		# Is there wall where it went through?
		var from: Vector3 = _car.global_position + Vector3(_walls[_k]["n"]) * 6.0
		var ray := PhysicsRayQueryParameters3D.create(from, from - Vector3(_walls[_k]["n"]) * 7.0, 1, [_car.get_rid()])
		var hit: Dictionary = _car.get_world_3d().direct_space_state.intersect_ray(ray)
		_crossed = "crossed %.1f m above and %.1f m beside the place aimed at, %s" % [d.y, d.dot(side), "over or around the house" if hit.is_empty() else "THROUGH the wall at %s, aimed at %s, normal %s" % [hit["position"], _walls[_k]["p"], _walls[_k]["n"]]]
		_through = not hit.is_empty()
	_deepest = maxf(_deepest, past)
	_touched = _touched or past > -3.2
	if _t > 1.6:
		_next()
