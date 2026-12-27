class_name CarModel
extends RefCounted
## A car's modelled body: body.glb and look.json in the car's folder, both written by tools/carbuilder.
## The file holds the nodes body, wheel_f, wheel_r and hub_f, hub_r (what turns with the steering but does
## not spin), each of them again with _1 and _2 at the end, for use further away. The name of a surface's
## material says what it is: paint, glass, lens, lamp, fog, tail, reverse, amber_l, amber_r, plate_f, plate_r;
## "parts" is everything else, coloured by its corners. A model is read once and shared by all who show it.
## Lamps that fold away are a node of their own, popup, drawn as they lie when shut; "popup" in look.json has the
## hinge's height and place along the car, and by how many degrees they rise.

var facts: Dictionary = {}
var nodes: Dictionary = {}      # node name -> Array of [material name, the arrays of the surface]
var table: Texture2D            # how rough (green) and how metallic (blue) the parts are, looked up with their UV
var _meshes: Dictionary = {}
var _shadows: Dictionary = {}
var _spare: Dictionary = {}     # meshes made ahead for the one car that will have them to itself

static var _known: Dictionary = {}


## The model in a file, or null if there is none, or none of this kind (see MODDING.md).
static func read(path: String) -> CarModel:
	if not _known.has(path):
		var m: CarModel = CarModel.new()
		_known[path] = m if m._load(path) else null
	return _known[path]


## The same for another processor core, which hands over what it has read with know(). All that takes time in
## showing the car is done here too.
static func from_file(path: String) -> CarModel:
	var m: CarModel = CarModel.new()
	if not m._load(path):
		return null
	for node: String in m.nodes:
		m.mesh(node)
		if node.begins_with("body") or node.begins_with("popup"):
			m._spare[node] = build(m.nodes[node])
	for node: String in ["body_1", "popup_1" if m.nodes.has("popup_1") else "popup"]:
		if m.nodes.has(node):
			m._spare[node + " shade"] = build(m.shadow_shape(node))
	return m


static func know(path: String, m: CarModel) -> void:
	if not _known.has(path):
		_known[path] = m


static func is_known(path: String) -> bool:
	return _known.has(path)


static func forget(path: String) -> void:
	_known.erase(path)


func _load(path: String) -> bool:
	var sheet := path.get_base_dir().path_join("look.json")
	if not FileAccess.file_exists(path) or not FileAccess.file_exists(sheet):
		return false
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(sheet))
	if not said is Dictionary:
		push_warning("CarModel: cannot read %s" % sheet)
		return false
	facts = said
	_sort_out(sheet)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_warning("CarModel: cannot read %s" % path)
		return false
	var meshes := state.get_meshes()
	for node: GLTFNode in state.get_nodes():
		if node.mesh < 0:
			continue
		var from := (meshes[node.mesh] as GLTFMesh).mesh
		var out: Array = []
		for s in from.get_surface_count():
			var mat := from.get_surface_material(s) as StandardMaterial3D
			var key := mat.resource_name if mat != null else "parts"
			if key == "parts" and table == null and mat != null:
				table = mat.roughness_texture
			var all := from.get_surface_arrays(s)
			var arrays: Array = []
			arrays.resize(Mesh.ARRAY_MAX)
			for k: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
				arrays[k] = all[k]
			out.append([key, arrays])
		nodes[String(node.original_name if node.original_name != "" else node.resource_name)] = out
	if table == null:
		table = CarVisual._flat_table(0.6, 0.0)
	return nodes.has("body")


## Leaves out of look.json what is not what it should be, so that the usual values stand in for it.
func _sort_out(sheet: String) -> void:
	var wrong: Array = []
	for key: String in ["nose", "tail", "half_width", "half_width_mirrors", "height"]:
		if facts.has(key) and not _is_number(facts[key]):
			wrong.append(key)
	for key: String in ["headlights", "plate_front", "plate_rear", "plate_size", "plate_size_front", "real"]:
		if facts.has(key) and not (facts[key] is Array and (facts[key] as Array).size() >= (2 if key.begins_with("plate_size") else 3) and (facts[key] as Array).all(_is_number)):
			wrong.append(key)
	if facts.has("wheels"):
		if not facts["wheels"] is Dictionary:
			wrong.append("wheels")
		else:
			for key: String in (facts["wheels"] as Dictionary).keys():
				if not _is_number(facts["wheels"][key]):
					push_warning("CarModel: wheels, %s in %s is not a number, ignored" % [key, sheet])
					(facts["wheels"] as Dictionary).erase(key)
	if facts.has("popup") and not (facts["popup"] is Array and (facts["popup"] as Array).size() == 3 and (facts["popup"] as Array).all(_is_number)):
		wrong.append("popup")
	if facts.has("fog_colour") and not Color.html_is_valid(str(facts["fog_colour"])):
		wrong.append("fog_colour")
	for key: String in wrong:
		push_warning("CarModel: %s in %s is not what it should be, ignored" % [key, sheet])
		facts.erase(key)


