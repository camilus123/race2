class_name TerrainStreamer
extends Node3D
## Streams the near terrain in square chunks around a focus point.
## Chunk meshes are built on worker threads; each loaded chunk has a height-field collider.

var raster: TerrainRaster
var material: Material
var load_radius := 1000.0
var synchronous := false   # build on the main thread (tests, first frame)
var scatter: Scatter
var blocks: GroundBlocks      # finer ground beside the road, on tracks that ship it

var _chunks: Dictionary = {}    # Vector2i -> Node3D
var _pending: Dictionary = {}   # Vector2i -> true
var _results: Array = []
var _mutex := Mutex.new()
var _tasks: Array[int] = []
var first := {}                # Vector2i -> the ground of a piece, kept from an earlier start for the first prime()
var keep_first := false        # whether the next prime() shall leave its ground in `first`
var _indices := PackedInt32Array()
var _coarse := PackedInt32Array()      # the same for the half-detail mesh; empty = this track has none
var _focus := Vector3.ZERO
var _waiting: Array = []       # finer ground still to be made solid: [piece of terrain, what GroundBlocks.solids gave]
var _steps: Array[Callable] = []        # what is left to do for new pieces of terrain, one of them a frame
var _looked := Vector2.INF     # where the focus was when all that was wanted there had been started
var _size := 256.0
var _nx := 0
var _nz := 0


func setup(r: TerrainRaster, mat: Material, radius: float) -> void:
	raster = r
	material = mat
	load_radius = radius
	var cells := r.chunk_cells
	_size = cells * r.res
	_nx = (r.cols - 1) / cells
	_nz = (r.rows - 1) / cells
	var n := cells + 1
	_indices.resize(cells * cells * 6)
	var k := 0
	for row in cells:
		for col in cells:
			var a := row * n + col
			_indices[k] = a; _indices[k + 1] = a + 1; _indices[k + 2] = a + n + 1
			_indices[k + 3] = a; _indices[k + 4] = a + n + 1; _indices[k + 5] = a + n
			k += 6
	if r.res < FINE_GRID:
		_coarse = _coarse_indices(cells / 2)


# A fine grid is too many triangles to draw out to the edge of the near terrain, so pieces further off
# show a mesh of every other point. Its edges hang down a little, which hides the cracks to its neighbours.
const FINE_GRID := 3.0          # metres between points; coarser grids are drawn whole
const COARSE_FROM := 420.0      # metres from the camera to the middle of the piece
const HEM := 5.0


## Triangles of a grid of so many cells a side, followed by the hem: top, bottom, left and right edge.
func _coarse_indices(cells: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := cells + 1
	for row in cells:
		for col in cells:
			var a := row * n + col
			out.append_array([a, a + 1, a + n + 1, a, a + n + 1, a + n])
	for edge in 4:
		for j in cells:
			var a := edge_point(edge, j, n)
			var b := edge_point(edge, j + 1, n)
			var c := n * n + edge * n + j
			out.append_array([a, b, c + 1, a, c + 1, c, a, c + 1, b, a, c, c + 1])     # seen from both sides
	return out


static func edge_point(edge: int, j: int, n: int) -> int:
	return [j, (n - 1) * n + j, j * n, j * n + n - 1][edge]


## Every other point of a piece. Beside the road each takes the lowest height around it, so that the
## longer triangles do not come up through the road.
func _build_coarse(r0: int, c0: int, normals: PackedVector3Array) -> Array:
	var cells := raster.chunk_cells
	var n := cells / 2 + 1
	var res := raster.res
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var hang := PackedVector2Array()      # y: how far a point hangs below the ground, for the shader
	verts.resize(n * n + 4 * n)
	norms.resize(n * n + 4 * n)
	hang.resize(n * n + 4 * n)
	var k := 0
	for row in n:
		for col in n:
			var r := r0 + row * 2
			var c := c0 + col * 2
			var h := raster.h(r, c)
			if scatter != null and scatter.blocked(raster.x + (c + 0.5) * res, raster.z + (r + 0.5) * res):
				for dr in [-1, 0, 1]:
					for dc in [-1, 0, 1]:
						h = minf(h, raster.h(r + dr, c + dc))
			verts[k] = Vector3(col * 2 * res, h, row * 2 * res)
			norms[k] = normals[row * 2 * (cells + 1) + col * 2]
			k += 1
	for edge in 4:
		for j in n:
			var a := edge_point(edge, j, n)
			verts[k] = verts[a] - Vector3(0, HEM, 0)
			norms[k] = norms[a]
			hang[k] = Vector2(0, HEM)
			k += 1
	return [verts, norms, hang]


func loaded_count() -> int:
	return _chunks.size()


## Load everything around a point right now (blocks). Call before spawning the car.
func prime(pos: Vector3) -> void:
	_focus = pos
	# Pieces already being worked out are waited for: without them the car could be put down over a hole.
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	for data: Dictionary in _results:
		_finish(data)
	_results = []
	_pending.clear()
	for step in _steps:
		step.call()
	_steps.clear()
	_looked = Vector2.INF
	var keys: Array[Vector2i] = []
	for key in _wanted():
		if not _chunks.has(key) and not _pending.has(key):
			keys.append(key)
	if keys.is_empty():
		_settle(1 << 30)
		return
	# The pieces are worked out on a few worker threads, then put into the world here.
	var built: Array = []
	built.resize(keys.size())
	var job := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var data := _build(keys[i])
		_mutex.lock()
		built[i] = data
		_mutex.unlock(), keys.size(), 4)    # four at a time measured fastest; more get in each other's way
	WorkerThreadPool.wait_for_group_task_completion(job)
	first = {}
	if keep_first:
		for data: Dictionary in built:
			var ground := data.duplicate()
			ground.erase("scatter")
			first[data["key"]] = ground
		keep_first = false
	for data: Dictionary in built:
		_finish(data)
	_settle(1 << 30)
	if scatter != null:
		scatter.pump(1 << 30)


