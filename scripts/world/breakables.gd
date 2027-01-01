class_name Breakables
extends Node3D
## Signs and marker posts beside the road. They do not stop the car: driving into one snaps it off
## A light marker post snaps off just before the car reaches it and the car strikes it as a loose
## body, which the physics engine throws and tumbles. A sign on a steel post is bent over at the foot
## by the bumper, goes down in front of the car and is run over. Neither slows or dents the car, and
## cars do not count them as a crash. They stand again at
## the start of a run.
##
## Each entry of `items` is one of
##   {"node": Node3D, "h": height}                       a sign on its post
##   {"mm": MultiMesh, "index": int, "local": Transform3D, "xf": Transform3D, "mesh": Mesh, "h": height}
##                                                       one post of an instanced row
## An instanced one may also have "make", which gives a node that shows it by itself, "size", its box, and "fold": true
## for a sign.

const RACERS_TO := 200.0         # metres from the player up to which the other racers knock things down
const CELL := 16.0
const GROUND := 8             # collision layer of terrain and road
const LOOSE := 16             # collision layer of things that have been knocked off

static var instance: Breakables

var car: Car
var broken := 0               # how many are down, for the tests

var _items: Array = []
var _grid := {}               # Vector2i -> indices into _items
var _rng := RandomNumberGenerator.new()
var _folding: Array = []      # signs being bent over right now
var _flying: Array = []       # posts just knocked off: [body, seconds since, speed of the car that hit it]

const LOW := 1.2              # metres a second: the most a struck post may rise at
const CLEAR_AFTER := 0.35     # seconds after which a struck post no longer touches cars

const BUMPER := 0.5           # height at which a car strikes a post


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func setup(items: Array, player: Car) -> void:
	car = player
	_items = items
	for i in _items.size():
		var it: Dictionary = _items[i]
		if it.has("node"):
			it["xf"] = (it["node"] as Node3D).global_transform
		it["down"] = false
		var p: Vector3 = (it["xf"] as Transform3D).origin
		var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(i)


## Stands everything up again.
func restore() -> void:
	for it: Dictionary in _items:
		if not it["down"]:
			continue
		it["down"] = false
		var loose: RigidBody3D = it.get("loose")
		if it.has("mm"):
			_stand(it, it["local"])
			if it.has("node"):              # a sign that got a node of its own when it was hit
				if not is_instance_valid(loose):
					(it["node"] as Node).queue_free()
				it.erase("node")
				it.erase("home")
		else:
			var node: Node3D = it["node"]
			if it.has("home"):
				node.get_parent().remove_child(node)
				(it["home"] as Node).add_child(node)
				it.erase("home")
			node.global_transform = it["xf"]
		if is_instance_valid(loose):
			loose.queue_free()
		it.erase("loose")
	_folding.clear()
	_flying.clear()
	broken = 0


func _physics_process(_dt: float) -> void:
	if car != null and car.linear_velocity.length() > 1.5:
		_check_car(car)
	for racer in Car.rivals:
		# Only where the ground beside the road is solid, and somebody can see it.
		if car != null and racer.linear_velocity.length() > 1.5 and racer.global_position.distance_squared_to(car.global_position) < RACERS_TO * RACERS_TO:
			_check_car(racer)
	var k := 0
	while k < _folding.size():
		if _fold(_items[_folding[k]]):
			_folding.remove_at(k)
		else:
			k += 1
	_settle_posts(_dt)


## A marker post is a light, bendy thing: the bumper takes it at the knees, it goes down and
## tumbles along the ground ahead or to the side. A 4 kg post cannot push a car of 1.3 tonnes
## about, and the physics engine makes a poor job of the two meeting: it flipped posts many metres
## into the air, laid them on the roof, and, once they were held low, had them shove the car off
## the road. So a post never touches a car or a wheel at all: the car's blow is worked out here
## (see _knock_down), and the post is then only kept low and no faster than the car while it tumbles.
func _settle_posts(dt: float) -> void:
	var k := 0
	while k < _flying.size():
		var f: Array = _flying[k]
		var body: RigidBody3D = f[0]
		if not is_instance_valid(body):
			_flying.remove_at(k)
			continue
		f[1] = float(f[1]) + dt
		var v := body.linear_velocity
		var flat := Vector2(v.x, v.z)
		var most := float(f[2]) * 1.1 + 1.0
		if flat.length() > most:
			flat = flat.normalized() * most
		# Every bounce is lower than the one before: a gust or a hump kept some of them hopping for a second and a half.
		var rise := LOW * clampf(1.25 - float(f[1]) * 1.25, 0.1, 1.0)
		body.linear_velocity = Vector3(flat.x, minf(v.y, rise), flat.y)
		if body.angular_velocity.length() > 14.0:
			body.angular_velocity = body.angular_velocity.normalized() * 14.0
		if float(f[1]) >= CLEAR_AFTER:
			# A box can come to stand on its end, and one did so for most of a second, on its head. A thin post tips over.
			var up_end := body.global_transform.basis.y * signf(body.global_transform.basis.y.y)
			if up_end.y > 0.5:
				body.angular_velocity += Vector3.UP.cross(Vector3(up_end.x, 0.0, up_end.z).normalized()) * 20.0 * dt
			body.linear_damp = 1.6      # it drags and catches on the ground: it does not slide for a hundred metres
		if float(f[1]) > 1.5:
			_flying.remove_at(k)
		else:
			k += 1


