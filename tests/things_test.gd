extends Node
## Drives the car into one of every kind of thing that stands in the streets of a city:
##   godot --headless --path . --fixed-fps 120 -- --things-test --track=ljubljana
## Lamps, walls of shelters and trains have to stop it, signs and bins to fall and to stand again at the next start,
## parked cars to be pushed. With --things-check it looks at everything near the road instead: whether it stands on the
## ground, off the road and not in a house.

const RUN := 11.0
const NEAR := 45.0                 # metres from the middle of the road to which --things-check looks

var main: Node
var _car: Car
var _things: StreetThings
var _track: TrackData
var _todo: Array = []              # [kind, what it should do, place]
var _k := -1
var _more := {}                    # kind -> other places to try, when a kerb or a slope sent the car past the first one
var _t := 0.0
var _past := -99.0
var _slowest := 99.0
var _aside := 0.0                  # how far to the side of it the car was when it got there
var _fell := 0
var _bad := 0
var _unreached := 0
var _going := Vector3.ZERO
var _speed := 16.0
var _stand := 0.0


func _ready() -> void:
	_car = main.car
	_things = main.track_world.things
	_track = main.track_world.track
	main.controls.scripted = true
	process_physics_priority = -20
	await get_tree().physics_frame
	await get_tree().physics_frame
	if OS.get_cmdline_user_args().has("--things-check"):
		_check()
		return
	for kind: String in _things.places:
		var act: String = _things.acts[kind]
		if main._args.has("only") and not kind in String(main._args["only"]).split(","):
			continue
		if act == "":
			continue
		var best: Array = _things.places[kind].duplicate()
		best.sort_custom(func(a: Transform3D, b: Transform3D) -> bool: return _off(a.origin) < _off(b.origin))
		# The nearest one that can be driven at: with nothing before it.
		var found: Array = []
		for xf: Transform3D in best.slice(0, 60):
			var from: Variant = _run_up(xf, kind)
			if from != null:
				found.append([kind, act, xf, from])
				if found.size() == 4:
					break
		if not found.is_empty():
			_todo.append(found.pop_front())
			_more[kind] = found
		if _todo.is_empty() or _todo[-1][0] != kind:
			print("  --    %s: none that can be driven at" % kind)
	for k in range(0, _things.car_spots.size() / 11, 97):
		var from: Variant = _run_up(_things.car_place(k), "parked")
		if from != null and _todo.filter(func(q: Array) -> bool: return q[0] == "parked car").size() < 24:
			_todo.append(["parked car", "car", _things.car_place(k), from, k])
	var spare: Array = []          # other parked cars, for when the car slides past one on a slope
	for k in range(48, _things.car_spots.size() / 11, 97):
		var from: Variant = _run_up(_things.car_place(k), "parked")
		if from != null and spare.size() < 4:
			spare.append(["parked car", "car", _things.car_place(k), from, k])
	_more["parked car"] = spare
	print("THINGS TEST %d kinds" % _todo.size())
	_next()


func _off(p: Vector3) -> float:
	var q := _track.points[_track.nearest_index(p)]
	return Vector2(p.x - q.x, p.z - q.z).length()


func _run_up(xf: Transform3D, kind: String) -> Variant:
	var space := _car.get_world_3d().direct_space_state
	var front := xf.basis.z.normalized()
	if kind.begins_with("wagon") or kind.begins_with("rail") or kind in ["coach", "engine", "parked", "locker", "bench", "city_light"]:
		front = xf.basis.x.normalized()
	var ways := [front, -front, front.cross(Vector3.UP), -front.cross(Vector3.UP)]
	if kind == "coach" or kind == "engine" or kind.begins_with("wagon") or kind.begins_with("railcar"):
		ways = ways.slice(0, 2)      # these are longer than the run-up: from their ends it would begin inside
	for way: Vector3 in ways:
		var beyond := 1.0
		if kind in ["coach", "engine", "shelter", "stop_house", "kiosk", "parked", "column"] or kind.begins_with("wagon") or kind.begins_with("railcar"):
			beyond = 3.0
		var a := xf.origin + way * RUN + Vector3.UP * 0.8
		var ok := true
		for side: float in [-0.8, 0.0, 0.8]:
			var over := way.cross(Vector3.UP) * side
			var ray := PhysicsRayQueryParameters3D.create(a + over, xf.origin + way * beyond + over + Vector3.UP * 0.8, 1, [_car.get_rid()])
			ok = ok and space.intersect_ray(ray).is_empty()
			ray.from.y -= 0.4                 # and something low, a plant tub, say
			ray.to.y -= 0.4
			ray.to += way * 0.6
			ok = ok and space.intersect_ray(ray).is_empty()
		# Parked cars become solid only near the player, so the rays do not see them.
		for k in _things.car_spots.size() / 11:
			var to := Vector3(_things.car_spots[k * 11], 0.0, _things.car_spots[k * 11 + 2]) - Vector3(xf.origin.x, 0.0, xf.origin.z)
			var along := to.dot(way)
			if to.length_squared() > 0.25 and along > -1.0 and along < RUN + 5.0 and absf(to.dot(way.cross(Vector3.UP))) < 3.3:
				ok = false
				break
		if ok and absf(_track.near.height_at(a.x, a.z) - xf.origin.y) < 0.8:
			return way
	return null


