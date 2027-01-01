class_name Scatter
extends RefCounted
## Scatters bushes, trees, rocks and grass tufts over each terrain chunk with instanced meshes.
## Placement is decided from the terrain itself (slope, height above the sea, distance to the road)
## and is the same on every run. Meshes are generated in code; a glTF file dropped at
## mods/props/<bush|tree|rock|tuft>.glb replaces the generated one.

const KINDS := ["bush", "tree", "rock", "tuft"]
const CANDIDATES := {"bush": 520, "tree": 82, "rock": 420, "tuft": 3200}
const RANGE := {"bush": 520.0, "tree": 1100.0, "rock": 520.0, "tuft": 130.0}
const GROWN := "#grown"     # and its trees, where OpenLand draws them
const GROWN_FAR := "#grown far"     # and those as OpenLand draws them from afar
const SOLID := "#solid"     # key under which a chunk's tree trunks and big rocks are handed over
const ROAD_CLEAR := 12.5   # metres from the centreline kept free of everything, unless the track says otherwise
# Scanned models (Poly Haven, CC0) in data/props/<name>/<name>.gltf: [name, size in metres, sink].
# Sized by width. Every mesh in a file becomes its own variant.
const MODELS := {"rock": [["rock_07", 2.2, 0.18], ["rock_09", 2.2, 0.18]]}
const CELLS := {"rock": 2, "tree": 1, "bush": 1}            # each chunk is split CELLS x CELLS for the detailed models
const DETAIL_RANGE := {"rock": 40.0, "tree": 45.0, "bush": 35.0}  # metres within which the detailed model is drawn

var variants: Dictionary = {}   # kind -> Array of {"near": Mesh, "far": Mesh}

var density := 1.0
var solid_count := 0           # trunks and rocks given a solid shape so far, for the tests
var trunks := PackedVector3Array()   # where the first few thousand solid trunks stand, for the tests
var _solid_shapes := {}
var _own_trees := true          # the trees are the generated species, not a model from a mod
var shadows := true
var raster: TerrainRaster
var sea_level := 0.0
var kinds: Array = KINDS        # what grows and lies on this track
var cover: GroundCover          # the track's own map of its ground, or null
var forest: Forest              # and its trees
var land: OpenLand              # draws the trees, bushes and grass of a track without such a map; or null, and they are drawn here
var built := {}                 # Vector2i of a cell -> true where something was put up: a house, a car park
var road_clear := ROAD_CLEAR
var meshes: Dictionary = {}
var mask := PackedByteArray()   # 1 = road corridor or building, per near-terrain cell
var beside := PackedByteArray() # 1 = within 40 m of the road (cut banks and the foot of them)

var _noise := FastNoiseLite.new()
var _groves := FastNoiseLite.new()


var _mask_job := -1


## Starts working out where the road is (where nothing may grow) on a worker thread.
func begin(track: TrackData) -> void:
	raster = track.near
	sea_level = float(track.info.get("sea_level", 0.0))
	kinds = track.scenery("plants", KINDS)
	road_clear = track.scenery("road_clear_m", ROAD_CLEAR)
	_noise.seed = 11
	_noise.frequency = 0.012
	_groves.seed = 29
	_groves.frequency = 0.004
	mask.resize(raster.rows * raster.cols)
	beside.resize(raster.rows * raster.cols)
	var fewer := track.stacked or track.info.has("streets")      # one point in two metres is enough for cells of two metres
	_mask_job = WorkerThreadPool.add_task(_mark_road.bind(track.points, track.steps(2.0) if fewer else 1, track.steps(8.0) if fewer else 1), true)


func setup(track: TrackData) -> void:
	if _mask_job < 0:
		begin(track)
	WorkerThreadPool.wait_for_task_completion(_mask_job)
	_own_trees = not FileAccess.file_exists(Data.resolve("props/tree.glb"))
	if DisplayServer.get_name() != "headless":
		for kind: String in KINDS:
			if not _elsewhere(kind):
				meshes[kind] = _load_or_make(kind)
		_load_models()
		# Everything that grows moves in the wind.
		for how: Array in [["tuft", 0.75, 2.2, 0.35], ["bush", 1.3, 0.75, 1.0], ["tree", 8.0, 0.11, 1.0]]:
			if meshes.has(how[0]):
				_sway_mesh(meshes[how[0]], how[1], how[2], how[3])
		for kind: String in ["bush", "tree"]:
			for pair: Dictionary in variants.get(kind, []):
				var tall: float = maxf((pair["near"] as Mesh).get_aabb().end.y, 0.5)
				for which: String in ["near", "far"]:
					_sway_mesh(pair[which], tall, 0.5 if kind == "bush" else 0.09, 0.7 if kind == "bush" else 1.0)


## Whether OpenLand draws a kind, so that nothing has to be made for it here.
func _elsewhere(kind: String) -> bool:
	return land != null and (land.grows(kind) or (kind == "tree" and _own_trees))


## `every` and `wide_every`: points to go on by, where they lie closer together than the ground's own.
func _mark_road(points: PackedVector3Array, every: int, wide_every: int) -> void:
	var reach := int(ceil(road_clear / raster.res))
	var wide := int(ceil(40.0 / raster.res))
	for i in range(0, points.size(), every):
		var p := points[i]
		_fill(p.x, p.z, reach)
		if i % wide_every != 0:
			continue
		var c0 := int((p.x - raster.x) / raster.res)
		var r0 := int((p.z - raster.z) / raster.res)
		for r in range(maxi(r0 - wide, 0), mini(r0 + wide + 1, raster.rows), 2):
			for c in range(maxi(c0 - wide, 0), mini(c0 + wide + 1, raster.cols)):
				beside[r * raster.cols + c] = 1
				beside[mini(r + 1, raster.rows - 1) * raster.cols + c] = 1


## Marks a square of cells as occupied so nothing grows there.
func block(wx: float, wz: float, reach: int) -> void:
	var c := Vector2i(int((wx - raster.x) / raster.res), int((wz - raster.z) / raster.res))
	for x in range(-reach, reach + 1):
		for z in range(-reach, reach + 1):
			built[c + Vector2i(x, z)] = true
	_fill(wx, wz, reach)


func _fill(wx: float, wz: float, reach: int) -> void:
	var c0 := int((wx - raster.x) / raster.res)
	var r0 := int((wz - raster.z) / raster.res)
	for r in range(maxi(r0 - reach, 0), mini(r0 + reach + 1, raster.rows)):
		for c in range(maxi(c0 - reach, 0), mini(c0 + reach + 1, raster.cols)):
			mask[r * raster.cols + c] = 1


## Whether a house or a viewpoint stands within `reach` metres.
func stands_near(wx: float, wz: float, reach: float) -> bool:
	for dx: float in [-reach, 0.0, reach]:
		for dz: float in [-reach, 0.0, reach]:
			if built.has(Vector2i(int((wx + dx - raster.x) / raster.res), int((wz + dz - raster.z) / raster.res))):
				return true
	return false


func near_road(row: int, col: int) -> bool:
	return beside[mini(row, raster.rows - 1) * raster.cols + mini(col, raster.cols - 1)] != 0