const SOLID_TIME := 500     # microseconds a frame spent making finer ground solid


func _settle(budget: int) -> void:
	var started := Time.get_ticks_usec()
	while not _waiting.is_empty():
		var w: Array = _waiting.pop_front()
		if is_instance_valid(w[0]):
			var t0 := Perf.begin()
			var ground := blocks.solid(w[1])
			ground.position -= (w[0] as Node3D).position
			(w[0] as Node3D).add_child(ground)
			Perf.end("solid ground", t0)
		if Time.get_ticks_usec() - started >= budget:
			break


var _let_go := Vector2.INF  # where the car was when pieces were last looked through for old ones
const PLANT_TIME := 800     # microseconds a frame spent adding plants to new terrain


func set_focus(pos: Vector3) -> void:
	_focus = pos


func _process(_dt: float) -> void:
	if raster == null:
		return
	# Which pieces are wanted is looked up again only once the car is a few metres on.
	var here := Vector2(_focus.x, _focus.z)
	var wanted: Array[Vector2i] = []
	if synchronous or here.distance_squared_to(_looked) > 64.0:
		wanted = _wanted()
		_looked = here
	var started := 0
	for key in wanted:
		if _chunks.has(key) or _pending.has(key):
			continue
		if synchronous:
			_finish(_build(key))
			continue
		_looked = Vector2.INF           # there may be more to start in the next frame
		if _pending.size() < 6 and started < 2:
			_pending[key] = true
			started += 1
			_tasks.append(WorkerThreadPool.add_task(_thread_build.bind(key)))
	_mutex.lock()
	var done := _results
	_results = []
	_mutex.unlock()
	for data: Dictionary in done:
		_pending.erase(data["key"])
		_finish(data, true)
	# Putting a piece into the world takes a few milliseconds: its parts share them out among as many frames, and the
	# finer ground waits for its turn. All of it is far off still.
	if not _steps.is_empty():
		var t0 := Perf.begin()
		(_steps.pop_front() as Callable).call()
		Perf.end("terrain piece", t0)
	else:
		_settle(1 << 30 if synchronous else SOLID_TIME)
	if _pending.is_empty() and not _tasks.is_empty():
		for id in _tasks:
			WorkerThreadPool.wait_for_task_completion(id)
		_tasks.clear()
	if scatter != null:
		# Plants go in a little each frame, faster when many are waiting.
		var t0 := Perf.begin()
		scatter.pump(1 << 30 if synchronous else (PLANT_TIME if scatter.waiting() < 600 else PLANT_TIME * 3))
		Perf.end("plants of the terrain", t0)
	# Unload chunks well outside the radius: that too only after a few metres.
	if here.distance_squared_to(_let_go) < 64.0:
		return
	_let_go = here
	var limit := load_radius + _size * 2.0
	for key: Vector2i in _chunks.keys():
		if _center(key).distance_to(Vector2(_focus.x, _focus.z)) > limit:
			_chunks[key].queue_free()
			_chunks.erase(key)


