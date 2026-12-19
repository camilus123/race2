class_name Breakables
extends Node3D
## Signs and marker posts beside the road. They do not stop the car: driving into one snaps it off
## just before the car reaches it, and the physics engine does the rest: the car strikes a loose
## body of a few kilos, which is thrown, tumbles and comes to lie on the ground. It is far too light
## to slow the car, and cars do not count it as a crash. They stand again at
## the start of a run.
##
## Each entry of `items` is one of
##   {"node": Node3D, "h": height}                       a sign on its post
##   {"mm": MultiMesh, "index": int, "local": Transform3D, "xf": Transform3D, "mesh": Mesh, "h": height}
##                                                       one post of an instanced row

const CELL := 16.0
const GROUND := 8             # collision layer of terrain and road
const LOOSE := 16             # collision layer of things that have been knocked off

static var instance: Breakables

var car: Car
var broken := 0               # how many are down, for the tests

var _items: Array = []
var _grid := {}               # Vector2i -> indices into _items
var _rng := RandomNumberGenerator.new()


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
			(it["mm"] as MultiMesh).set_instance_transform(it["index"], it["local"])
		else:
			var node: Node3D = it["node"]
			node.get_parent().remove_child(node)
			(it["home"] as Node).add_child(node)
			node.global_transform = it["xf"]
		if is_instance_valid(loose):
			loose.queue_free()
		it.erase("loose")
	broken = 0


func _physics_process(_dt: float) -> void:
	if car != null and car.linear_velocity.length() > 1.5:
		_check_car()


func _check_car() -> void:
	var inv := car.global_transform.affine_inverse()
	var half := car.def.collision_size * 0.5
	var mid := car.def.collision_center
	var p := car.global_position
	var reach := car.linear_velocity.length() * 2.5 / Engine.physics_ticks_per_second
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
					_knock_down(i)


func _knock_down(i: int) -> void:
	var it: Dictionary = _items[i]
	it["down"] = true
	broken += 1
	var xf: Transform3D = it["xf"]
	var h: float = it["h"]
	var sign := it.has("node")
	# A loose body the shape of the thing: a thin post, and for a sign its plate on top.
	var loose := RigidBody3D.new()
	loose.collision_layer = LOOSE
	loose.collision_mask = 1 | GROUND | LOOSE
	loose.mass = 14.0 if sign else 4.0
	loose.continuous_cd = true
	loose.angular_damp = 0.4
	var pm := PhysicsMaterial.new()
	pm.friction = 0.8
	pm.bounce = 0.25
	loose.physics_material_override = pm
	var post := BoxShape3D.new()
	post.size = Vector3(0.12, h - 0.06, 0.10)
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
	loose.global_transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
	loose.reset_physics_interpolation()
	if sign:
		var node: Node3D = it["node"]
		it["home"] = node.get_parent()
		node.get_parent().remove_child(node)
		loose.add_child(node)
		node.transform = Transform3D.IDENTITY
	else:
		(it["mm"] as MultiMesh).set_instance_transform(it["index"], Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), (it["local"] as Transform3D).origin))
		var piece := MeshInstance3D.new()
		piece.mesh = it["mesh"]
		loose.add_child(piece)
		Mirror.tag(piece)
	it["loose"] = loose
	it["fly_node"] = loose
	var flat := Vector3(car.linear_velocity.x, 0.0, car.linear_velocity.z)
	if CrashFx.instance != null:
		CrashFx.instance.clatter(xf.origin + Vector3.UP * 0.5, flat.length())
