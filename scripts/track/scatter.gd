class_name Scatter
extends RefCounted
## Scatters bushes, trees, rocks and grass tufts over each terrain chunk with instanced meshes.
## Placement is decided from the terrain itself (slope, height above the sea, distance to the road)
## and is the same on every run. Meshes are generated in code; a glTF file dropped at
## mods/props/<bush|tree|rock|tuft>.glb replaces the generated one.

const KINDS := ["bush", "tree", "rock", "tuft"]
const CANDIDATES := {"bush": 520, "tree": 70, "rock": 90, "tuft": 2600}
const RANGE := {"bush": 520.0, "tree": 1100.0, "rock": 520.0, "tuft": 130.0}
const ROAD_CLEAR := 12.5   # metres from the centreline kept free of everything
# Scanned models (Poly Haven, CC0) in data/props/<name>/<name>.gltf: [name, size in metres, sink].
# Sized by width. Every mesh in a file becomes its own variant.
const MODELS := {"rock": [["rock_07", 2.2, 0.18], ["rock_09", 2.2, 0.18]]}
const CELLS := 2            # each chunk is split CELLS x CELLS for the detailed models
const DETAIL_RANGE := 85.0  # metres within which the full scanned model is drawn

var variants: Dictionary = {}   # kind -> Array of {"near": Mesh, "far": Mesh}

var density := 1.0
var shadows := true
var raster: TerrainRaster
var sea_level := 0.0
var meshes: Dictionary = {}
var mask := PackedByteArray()   # 1 = road corridor or building, per near-terrain cell

var _noise := FastNoiseLite.new()
var _groves := FastNoiseLite.new()


func setup(track: TrackData) -> void:
	raster = track.near
	sea_level = float(track.info.get("sea_level", 0.0))
	_noise.seed = 11
	_noise.frequency = 0.012
	_groves.seed = 29
	_groves.frequency = 0.004
	mask.resize(raster.rows * raster.cols)
	var reach := int(ceil(ROAD_CLEAR / raster.res))
	for p in track.points:
		block(p.x, p.z, reach)
	if DisplayServer.get_name() != "headless":
		for kind: String in KINDS:
			meshes[kind] = _load_or_make(kind)
		_load_models()


## Marks a square of cells as occupied so nothing grows there.
func block(wx: float, wz: float, reach: int) -> void:
	var c0 := int((wx - raster.x) / raster.res)
	var r0 := int((wz - raster.z) / raster.res)
	for r in range(maxi(r0 - reach, 0), mini(r0 + reach + 1, raster.rows)):
		for c in range(maxi(c0 - reach, 0), mini(c0 + reach + 1, raster.cols)):
			mask[r * raster.cols + c] = 1


func blocked(wx: float, wz: float) -> bool:
	var c := int((wx - raster.x) / raster.res)
	var r := int((wz - raster.z) / raster.res)
	if c < 0 or r < 0 or c >= raster.cols or r >= raster.rows:
		return true
	return mask[r * raster.cols + c] != 0


# ---------------------------------------------------------------- per chunk (worker thread)
func build_chunk(key: Vector2i, origin: Vector3, size: float) -> Dictionary:
	var out := {}
	if meshes.is_empty():
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) + 977
	for kind: String in KINDS:
		var bufs: Dictionary = {}
		var nvar: int = (variants[kind] as Array).size() if variants.has(kind) else 0
		var cell := size / CELLS
		var n := int(CANDIDATES[kind] * density)
		for i in n:
			var x := origin.x + rng.randf() * size
			var z := origin.z + rng.randf() * size
			var roll := rng.randf()
			var yaw := rng.randf() * TAU
			var vary := rng.randf()
			if blocked(x, z):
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
					if ny < 0.80 or h < 10.0 or _groves.get_noise_2d(x, z) + roll * 0.25 < 0.22:
						continue
					s = lerpf(0.75, 1.5, vary)
					col = Color(0.8 + roll * 0.3, 0.85 + vary * 0.25, 0.8)
				"rock":
					var steep := ny < 0.84 and ny > 0.5
					if not (steep or h < 5.0) or roll > (0.9 if h < 5.0 else 0.45):
						continue
					s = lerpf(0.4, 2.2, vary * vary)
					squash = lerpf(0.75, 1.1, roll)
					y -= 0.12 * s
					col = Color(0.85 + vary * 0.25, 0.85 + vary * 0.22, 0.85 + vary * 0.2)
				"tuft":
					if ny < 0.74 or h < 2.0 or patch * 0.5 + roll < 0.35:
						continue
					s = lerpf(0.6, 1.5, vary)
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
				key_s = "%s:%d:%d:%d" % [kind, int(vary * 977.0) % nvar, mini(int(o.x / cell), CELLS - 1), mini(int(o.z / cell), CELLS - 1)]
			var buf: PackedFloat32Array = bufs.get(key_s, PackedFloat32Array())
			buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, col.r, col.g, col.b, 1.0])
			bufs[key_s] = buf
		for key_s: String in bufs:
			out[key_s] = bufs[key_s]
	return out


