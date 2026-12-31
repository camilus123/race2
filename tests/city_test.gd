extends Node
## Throws the car at walls of houses beside the road and checks that it stays outside:
##   godot --headless --path . --fixed-fps 120 -- --city-test --track=ljubljana
## Only the houses count: trees, parked cars and the things in the streets are taken out of the way first.
##   --bridges slides it along the walls under the bridges instead, see bridge_test.gd
##   --with-things leaves them in: then the car may be thrown up by one, over a low roof too, but never into a house.

const SPEEDS := [70.0, 40.0, 70.0, 15.0]
const EVERY := 120.0        # metres of road between two walls
const RUN := 9.0            # metres it starts before the wall
const REACH := 45.0         # so far from the middle of the road a wall is looked for
const PRESSED := 0.5        # metres the middle of the car may be in a wall for a moment, when it hits askew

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
var _in_wall := 0.0         # how deep its middle was in where there is wall at that height
var _met := {}              # what it touched on its way


func _ready() -> void:
	_car = main.car
	main.controls.scripted = true
	process_physics_priority = -20
	await get_tree().physics_frame
	await get_tree().physics_frame
	var t: TrackData = main.track_world.track
	var space: PhysicsDirectSpaceState3D = _car.get_world_3d().direct_space_state
	if not main._args.has("with-things"):
		_clear_streets()
		await get_tree().physics_frame
		await get_tree().physics_frame
	if main._args.has("bridges"):           # the bridges over the road instead of the houses
		if not main._args.has("with-things"):
			_clear_streets()
		var under: Node = load("res://tests/bridge_test.gd").new()
		under.main = main
		add_child(under)
		return
	var at := 200.0
	while at < t.length - 200.0:
		var i := t.index_at(at)
		for side: float in [-1.0, 1.0]:
			var right := t.tangent(i).cross(Vector3.UP).normalized() * side
			var from := t.points[i] + Vector3.UP * 1.0
			var ray := PhysicsRayQueryParameters3D.create(from, from + right * REACH, 1, [_car.get_rid()])
			var hit: Dictionary = space.intersect_ray(ray)
			if not hit.is_empty() and hit["collider"].get_parent() is City and absf(hit["normal"].y) < 0.1 and right.dot(hit["normal"]) < -0.8:
				# Nearer than usual where something stands opposite the wall.
				var out := PhysicsRayQueryParameters3D.create(hit["position"] + hit["normal"] * 0.1, hit["position"] + hit["normal"] * (RUN + 3.5), 1, [_car.get_rid()])
				var behind: Dictionary = space.intersect_ray(out)
				var run := RUN if behind.is_empty() else maxf((behind["position"] as Vector3).distance_to(hit["position"]) - 3.5, 3.5)
				_walls.append({"at": at, "p": hit["position"], "n": hit["normal"], "v": SPEEDS[_walls.size() % SPEEDS.size()], "run": run})
		at += EVERY
	print("CITY TEST %d walls" % _walls.size())
	_next()


func _clear_streets() -> void:
	for n: Node in main.track_world.find_children("*", "", true, false):
		if n is StreetThings:
			n.set_physics_process(false)          # or it would put real cars back where the drawn ones stand
			for b: Node in n.find_children("*", "CollisionObject3D", true, false):
				(b as CollisionObject3D).collision_layer = 0
		_clear_trunks(n)
	get_tree().node_added.connect(_clear_trunks)      # and those of the ground that comes later
	if Breakables.instance != null:
		Breakables.instance.set_physics_process(false)


func _clear_trunks(n: Node) -> void:
	if n is StaticBody3D and n.has_meta("solid"):
		(n as StaticBody3D).collision_layer = 0


## The middle of the body: the car's own place is lower, between its wheels.
func _middle() -> Vector3:
	return _car.to_global(_car.def.collision_center)


## What of the houses is between two places, if anything.
func _house_between(from: Vector3, to: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1, [_car.get_rid()])
	ray.hit_back_faces = true
	var hit: Dictionary = _car.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit if not hit.is_empty() and hit["collider"].get_parent() is City else {}


func _next() -> void:
	if _k >= 0:
		var w := _walls[_k]
		var n_: Vector3 = w["n"]
		var c := _middle()
		# At the end it is in the house if there is wall between it and the street, and roof over it.
		var stays := (c - Vector3(w["p"])).dot(n_) < 0.0 and not _house_between(c, c + n_ * 12.0).is_empty() and not _house_between(c, c + Vector3.UP * 40.0).is_empty()
		var ok := not stays and _in_wall <= PRESSED
		if stays:
			_crossed += "  STAYS IN THE HOUSE"
		if _in_wall > 0.0:
			_crossed += "  %.2f m into the wall" % _in_wall
		_hits += int(_touched)
		_failures += int(not ok)
		print("  %s  %5.0f m  %3.0f km/h  middle of the car at most %.2f m past the wall%s" % ["ok  " if ok else "FAIL", w["at"], float(w["v"]) * 3.6, _deepest, ("  " + _crossed) if _crossed != "" else "" if _touched else "  (never reached it, met %s)" % [_met.keys()]])
	_k += 1
	_t = 0.0
	_deepest = -1e9
	_touched = false
	_crossed = ""
	_in_wall = 0.0
	_met = {}
	if _k >= _walls.size():
		print("CITY TEST %d walls reached, %d let the car through" % [_hits, _failures])
		get_tree().quit(1 if _failures > 0 or _hits == 0 else 0)
		return
	var wall := _walls[_k]
	var n: Vector3 = wall["n"]
	var start: Vector3 = wall["p"] + n * float(wall["run"])
	start.y = maxf(main.track_world.track.near.height_at(start.x, start.z), float(wall["p"].y) - 1.0) + 0.4
	_car.reset_to(Transform3D(Basis.looking_at(-n, Vector3.UP), start))
	_car.linear_velocity = -n * float(wall["v"])


func _physics_process(dt: float) -> void:
	if _k < 0 or _k >= _walls.size():
		return
	main.controls.throttle = 1.0
	_t += dt
	var n: Vector3 = _walls[_k]["n"]
	var p: Vector3 = _walls[_k]["p"]
	var c := _middle()
	var past := -(c - p).dot(n)
	if past > 0.0:
		var hit := _house_between(c + n * (past + 3.0), c)       # is there wall where it went through?
		if not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.5:
			_in_wall = maxf(_in_wall, (hit["position"] as Vector3).distance_to(c))
		if _deepest <= 0.0:
			_crossed = "crossed %.1f m above and %.1f m beside the place aimed at%s" % [c.y - p.y, (c - p).dot(n.cross(Vector3.UP)), ", over or around the house" if hit.is_empty() else ""]
	elif _deepest < -3.2:
		for b: Node in _car.get_colliding_bodies():
			_met[String(b.get_parent().name).get_slice("@", 1) if String(b.get_parent().name).begins_with("@") else String(b.get_parent().name)] = true
	if main._args.has("trace") and absf(_walls[_k]["at"] - float(main._args["trace"])) < 1.0:
		print("T %.3f past %.2f up %.2f beside %.2f v %s upright %.2f %s" % [_t, past, c.y - p.y, (c - p).dot(n.cross(Vector3.UP)), _car.linear_velocity.round(), _car.global_basis.y.y, _car.get_colliding_bodies()])
	_deepest = maxf(_deepest, past)
	_touched = _touched or past > -3.2
	if _t > 1.6:
		_next()