func _next() -> void:
	if _k >= 0:
		var q: Array = _todo[_k]
		var said := ""
		var ok := true
		match q[1]:
			"stop":
				ok = _past < 0.6 or (q[0] == "canopy" and _past < 17.5)     # one drives in under its roof, up to the glass at its end
				said = "stops it %.1f m before its middle" % -_past
			"car":
				var real: KnockableCar = _things.real_at(q[4])
				ok = real != null and real.crashed
				if not ok:
					said = "%s, %d real ones around; " % ["it was only a picture" if real == null else "not hit at %s, layer %d" % [real.global_position, real.collision_layer], _things._at_spot.size()]
				said += "pushed %.1f m, the car came within %.1f m, at %s" % [real.global_position.distance_to(q[2].origin) if real != null else 0.0, -_past, q[2].origin]
			_:
				for it: Dictionary in _things.items:
					if it["kind"] == q[0] and (it["xf"] as Transform3D).origin.distance_to(q[2].origin) < 0.01:
						ok = it["down"]
				said = "falls, %d with it, the car goes on at %.0f of %.0f km/h, %.1f m past it" % [main.breakables.broken - _fell - 1, _slowest * 3.6, _speed * 3.6, _past]
		if not ok and (absf(_aside) > 0.8 or _past < -2.6) and not _more.get(q[0], []).is_empty():
			_todo[_k] = _more[q[0]].pop_front()
			_k -= 1
			said += ", it missed: once more elsewhere"
			ok = true
		var short: bool = not ok and q[1] != "stop" and -_past > (3.5 if q[1] == "car" else 2.6)
		if short:
			_unreached += 1
			said = "not reached: something else stopped the car %.1f m before it" % -_past
		_bad += int(not ok and not short)
		print("  %s  %-13s %s" % ["ok  " if ok else "--  " if short else "FAIL", q[0], said + ("" if ok or short else ", %.1f m to its side, at %s" % [_aside, q[2].origin])])
	_k += 1
	if _k >= _todo.size():
		main.breakables.restore()
		KnockableCar.reset_all()
		var still := 0
		for it: Dictionary in _things.items:
			still += int(it["down"])
		print("THINGS TEST %d tried, %d wrong, %d not reached, %d still lie after a new start" % [_todo.size(), _bad, _unreached, still])
		get_tree().quit(1 if _bad + still > 0 or _todo.is_empty() else 0)
		return
	_t = 0.0
	_past = -99.0
	_slowest = 99.0
	_fell = main.breakables.broken
	var at: Transform3D = _todo[_k][2]
	_going = -(_todo[_k][3] as Vector3)
	var start := at.origin - _going * RUN
	start.y = maxf(_track.near.height_at(start.x, start.z), at.origin.y - 0.8) + 0.45
	_car.reset_to(Transform3D(Basis.looking_at(_going, Vector3.UP), start))
	_stand = 0.3                   # as in play, what stands there is awake before the car comes


func _physics_process(dt: float) -> void:
	if _k < 0 or _k >= _todo.size():
		return
	if _stand > 0.0:
		_stand -= dt
		main.controls.throttle = 0.0
		_car.linear_velocity = Vector3(0.0, _car.linear_velocity.y, 0.0)
		if _stand <= 0.0:
			_car.linear_velocity = _going * _speed
		return
	main.controls.throttle = 0.6
	_t += dt
	_past = maxf(_past, (_car.global_position - (_todo[_k][2] as Transform3D).origin).dot(_going))
	var off := _car.global_position - (_todo[_k][2] as Transform3D).origin
	if off.dot(_going) < 1.5:
		_aside = off.dot(_going.cross(Vector3.UP))
	if _t < 0.95:
		_slowest = minf(_slowest, _car.linear_velocity.dot(_going))
	if _t > 1.5:
		_next()