func blocked(wx: float, wz: float) -> bool:
	var c := int((wx - raster.x) / raster.res)
	var r := int((wz - raster.z) / raster.res)
	if c < 0 or r < 0 or c >= raster.cols or r >= raster.rows:
		return true
	return mask[r * raster.cols + c] != 0


# ---------------------------------------------------------------- per chunk (worker thread)
func build_chunk(key: Vector2i, origin: Vector3, size: float) -> Dictionary:
	var out := {}
	# Without a screen there are no plants to draw, but the trunks and rocks a car can hit must be
	# the same as with one, so the places are worked out all the same.
	var unseen := meshes.is_empty()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) + 977
	var solid := PackedFloat32Array()     # trunks and big rocks a car cannot pass: x, y, z, radius, height (0: a ball)
	for kind: String in kinds:
		var bufs: Dictionary = {}
		var nvar: int = (variants[kind] as Array).size() if variants.has(kind) else 0
		if kind == "tree" and _own_trees:
			nvar = SPECIES.size()
		var cells: int = CELLS.get(kind, 1)
		var cell := size / cells
		var n := int(CANDIDATES[kind] * density)
		if land != null and land.grows(kind):
			for i in n * 5:                # OpenLand has its own; what comes after these must stay as it is
				rng.randf()
			continue
		var close_by := CloseLook.spots_in(kind, origin, size)      # what the close stretch of the track has besides, from a dice of its own
		var usual := rng
		var stand_at := PackedVector2Array()                        # the trees so far: the extra ones keep away from them
		for i in n + close_by.size():
			if i == n:
				rng = RandomNumberGenerator.new()
				rng.seed = hash(key) + 5151
			var x := origin.x + rng.randf() * size
			var z := origin.z + rng.randf() * size
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var vary := rng.randf()
			var set_size := 0.0
			if i >= n:
				var spot: Vector3 = close_by[i - n]
				x = spot.x
				z = spot.y
				set_size = spot.z
				if stands_near(x, z, 4.0):
					continue
				if kind == "tree":
					var crowded := false
					for other in stand_at:
						crowded = crowded or other.distance_squared_to(Vector2(x, z)) < 49.0
					if crowded:
						continue
			if blocked(x, z) and set_size == 0.0:
				continue
			var y := raster.height_at(x, z)
			var h := y - sea_level
			if h < 1.2:
				continue
			var ny := _normal_y(x, z)
			var patch := _noise.get_noise_2d(x, z)
			var s := 1.0
			var squash := 1.0
			var col := Color.WHITE
			match kind:
				"bush":
					if ny < 0.70 or h < 3.0 or patch + roll * 0.5 < 0.12:
						continue
					s = lerpf(0.7, 2.3, vary * vary)
					squash = lerpf(0.55, 0.9, roll)
					col = Color(0.75 + vary * 0.4, 0.8 + roll * 0.35, 0.7 + vary * 0.3)
				"tree":
					if ny < 0.80 or h < 10.0 or (_groves.get_noise_2d(x, z) + roll * 0.25 < 0.22 and set_size == 0.0):
						continue
					s = lerpf(0.65, 1.55, vary) if set_size == 0.0 else set_size
					col = Color(0.8 + roll * 0.3, 0.85 + vary * 0.25, 0.8)
				"rock" when cover != null:
					# Fallen stones lie on scree and at the foot of banks, never on a slope they would roll down.
					var c := cover.at(x, z)
					var foot := beside[clampi(int((z - raster.z) / raster.res), 0, raster.rows - 1) * raster.cols + clampi(int((x - raster.x) / raster.res), 0, raster.cols - 1)] != 0
					if ny < 0.83 or cover.road_gap(x, z) < 1.6 or cover.taken_at(x, z) or roll > maxf(c.b * 0.75, 0.10 if foot else 0.04):
						continue
					s = lerpf(0.12, 0.55, vary) if roll > 0.05 else lerpf(0.5, 1.9, vary * vary)
					squash = lerpf(0.65, 1.0, vary)
					y -= s * (0.10 + 0.75 * sqrt(1.0 - ny * ny) / ny)      # its lower side must reach the ground too
					col = Color(1.30, 1.33, 1.36) * (0.85 + 0.3 * vary)
				"rock" when set_size > 0.0:
					if ny < 0.66:
						continue
					s = set_size
					squash = lerpf(0.65, 1.0, roll)
					y -= s * 0.22
					col = Color(0.85 + vary * 0.25, 0.85 + vary * 0.22, 0.85 + vary * 0.2)
				"rock":
					var steep := ny < 0.84 and ny > 0.5
					var near_road := beside[clampi(int((z - raster.z) / raster.res), 0, raster.rows - 1) * raster.cols + clampi(int((x - raster.x) / raster.res), 0, raster.cols - 1)] != 0
					if near_road and ny < 0.93 and ny > 0.45:
						# Cut banks beside the road: outcrops breaking through, and loose stones.
						if roll > 0.8:
							continue
						s = lerpf(0.3, 3.4, vary * vary * vary) if ny < 0.86 else lerpf(0.15, 0.7, vary)
						squash = lerpf(0.6, 1.0, roll)
						y -= 0.22 * s
					elif near_road and roll < 0.08:
						# Stones that have rolled to the foot of the slope.
						s = lerpf(0.12, 0.45, vary)
						y -= 0.1 * s
					else:
						if not (steep or h < 5.0) or roll > (0.19 if h < 5.0 else 0.097):
							continue
						s = lerpf(0.4, 2.2, vary * vary)
						squash = lerpf(0.75, 1.1, roll)
						y -= 0.12 * s
					var close := CloseLook.at(x, z)
					if close > 0.5 and raster.is_fine(int((z - raster.z) / raster.res), int((x - raster.x) / raster.res)):
						# Where the ground has gullies and steps of its own, no slab hangs on a wall of earth.
						if ny < 0.72 and s > 0.7:
							continue
						y -= s * 0.16
					col = Color(0.85 + vary * 0.25, 0.85 + vary * 0.22, 0.85 + vary * 0.2)
				"tuft":
					# Tall grass grows in dense stands; elsewhere tufts are short and scattered.
					var stand := _groves.get_noise_2d(x * 5.0 + 300.0, z * 5.0)
					if ny < 0.74 or h < 2.0 or (patch * 0.5 + roll < 0.42 and stand < 0.18):
						continue
					s = lerpf(0.6, 1.5, vary) * (1.0 + 0.7 * smoothstep(0.18, 0.4, stand))
					col = Color(0.8 + vary * 0.4, 0.8 + roll * 0.35, 0.7)
			var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * squash, s))
			if kind == "rock":
				# Rocks lie along the slope instead of sticking out of it level.
				var e := raster.res
				var up := Vector3(raster.height_at(x - e, z) - raster.height_at(x + e, z), 2.0 * e,
						raster.height_at(x, z - e) - raster.height_at(x, z + e)).normalized()
				var tilt := Basis(Quaternion(Vector3.UP, up))
				b = tilt * b
			var o := Vector3(x - origin.x, y, z - origin.z)
			# Scanned kinds are grouped by model variant and by cell; the rest by chunk.
			var key_s := kind
			if nvar > 0:
				var pick := int(vary * 977.0) % nvar
				if nvar > 3:
					# Each chunk grows only three of the kinds, as real stands do, which also keeps the
					# number of batches down.
					pick = (absi(hash(key)) + [0, 1, 3][int(vary * 977.0) % 3]) % nvar
				key_s = "%s:%d:%d:%d" % [kind, pick, mini(int(o.x / cell), cells - 1), mini(int(o.z / cell), cells - 1)]
			if kind == "tree":
				if not close_by.is_empty():
					stand_at.append(Vector2(x, z))
				# The trunk where a car would meet it, half a metre up (trunks lean).
				var r0 := 0.3
				var lean := Vector3.ZERO
				if nvar > 0 and nvar == SPECIES.size():
					var spec: Dictionary = SPECIES[int(key_s.get_slice(":", 1))]
					var foot: Vector3 = spec["trunk"][0]
					var knee: Vector3 = spec["trunk"][1]
					lean = foot.lerp(knee, clampf((0.5 / s - foot.y) / (knee.y - foot.y), 0.0, 1.0))
					lean.y = 0.0
					r0 = float(spec["r"][0])
				var at := o + b * lean
				solid.append_array([at.x, at.y + 1.1, at.z, maxf(r0 * s * 0.85, 0.12), 3.0])
				if land != null and _own_trees:
					if not unseen:
						bufs[GROWN] = bufs.get(GROWN, PackedFloat32Array()) + land.tree(int(key_s.get_slice(":", 1)), s, yaw, vary, Vector2(origin.x + at.x, origin.z + at.z), col)
					continue
			elif kind == "rock" and s >= 0.9:
				var up_r := b.y.normalized()
				var at_r := o + up_r * 0.35 * s * squash
				solid.append_array([at_r.x, at_r.y, at_r.z, 0.55 * s * minf(squash, 1.0), 0.0])
			var buf: PackedFloat32Array = bufs.get(key_s, PackedFloat32Array())
			buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, col.r, col.g, col.b, 1.0])
			bufs[key_s] = buf
		rng = usual
		if not unseen:
			for key_s: String in bufs:
				out[key_s] = bufs[key_s]
	if forest != null:
		solid.append_array(forest.solids(key, origin))
	if not solid.is_empty():
		out[SOLID] = solid
	return out


