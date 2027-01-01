class_name StreetGround
extends GroundBlocks
## The ground beside the road of a town track (streets.bin, written by tools/trackbuilder/ljubljana/build_streets.py):
## carriageways, kerbs, pavements, lawns and water as triangles, in pieces of 64 m that lie in holes of the near
## terrain. The same triangles are drawn and driven on.
##
## The file: "STRT", version, pieces, blocks; then, each as packed and plain size and zlib data:
##   for each piece its column and row, corners and triangles; the corners' places (x and z from the piece's
##   north-west corner, y the height); their normals; which surface each is of, and 1 where it is sheltered;
##   the triangles; the blocks of 16 m; and the height at every whole metre of each block.

const SIDE := 64.0
const RIM := 16.0                # the ground is cut finely in blocks of this size
const LAP := 0.03                # metres that the solid ground of a piece reaches over its rim
const PART := 300                # triangles made solid in one go; larger pieces are cut up, or a frame would wait for them
const TEXTURES := ["asphalt_04_diff", "asphalt_04_nor", "concrete_pavement_diff", "concrete_pavement_nor"]    # no other kind of track needs them
const NOT_NEEDED := ["asphalt_02_diff", "asphalt_02_nor", "asphalt_02_rough", "aerial_grass_rock_diff", "aerial_grass_rock_nor", "coast_sand_01_diff", "coast_sand_01_nor",
	"rock_face_03_diff", "rock_face_03_nor", "marble_cliff_05_diff", "marble_cliff_05_nor", "broken_wall_diff", "broken_wall_nor", "forest_leaves_02_diff", "noise_mix"]
const SEEN := 1250.0

var _head := PackedInt32Array()
var _places := PackedVector3Array()
var _normals := PackedVector3Array()
var _kinds := PackedVector2Array()
var _corners := PackedInt32Array()
var _starts := {}               # Vector2i -> [first corner, first index, corners, indices]


static func used(track: TrackData) -> bool:
	return track.info.has("streets")


static func open_streets(track: TrackData) -> StreetGround:
	var where: Dictionary = track.info["streets"]
	var path := Data.resolve(track.folder.path_join(String(where["file"])))
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "STRT" or f.get_32() != 1:
		push_error("StreetGround: cannot read %s" % path)
		return null
	var g := StreetGround.new()
	g.name = "StreetGround"
	g._raster = track.near
	var pieces := f.get_32()
	g.count = f.get_32()
	var parts: Array[PackedByteArray] = []
	for k in 7:
		var plain := f.get_32()
		var bytes := f.get_buffer(f.get_32()).decompress(plain, FileAccess.COMPRESSION_DEFLATE)
		if bytes.size() != plain:
			push_error("StreetGround: %s is damaged" % path)
			g.free()
			return null
		parts.append(bytes)
	g._head = parts[0].to_int32_array()
	g._places = parts[1].to_vector3_array()
	g._normals = parts[2].to_vector3_array()
	g._kinds = parts[3].to_vector2_array()
	g._corners = parts[4].to_int32_array()
	var at := 0
	var from := 0
	for k in pieces:
		var n := g._head[k * 4 + 2]
		var t := g._head[k * 4 + 3] * 3
		g._starts[Vector2i(g._head[k * 4], g._head[k * 4 + 1])] = [at, from, n, t]
		at += n
		from += t
	g.block = 16
	g.step = 1.0
	var r := track.near
	r.fine_cells = int(round(16.0 / r.res))
	r.fine_side = 17
	r.fine_step = 1.0
	r.fine_cols = (r.cols - 1) / r.fine_cells
	r.fine_index.resize(r.fine_cols * ((r.rows - 1) / r.fine_cells))
	r.fine_index.fill(-1)
	r.fine = parts[6].to_float32_array()
	var ids := parts[5].to_int32_array()
	for k in g.count:
		r.fine_index[ids[k * 2 + 1] * r.fine_cols + ids[k * 2]] = k
	return g


static func bind(m: ShaderMaterial, track: TrackData) -> void:
	Tex.bind(m, {"asphalt_d": "asphalt_04_diff", "asphalt_n": "asphalt_04_nor", "slab_d": "concrete_pavement_diff", "slab_n": "concrete_pavement_nor",
		"gravel_d": "gravel_floor_02_diff", "gravel_n": "gravel_floor_02_nor", "lawn_d": "leafy_grass_diff", "rough_d": "sparse_grass_diff",
		"ballast_d": "rocks_ground_01_diff", "ballast_n": "rocks_ground_01_nor", "concrete_d": "concrete_wall_008_diff", "concrete_n": "concrete_wall_008_nor"})
	CloseLook.bind(m, {"lawn_n": "sparse_grass_nor", "relief_tex": "road_relief", "worn_tex": "road_wear"})
	var where: Dictionary = track.info["streets"]
	if DisplayServer.get_name() == "headless":
		return
	var tint := Image.load_from_file(ProjectSettings.globalize_path(Data.resolve(track.folder.path_join(String(where["tint"])))))
	var kinds := Image.load_from_file(ProjectSettings.globalize_path(Data.resolve(track.folder.path_join(String(where["kinds"])))))
	kinds.convert(Image.FORMAT_R8)
	var grown := Image.load_from_file(ProjectSettings.globalize_path(Data.resolve(track.folder.path_join(String(where["grown"])))))
	grown.convert(Image.FORMAT_RG8)
	m.set_shader_parameter("grown_tex", ImageTexture.create_from_image(grown))
	var r := track.near
	m.set_shader_parameter("tint_tex", ImageTexture.create_from_image(tint))
	m.set_shader_parameter("tint_rect", Vector4(r.x - r.res * 0.5, r.z - r.res * 0.5, tint.get_width() * 4.0, tint.get_height() * 4.0))
	m.set_shader_parameter("kind_tex", ImageTexture.create_from_image(kinds))
	m.set_shader_parameter("kind_rect", Vector4(r.x - r.res * 0.5, r.z - r.res * 0.5, kinds.get_width() * 2.0, kinds.get_height() * 2.0))