func _exit_tree() -> void:
	# A build still running on a worker thread must finish before this node is freed.
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	for step in _steps:             # or a half finished piece would be left over
		step.call()
	_steps.clear()
	for data: Dictionary in _results:
		_undress(data)
	_results = []


func _center(key: Vector2i) -> Vector2:
	return Vector2(raster.x + (key.x + 0.5) * _size, raster.z + (key.y + 0.5) * _size)


func _wanted() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var f := Vector2(_focus.x, _focus.z)
	var reach := load_radius + _size * 0.75
	var cx0 := maxi(int(floor((f.x - reach - raster.x) / _size)), 0)
	var cx1 := mini(int(floor((f.x + reach - raster.x) / _size)), _nx - 1)
	var cz0 := maxi(int(floor((f.y - reach - raster.z) / _size)), 0)
	var cz1 := mini(int(floor((f.y + reach - raster.z) / _size)), _nz - 1)
	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			var key := Vector2i(cx, cz)
			if _center(key).distance_to(f) <= reach:
				out.append(key)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _center(a).distance_squared_to(f) < _center(b).distance_squared_to(f))
	return out


func _thread_build(key: Vector2i) -> void:
	var data := _build(key)
	# What is drawn is made ready for the engine here too. What the car drives on is not: the physics engine gets that
	# from the main thread only.
	data["near mesh"] = _near_mesh(data)
	if data.has("coarse"):
		data["far mesh"] = _far_mesh(data)
	if data.has("scatter"):
		scatter.dress(data["scatter"], Vector3(raster.x + key.x * _size, 0.0, raster.z + key.y * _size), _size)
	_mutex.lock()
	_results.append(data)
	_mutex.unlock()


func _build(key: Vector2i) -> Dictionary:
	var known: Variant = first.get(key)
	var out: Dictionary = (known as Dictionary).duplicate() if known != null else _shape(key)
	if scatter != null:
		out["scatter"] = scatter.build_chunk(key, Vector3(raster.x + key.x * _size, 0.0, raster.z + key.y * _size), _size)
	return out


## The ground of a piece, without what grows on it.
func _shape(key: Vector2i) -> Dictionary:
	var cells := raster.chunk_cells
	var n := cells + 1
	var res := raster.res
	var r0 := key.y * cells
	var c0 := key.x * cells
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var heights := PackedFloat32Array()
	verts.resize(n * n)
	normals.resize(n * n)
	heights.resize(n * n)
	var smooth := scatter != null and scatter.cover != null
	var k := 0
	for row in n:
		for col in n:
			var r := r0 + row
			var c := c0 + col
			var h := raster.h(r, c)
			verts[k] = Vector3(col * res, h, row * res)
			heights[k] = h
			normals[k] = Vector3(raster.h(r, c - 1) - raster.h(r, c + 1), 2.0 * res, raster.h(r - 1, c) - raster.h(r + 1, c)).normalized()
			if smooth and scatter.near_road(r, c) and not (raster.is_fine(r, c) and raster.is_fine(r - 1, c - 1) and raster.is_fine(r, c - 1) and raster.is_fine(r - 1, c)):
				# On a bank as steep as a wall every other point leans the other way; its slope is taken over
				# a wider piece of it, or it would show in stripes of rock and grass.
				var dx := 0.0
				var dz := 0.0
				for o in range(-2, 3):
					var w: float = [1.0, 2.0, 3.0, 2.0, 1.0][o + 2]
					dx += w * (raster.h(r + o, c - 2) - raster.h(r + o, c + 2))
					dz += w * (raster.h(r - 2, c + o) - raster.h(r + 2, c + o))
				normals[k] = Vector3(dx / 9.0, 4.0 * res, dz / 9.0).normalized()
			k += 1
	var out := {"key": key, "verts": verts, "normals": normals, "heights": heights}
	if blocks != null:
		_cut(out, r0, c0)
		out["solids"] = blocks.solids(key, cells, synchronous)
	if not _coarse.is_empty():
		out["coarse"] = _build_coarse(r0, c0, normals)
	return out