## Where the tree groves are, as a texture over the near terrain (32 m a pixel), so the far hills
## can be painted with tree cover in the same places the trees really grow.
func grove_texture() -> ImageTexture:
	var step := 32.0
	var w := int(raster.cols * raster.res / step)
	var h := int(raster.rows * raster.res / step)
	var data := PackedByteArray()
	data.resize(w * h)
	for r in h:
		for c in w:
			data[r * w + c] = clampi(int((0.5 + _groves.get_noise_2d(raster.x + (c + 0.5) * step, raster.z + (r + 0.5) * step)) * 255.0), 0, 255)
	return ImageTexture.create_from_image(Image.create_from_data(w, h, false, Image.FORMAT_R8, data))


func _normal_y(x: float, z: float) -> float:
	var e := raster.res
	return Vector3(raster.height_at(x - e, z) - raster.height_at(x + e, z), 2.0 * e,
			raster.height_at(x, z - e) - raster.height_at(x, z + e)).normalized().y


# ---------------------------------------------------------------- per chunk (main thread)
var _jobs: Array = []     # batches of plants waiting to be added, a few each frame
var _next_job := 0
var longest_queue := 0
var total_batches := 0


## Queues the plants and rocks of a new piece of terrain. Adding them all in one frame makes that
## frame slow, so pump() adds them a few at a time.
func finish_chunk(parent: Node3D, data: Dictionary, size: float) -> void:
	# What shows from furthest away goes in first.
	var keys: Array = data.keys()
	if data.has(SOLID):
		keys.erase(SOLID)
		_jobs.append([parent, SOLID, data[SOLID]])
	if data.has(GROWN):
		keys.erase(GROWN)
		land.put_up(parent, data[GROWN], data[GROWN_FAR] if data.has(GROWN_FAR) else land.far_batches(land.piece_of(parent.position), data[GROWN]))
		keys.erase(GROWN_FAR)
	keys.sort_custom(func(a: String, b: String) -> bool: return float(RANGE[a.get_slice(":", 0)]) > float(RANGE[b.get_slice(":", 0)]))
	for key_s: String in keys:
		_jobs.append([parent, key_s, data[key_s] if data[key_s] is Array else _batches(key_s, data[key_s], size)])
	total_batches += keys.size()
	longest_queue = maxi(longest_queue, _jobs.size() - _next_job)


## Adds waiting batches for at most this many microseconds, and at least one.
func pump(budget: int) -> void:
	var started := Time.get_ticks_usec()
	while _next_job < _jobs.size():
		var job: Array = _jobs[_next_job]
		_jobs[_next_job] = null
		_next_job += 1
		if not is_instance_valid(job[0]):
			if job[1] != SOLID:
				let_go_of(job[2])
			continue
		if job[1] == SOLID:
			_add_solid(job[0], job[2])
		else:
			for n: Node in job[2]:
				(job[0] as Node3D).add_child(n)
		if Time.get_ticks_usec() - started >= budget:
			break
	Perf.end("plants", started)
	if _next_job >= _jobs.size():
		_jobs.clear()
		_next_job = 0


func waiting() -> int:
	return _jobs.size() - _next_job


## Makes of what build_chunk() gave everything that the engine needs for drawing it, on a worker thread: then there is only
## little left for finish_chunk() and pump() to do.
func dress(data: Dictionary, corner: Vector3, size: float) -> void:
	for key_s: String in data.keys():
		if key_s == GROWN:
			data[GROWN_FAR] = land.far_batches(land.piece_of(corner), data[GROWN])
		elif key_s != SOLID:
			data[key_s] = _batches(key_s, data[key_s], size)


## For a piece of terrain that is not wanted any more.
static func undress(data: Dictionary) -> void:
	for key_s: String in data:
		if data[key_s] is Array:
			let_go_of(data[key_s])


static func let_go_of(nodes: Array) -> void:
	for n: Node in nodes:
		n.free()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for k in range(_next_job, _jobs.size()):
			if _jobs[k][2] is Array:
				for n: Node in _jobs[k][2]:
					n.free()


func _batches(key_s: String, buf: PackedFloat32Array, size: float) -> Array:
	var parts := key_s.split(":")
	var kind := parts[0]
	if parts.size() == 1:
		return [_instances(kind, meshes[kind], buf, Vector3(size * 0.5, 0, size * 0.5), size, 0.0, RANGE[kind])]
	var pair: Dictionary = variants[kind][int(parts[1])]
	var cell := size / int(CELLS[kind])
	var centre := Vector3((int(parts[2]) + 0.5) * cell, 0, (int(parts[3]) + 0.5) * cell)
	return [_instances(kind, pair["near"], buf.duplicate(), centre, cell, 0.0, DETAIL_RANGE[kind]),
			_instances(kind, pair["far"], buf, centre, cell, DETAIL_RANGE[kind], RANGE[kind])]