## The paint, wear and roofs of the driven road (paint.bin and wear.png, written by build_paint.py).
static func bind_road(m: ShaderMaterial, track: TrackData) -> void:
	Tex.bind(m, {"asphalt_d": "asphalt_04_diff", "asphalt_n": "asphalt_04_nor", "slab_d": "concrete_pavement_diff"})
	if DisplayServer.get_name() == "headless":
		return
	var where: Dictionary = track.info["streets"]
	var path := Data.resolve(track.folder.path_join(String(where["paint"])))
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "PNT1":
		push_error("StreetGround: cannot read %s" % path)
		return
	var w := f.get_32()
	var h := f.get_32()
	f.get_32()                  # sizes of the second picture
	f.get_32()                  # metres
	var texel := f.get_float()
	var half := f.get_float()
	var row := f.get_float()
	var margin := f.get_float()
	var across := f.get_float()
	for name: String in ["paint_near", "paint_far"]:
		var plain := f.get_32()
		var bytes := f.get_buffer(f.get_32()).decompress(plain, FileAccess.COMPRESSION_DEFLATE)
		var img := Image.create_from_data(w, h, name == "paint_far", Image.FORMAT_RGTC_RG if name == "paint_far" else Image.FORMAT_RG8, bytes)
		m.set_shader_parameter(name, ImageTexture.create_from_image(img))
		w = roundi(w * texel / 0.2)           # the second picture has squares of 20 cm
		h = roundi(h * across / 0.2)
	m.set_shader_parameter("paint_across", across)
	var red: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]
	var bands: Array = where.get("red_rows", [])
	for i in mini(bands.size(), 2):
		red[i] = Vector4(bands[i][0], bands[i][1], bands[i][2], 0.0)
	m.set_shader_parameter("red_rows", red)
	m.set_shader_parameter("paint_rows", Vector4(row, margin, half, texel))
	var wear := Image.load_from_file(ProjectSettings.globalize_path(Data.resolve(track.folder.path_join(String(where["wear"])))))
	m.set_shader_parameter("wear_tex", ImageTexture.create_from_image(wear))


func show_with(material: ShaderMaterial) -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Four pieces are drawn as one: every one drawn by itself costs the processor time.
	var fours := {}
	for key: Vector2i in _starts:
		var four := Vector2i(key.x & ~1, key.y & ~1)
		if not fours.has(four):
			fours[four] = []
		fours[four].append(key)
	for four: Vector2i in fours:
		var places := PackedVector3Array()
		var normals := PackedVector3Array()
		var kinds := PackedVector2Array()
		var corners := PackedInt32Array()
		for key: Vector2i in fours[four]:
			var s: Array = _starts[key]
			var a: int = s[0]
			var before := places.size()
			var moved := Transform3D(Basis.IDENTITY, _corner(key) - _corner(four))
			places.append_array(moved * _places.slice(a, a + int(s[2])))
			normals.append_array(_normals.slice(a, a + int(s[2])))
			kinds.append_array(_kinds.slice(a, a + int(s[2])))
			var own := _corners.slice(int(s[1]), int(s[1]) + int(s[3]))
			if before > 0:
				for k in own.size():
					own[k] += before
			corners.append_array(own)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = places
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = kinds
		arrays[Mesh.ARRAY_INDEX] = corners
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		var mi := MeshInstance3D.new()
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mi.mesh = mesh
		mi.position = _corner(four)
		add_child(mi)
	_normals = PackedVector3Array()
	_kinds = PackedVector2Array()


func _corner(key: Vector2i) -> Vector3:
	return Vector3(_raster.x + key.x * SIDE, 0.0, _raster.z + key.y * SIDE)


func solids(piece: Vector2i, cells: int, at_once := false) -> Array:
	var out := []
	var across := int(cells * _raster.res / SIDE)
	for z in range(piece.y * across, (piece.y + 1) * across):
		for x in range(piece.x * across, (piece.x + 1) * across):
			var s: Variant = _starts.get(Vector2i(x, z))
			if s == null:
				continue
			var a: int = s[0]
			var from: int = s[1]
			var faces := PackedVector3Array()
			faces.resize(s[3])
			for k in int(s[3]):
				faces[k] = _places[a + _corners[from + k]]
			_lap(faces)
			var place := _corner(Vector2i(x, z))
			for part in ([faces] if at_once else _cut_up(faces)):
				out.append([place, part])
	return out