## A sign on a steel post is set in the ground. The bumper bends it over at the foot, so it folds
## forward and down in front of the car as the car comes on, and the car then runs over it. Only
## when it is nearly flat does it tear free. Returns true once it has.
func _fold(it: Dictionary) -> bool:
	var node: Node3D = it["node"]
	var xf: Transform3D = it["xf"]
	var dir: Vector3 = it["fold_dir"]
	var by: Variant = it.get("by")
	var gone := ((by as Car).global_position - (it["fold_from"] as Vector3)).dot(dir) if is_instance_valid(by) and (by as Car).is_inside_tree() else 99.0
	it["fold_time"] = float(it["fold_time"]) + 1.0 / Engine.physics_ticks_per_second
	# The bumper, half a metre up, has come `gone` metres past the foot: that fixes the angle.
	var angle := maxf(atan2(maxf(gone, 0.0), BUMPER), float(it["fold_angle"]))
	it["fold_angle"] = angle
	var axis := Vector3.UP.cross(dir).normalized()
	node.global_transform = Transform3D(Basis(axis, minf(angle, 1.5)) * xf.basis.orthonormalized(), xf.origin)
	if angle < 1.25 and float(it["fold_time"]) < 0.6:
		return false
	node.global_transform = Transform3D(Basis(axis, 1.5) * xf.basis.orthonormalized(), xf.origin + Vector3.UP * 0.06)
	var loose := _make_loose(it, node.global_transform, true)
	loose.linear_velocity = dir * float(it["fold_speed"]) * 0.22
	loose.angular_velocity = Vector3.UP * _rng.randf_range(-1.5, 1.5)
	return true

func _check_car(by: Car) -> void:
	var inv := by.global_transform.affine_inverse()
	var half := by.def.collision_size * 0.5
	var mid := by.def.collision_center
	var p := by.global_position
	var reach := by.linear_velocity.length() * 2.5 / Engine.physics_ticks_per_second
	var cx := floori(p.x / CELL)
	var cz := floori(p.z / CELL)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var cell: Array = _grid.get(Vector2i(cx + dx, cz + dz), [])
			for i: int in cell:
				var it: Dictionary = _items[i]
				if it["down"]:
					continue
				var at: Vector3 = (it["xf"] as Transform3D).origin
				if absf(at.x - p.x) > 4.0 or absf(at.z - p.z) > 4.0:
					continue
				var local := inv * (at + Vector3.UP * 0.4) - mid
				# A step or two before the car gets there, so that it is the car that hits it.
				if absf(local.x) < half.x + 0.12 and absf(local.z) < half.z + 0.1 + reach and absf(local.y) < half.y + 1.0:
					_knock_down(i, by)


## Puts one of many there, or takes it away with a size of nothing. Where the places of all of them are known ("rows") they
## are handed over anew: to change one alone, the engine would fetch them back from the graphics card and wait for it.
func _stand(it: Dictionary, xf: Transform3D) -> void:
	var many: MultiMesh = it["mm"]
	if not it.has("rows"):
		many.set_instance_transform(it["index"], xf)
		return
	var rows: PackedFloat32Array = it["rows"][0]
	var o := int(it["index"]) * 16
	for i in 3:
		for c in 3:
			rows[o + i * 4 + c] = xf.basis[c][i]
		rows[o + i * 4 + 3] = xf.origin[i]
	it["rows"][0] = rows
	many.buffer = rows