const LOW: Array[String] = ["weed_a", "weed_b", "weed_c", "bike", "bike_stand", "bin", "bench", "pot", "planter", "a_board", "crates", "wheelie", "cafe_table", "cafe_chair", "bollard"]


## Whether there are walls of houses on nearly every side of a point: it is inside one.
func _walled_in(space: PhysicsDirectSpaceState3D, p: Vector3) -> bool:
	var hits := 0
	for k in 12:
		var from := p + Vector3.UP * 0.5
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.FORWARD.rotated(Vector3.UP, TAU * (k + 0.5) / 12.0) * 25.0, 1, [_car.get_rid()])
		q.hit_back_faces = true
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and hit["collider"].get_parent() is City:
			hits += 1
	return hits == 12


## Everything that stands near the road, seen by the game itself: rays down to the ground, and up for a roof.
func _check() -> void:
	var space := _car.get_world_3d().direct_space_state
	var near := {}                 # every 60 m of road -> what stands there
	var count := 0
	for kind: String in _things.places:
		if kind in ["rail_arm", "lamp_wall"]:
			continue
		for xf: Transform3D in _things.places[kind]:
			if _off(xf.origin) < NEAR:
				var key := _track.nearest_index(xf.origin) / 60
				near[key] = near.get(key, []) + [[kind, xf.origin]]
	for k in _things.car_spots.size() / 11:
		var p := _things.car_place(k).origin
		if _off(p) < NEAR:
			var key := _track.nearest_index(p) / 60
			near[key] = near.get(key, []) + [["parked car", p]]
	var wrong := {"on the road": 0, "in the air": 0, "in the ground": 0, "in a house": 0}
	for key: int in near:
		var i := mini(key * 60 + 30, _track.count() - 1)
		_car.reset_to(_track.frame_at(_track.distance_at(_track.points[i], i), 0.6))
		_car.linear_velocity = Vector3.ZERO
		for n in 5:
			await get_tree().physics_frame
		for n in 600:                  # the ground of a new stretch comes from a thread: on a busy computer that takes a while
			var q: Vector3 = near[key][0][1]
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(q + Vector3.UP * 1.2, q - Vector3.UP * 6.0, Breakables.GROUND, [_car.get_rid()])).is_empty():
				break
			await get_tree().physics_frame
		for e: Array in near[key]:
			var p: Vector3 = e[1]
			count += 1
			var said := ""
			var j := _track.nearest_index(p)
			if _off(p) < _track.width_at(j) * 0.5 and absf(p.y - _track.points[j].y) < 4.0:
				said = "on the road"
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.2, p - Vector3.UP * 6.0, Breakables.GROUND, [_car.get_rid()]))
			if said != "" and not down.is_empty() and float(down["position"].y) - minf(p.y - 0.01, _track.points[j].y) > 0.07:
				said = ""              # on a raised strip that lies over the road's edge
			if down.is_empty():
				said = "in the air"
			elif p.y - float(down["position"].y) > 0.22:
				said = "in the air"
			elif p.y - float(down["position"].y) < -0.30:
				said = "in the ground"
			var up := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.4, p + Vector3.UP * 80.0, 1, [_car.get_rid()])
			up.hit_back_faces = true
			var over: Dictionary = space.intersect_ray(up)
			var tries := 0
			while not over.is_empty() and tries < 6:
				if over["collider"].get_parent() is City:
					if not e[0].begins_with("weed") and (not e[0] in LOW or _walled_in(space, p)):       # what is low may stand under eaves and awnings
						said = "in a house"
					break
				tries += 1
				up.from = over["position"] + Vector3.UP * 0.05
				over = space.intersect_ray(up)
			if said != "":
				wrong[said] += 1
				if wrong[said] <= 12:
					print("  %s: %s at %.0f m, %s, ground %s" % [said, e[0], _track.distance_at(p, j), p, down.get("position", Vector3.ZERO).y])
	var all := 0
	for w: String in wrong:
		all += wrong[w]
	print("THINGS CHECK %d things within %.0f m of the road, wrong: %s" % [count, NEAR, wrong])
	get_tree().quit(1 if all > 0 or count == 0 else 0)