static func _is_number(v: Variant) -> bool:
	return v is float or v is int


## The undamaged mesh of a node, shared.
func mesh(node: String) -> ArrayMesh:
	if not _meshes.has(node):
		_meshes[node] = build(nodes[node])
	return _meshes[node]


## A mesh of a node, or of the shape that throws its shadow, for one car alone: dents are pressed into it.
func own_mesh(node: String, shade := false) -> ArrayMesh:
	var key := node + (" shade" if shade else "")
	if _spare.has(key):
		var made: ArrayMesh = _spare[key]
		_spare.erase(key)
		return made
	return build(shadow_shape(node) if shade else nodes[node])


## All that throws a shadow in a node, as one surface, slimmer than the car by so much all round.
func shadow_shape(node: String, slimmer := 0.007) -> Array:
	if not _shadows.has(node):
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var ix := PackedInt32Array()
		for s: Array in nodes[node]:
			if s[0] == "glass" or s[0] == "lens":
				continue
			var first := verts.size()
			var v: PackedVector3Array = s[1][Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = s[1][Mesh.ARRAY_NORMAL]
			for i in v.size():
				verts.append(v[i] - n[i] * slimmer)
			normals.append_array(n)
			for i: int in s[1][Mesh.ARRAY_INDEX]:
				ix.append(first + i)
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = ix
		_shadows[node] = [["shade", arrays]]
	return _shadows[node]


static func build(surfaces: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s: Array in surfaces:
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, s[1])
	return out


## A place from look.json, three numbers.
func place(key: String, fallback: Vector3) -> Vector3:
	var a: Variant = facts.get(key)
	return Vector3(a[0], a[1], a[2]) if a is Array and (a as Array).size() >= 3 else fallback


# ---------------------------------------------------------------- dents
## Where a point of the body goes when something is pressed into it: a soft hollow with folds in it, the
## same for every part at the same place, so that nothing tears.
static func pressed(p: Vector3, at: Vector3, dir: Vector3, depth: float, radius: float) -> Vector3:
	var dist := p.distance_to(at)
	if dist >= radius:
		return p
	var k := 1.0 - dist / radius
	k = k * k * (3.0 - 2.0 * k)
	var fold := absf(sin(p.x * 5.3 + p.y * 9.7 + p.z * 6.1)) * 0.65 + absf(sin(p.y * 12.1 - p.z * 8.3 + p.x * 4.9)) * 0.35
	return p + dir * (depth * k * (0.55 + 0.45 * fold)) + Vector3(0.0, (fold - 0.6) * depth * 0.25 * k, 0.0)


## How a number plate with its middle here goes with a dent: as one stiff piece, turned and pushed in, and lying on
## what is crumpled.
static func _plate_moved(middle: Vector3, d: Array) -> Transform3D:
	var side := Vector3(0.2, 0.0, 0.0)
	var a := pressed(middle + side, d[0], d[1], d[2], d[3])
	var b := pressed(middle - side, d[0], d[1], d[2], d[3])
	var c := pressed(middle, d[0], d[1], d[2], d[3])
	var to := (a + b) * 0.5
	if to.distance_to(middle) + c.distance_to(middle) < 0.001:
		return Transform3D.IDENTITY
	var out := signf(middle.z)
	var turn := Basis(Quaternion(side.normalized(), (a - b).normalized()))
	# As far out as what lies furthest out behind it.
	var normal := turn.z * out
	var most := 0.0
	for i in range(-6, 7):
		for j in range(-2, 3):
			var p := middle + Vector3(i * 0.045, j * 0.03, 0.0)
			most = maxf(most, (pressed(p, d[0], d[1], d[2], d[3]) - to).dot(normal))
	to += normal * (most + 0.004)
	return Transform3D(turn, to - turn * middle)


## Which points of a surface are the corners of the plate at a place: of the plate, 52 by 11.2 cm, and of the frame behind it.
static func corners_of_plate(v: PackedVector3Array, place: Vector3) -> PackedInt32Array:
	var found := PackedInt32Array()
	for i in v.size():
		if absf(v[i].z - place.z) < 0.012:
			var x := absf(v[i].x - place.x)
			var y := absf(v[i].y - place.y)
			if (absf(x - 0.26) < 0.002 and absf(y - 0.056) < 0.002) or (absf(x - 0.267) < 0.002 and absf(y - 0.063) < 0.002):
				found.append(i)
	return found


## The way a stiff surface has gone from one set of points to another.
static func way(before: PackedVector3Array, now: PackedVector3Array) -> Transform3D:
	var far := 0
	var off := 0
	for i in before.size():
		if before[i].distance_to(before[0]) > before[far].distance_to(before[0]):
			far = i
	var line := (before[far] - before[0]).normalized()
	for i in before.size():
		if (before[i] - before[0]).cross(line).length() > (before[off] - before[0]).cross(line).length():
			off = i
	var frames: Array[Transform3D] = []
	for v: PackedVector3Array in [before, now]:
		var x := (v[far] - v[0]).normalized()
		var z := x.cross(v[off] - v[0]).normalized()
		frames.append(Transform3D(Basis(x, z.cross(x), z), v[0]))
	return frames[1] * frames[0].affine_inverse()


## Presses dents into surfaces ([name, arrays] as in `nodes`), giving new arrays where something moved.
## Returns for each surface whether it did. May run on another thread.
## A surface that has number plates among other things says so with two more entries: its points before any damage,
## and where the plates are. They go in one piece, as plates on their own do. A plate's face, its frame and its writing may
## be parts of several surfaces: all of them go the way of the plate's own middle.
static func press(surfaces: Array, dents: Array) -> PackedInt32Array:
	var moved := PackedInt32Array()
	var gone := {}                # place of a plate -> how it goes with each of the dents
	for s: Array in surfaces:
		var arrays: Array = s[1]
		# Copies: packed arrays are shared, and these belong to every car of the kind.
		var v: PackedVector3Array = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		var nm: PackedVector3Array = (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array).duplicate()
		var any := 0
		var plates: Array[PackedInt32Array] = []
		for place: Vector3 in (s[3] if s.size() > 3 else []):
			plates.append(corners_of_plate(s[2], place))
			if plates.back().size() >= 4 and not gone.has(place):
				var before := PackedVector3Array()
				var now := PackedVector3Array()
				for i in plates.back():
					before.append(s[2][i])
					now.append(v[i])
				var middle := way(before, now) * place
				gone[place] = []
				for d: Array in dents:
					gone[place].append(_plate_moved(middle, d))
					middle = gone[place].back() * middle
		for n_dent in dents.size():
			var d: Array = dents[n_dent]
			var at: Vector3 = d[0]
			var dir: Vector3 = d[1]
			var depth: float = d[2]
			var radius: float = d[3]
			var z0 := at.z - radius
			var z1 := at.z + radius
			var r2 := radius * radius
			if String(s[0]).begins_with("plate"):
				var middle := Vector3.ZERO
				for p in v:
					middle += p / v.size()
				var go := _plate_moved(middle, d)
				if go != Transform3D.IDENTITY:
					any = 1
					for i in v.size():
						v[i] = go * v[i]
						nm[i] = go.basis * nm[i]
				continue
			var going: Array = []
			for n_plate in plates.size():
				var of_plate := plates[n_plate]
				var here := PackedVector3Array()
				var ways := PackedVector3Array()
				for i in of_plate:
					here.append(v[i])
					ways.append(nm[i])
				if here.size() >= 4:
					going.append([of_plate, here, ways, gone[s[3][n_plate]][n_dent]])
			for i in v.size():
				var p := v[i]
				if p.z <= z0 or p.z >= z1 or p.distance_squared_to(at) >= r2:
					continue
				var q := pressed(p, at, dir, depth, radius)
				var n := nm[i]
				var t := n.cross(Vector3.UP if absf(n.y) < 0.8 else Vector3.RIGHT).normalized() * 0.01
				var b := n.cross(t)
				var turned := (pressed(p + t, at, dir, depth, radius) - q).cross(pressed(p + b, at, dir, depth, radius) - q)
				v[i] = q
				if turned.dot(n) != 0.0:
					nm[i] = turned.normalized() * signf(turned.dot(n))
				any = 1
			for g: Array in going:
				var go: Transform3D = g[3]
				for k in (g[0] as PackedInt32Array).size():
					v[g[0][k]] = go * (g[1][k] as Vector3)
					nm[g[0][k]] = go.basis * (g[2][k] as Vector3)
				any = 1 if go != Transform3D.IDENTITY else any
		if any == 1:
			arrays[Mesh.ARRAY_VERTEX] = v
			arrays[Mesh.ARRAY_NORMAL] = nm
		moved.append(any)
	return moved


## The bytes of a surface's points and normals as the graphics card keeps them: places first, then
## a normal and a tangent for each. The engine keeps a tangent even where none was given; nothing on the
## cars has a normal map, so what it says does not matter.
static func packed(arrays: Array) -> PackedByteArray:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var nm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var out := v.to_byte_array()
	var at := out.size()
	out.resize(at + v.size() * 8)
	for i in nm.size():
		var o := nm[i].octahedron_encode()
		out.encode_u16(at, int(clampf(o.x * 65535.0, 0.0, 65535.0)))
		out.encode_u16(at + 2, int(clampf(o.y * 65535.0, 0.0, 65535.0)))
		out.encode_u32(at + 4, 0x7fff7fff)
		at += 8
	return out
