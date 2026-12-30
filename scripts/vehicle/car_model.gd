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
var _inside: Dictionary = {}    # name of a version -> depth_inside() of it, worked out once, see DentsAhead
var inside_asked: Dictionary = {}      # the versions for which that has been started ahead; for the main thread only
var _inside_lock := Mutex.new()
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


## depth_inside() of one version of the body. Several cars of a kind may ask at once, from other processor cores.
func inside_of(node: String, half_width: float, half_length: float) -> Array:
	_inside_lock.lock()
	if not _inside.has(node):
		_inside[node] = depth_inside(nodes[node], half_width, half_length, node == "driver")
	var out: Array = _inside[node]
	_inside_lock.unlock()
	return out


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


## Where something inside the car goes when its side is pressed in: at least as far as the metal in front of it, whatever
## the folds, so that it never comes through; less and less towards the other side, which stays where it is.
static func _pushed(p: Vector3, at: Vector3, dir: Vector3, depth: float, radius: float) -> Vector3:
	var way_in := dir.normalized()
	var far := (p - at).dot(way_in)
	var beside := (p - at) - way_in * far
	var k := 1.0 - sqrt(beside.length_squared() + pow(maxf(far, 0.0) * 0.5, 2.0)) / radius
	if k <= 0.0:
		return p
	return p + dir * (depth * k * k * (3.0 - 2.0 * k) * smoothstep(1.25, 0.6, far))


## Large flat pieces inside the car, the side of a bench for instance, have corners only at their ends, which a dent may
## miss: they go in whole, as far as the deepest of the places on them. Points at the same place stay together.
## Returns which points have been moved.
static func _push_large(v: PackedVector3Array, large: PackedInt32Array, d: Array) -> Dictionary:
	var at: Vector3 = d[0]
	var dir: Vector3 = d[1]
	var radius: float = d[3]
	var most := {}             # place -> how far, as a part of dir
	for t in range(0, large.size(), 3):
		var a := v[large[t]]
		var b := v[large[t + 1]]
		var c := v[large[t + 2]]
		if minf(a.z, minf(b.z, c.z)) > at.z + radius or maxf(a.z, maxf(b.z, c.z)) < at.z - radius:
			continue
		var steps := ceili(maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) / 0.08)
		var far := 0.0
		for i in steps + 1:
			for j in steps + 1 - i:
				var p := a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
				far = maxf(far, _pushed(p, at, dir, d[2], radius).distance_to(p))
		if far > 0.0:
			for p: Vector3 in [a, b, c]:
				most[p] = maxf(most.get(p, 0.0), far)
	var done := {}
	if not most.is_empty():
		var by := dir.normalized()
		for i in v.size():
			if most.has(v[i]):
				v[i] += by * float(most[v[i]])
				done[i] = true
	return done


const INSIDE_CELL := 0.05        # how finely the outside of a car is looked at to tell what lies inside
const INSIDE_HIGH := 60