## Tree trunks and big rocks stop a car. One body for the whole piece of terrain, with its shapes
## handed straight to the physics engine: no node for each, so a new piece of terrain costs nothing
## that can be felt. Shapes are shared between trunks of the same thickness.
func _add_solid(parent: Node3D, buf: PackedFloat32Array) -> void:
	var body := StaticBody3D.new()
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.collision_layer = 1        # cars only: the camera and things that look for the ground pass them by
	body.collision_mask = 0
	body.set_meta("solid", true)
	var rid := body.get_rid()
	for i in buf.size() / 5:
		var r := snappedf(buf[i * 5 + 3], 0.05)
		var h := buf[i * 5 + 4]
		var key := Vector2(r, h)
		if not _solid_shapes.has(key):
			if h > 0.0:
				var cyl := CylinderShape3D.new()
				cyl.radius = r
				cyl.height = h
				_solid_shapes[key] = cyl
			else:
				var ball := SphereShape3D.new()
				ball.radius = r
				_solid_shapes[key] = ball
		PhysicsServer3D.body_add_shape(rid, (_solid_shapes[key] as Shape3D).get_rid(), Transform3D(Basis.IDENTITY, Vector3(buf[i * 5], buf[i * 5 + 1], buf[i * 5 + 2])))
	# Only now into the world: there the physics engine would put the whole body together again for every
	# single trunk, which held a frame up by 15 ms where the forest is dense.
	parent.add_child(body)
	solid_count += buf.size() / 5
	if trunks.size() < 4000:
		for i in buf.size() / 5:
			if buf[i * 5 + 4] > 0.0:
				trunks.append(parent.global_position + Vector3(buf[i * 5], buf[i * 5 + 1] - 1.1, buf[i * 5 + 2]))


