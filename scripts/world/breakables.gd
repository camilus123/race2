class_name Breakables
extends Node3D
## Signs and marker posts beside the road. They do not stop the car: driving into one snaps it off,
## throws it ahead and leaves it lying on the ground, with no damage to the car. They stand again at
## the start of a run.
##
## Each entry of `items` is one of
##   {"node": Node3D, "h": height}                       a sign on its post
##   {"mm": MultiMesh, "index": int, "local": Transform3D, "xf": Transform3D, "mesh": Mesh, "h": height}
##                                                       one post of an instanced row

const CELL := 16.0
const GROUND := 8             # collision layer of terrain and road

static var instance: Breakables

var car: Car
var broken := 0               # how many are down, for the tests

var _items: Array = []
var _grid := {}               # Vector2i -> indices into _items
var _flying: Array = []       # indices of items in the air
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
		if it.has("mm"):
			(it["mm"] as MultiMesh).set_instance_transform(it["index"], it["local"])
			if is_instance_valid(it.get("piece")):
				(it["piece"] as Node).queue_free()
			it.erase("piece")
		else:
			(it["node"] as Node3D).global_transform = it["xf"]
	_flying.clear()
	broken = 0


func _physics_process(dt: float) -> void:
	if car != null and car.linear_velocity.length() > 1.5:
		_check_car()
	if not _flying.is_empty():
		_fly(dt)


func _check_car() -> void:
	var inv := car.global_transform.affine_inverse()
	var half := car.def.collision_size * 0.5
	var mid := car.def.collision_center
	var p := car.global_position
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
				if absf(local.x) < half.x + 0.12 and absf(local.z) < half.z + 0.15 and absf(local.y) < half.y + 1.0:
					_knock_down(i)


func _knock_down(i: int) -> void:
	var it: Dictionary = _items[i]
	it["down"] = true
	broken += 1
	var xf: Transform3D = it["xf"]
	var node: Node3D
	if it.has("mm"):
		(it["mm"] as MultiMesh).set_instance_transform(it["index"], Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), (it["local"] as Transform3D).origin))
		var piece := MeshInstance3D.new()
		piece.mesh = it["mesh"]
		piece.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(piece)
		Mirror.tag(piece)
		it["piece"] = piece
		node = piece
	else:
		node = it["node"]
	var h: float = it["h"]
	var v := car.linear_velocity
	var flat := Vector3(v.x, 0.0, v.z)
	var dir := flat.normalized() if flat.length() > 0.1 else -car.global_transform.basis.z
	var side := dir.cross(Vector3.UP)
	it["fly_node"] = node
	it["basis"] = xf.basis.orthonormalized()
	it["centre"] = xf.origin + Vector3.UP * h * 0.5
	it["vel"] = flat * _rng.randf_range(0.55, 0.8) + side * _rng.randf_range(-1.5, 1.5) + Vector3.UP * clampf(2.0 + flat.length() * 0.09, 2.0, 6.5)
	it["axis"] = (-side + dir * _rng.randf_range(-0.3, 0.3)).normalized()     # tumbles forward over its top
	it["spin"] = clampf(flat.length() * 0.45, 3.0, 14.0)
	it["dir"] = dir
	_flying.append(i)
	if CrashFx.instance != null:
		CrashFx.instance.clatter(xf.origin + Vector3.UP * 0.5, flat.length())


func _fly(dt: float) -> void:
	var space := get_world_3d().direct_space_state
	var k := 0
	while k < _flying.size():
		var it: Dictionary = _items[_flying[k]]
		var node: Node3D = it["fly_node"]
		if not is_instance_valid(node):
			_flying.remove_at(k)
			continue
		var h: float = it["h"]
		var vel: Vector3 = it["vel"] + Vector3.DOWN * 9.81 * dt
		var centre: Vector3 = it["centre"] + vel * dt
		var basis: Basis = (it["basis"] as Basis).rotated(it["axis"], float(it["spin"]) * dt)
		var q := PhysicsRayQueryParameters3D.create(centre + Vector3.UP * 3.0, centre + Vector3.DOWN * 30.0, GROUND)
		var hit := space.intersect_ray(q)
		var floor_y: float = hit.position.y if not hit.is_empty() else (it["xf"] as Transform3D).origin.y
		if vel.y < 0.0 and centre.y - floor_y < 0.25:
			# Down: lies flat, face up, pointing the way it was thrown.
			var along: Vector3 = Vector3(vel.x, 0.0, vel.z)
			along = along.normalized() if along.length() > 0.1 else (it["dir"] as Vector3)
			var up: Vector3 = hit.normal if not hit.is_empty() else Vector3.UP
			along = (along - up * along.dot(up)).normalized()
			basis = Basis(along.cross(up), along, up).rotated(up, _rng.randf_range(-0.5, 0.5))
			centre.y = floor_y + 0.06
			node.global_transform = Transform3D(basis, centre - basis.y * h * 0.5)
			_flying.remove_at(k)
			continue
		it["vel"] = vel
		it["centre"] = centre
		it["basis"] = basis
		node.global_transform = Transform3D(basis, centre - basis.y * h * 0.5)
		k += 1