## How far inside the car each point of a version lies: 0 on its skin or just behind it, 1 where there is metal well in
## front of it, seen from its side. Two lists for each surface, empty where all of it is skin: that of the points, and the
## corners of its large flat pieces along the car, whose middle goes nowhere by itself. `half_width` leaves out mirrors.
## `all`: these are things or people in the car, without any skin.
static func depth_inside(surfaces: Array, half_width: float, half_length: float, all := false) -> Array:
	var out: Array = []
	if all:
		for s: Array in surfaces:
			var whole := PackedFloat32Array()
			whole.resize((s[1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			whole.fill(1.0)
			out.append([whole, PackedInt32Array()])
		return out
	var long := ceili(half_length * 2.0 / INSIDE_CELL) + 1
	var skin: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]       # left, right: how far out the metal is; from above: how high
	for side in 3:
		skin[side].resize(long * INSIDE_HIGH)
	for s: Array in surfaces:
		var metal: bool = s[0] in ["paint", "bumper"]
		if not metal and not s[0] in ["glass", "window"]:
			continue
		var v: PackedVector3Array = s[1][Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = s[1][Mesh.ARRAY_INDEX]
		for t in range(0, ix.size(), 3):
			var a := v[ix[t]]
			var b := v[ix[t + 1]]
			var c := v[ix[t + 2]]
			# Points close enough together that none of the squares is passed over.
			var steps := maxi(ceili(maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) / INSIDE_CELL * 1.5), 1)
			for i in steps + 1:
				for j in steps + 1 - i:
					var p := a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
					if absf(p.x) > half_width:
						continue
					var row := clampi(int((p.z + half_length) / INSIDE_CELL), 0, long - 1) * INSIDE_HIGH
					var above := row + clampi(int(p.x / INSIDE_CELL + INSIDE_HIGH * 0.5), 0, INSIDE_HIGH - 1)
					skin[2][above] = maxf(skin[2][above], p.y)
					if metal:
						var side := 0 if p.x < 0.0 else 1
						var cell := row + clampi(int(p.y / INSIDE_CELL), 0, INSIDE_HIGH - 1)
						skin[side][cell] = maxf(skin[side][cell], absf(p.x))
	# At the windows the metal below them counts, and under the sills that above.
	for side in 2:
		for z in long:
			for y in range(1, INSIDE_HIGH):
				if skin[side][z * INSIDE_HIGH + y] == 0.0:
					skin[side][z * INSIDE_HIGH + y] = skin[side][z * INSIDE_HIGH + y - 1]
			for y in range(INSIDE_HIGH - 2, -1, -1):
				if skin[side][z * INSIDE_HIGH + y] == 0.0:
					skin[side][z * INSIDE_HIGH + y] = skin[side][z * INSIDE_HIGH + y + 1]
	for s: Array in surfaces:
		var within := PackedFloat32Array()
		var large := PackedInt32Array()
		if s[0] == "parts":
			var v: PackedVector3Array = s[1][Mesh.ARRAY_VERTEX]
			var ix: PackedInt32Array = s[1][Mesh.ARRAY_INDEX]
			within.resize(v.size())
			for i in v.size():
				within[i] = _behind(v[i], skin, half_length, long)
			for t in range(0, ix.size(), 3):
				var a := v[ix[t]]
				var b := v[ix[t + 1]]
				var c := v[ix[t + 2]]
				var size := maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a)))
				if size < 0.2 or maxf(a.x, maxf(b.x, c.x)) - minf(a.x, minf(b.x, c.x)) > 0.25:
					continue
				# The ends may lie in a wheel arch, with nothing in front of them: the middle counts too.
				if maxf(_behind((a + b + c) / 3.0, skin, half_length, long), maxf(_behind((a + b) * 0.5, skin, half_length, long), maxf(_behind((b + c) * 0.5, skin, half_length, long), _behind((c + a) * 0.5, skin, half_length, long)))) > 0.5:
					large.append_array([ix[t], ix[t + 1], ix[t + 2]])
		out.append([within, large])
	return out


static func _behind(p: Vector3, skin: Array[PackedFloat32Array], half_length: float, long: int) -> float:
	var row := clampi(int((p.z + half_length) / INSIDE_CELL), 0, long - 1) * INSIDE_HIGH
	var side := skin[0 if p.x < 0.0 else 1][row + clampi(int(p.y / INSIDE_CELL), 0, INSIDE_HIGH - 1)]
	var top := skin[2][row + clampi(int(p.x / INSIDE_CELL + INSIDE_HIGH * 0.5), 0, INSIDE_HIGH - 1)]
	# What is seen from above, of the nose and of the tail is skin too, however far from the sides.
	return smoothstep(0.015, 0.05, side - absf(p.x)) * smoothstep(0.03, 0.08, top - p.y) * smoothstep(0.15, 0.4, half_length - absf(p.z))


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
## `inner` says for each surface how far inside each of its points lies, see depth_inside(); without it all are skin.
static func press(surfaces: Array, dents: Array, inner: Array = []) -> PackedInt32Array:
	var moved := PackedInt32Array()
	var gone := {}                # place of a plate -> how it goes with each of the dents
	for n_surface in surfaces.size():
		var s: Array = surfaces[n_surface]
		var arrays: Array = s[1]
		var within: PackedFloat32Array = inner[n_surface][0] if n_surface < inner.size() else PackedFloat32Array()
		var large: PackedInt32Array = inner[n_surface][1] if n_surface < inner.size() else PackedInt32Array()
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
			var sideways := not within.is_empty() and absf(dir.x) > 0.5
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
			# (packed arrays go to a function by reference, so v itself changes)
			var skip: Dictionary = _push_large(v, large, d) if sideways and not large.is_empty() else {}
			any = 1 if not skip.is_empty() else any
			for i in v.size():
				var p := v[i]
				if skip.has(i):
					continue
				if p.z <= z0 or p.z >= z1:
					continue
				if sideways and within[i] > 0.0:       # squeezed, not folded: it keeps the way it faces
					v[i] = pressed(p, at, dir, depth, radius).lerp(_pushed(p, at, dir, depth, radius), within[i])
					any = 1 if v[i] != p else any
					continue
				if p.distance_squared_to(at) >= r2:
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