## One instanced batch, shown between `from` and `to` metres from the camera.
func _instances(kind: String, mesh: Mesh, buf: PackedFloat32Array, centre: Vector3, extent: float, from: float, to: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = buf.size() / 16
	var mi := MultiMeshInstance3D.new()
	# Plants stand still. Left to smooth their movement between physics steps, the engine reads every
	# new batch back from the graphics card, which holds the frame up until the card has caught up.
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.multimesh = mm
	# Ranges are measured from the node's origin, so put it in the middle and allow for the half width.
	var slack := extent * 0.6
	mi.visibility_range_end = to + slack
	mi.visibility_range_end_margin = 25.0
	if from > 0.0:
		mi.visibility_range_begin = from + slack
		mi.visibility_range_begin_margin = 25.0
	# No cross-fade here: it would draw the plants as see-through, which the sea then paints over.
	# The far end fades per pixel in the materials instead (see _fade_out).
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and (kind == "tree" or (kind == "rock" and from == 0.0)) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = centre
	var lo := INF
	var hi := -INF
	for i in mm.instance_count:
		buf[i * 16 + 3] -= centre.x
		buf[i * 16 + 11] -= centre.z
		lo = minf(lo, buf[i * 16 + 7])
		hi = maxf(hi, buf[i * 16 + 7])
	mm.buffer = buf
	mm.custom_aabb = AABB(Vector3(-extent * 0.5 - 8.0, lo - 3.0, -extent * 0.5 - 8.0), Vector3(extent + 16.0, hi - lo + 16.0, extent + 16.0))
	return mi


# ---------------------------------------------------------------- scanned models
func _load_models() -> void:
	if _own_trees and not _elsewhere("tree"):
		var trees: Array = []
		for k in SPECIES.size():
			trees.append({"near": _species_mesh(SPECIES[k], 1.0, 91 + k), "far": _species_mesh(SPECIES[k], 0.3, 91 + k)})
		variants["tree"] = trees
	if not FileAccess.file_exists(Data.resolve("props/bush.glb")) and not _elsewhere("bush"):
		variants["bush"] = [{"near": _bush_mesh(1.0), "far": _bush_mesh(0.0)}]
	for kind: String in MODELS:
		if FileAccess.file_exists(Data.resolve("props/%s.glb" % kind)):
			continue   # a mod replaces this kind with its own single model
		if _elsewhere(kind):
			continue
		var list: Array = []
		for entry: Array in MODELS[kind]:
			var path: String = Data.resolve("props/%s/%s.gltf" % [entry[0], entry[0]])
			if not FileAccess.file_exists(path):
				continue
			var scene := ModelLoader.load_scene(path)
			if scene == null:
				continue
			var found: Array[MeshInstance3D] = []
			_collect(scene, found)
			for mi in found:
				var pair := _prepare(mi.mesh, float(entry[1]), kind == "bush", float(entry[2]), meshes[kind])
				if not pair.is_empty():
					list.append(pair)
			scene.free()
		if not list.is_empty():
			variants[kind] = list


static func _collect(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append(node)
	for child in node.get_children():
		_collect(child, out)


## Centres a scanned mesh on the ground, scales it to `target` metres and makes a light version of
## it for the distance. Returns {"near": Mesh, "far": Mesh}.
static func _prepare(src: Mesh, target: float, by_height: bool, sink: float, fallback: Mesh) -> Dictionary:
	if src.get_surface_count() == 0:
		return {}
	var arrays := src.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if verts.is_empty() or arrays[Mesh.ARRAY_INDEX] == null:
		return {}
	var box := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		box = box.expand(v)
	var s := target / maxf(box.size.y if by_height else maxf(box.size.x, box.size.z), 0.001)
	var shift := Vector3(box.get_center().x, box.position.y + box.size.y * sink, box.get_center().z)
	for i in verts.size():
		verts[i] = (verts[i] - shift) * s
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = null
	var mat := src.surface_get_material(0)
	if mat is BaseMaterial3D:
		mat = mat.duplicate()
		(mat as BaseMaterial3D).vertex_color_use_as_albedo = true   # lets each instance carry its own tint
		(mat as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var near := ArrayMesh.new()
	near.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	near.surface_set_material(0, mat)
	# Distance version: the same vertices with a much shorter triangle list.
	var far: Mesh = near
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	im.generate_lods(60.0, 60.0, [])
	var best := PackedInt32Array()
	var mid := PackedInt32Array()
	for l in im.get_surface_lod_count(0):
		var idx := im.get_surface_lod_indices(0, l)
		if idx.size() >= 240 and (best.is_empty() or idx.size() < best.size()):
			best = idx
		if idx.size() >= 3600 and (mid.is_empty() or idx.size() < mid.size()):
			mid = idx
	# The full scan is far more detail than a roadside rock needs, so draw a mid version up close.
	if not mid.is_empty() and mid.size() < (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size():
		var medium := arrays.duplicate()
		medium[Mesh.ARRAY_INDEX] = mid
		near = ArrayMesh.new()
		near.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, medium)
		near.surface_set_material(0, mat)
	if not best.is_empty():
		var light := arrays.duplicate()
		light[Mesh.ARRAY_INDEX] = best
		var fm := ArrayMesh.new()
		fm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, light)
		fm.surface_set_material(0, _fade_out(mat.duplicate(), RANGE["rock"]) if mat is BaseMaterial3D else mat)
		far = fm
	if OS.get_cmdline_user_args().has("--list-props"):
		print("PROP %s: %d triangles near, %d far, %.2f m tall" % [src.resource_name, near.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3,
			far.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3, box.size.y * s])
	return {"near": near, "far": far}


# ---------------------------------------------------------------- meshes
func _load_or_make(kind: String) -> Mesh:
	var path: String = Data.resolve("props/%s.glb" % kind)
	if FileAccess.file_exists(path):
		var mesh := ModelLoader.first_mesh(path)
		if mesh != null:
			return mesh
	match kind:
		"bush":
			return _bush_mesh()
		"tree":
			return _tree_mesh()
		"rock":
			return _rock_mesh()
	return _tuft_mesh()


static func _leaf_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## A lumpy sphere: `top` colour above, `bottom` colour in the shaded underside.
static func _blob(st: SurfaceTool, xf: Transform3D, top: Color, bottom: Color, lump: float, seed_value: int) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 10
	sphere.rings = 6
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.9
	for i in idx.size():
		var v := verts[idx[i]]
		var dir := v.normalized()
		var p := dir * (1.0 + noise.get_noise_3dv(dir * 1.7) * lump)
		st.set_color(bottom.lerp(top, clampf(p.y * 0.6 + 0.55, 0.0, 1.0)))
		st.set_normal((xf.basis * dir).normalized())
		st.add_vertex(xf * p)


static func _blob_mesh(top: Color, bottom: Color, radius: float, lump: float, seed_value: int) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_blob(st, Transform3D(Basis.IDENTITY.scaled(Vector3(radius, radius * 0.8, radius)), Vector3(0, radius * 0.45, 0)), top, bottom, lump, seed_value)
	_blob(st, Transform3D(Basis.IDENTITY.scaled(Vector3(radius * 0.7, radius * 0.6, radius * 0.7)), Vector3(radius * 0.7, radius * 0.3, 0.2)), top, bottom, lump, seed_value + 1)
	var mesh := st.commit()
	mesh.surface_set_material(0, _leaf_material())
	return mesh


# ---------------------------------------------------------------- foliage
static var _leaf_tex: ImageTexture


## A cluster of leaves painted into a texture with a cut-out edge. Foliage is built from many
## small cards carrying this picture.
static func _leaf_texture() -> ImageTexture:
	if _leaf_tex != null:
		return _leaf_tex
	const N := 256
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.16, 0.22, 0.09, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	var leaves := 150
	for k in leaves:
		var depth := float(k) / leaves                      # later leaves lie on top and are lighter
		var a := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * N * 0.40
		var c := Vector2(N * 0.5 + cos(a) * rad, N * 0.5 + sin(a) * rad)
		var dir := Vector2.from_angle(a + rng.randf_range(-1.1, 1.1))
		var half_l := rng.randf_range(15.0, 24.0)
		var half_w := half_l * rng.randf_range(0.26, 0.36)
		var shade := lerpf(0.6, 1.25, depth) * rng.randf_range(0.85, 1.1)
		var col := Color(0.20, 0.31, 0.11).lerp(Color(0.33, 0.40, 0.15), rng.randf()) * shade
		for y in range(maxi(int(c.y - half_l), 0), mini(int(c.y + half_l) + 1, N)):
			for x in range(maxi(int(c.x - half_l), 0), mini(int(c.x + half_l) + 1, N)):
				var d := Vector2(x, y) - c
				var u := d.dot(dir) / half_l
				var v := d.dot(dir.orthogonal()) / half_w
				# Pointed leaf: wide in the middle, narrowing to both ends.
				if absf(u) < 1.0 and absf(v) < 1.0 - u * u:
					var vein := 1.12 if absf(v) < 0.1 else 1.0 - 0.2 * absf(v)
					img.set_pixel(x, y, Color(col.r * vein, col.g * vein, col.b * vein, 1.0))
	img.generate_mipmaps()
	_leaf_tex = ImageTexture.create_from_image(img)
	return _leaf_tex


static func _foliage_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _leaf_texture()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.3
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.85
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.backlight_enabled = true
	m.backlight = Color(0.25, 0.32, 0.08)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## Leaf cards spread over an ellipsoid. Normals point outwards from its middle so the whole mass
## shades like one rounded shape; colours darken towards the inside and underside.
static func _foliage(st: SurfaceTool, xf: Transform3D, cards: int, card: float, rng: RandomNumberGenerator, tint := Color.WHITE) -> void:
	for i in cards:
		var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.35, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
		var depth := rng.randf_range(0.62, 1.0)
		var p := xf * (dir * depth)
		var n := (xf.basis * dir).normalized()
		# The card faces roughly outwards, tilted at random.
		var face := (n + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.3, 0.6), rng.randf_range(-0.6, 0.6))).normalized()
		var side := face.cross(Vector3.UP if absf(face.y) < 0.9 else Vector3.RIGHT).normalized().rotated(face, rng.randf() * TAU)
		var up := face.cross(side)
		var h := card * rng.randf_range(0.75, 1.25) * 0.5
		var light := clampf(0.62 + 0.6 * depth * depth + 0.4 * dir.y, 0.45, 1.6)
		var col := Color(light, light, light * 0.95) * tint
		var shade_n := (n * 0.75 + Vector3.UP * 0.25).normalized()
		var corners := [[-1.0, -1.0, 0.0, 1.0], [1.0, -1.0, 1.0, 1.0], [1.0, 1.0, 1.0, 0.0], [-1.0, 1.0, 0.0, 0.0]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			var c: Array = corners[k]
			st.set_color(col)
			st.set_normal(shade_n)
			st.set_uv(Vector2(c[2], c[3]))
			st.add_vertex(p + side * (h * float(c[0])) + up * (h * float(c[1])))


# ---------------------------------------------------------------- wind
static var _swaying := {}     # material and settings -> its swaying twin
static var _sway_shaders := {} # shader text -> Shader, so equal materials share one

const SWAY_UNIFORMS := """
#include "res://shaders/wind.gdshaderinc"
uniform float sway_height = 1.0;   // metres from the foot of the plant to its top
uniform float sway_bend = 0.3;     // how far the top leans in a gale, as a share of the height
uniform float sway_flutter = 1.0;  // how much the leaves shake on their own
"""

const SWAY_CODE := """
	{
		// Wind: the whole plant leans with the gusts, most at the top and not at all at the foot;
		// leaves shake on top of that. The gust pattern is the one in shaders/wind.gdshaderinc.
		vec4 air = wind_at(TIME);
		vec3 foot = MODEL_MATRIX[3].xyz;
		float up = clamp(VERTEX.y / sway_height, 0.0, 1.3);
		float s = air.w - dot(foot.xz, air.xy);
		float across = dot(foot.xz, vec2(-air.y, air.x));
		float blow = blowing(air, foot.xz);
		float force = pow(blow / 20.0, 1.5);                       // 1 in a 20 m/s gale, and a breeze still shows
		// Each plant whips back and forth on its own in the gusts; a wave of bending also runs downwind
		// through all of them, which is what shows on a slope of grass.
		// A tall tree rocks slowly and a tuft of grass quickly, and only small plants ride the ripple.
		float tall = smoothstep(1.5, 6.0, sway_height);
		float rock = 0.66 + mix(0.24, 0.20, tall) * sin(TIME * 3.2 / sqrt(max(sway_height, 1.0)) + foot.x * 0.37 + foot.z * 0.23)
				+ mix(0.20, 0.04, tall) * sin(s * 0.45 + across * 0.11);
		// The plant bends over like a rod, more towards the top, and keeps its length: it lies down
		// rather than stretches. The angle has a soft limit, so the wildest wind flattens grass and
		// bows trees without folding anything.
		float want = force * rock * sway_bend;
		float angle = 1.3 * (1.0 - exp(-want / 1.3)) * min(up, 1.15);
		float lean = sway_height * up * sin(angle);
		float sink = sway_height * up * (1.0 - cos(angle));
		// Leaves tremble at a steady pace, a few centimetres at most. (The pace was once tied to the
		// strength of the gust, which, multiplied by the time, threw every leaf to a new place whenever
		// the gust changed: trees jumped from pose to pose.)
		float leaf = VERTEX.x * 2.3 + VERTEX.z * 1.9 + VERTEX.y * 1.1 + foot.x;
		float shake = (sin(TIME * 6.1 + leaf) + 0.5 * sin(TIME * 9.7 + leaf * 1.7))
				* min(0.0025 * blow, 0.05) * sway_flutter * smoothstep(0.15, 0.6, up);
		vec3 moved = vec3(air.x, 0.0, air.y) * (lean + shake) + vec3(-air.y, 0.0, air.x) * shake * 0.6;
		moved.y = -sink;
		VERTEX += inverse(mat3(MODEL_MATRIX)) * moved;
	}
"""


## Replaces every material of a plant's mesh by one that also moves in the wind.
static func _sway_mesh(mesh: Mesh, height: float, bend: float, flutter: float) -> void:
	if mesh == null:
		return
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		if mat is BaseMaterial3D:
			var wood := (mat as BaseMaterial3D).normal_enabled      # bark: trunks and limbs do not flutter
			mesh.surface_set_material(s, _sway(mat, height, bend, 0.0 if wood else flutter))


## A material that looks like the given standard one and also moves in the wind. The engine's own
## materials cannot move their vertices, so the few features the plants use are written out here.
static func _sway(src: BaseMaterial3D, height: float, bend: float, flutter: float) -> Material:
	var key := [src, height, bend, flutter]
	if _swaying.has(key):
		return _swaying[key]
	var scissor := src.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	var textured := src.albedo_texture != null
	var triplanar := src.uv1_triplanar
	var bumpy := src.normal_enabled and src.normal_texture != null
	var fades := src.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	var modes := "blend_mix, depth_draw_opaque, diffuse_burley"
	modes += ", cull_disabled" if src.cull_mode == BaseMaterial3D.CULL_DISABLED else ", cull_back"
	modes += ", specular_disabled" if src.specular_mode == BaseMaterial3D.SPECULAR_DISABLED else ", specular_schlick_ggx"
	var code := "shader_type spatial;\nrender_mode %s;\n" % modes
	code += """uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D texture_normal : hint_roughness_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float roughness = 1.0;
uniform float normal_scale = 1.0;
uniform vec3 uv1_scale = vec3(1.0);
uniform vec4 backlight : source_color = vec4(0.0);
uniform float alpha_scissor = 0.3;
uniform float fade_from = 0.0;     // metres: solid up to here
uniform float fade_to = 1.0;       // gone from here
varying vec3 tri_pos;
varying vec3 tri_w;
""" + SWAY_UNIFORMS + """
vec4 three_sides(sampler2D t, vec3 w, vec3 p) {
	return texture(t, p.xy) * w.z + texture(t, p.xz) * w.y + texture(t, p.zy * vec2(-1.0, 1.0)) * w.x;
}

void vertex() {
"""
	if src.vertex_color_is_srgb:
		code += "	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));\n"
	if triplanar:
		code += """	TANGENT = normalize(vec3(0.0, 0.0, -1.0) * abs(NORMAL.x) + vec3(1.0, 0.0, 0.0) * abs(NORMAL.y) + vec3(1.0, 0.0, 0.0) * abs(NORMAL.z));
	BINORMAL = normalize(vec3(0.0, 1.0, 0.0) * abs(NORMAL.x) + vec3(0.0, 0.0, -1.0) * abs(NORMAL.y) + vec3(0.0, 1.0, 0.0) * abs(NORMAL.z));
	tri_w = abs(NORMAL);
	tri_w /= dot(tri_w, vec3(1.0));
	tri_pos = VERTEX * uv1_scale * vec3(1.0, -1.0, 1.0);
"""
	code += SWAY_CODE + "}\n\nvoid fragment() {\n	vec4 a = albedo;\n"
	if textured:
		code += "	a *= three_sides(texture_albedo, tri_w, tri_pos);\n" if triplanar else "	a *= texture(texture_albedo, UV);\n"
	if src.vertex_color_use_as_albedo:
		code += "	a *= COLOR;\n"
	code += "	ALBEDO = a.rgb;\n	ROUGHNESS = roughness;\n	METALLIC = 0.0;\n	SPECULAR = 0.5;\n"
	if bumpy:
		code += ("	NORMAL_MAP = three_sides(texture_normal, tri_w, tri_pos).rgb;\n" if triplanar else "	NORMAL_MAP = texture(texture_normal, UV).rgb;\n") + "	NORMAL_MAP_DEPTH = normal_scale;\n"
	if scissor:
		code += "	ALPHA = a.a;\n	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;\n"
	if src.backlight_enabled:
		code += "	BACKLIGHT = backlight.rgb;\n"
	if fades:
		code += """	{
		// Thins out with a dither pattern towards the end of its range.
		float keep = clamp((fade_to - length(VERTEX)) / (fade_to - fade_from), 0.0, 1.0);
		if (keep < 0.001 || keep < fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))))) {
			discard;
		}
	}
"""
	code += "}\n"
	var shader: Shader = _sway_shaders.get(code)
	if shader == null:
		shader = Shader.new()
		shader.code = code
		_sway_shaders[code] = shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("albedo", src.albedo_color)
	mat.set_shader_parameter("texture_albedo", src.albedo_texture)
	mat.set_shader_parameter("texture_normal", src.normal_texture)
	mat.set_shader_parameter("roughness", src.roughness)
	mat.set_shader_parameter("normal_scale", src.normal_scale)
	mat.set_shader_parameter("uv1_scale", src.uv1_scale)
	mat.set_shader_parameter("backlight", src.backlight)
	mat.set_shader_parameter("alpha_scissor", src.alpha_scissor_threshold)
	mat.set_shader_parameter("fade_from", src.distance_fade_max_distance)
	mat.set_shader_parameter("fade_to", src.distance_fade_min_distance)
	mat.set_shader_parameter("sway_height", height)
	mat.set_shader_parameter("sway_bend", bend)
	mat.set_shader_parameter("sway_flutter", flutter)
	_swaying[key] = mat
	return mat


## Makes a material thin out with a dither pattern over the last 70 m before `at` metres, so
## things do not pop in at the edge of their range. It stays solid, so nothing draws over it.
static func _fade_out(m: BaseMaterial3D, at: float) -> BaseMaterial3D:
	if at > 0.0:
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
		m.distance_fade_max_distance = at - 70.0
		m.distance_fade_min_distance = at
	return m


static func _commit_plant(leaves: SurfaceTool, core: SurfaceTool, wood: SurfaceTool, fade_at := 0.0) -> ArrayMesh:
	var mesh := leaves.commit()
	mesh.surface_set_material(0, _fade_out(_foliage_material(), fade_at))
	core.commit(mesh)
	mesh.surface_set_material(1, _fade_out(_leaf_material(), fade_at))   # dark mass inside, so you cannot see through
	if wood != null:
		var bark := StandardMaterial3D.new()
		bark.albedo_texture = Tex.get_tex("pine_bark_diff")
		bark.albedo_color = Color(0.75, 0.68, 0.62)
		bark.normal_enabled = true
		bark.normal_texture = Tex.get_tex("pine_bark_nor")
		bark.uv1_triplanar = true
		bark.uv1_scale = Vector3(0.45, 0.45, 0.45)
		bark.vertex_color_use_as_albedo = true
		bark.vertex_color_is_srgb = true
		bark.roughness = 0.95
		wood.generate_normals()
		wood.commit(mesh)
		mesh.surface_set_material(2, _fade_out(bark, fade_at))
	return mesh


## A dense coastal scrub bush about 1.2 m tall: two or three rounded masses of leaves.
## detail 1 is the close-up bush; 0 is a few big cards over a green mass for the distance.
static func _bush_mesh(detail := 1.0) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := SurfaceTool.new()
	core.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dark := Color(0.05, 0.07, 0.03)
	var top := dark if detail > 0.5 else Color(0.10, 0.14, 0.055)
	var lobe_index := 0
	for lobe: Array in [[Vector3(0, 0.5, 0), Vector3(1.0, 0.75, 0.95), 44], [Vector3(0.75, 0.38, 0.25), Vector3(0.7, 0.55, 0.7), 24], [Vector3(-0.5, 0.33, -0.55), Vector3(0.6, 0.48, 0.6), 18]]:
		var xf := Transform3D(Basis.IDENTITY.scaled(lobe[1]), lobe[0])
		# The distance version is the first part of the same cards, so the swap between the two
		# only thins the leaves instead of changing the bush's shape.
		rng.seed = 77 + lobe_index
		lobe_index += 1
		_foliage(leaves, xf, int(lobe[2]) if detail > 0.5 else int(lobe[2]) / 4, 0.8 if detail > 0.5 else 1.05, rng)
		_blob(core, Transform3D(xf.basis.scaled(Vector3.ONE * (0.7 if detail > 0.5 else 0.8)), xf.origin), top, dark, 0.25, 5)
	return _commit_plant(leaves, core, null, 0.0 if detail > 0.5 else RANGE["bush"])


# Tree species: trunk points, trunk radii, crown ellipsoids [centre, radii], leaf card size, leaf
# tint, bark tint. Crowns are joined to the trunk by limbs.
const SPECIES := [
	{   # wind-shaped coastal cypress with flat layered crowns
		"trunk": [Vector3(0, -0.4, 0), Vector3(0.1, 2.2, 0.05), Vector3(0.5, 4.4, 0.1), Vector3(1.1, 6.4, 0.2)], "r": [0.36, 0.12],
		"crowns": [[Vector3(1.2, 4.9, 0.3), Vector3(3.0, 1.0, 2.6)], [Vector3(2.0, 6.1, -0.4), Vector3(2.5, 0.9, 2.2)],
			[Vector3(-0.2, 5.6, 1.5), Vector3(2.1, 0.85, 1.9)], [Vector3(1.5, 7.2, 0.4), Vector3(1.9, 0.9, 1.7)], [Vector3(-0.9, 4.5, -1.3), Vector3(1.6, 0.7, 1.5)]],
		"card": 1.4, "leaf": Color(0.80, 0.95, 0.85), "bark": Color(0.75, 0.68, 0.62)},
	{   # old cypress, broad and leaning hard
		"trunk": [Vector3(0, -0.4, 0), Vector3(0.5, 1.8, 0.1), Vector3(1.6, 3.4, 0.3), Vector3(3.0, 4.6, 0.4)], "r": [0.5, 0.16],
		"crowns": [[Vector3(3.2, 5.0, 0.4), Vector3(3.6, 1.0, 3.0)], [Vector3(0.6, 4.4, -1.6), Vector3(2.4, 0.8, 2.0)],
			[Vector3(1.4, 5.6, 1.6), Vector3(2.6, 0.8, 2.2)], [Vector3(4.6, 5.8, -0.6), Vector3(2.2, 0.8, 1.9)], [Vector3(2.6, 6.4, 0.2), Vector3(2.0, 0.8, 1.8)]],
		"card": 1.4, "leaf": Color(0.72, 0.90, 0.80), "bark": Color(0.80, 0.74, 0.68)},
	{   # pine: straight trunk, tiers that narrow towards the top
		"trunk": [Vector3(0, -0.4, 0), Vector3(0.05, 3.5, 0.0), Vector3(0.0, 7.5, 0.05), Vector3(0.05, 11.0, 0.0)], "r": [0.30, 0.05],
		"crowns": [[Vector3(0.1, 4.2, 0.0), Vector3(2.7, 0.8, 2.7)], [Vector3(-0.1, 5.7, 0.1), Vector3(2.3, 0.8, 2.3)], [Vector3(0.1, 7.2, -0.1), Vector3(1.8, 0.8, 1.8)],
			[Vector3(0.0, 8.6, 0.0), Vector3(1.35, 0.8, 1.35)], [Vector3(0.0, 9.9, 0.0), Vector3(0.9, 0.8, 0.9)], [Vector3(0.05, 11.1, 0.0), Vector3(0.5, 0.8, 0.5)]],
		"card": 1.1, "leaf": Color(0.72, 0.92, 0.80), "bark": Color(0.72, 0.58, 0.50)},
	{   # coast oak: short trunk, wide round crown
		"trunk": [Vector3(0, -0.4, 0), Vector3(0.1, 1.2, 0.0), Vector3(-0.1, 2.4, 0.1)], "r": [0.48, 0.30],
		"crowns": [[Vector3(0.0, 4.6, 0.0), Vector3(2.9, 2.0, 2.9)], [Vector3(2.6, 3.9, 0.6), Vector3(2.2, 1.5, 2.1)], [Vector3(-2.4, 3.8, -0.8), Vector3(2.2, 1.5, 2.1)],
			[Vector3(0.4, 3.9, 2.6), Vector3(2.1, 1.4, 2.0)], [Vector3(-0.6, 4.0, -2.7), Vector3(2.0, 1.4, 2.0)]],
		"card": 1.25, "leaf": Color(0.95, 1.0, 0.75), "bark": Color(0.62, 0.60, 0.58)},
	{   # tall gum tree: pale trunk, small clumps of leaves high up
		"trunk": [Vector3(0, -0.4, 0), Vector3(0.15, 4.0, 0.1), Vector3(-0.1, 8.5, -0.1), Vector3(0.3, 12.5, 0.1)], "r": [0.34, 0.07],
		"crowns": [[Vector3(1.6, 9.2, 0.3), Vector3(1.7, 1.5, 1.6)], [Vector3(-1.5, 10.4, -0.5), Vector3(1.6, 1.5, 1.5)], [Vector3(0.4, 12.6, 0.3), Vector3(1.6, 1.7, 1.6)],
			[Vector3(-0.4, 8.0, 1.7), Vector3(1.4, 1.2, 1.3)], [Vector3(0.6, 11.0, -1.6), Vector3(1.4, 1.3, 1.4)]],
		"card": 1.2, "leaf": Color(0.85, 0.98, 0.95), "bark": Color(1.25, 1.2, 1.1)},
	{   # young pine
		"trunk": [Vector3(0, -0.3, 0), Vector3(0.0, 2.0, 0.0), Vector3(0.05, 5.2, 0.0)], "r": [0.16, 0.04],
		"crowns": [[Vector3(0.0, 1.9, 0.0), Vector3(1.5, 0.7, 1.5)], [Vector3(0.0, 3.0, 0.0), Vector3(1.15, 0.7, 1.15)], [Vector3(0.0, 4.1, 0.0), Vector3(0.8, 0.7, 0.8)],
			[Vector3(0.0, 5.1, 0.0), Vector3(0.45, 0.7, 0.45)]],
		"card": 0.9, "leaf": Color(0.66, 0.92, 0.78), "bark": Color(0.72, 0.58, 0.50)},
]


## One tree of the given species. `detail` 1 is the close-up version; lower values use fewer,
## larger leaf cards for the distance.
static func _species_mesh(spec: Dictionary, detail: float, seed_value: int) -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := SurfaceTool.new()
	core.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk: Array = spec["trunk"]
	var bark: Color = spec["bark"]
	_limb(wood, trunk, spec["r"][0], spec["r"][1], bark)
	var tint: Color = spec["leaf"]
	var dark := Color(0.085, 0.125, 0.05) * tint
	var card: float = float(spec["card"])
	var crown_index := 0
	for c: Array in spec["crowns"]:
		var centre: Vector3 = c[0]
		var radii: Vector3 = c[1]
		var xf := Transform3D(Basis.IDENTITY.scaled(radii), centre)
		var area := radii.x * radii.z + radii.y * (radii.x + radii.z)
		# The distance version is the first part of the same cards over a slightly fuller inner
		# mass, so the swap between the two only thins the leaves.
		rng.seed = seed_value * 31 + crown_index
		crown_index += 1
		_foliage(leaves, xf, maxi(int(11.0 * area * (1.0 if detail > 0.6 else 0.22) / (card * card)), 5), card * (1.0 if detail > 0.6 else 1.3), rng, tint)
		var lit := dark if detail > 0.6 else Color(0.11, 0.16, 0.065) * tint
		_blob(core, Transform3D(xf.basis.scaled(Vector3.ONE * (0.8 if detail > 0.6 else 0.87)), centre), lit, dark, 0.3, 40)
		# A limb from the nearest part of the trunk into the crown. The distance version keeps it,
		# thicker, or the crowns seem to hang in the air beside the trunk.
		var from: Vector3 = trunk[trunk.size() - 1]
		for k in range(1, trunk.size()):
			if (trunk[k] as Vector3).y > centre.y - 1.6:
				from = (trunk[k - 1] as Vector3).lerp(trunk[k], 0.5)
				break
		var thick := 1.0 if detail > 0.6 else 1.6
		_limb(wood, [from, from.lerp(centre, 0.55) + Vector3(0, 0.25, 0), centre - Vector3(0, 0.15, 0)], 0.13 * thick, 0.05 * thick, bark)
	return _commit_plant(leaves, core, wood, 0.0 if detail > 0.6 else RANGE["tree"])


static func _tree_mesh() -> Mesh:
	return _species_mesh(SPECIES[0], 1.0, 91)


## A tapering tube through the given points. Each point gets one ring that both neighbouring
## sections share, so there are no cracks at the joints.
static func _limb(st: SurfaceTool, pts: Array, r0: float, r1: float, tint := Color.WHITE) -> void:
	var sides := 7
	var rings: Array = []
	for r in pts.size():
		var p: Vector3 = pts[r]
		var prev: Vector3 = pts[maxi(r - 1, 0)]
		var next: Vector3 = pts[mini(r + 1, pts.size() - 1)]
		var axis := (next - prev).normalized()
		var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.FORWARD).normalized()
		var v := axis.cross(u)
		var rad := lerpf(r0, r1, float(r) / (pts.size() - 1))
		var ring := PackedVector3Array()
		for s in sides:
			var a := TAU * s / sides
			ring.append(p + (u * cos(a) + v * sin(a)) * rad)
		rings.append(ring)
	for r in pts.size() - 1:
		var lo: PackedVector3Array = rings[r]
		var hi: PackedVector3Array = rings[r + 1]
		for s in sides:
			var s1 := (s + 1) % sides
			for q: Vector3 in [lo[s], lo[s1], hi[s1], lo[s], hi[s1], hi[s]]:
				st.set_color(tint)
				st.add_vertex(q)