func _normal_y(x: float, z: float) -> float:
	var e := raster.res
	return Vector3(raster.height_at(x - e, z) - raster.height_at(x + e, z), 2.0 * e,
			raster.height_at(x, z - e) - raster.height_at(x, z + e)).normalized().y


# ---------------------------------------------------------------- per chunk (main thread)
func finish_chunk(parent: Node3D, data: Dictionary, size: float) -> void:
	for key_s: String in data:
		var buf: PackedFloat32Array = data[key_s]
		var parts := key_s.split(":")
		var kind := parts[0]
		if parts.size() == 1:
			_add_instances(parent, kind, meshes[kind], buf, Vector3(size * 0.5, 0, size * 0.5), size, 0.0, RANGE[kind])
			continue
		var pair: Dictionary = variants[kind][int(parts[1])]
		var cell := size / CELLS
		var centre := Vector3((int(parts[2]) + 0.5) * cell, 0, (int(parts[3]) + 0.5) * cell)
		_add_instances(parent, kind, pair["near"], buf.duplicate(), centre, cell, 0.0, DETAIL_RANGE)
		_add_instances(parent, kind, pair["far"], buf, centre, cell, DETAIL_RANGE, RANGE[kind])


## One instanced batch, shown between `from` and `to` metres from the camera.
func _add_instances(parent: Node3D, kind: String, mesh: Mesh, buf: PackedFloat32Array, centre: Vector3, extent: float, from: float, to: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = buf.size() / 16
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	# Ranges are measured from the node's origin, so put it in the middle and allow for the half width.
	var slack := extent * 0.6
	mi.visibility_range_end = to + slack
	mi.visibility_range_end_margin = 25.0
	if from > 0.0:
		mi.visibility_range_begin = from + slack
		mi.visibility_range_begin_margin = 25.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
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
	parent.add_child(mi)


# ---------------------------------------------------------------- scanned models
func _load_models() -> void:
	for kind: String in MODELS:
		if FileAccess.file_exists(Data.resolve("props/%s.glb" % kind)):
			continue   # a mod replaces this kind with its own single model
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
		fm.surface_set_material(0, mat)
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
		var shade := lerpf(0.4, 1.05, depth) * rng.randf_range(0.85, 1.1)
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
static func _foliage(st: SurfaceTool, xf: Transform3D, cards: int, card: float, rng: RandomNumberGenerator) -> void:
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
		var light := clampf(0.5 + 0.65 * depth * depth + 0.4 * dir.y, 0.3, 1.5)
		var col := Color(light, light, light * 0.95)
		var shade_n := (n * 0.75 + Vector3.UP * 0.25).normalized()
		var corners := [[-1.0, -1.0, 0.0, 1.0], [1.0, -1.0, 1.0, 1.0], [1.0, 1.0, 1.0, 0.0], [-1.0, 1.0, 0.0, 0.0]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			var c: Array = corners[k]
			st.set_color(col)
			st.set_normal(shade_n)
			st.set_uv(Vector2(c[2], c[3]))
			st.add_vertex(p + side * (h * float(c[0])) + up * (h * float(c[1])))


static func _commit_plant(leaves: SurfaceTool, core: SurfaceTool, wood: SurfaceTool) -> ArrayMesh:
	var mesh := leaves.commit()
	mesh.surface_set_material(0, _foliage_material())
	core.commit(mesh)
	mesh.surface_set_material(1, _leaf_material())   # dark mass inside, so you cannot see through
	if wood != null:
		var bark := StandardMaterial3D.new()
		bark.albedo_texture = Tex.get_tex("pine_bark_diff")
		bark.albedo_color = Color(0.75, 0.68, 0.62)
		bark.normal_enabled = true
		bark.normal_texture = Tex.get_tex("pine_bark_nor")
		bark.uv1_triplanar = true
		bark.uv1_scale = Vector3(0.45, 0.45, 0.45)
		bark.vertex_color_use_as_albedo = true
		bark.roughness = 0.95
		wood.generate_normals()
		wood.commit(mesh)
		mesh.surface_set_material(2, bark)
	return mesh


## A dense coastal scrub bush about 1.2 m tall: two or three rounded masses of leaves.
static func _bush_mesh() -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := SurfaceTool.new()
	core.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dark := Color(0.05, 0.07, 0.03)
	for lobe: Array in [[Vector3(0, 0.5, 0), Vector3(1.0, 0.75, 0.95), 44], [Vector3(0.75, 0.38, 0.25), Vector3(0.7, 0.55, 0.7), 24], [Vector3(-0.5, 0.33, -0.55), Vector3(0.6, 0.48, 0.6), 18]]:
		var xf := Transform3D(Basis.IDENTITY.scaled(lobe[1]), lobe[0])
		_foliage(leaves, xf, lobe[2], 0.8, rng)
		_blob(core, Transform3D(xf.basis.scaled(Vector3.ONE * 0.7), xf.origin), dark, dark, 0.25, 5)
	return _commit_plant(leaves, core, null)


## A wind-shaped coastal pine: leaning trunk, a few limbs, flat layered crowns of foliage.
static func _tree_mesh() -> Mesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := SurfaceTool.new()
	core.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk: Array[Vector3] = [Vector3(0, -0.4, 0), Vector3(0.1, 2.2, 0.05), Vector3(0.5, 4.4, 0.1), Vector3(1.1, 6.4, 0.2)]
	_limb(wood, trunk, 0.36, 0.12)
	var crowns := [[Vector3(1.2, 4.9, 0.3), Vector3(3.0, 1.0, 2.6)], [Vector3(2.0, 6.1, -0.4), Vector3(2.5, 0.9, 2.2)],
		[Vector3(-0.2, 5.6, 1.5), Vector3(2.1, 0.85, 1.9)], [Vector3(1.5, 7.2, 0.4), Vector3(1.9, 0.9, 1.7)], [Vector3(-0.9, 4.5, -1.3), Vector3(1.6, 0.7, 1.5)]]
	var dark := Color(0.07, 0.10, 0.04)
	for c: Array in crowns:
		var centre: Vector3 = c[0]
		var xf := Transform3D(Basis.IDENTITY.scaled(c[1]), centre)
		_foliage(leaves, xf, int(60.0 * (c[1] as Vector3).x / 2.4), 1.4, rng)
		_blob(core, Transform3D(xf.basis.scaled(Vector3.ONE * 0.8), centre), dark, dark, 0.3, 40)
		# A limb from the trunk up into each crown.
		var from := trunk[2].lerp(trunk[1], clampf((5.4 - centre.y) * 0.5, 0.0, 1.0))
		_limb(wood, [from, from.lerp(centre, 0.55) + Vector3(0, 0.25, 0), centre - Vector3(0, 0.2, 0)], 0.13, 0.05)
	return _commit_plant(leaves, core, wood)


## A tapering tube through the given points. Each point gets one ring that both neighbouring
## sections share, so there are no cracks at the joints.
static func _limb(st: SurfaceTool, pts: Array, r0: float, r1: float) -> void:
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
				st.set_color(Color.WHITE)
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
	mesh.surface_set_material(0, m)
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
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, m)
	return mesh