## Leaves the ground out where finer blocks lie.
func _cut(out: Dictionary, r0: int, c0: int) -> void:
	var cells := raster.chunk_cells
	var each := raster.fine_cells
	var any := false
	for r in range(r0, r0 + cells, each):
		for c in range(c0, c0 + cells, each):
			any = any or raster.is_fine(r, c)
	if not any:
		return
	var whole := PackedInt32Array()
	var half := PackedInt32Array()
	for row in range(0, cells, each):
		for k in each:
			for col in range(0, cells, each):
				if raster.is_fine(r0 + row, c0 + col):
					continue
				var a := ((row + k) * cells + col) * 6
				whole.append_array(_indices.slice(a, a + each * 6))
				if k % 2 == 0:
					a = ((row + k) / 2 * (cells / 2) + col / 2) * 6
					half.append_array(_coarse.slice(a, a + each * 3))
	half.append_array(_coarse.slice(cells / 2 * (cells / 2) * 6))
	out["indices"] = whole
	out["coarse_indices"] = half
	# A point with blocks all round it holds no ground up.
	var heights: PackedFloat32Array = out["heights"]
	for row in cells + 1:
		for col in cells + 1:
			var r := r0 + row
			var c := c0 + col
			if raster.is_fine(r, c) and raster.is_fine(r - 1, c - 1) and raster.is_fine(r, c - 1) and raster.is_fine(r - 1, c):
				heights[row * (cells + 1) + col] = NAN
	out["heights"] = heights


func _finish(data: Dictionary, by_and_by := false) -> void:
	var key: Vector2i = data["key"]
	if _chunks.has(key):
		_undress(data)
		return
	var body := StaticBody3D.new()
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # it never moves
	body.collision_layer = 1 | Breakables.GROUND
	body.position = Vector3(raster.x + key.x * _size, 0.0, raster.z + key.y * _size)
	_chunks[key] = body
	var steps: Array[Callable] = [_show_ground.bind(body, data), _make_solid.bind(body, data)]
	if by_and_by:
		_steps.append_array(steps)
	else:
		for step in steps:
			step.call()


func _show_ground(body: Variant, data: Dictionary) -> void:
	if not is_instance_valid(body):
		return                  # the car went elsewhere in the meantime: _make_solid() lets go of the rest
	var mi: MeshInstance3D = data["near mesh"] if data.has("near mesh") else _near_mesh(data)
	data.erase("near mesh")
	body.add_child(mi)
	if data.has("coarse"):
		var far_mi: MeshInstance3D = data["far mesh"] if data.has("far mesh") else _far_mesh(data)
		data.erase("far mesh")
		# The engine measures to the middle of each mesh's own box. Both get the same one, so that one
		# starts to show in the very frame the other stops: there is never a hole and never both.
		var box := mi.mesh.get_aabb().grow(HEM)
		mi.custom_aabb = box
		mi.visibility_range_end = COARSE_FROM
		far_mi.custom_aabb = box
		far_mi.visibility_range_begin = COARSE_FROM
		body.add_child(far_mi)


## For a piece that is not wanted any more.
func _undress(data: Dictionary) -> void:
	for what: String in ["near mesh", "far mesh"]:
		if data.has(what):
			(data[what] as Node).free()
			data.erase(what)
	if data.has("scatter"):
		Scatter.undress(data["scatter"])


func _near_mesh(data: Dictionary) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data["verts"]
	arrays[Mesh.ARRAY_NORMAL] = data["normals"]
	arrays[Mesh.ARRAY_INDEX] = data.get("indices", _indices)
	return _mesh_of(arrays)


func _far_mesh(data: Dictionary) -> MeshInstance3D:
	var plain := []
	plain.resize(Mesh.ARRAY_MAX)
	plain[Mesh.ARRAY_VERTEX] = data["coarse"][0]
	plain[Mesh.ARRAY_NORMAL] = data["coarse"][1]
	plain[Mesh.ARRAY_TEX_UV] = data["coarse"][2]
	plain[Mesh.ARRAY_INDEX] = data.get("coarse_indices", _coarse)
	return _mesh_of(plain)


func _mesh_of(arrays: Array) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	if not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


func _make_solid(body: Variant, data: Dictionary) -> void:
	if not is_instance_valid(body):
		_undress(data)
		return
	var cells := raster.chunk_cells
	var shape := HeightMapShape3D.new()
	shape.map_width = cells + 1
	shape.map_depth = cells + 1
	shape.map_data = data["heights"]
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(_size * 0.5, 0.0, _size * 0.5)
	cs.scale = Vector3(raster.res, 1.0, raster.res)
	body.add_child(cs)
	add_child(body)
	for made: Array in data.get("solids", []):
		_waiting.append([body, made])
	if scatter != null and data.has("scatter"):
		scatter.finish_chunk(body, data["scatter"], _size)