static func _rock_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_blob(st, Transform3D(Basis.IDENTITY.scaled(Vector3(1.0, 0.75, 0.85)), Vector3(0, 0.3, 0)), Color.WHITE, Color(0.55, 0.55, 0.55), 0.55, 71)
	st.generate_normals()
	var mesh := st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Tex.get_tex("rock_face_03_diff")
	m.albedo_color = Color(0.95, 0.9, 0.82)
	m.normal_enabled = true
	m.normal_texture = Tex.get_tex("rock_face_03_nor")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.22, 0.22, 0.22)
	m.roughness = 0.9
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mesh.surface_set_material(0, SnowCaps.on(m))
	return mesh


## A clump of dry grass blades.
static func _tuft_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 14:
		var a := rng.randf() * TAU
		var base := Vector3(cos(a), 0, sin(a)) * rng.randf() * 0.22
		var side := Vector3(-sin(a), 0, cos(a)) * 0.035
		var h := lerpf(0.3, 0.75, rng.randf())
		var tip := base + Vector3(cos(a) * 0.28, h, sin(a) * 0.28) * Vector3(rng.randf(), 1, rng.randf())
		var straw := Color(0.62, 0.55, 0.30).lerp(Color(0.36, 0.42, 0.16), rng.randf())
		for v: Array in [[base - side, 0.35], [base + side, 0.35], [tip, 1.0]]:
			st.set_color(straw * float(v[1]))
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	var mesh := st.commit()
	var m := _leaf_material()
	_fade_out(m, RANGE["tuft"])
	m.distance_fade_max_distance = RANGE["tuft"] - 40.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, m)
	return mesh
