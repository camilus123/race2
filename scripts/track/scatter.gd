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
		var buf := PackedFloat32Array()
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
					s = lerpf(0.4, 2.6, vary * vary)
					squash = lerpf(0.5, 1.0, roll)
					y -= 0.25 * s
					col = Color(0.85 + vary * 0.25, 0.85 + vary * 0.22, 0.85 + vary * 0.2)
				"tuft":
					if ny < 0.74 or h < 2.0 or patch * 0.5 + roll < 0.35:
						continue
					s = lerpf(0.6, 1.5, vary)
					col = Color(0.8 + vary * 0.4, 0.8 + roll * 0.35, 0.7)
			var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * squash, s))
			var o := Vector3(x - origin.x, y, z - origin.z)
			buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z, col.r, col.g, col.b, 1.0])
		if not buf.is_empty():
			out[kind] = buf
	return out


func _normal_y(x: float, z: float) -> float:
	var e := raster.res
	return Vector3(raster.height_at(x - e, z) - raster.height_at(x + e, z), 2.0 * e,
			raster.height_at(x, z - e) - raster.height_at(x, z + e)).normalized().y


# ---------------------------------------------------------------- per chunk (main thread)
func finish_chunk(parent: Node3D, data: Dictionary, size: float) -> void:
	for kind: String in data:
		var buf: PackedFloat32Array = data[kind]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[kind]
		mm.instance_count = buf.size() / 16
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		# Ranges are measured from the middle of the chunk, so allow for its half width.
		mi.visibility_range_end = RANGE[kind] + size * 0.6
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.position = Vector3(0, 0, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows and kind != "tuft" \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Visibility ranges are measured from the node origin, so put it at the chunk centre.
		mi.position = Vector3(size * 0.5, 0, size * 0.5)
		var shift := -mi.position
		var lo := INF
		var hi := -INF
		for i in mm.instance_count:
			buf[i * 16 + 3] += shift.x
			buf[i * 16 + 11] += shift.z
			lo = minf(lo, buf[i * 16 + 7])
			hi = maxf(hi, buf[i * 16 + 7])
		mm.buffer = buf
		mm.custom_aabb = AABB(Vector3(-size * 0.5 - 8.0, lo - 3.0, -size * 0.5 - 8.0), Vector3(size + 16.0, hi - lo + 16.0, size + 16.0))
		parent.add_child(mi)


# ---------------------------------------------------------------- meshes
func _load_or_make(kind: String) -> Mesh:
	var path: String = Data.resolve("props/%s.glb" % kind)
	if FileAccess.file_exists(path):
		var mesh := ModelLoader.first_mesh(path)
		if mesh != null:
			return mesh
	match kind:
		"bush":
			return _blob_mesh(Color(0.26, 0.31, 0.15), Color(0.10, 0.13, 0.06), 1.0, 0.5, 5)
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


## A wind-shaped coastal conifer: leaning trunk with flat layered crowns.
static func _tree_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color(0.24, 0.19, 0.15)
	var sides := 7
	var rings := [[0.0, 0.34, 0.0], [2.2, 0.26, 0.25], [4.6, 0.2, 0.7], [6.6, 0.1, 1.2]]   # height, radius, lean
	for r in rings.size() - 1:
		for s in sides:
			var a0 := TAU * s / sides
			var a1 := TAU * (s + 1) / sides
			var quad: Array[Vector3] = []
			for pair: Array in [[r, a0], [r + 1, a0], [r + 1, a1], [r, a0], [r + 1, a1], [r, a1]]:
				var ring: Array = rings[pair[0]]
				quad.append(Vector3(cos(pair[1]) * ring[1] + ring[2], ring[0], sin(pair[1]) * ring[1]))
			for v in quad:
				st.set_color(bark)
				st.set_normal(Vector3(v.x, 0, v.z).normalized())
				st.add_vertex(v)
	var top := Color(0.17, 0.26, 0.13)
	var under := Color(0.06, 0.10, 0.05)
	var crowns := [[Vector3(0.9, 4.6, 0.2), Vector3(3.2, 0.9, 2.8)], [Vector3(1.6, 5.9, -0.3), Vector3(2.6, 0.8, 2.3)],
		[Vector3(0.2, 5.3, 1.2), Vector3(2.2, 0.75, 2.0)], [Vector3(1.4, 7.0, 0.3), Vector3(1.9, 0.8, 1.7)]]
	for i in crowns.size():
		_blob(st, Transform3D(Basis.IDENTITY.scaled(crowns[i][1]), crowns[i][0]), top, under, 0.3, 40 + i)
	var mesh := st.commit()
	mesh.surface_set_material(0, _leaf_material())
	return mesh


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