func _knock_down(i: int, by: Car = car) -> void:
	var it: Dictionary = _items[i]
	it["by"] = by
	it["down"] = true
	broken += 1
	var xf: Transform3D = it["xf"]
	var flat := Vector3(by.linear_velocity.x, 0.0, by.linear_velocity.z)
	if CrashFx.instance != null:
		CrashFx.instance.clatter(xf.origin + Vector3.UP * 0.5, flat.length())
	if it.has("mm"):
		_stand(it, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), (it["local"] as Transform3D).origin))
		if it.get("fold", false):
			var stands: Node3D = (it["make"] as Callable).call()
			add_child(stands)
			stands.global_transform = xf
			it["node"] = stands
	if it.has("node"):
		var way := flat.normalized()
		if way == Vector3.ZERO:             # it hardly moves, or falls straight down on it: over the way it faces
			way = Vector3(-by.global_basis.z.x, 0.0, -by.global_basis.z.z).normalized()
			if way == Vector3.ZERO:
				way = Vector3.FORWARD
		it["fold_dir"] = way
		it["fold_speed"] = flat.length()
		# Where the car is when its nose reaches the foot of the post.
		var nose := by.def.collision_size.z * 0.5 + absf(by.def.collision_center.z)
		it["fold_from"] = xf.origin - way * nose
		it["fold_angle"] = 0.0
		it["fold_time"] = 0.0
		it["fly_node"] = it["node"]
		_folding.append(i)
		return
	# A marker post is light plastic: it snaps off at once and the car strikes it as a loose thing.
	var post := _make_loose(it, Transform3D(xf.basis.orthonormalized(), xf.origin), false)
	post.linear_damp = 0.35
	post.gravity_scale = 1.6      # it is pushed down by the bumper as much as it falls
	# The blow: sent on ahead a little faster than the car, off to the side it was caught on, tipping
	# forward over its foot. The car itself is left alone: what a 4 kg post would take from it is a third of one percent of its speed.
	var ahead := flat.normalized()
	var speed := flat.length()
	# At the very edge of the car it is only grazed: thrown any further aside it came down on the slope and leapt.
	var off := clampf((by.global_transform.affine_inverse() * xf.origin).x / maxf(by.def.collision_size.x * 0.5, 0.1), -1.0, 1.0)
	var aside := by.global_transform.basis.x * off * (0.10 + 0.22 * minf(absf(off), 0.75)) * speed
	post.linear_velocity = ahead * (speed * 1.05 + 0.5) + aside + Vector3.UP * 0.6
	post.angular_velocity = Vector3.UP.cross(ahead) * minf(speed * 1.2, 11.0) + Vector3.UP * off * 2.5
	_flying.append([post, 0.0, flat.length()])


## A loose body the shape of the thing: a thin post, and for a sign its plate on top.
func _make_loose(it: Dictionary, at: Transform3D, sign: bool) -> RigidBody3D:
	var h: float = it["h"]
	var loose := RigidBody3D.new()
	loose.collision_layer = LOOSE
	# Neither touches a car: a fallen sign lies under it, and a post is sent off by _knock_down.
	loose.collision_mask = GROUND | LOOSE
	loose.mass = 30.0 if sign else 4.0
	loose.continuous_cd = true
	loose.angular_damp = 1.5 if sign else 0.4
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.0 if sign else 0.1
	loose.physics_material_override = pm
	var post := BoxShape3D.new()
	post.size = Vector3(0.12, h - 0.06, 0.10)
	if it.has("size") and not sign:
		post.size = (it["size"] as Vector3).max(Vector3(0.1, 0.1, 0.1)) - Vector3(0.02, 0.06, 0.02)
	var pc := CollisionShape3D.new()
	pc.shape = post
	pc.position = Vector3(0, h * 0.5 + 0.03, 0)
	loose.add_child(pc)
	if sign:
		var plate := BoxShape3D.new()
		plate.size = Vector3(0.7, 0.75, 0.05)
		var sc := CollisionShape3D.new()
		sc.shape = plate
		sc.position = Vector3(0, h - 0.4, 0.03)
		loose.add_child(sc)
	add_child(loose)
	loose.global_transform = at
	loose.reset_physics_interpolation()
	if sign:
		var node: Node3D = it["node"]
		it["home"] = node.get_parent()
		node.get_parent().remove_child(node)
		loose.add_child(node)
		node.transform = Transform3D.IDENTITY
	else:
		var piece: Node3D
		if it.has("make"):
			piece = (it["make"] as Callable).call()
		else:
			piece = MeshInstance3D.new()
			(piece as MeshInstance3D).mesh = it["mesh"]
		loose.add_child(piece)
		Mirror.tag(piece)
	it["loose"] = loose
	it["fly_node"] = loose
	return loose