## The triangles in parts that lie together, each small enough to be made solid within a frame. Triangles
## along the cuts are in all the parts they touch, or a wheel's ray could fall between two.
func _cut_up(faces: PackedVector3Array) -> Array[PackedVector3Array]:
	var n := faces.size() / 3
	if n <= PART:
		return [faces]
	var middles := PackedVector2Array()
	middles.resize(n)
	for t in n:
		var m := faces[t * 3] + faces[t * 3 + 1] + faces[t * 3 + 2]
		middles[t] = Vector2(m.x, m.z)
	var all := PackedInt32Array(range(n))
	var open: Array[PackedInt32Array] = [all]
	var groups: Array[PackedInt32Array] = []
	while not open.is_empty():
		var g: PackedInt32Array = open.pop_back()
		if g.size() <= PART:
			groups.append(g)
			continue
		var low := Vector2.INF
		var high := -Vector2.INF
		for t in g:
			low = low.min(middles[t])
			high = high.max(middles[t])
		# Half of them on each side of a line across the longer way.
		var along := 0 if high.x - low.x > high.y - low.y else 1
		var places := PackedFloat32Array()
		places.resize(g.size())
		for k in g.size():
			places[k] = middles[g[k]][along]
		places.sort()
		var line := places[places.size() / 2]
		var one := PackedInt32Array()
		var other := PackedInt32Array()
		for t in g:
			if middles[t][along] < line:
				one.append(t)
			else:
				other.append(t)
		if one.is_empty():              # all on one spot
			groups.append(g)
			continue
		open.append(one)
		open.append(other)
	# Who is at each corner, to the centimetre; a triangle goes to all the parts that one of its corners is in.
	var of := PackedInt32Array()
	of.resize(n)
	for p in groups.size():
		for t in groups[p]:
			of[t] = p
	var at := {}                    # corner -> the part there, or the parts where they are several
	var names: Array[Vector3i] = []
	names.resize(n * 3)
	for k in n * 3:
		var corner := Vector3i((faces[k] * 100.0).round())
		names[k] = corner
		var there: Variant = at.get(corner)
		var p := of[k / 3]
		if there == null:
			at[corner] = p
		elif there is int:
			if there != p:
				at[corner] = PackedInt32Array([there, p])
		elif not (there as PackedInt32Array).has(p):
			at[corner] = (there as PackedInt32Array) + PackedInt32Array([p])
	for t in n:
		var guests := PackedInt32Array()
		for e in 3:
			var there: Variant = at[names[t * 3 + e]]
			if there is PackedInt32Array:
				for p: int in there:
					if p != of[t] and not guests.has(p):
						guests.append(p)
		for p in guests:
			groups[p].append(t)
	var parts: Array[PackedVector3Array] = []
	for g in groups:
		var part := PackedVector3Array()
		part.resize(g.size() * 3)
		var k := 0
		for t in g:
			part[k] = faces[t * 3]
			part[k + 1] = faces[t * 3 + 1]
			part[k + 2] = faces[t * 3 + 2]
			k += 3
		parts.append(part)
	return parts


## Makes the ground of a piece reach a little beyond its rim, or a wheel's ray could fall between two pieces that only touch.
func _lap(faces: PackedVector3Array) -> void:
	var rim := {}                   # edges along the lines of the 16 m blocks that only one triangle has: ends, the third corner
	for k in range(0, faces.size(), 3):
		for e in 3:
			var a := faces[k + e]
			var b := faces[k + (e + 1) % 3]
			var line := -1
			if absf(a.x - b.x) < 0.001 and absf(a.x - roundf(a.x / RIM) * RIM) < 0.001:
				line = 0
			elif absf(a.z - b.z) < 0.001 and absf(a.z - roundf(a.z / RIM) * RIM) < 0.001:
				line = 2
			if line < 0:
				continue
			var key := [a, b] if (a.x + a.z < b.x + b.z) else [b, a]
			if rim.has(key):
				rim[key] = null
			else:
				rim[key] = [a, b, faces[k + (e + 2) % 3], line]
	for made: Variant in rim.values():
		if made == null:
			continue
		var a: Vector3 = made[0]
		var b: Vector3 = made[1]
		var c: Vector3 = made[2]
		var n := (b - a).cross(c - a).normalized()
		if absf(n.y) < 0.3:
			continue
		var out := Vector3.ZERO
		out[made[3]] = signf(a[made[3]] - c[made[3]]) * LAP
		out.y = -(n.x * out.x + n.z * out.z) / n.y       # on in the triangle's own plane
		faces.append_array([a, a + out, b + out, a, b + out, b])


func solid(made: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.collision_layer = 1 | Breakables.GROUND
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(made[1])
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	body.position = made[0]
	return body
