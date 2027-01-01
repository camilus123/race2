class_name TreeModels
extends RefCounted
## The trees that tools/plantbuilder/build_trees.py grows: loads them from data/trees/ and makes of each the meshes
## it is drawn with. What data/trees/trees.json says of a tree:
##   file, kind     its model, and the kind of tree it is
##   row            its place in the sheet with the pictures of trees far off
##   full_to, pace, grow   how twigs get fewer with distance, see shaders/tree_leaves.gdshaderinc
##   picture_from   how many of its heights away the picture takes over
##   meshes         for each mesh: how many heights away it starts, and how many triangles of leaves and bark it has
##   shade          the same for the shape that throws the shadow, with the share of twigs it keeps
##   thin           how much light its leaves let through; thin_far: for the picture, where bright gaps have run together
##   pale           how much lighter its picture is drawn than it was taken
##   leaf           the colour of its leaves, times that of the pictures of twigs
##   sky_deep       how much darker the sky's light gets inside its crown: 0 not at all; deep_far: in the picture, whose dots mix deep and open spots
##   edge           how solid a dot of the picture has to be to be drawn: higher makes the picture's crown thinner
##   lets           how much more light its crown lets through than the other trees', once it shades itself
##                  (crown_lets() in shaders/tree_light.gdshaderinc): the model and the picture, then for each what comes from above, then for each what one
##                  sees more of with the light behind one
##   bend           how far it leans in the wind, in radians (sway_bend in shaders/tree_sway.gdshaderinc)
##   wide           how much wider than tall one unit of the model is drawn; 1 if it is not there
##   broad          its pictures lie four beside each other in two rows, each twice as wide as others' and half as high
##   boughs         how much its boughs bob on it, 1 as the first trees did (sway_boughs there). Both are set so that the crown
##                  moves as far at the usual wind as it did before there were these trees
##   outline        for the three heights the pictures were taken from: how wide the card is at each cut, from the foot up
##   bark           what its trunk looks like
## And of all of them: `sway`, how they move (shaders/tree_sway.gdshaderinc; with `metres` each `bend` is
## in metres, for trees of every size), and `shade_to`.

const FOLDER := "trees"
const MOST := 16                # models, as in shaders/tree_far.gdshader
const CUTS := 8                 # parts of a picture's card, one above the other
const ALONE_LETS := 0.05        # without the shadow of its twigs a model close by was a little too dark under a high sun, next to its picture
const CARD_FAR := 0.10          # the engine's measure for the card's lighter shape: from about 150 m on 1920 dots across, further on more
const BAND := 26.0              # metres over which model and picture take turns: half a second at 200 km/h
const BAND_DOTS := 9.0          # the same where no upscaler melts the dots of that together: seen for less long
const SHADE_TO := 1.4           # heights away to which the shadow comes from twigs; from there the picture throws it
const SHADE_BAND := 18.0

static var _known := {}

var folder := FOLDER             # of data: that of a track's own trees, see at()

var info: Dictionary
var trees: Array = []           # of info, in the order of their rows
var near: Array = []            # for each tree its meshes, the fullest first
var starts: Array[PackedFloat32Array] = []     # and how many heights away each of those starts
var shade: Array[Mesh] = []
var far_material: ShaderMaterial
var far_shade_material: ShaderMaterial
var road_shade_material: ShaderMaterial      # the same for the trees whose shadow falls on the road, which is seen from farther off
var mirror_material: ShaderMaterial     # what puddles show of the trees, see Mirror
var card: ArrayMesh
var card_shade: ArrayMesh
var _pictures := {}             # file -> its texture
const PICTURES := ["twigs.dds", "twigs_relief.dds", "far.dds", "far_relief.dds"]
static var _reading := {}       # file -> the task that reads it
static var _read := {}          # file -> what it has read
static var _lock := Mutex.new()
var twigs: Texture2D
var twigs_relief: Texture2D
var materials: Array[ShaderMaterial] = []
var _band := BAND
var by_leaves := false            # they change from model to picture leaf by leaf: see change_by_leaves()
var sway := {}                  # of the set: haste, rock and needles as in shaders/tree_sway.gdshaderinc, where they are not as there
var twigs_to := SHADE_TO        # heights away to which the shadow of these trees comes from twigs
var shade_to := SHADE_TO        # the same, or almost 0: no twig throws a shadow


## The folder of a set of trees: "" for those of Vršič, or the name of one inside theirs.
static func at(which: String) -> String:
	return FOLDER if which == "" else FOLDER.path_join(which)


static func exists(which := "") -> bool:
	return FileAccess.file_exists(Data.resolve(at(which) + "/trees.json"))


## Starts reading the models and pictures on the worker threads, so that load_all() finds them ready.
static func begin(which := "") -> void:
	var from := at(which)
	if _known.has(from) or not _reading.is_empty() or not exists(which) or DisplayServer.get_name() == "headless":
		return
	for file: String in PICTURES:
		var path := from.path_join(file)
		_reading[path] = WorkerThreadPool.add_task(func() -> void: _put(path, _image(path)))
	for t: Dictionary in Data.load_json(from + "/trees.json")["trees"]:
		var path := from.path_join(t["file"])
		_reading[path] = WorkerThreadPool.add_task(func() -> void: _put(path, _parts(t, path)))


static func _put(file: String, what: Variant) -> void:
	_lock.lock()
	_read[file] = what
	_lock.unlock()


## What begin() has read, or null if it was not asked to.
static func _ready_made(file: String) -> Variant:
	if not _reading.has(file):
		return null
	WorkerThreadPool.wait_for_task_completion(_reading[file])
	_reading.erase(file)
	_lock.lock()
	var what: Variant = _read.get(file)
	_read.erase(file)
	_lock.unlock()
	return what


## Everything ready to draw. Kept, as reading it takes a tenth of a second.
static func load_all(which := "") -> TreeModels:
	var from := at(which)
	if not _known.has(from):
		var m := TreeModels.new()
		m.folder = from
		m._load()
		_known[from] = m
	return _known[from]


func _load() -> void:
	info = Data.load_json(folder + "/trees.json")
	twigs_to = float(info.get("shade_to", SHADE_TO))
	shade_to = twigs_to
	sway = info.get("sway", {})
	trees = info["trees"]
	twigs = picture("twigs.dds")
	twigs_relief = picture("twigs_relief.dds")
	for t: Dictionary in trees:
		var read: Variant = _ready_made(folder.path_join(t["file"]))
		var parts: Array = read if read is Array else _parts(t, folder.path_join(t["file"]))
		var own: Array = []
		var from := PackedFloat32Array()
		var mats: Array = [_leaves(t, twigs, twigs_relief), _bark(t)]
		for level: Dictionary in t["meshes"]:
			own.append(_mesh(parts[own.size()], mats))
			from.append(float(level["starts"]))
		near.append(own)
		starts.append(from)
		var dark: Array = [_shade(t, twigs, false), _shade(t, twigs, true)]
		shade.append(_mesh(parts[-1], dark))
	far_material = _far("far.dds", "far_relief.dds", "")
	far_shade_material = _far("far.dds", "far_relief.dds", "#define SHADE")
	road_shade_material = far_shade_material.duplicate()
	road_shade_material.set_shader_parameter("knows_length", true)
	mirror_material = _far("far.dds", "far_relief.dds", "#define MIRROR")
	mirror_material.set_shader_parameter("shown_to", Mirror.TREES_TO)
	mirror_material.set_shader_parameter("band_to", Mirror.TREES_END)
	Mirror.trees = mirror_material
	card = _card(far_material)
	card_shade = _card(far_shade_material)


## Without shadows, or with a shadow map too coarse for twigs, the picture throws the shadow from the start and the
## crown shades itself. Cells that are there already have to begin() again after this.
func set_twig_shadows(on: bool) -> void:
	shade_to = twigs_to if on else 0.01
	for m: ShaderMaterial in materials + [far_material, far_shade_material, road_shade_material]:
		m.set_shader_parameter("shade_from", shade_to)
		if m.get_shader_parameter("fixed_keep") != null:
			m.set_shader_parameter("picture_from", shade_to)
		if m.has_meta("lets"):
			m.set_shader_parameter("lets_more", (m.get_meta("lets") as Vector3) + Vector3(0.0, 0.0 if on else ALONE_LETS, 0.0))


## Metres over which model and picture take turns.
func set_band(wide: float) -> void:
	if wide == _band:
		return
	_band = wide
	for m: ShaderMaterial in materials + [far_material]:
		if m.get_shader_parameter("fixed_keep") == null:         # not for what throws the shadows
			m.set_shader_parameter("picture_band", wide)


## From now on models give way to their pictures twig by twig and leaf by leaf, not by a pattern of dots.
func change_by_leaves() -> void:
	by_leaves = true
	for m: ShaderMaterial in materials + [far_material]:
		if m.get_shader_parameter("fixed_keep") == null:         # not for what throws the shadows
			m.set_shader_parameter("by_leaves", 1.0)
	set_band(BAND)


func picture(file: String) -> Texture2D:
	if _pictures.has(file):             # several materials show the same ones
		return _pictures[file]
	var path := folder.path_join(file)
	var img: Image = _ready_made(path)
	if img == null:
		img = _image(path)
	_pictures[file] = null if img == null else ImageTexture.create_from_image(img)
	return _pictures[file]


static func _image(file: String) -> Image:
	var img := Image.new()
	if img.load_dds_from_buffer(FileAccess.get_file_as_bytes(Data.resolve(file))) != OK:
		push_error("TreeModels: cannot read %s" % file)
		return null
	return img


## The surfaces of all a model's meshes, and last those of what throws its shadow: [leaves, bark] each, or null.
static func _parts(t: Dictionary, path: String) -> Array:
	var arrays := _arrays(Data.resolve(path))
	return ((t["meshes"] as Array) + [t["shade"]]).map(func(level: Dictionary) -> Array: return _part(arrays, int(level["leaves"]), int(level["bark"])))


## The two surfaces of a model, as arrays.
static func _arrays(path: String) -> Array:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_error("TreeModels: cannot read %s" % path)
		return []
	var mesh: ImporterMesh = state.meshes[0].mesh
	return [mesh.get_surface_arrays(0), mesh.get_surface_arrays(1)]


## The first so many triangles of leaves and bark: they are sorted by rank.
static func _part(arrays: Array, leaves: int, bark: int) -> Array:
	var out := [null, null]
	for k in 2:
		var many: int = [leaves, bark][k] * 3
		if many == 0:
			continue
		var a: Array = (arrays[k] as Array).duplicate()
		var index := (a[Mesh.ARRAY_INDEX] as PackedInt32Array).slice(0, many)
		var corners := 0
		for i in index:
			corners = maxi(corners, i + 1)
		for c in a.size():
			if a[c] != null and c != Mesh.ARRAY_INDEX:
				a[c] = a[c].slice(0, corners * (a[c].size() / (arrays[k][Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
		a[Mesh.ARRAY_INDEX] = index
		a[Mesh.ARRAY_TEX_UV2] = null
		out[k] = a
	return out


static func _mesh(part: Array, mats: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for k in 2:
		if part[k] != null:
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part[k], [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mats[k])
	return mesh


static var _shaders := {}

static func _shader(file: String, kind := "") -> Shader:
	if not _shaders.has(file + kind):
		var s: Shader = load("res://shaders/%s.gdshader" % file)
		if kind != "":
			var own := Shader.new()
			own.code = s.code.replace("//KIND", kind)
			s = own
		_shaders[file + kind] = s
	return _shaders[file + kind]


func _material(t: Dictionary, shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	for p: Array in [["full_to", t["full_to"]], ["fewer_by", t["pace"]], ["sway_bend", t["bend"]], ["sway_boughs", t.get("boughs", 1.0)], ["picture_from", t["picture_from"]], ["picture_band", BAND], ["shade_from", twigs_to], ["shade_band", SHADE_BAND]]:
		m.set_shader_parameter(p[0], p[1])
	materials.append(m)
	return _sways(m)


func _sways(m: ShaderMaterial) -> ShaderMaterial:
	for what: String in sway:
		m.set_shader_parameter("sway_" + what, sway[what])
	return m


func _leaves(t: Dictionary, twigs: Texture2D, relief: Texture2D) -> ShaderMaterial:
	var m := _material(t, _shader("tree_leaves"))
	m.set_shader_parameter("twigs", twigs)
	m.set_shader_parameter("twigs_plain", twigs)
	m.set_shader_parameter("twigs_relief", relief)
	m.set_shader_parameter("grow", t["grow"])
	m.set_shader_parameter("thin", t["thin"])
	m.set_shader_parameter("leaf_colour", _leaf(t))
	m.set_shader_parameter("sky_deep", t.get("sky_deep", 1.0))
	var lets: Array = t.get("lets", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	m.set_meta("lets", Vector3(lets[0], lets[2], lets[4]))
	m.set_shader_parameter("lets_more", m.get_meta("lets"))
	m.set_shader_parameter("crown_form", _form(t))
	return m


static func _leaf(t: Dictionary) -> Vector3:
	var c: Array = t.get("leaf", [1.0, 1.0, 1.0])
	return Vector3(c[0], c[1], c[2])


## At what height its leaves begin, in heights of the tree.
static func _leaves_from(t: Dictionary) -> float:
	var wide: Array = t.get("widest", [])
	var most := 0.0
	for w: float in wide:
		most = maxf(most, w)
	for k in wide.size():
		if float(wide[k]) > most * 0.35:
			return float(k) / wide.size()
	return 0.0


## The round body that way_through() in shaders/tree_light.gdshaderinc takes the crown for: the curve that fits its
## outline best, without the bare trunk below.
static func _form(t: Dictionary) -> Vector3:
	var wide: Array = (t.get("outline", [[], []]) as Array)[1]
	var most := 0.0
	for w: float in wide:
		most = maxf(most, w)
	if most <= 0.0:
		return Vector3(0.04, -0.04, 0.0)
	var a := Basis.from_scale(Vector3.ZERO)
	var b := Vector3.ZERO
	for k in wide.size():
		if float(wide[k]) > most * 0.45 or k > CUTS / 2:
			var y := float(k) / CUTS
			var row := Vector3(1.0, y, y * y)
			b += row * pow(float(wide[k]) * 0.26 * 0.9, 2.0)        # the outline has a little room round it
			a = Basis(a.x + row * row.x, a.y + row * row.y, a.z + row * row.z)
	return a.inverse() * b


func _bark(t: Dictionary) -> ShaderMaterial:
	var m := _material(t, _shader("tree_bark"))
	Tex.bind(m, {"bark": "pine_bark_diff", "bark_relief": "pine_bark_nor", "patches": "noise_mix"})
	m.set_shader_parameter("crown_form", _form(t))
	m.set_shader_parameter("crown_from", _leaves_from(t))
	var b: Dictionary = t["bark"]
	m.set_shader_parameter("bark_tint", Vector3(b["tint"][0], b["tint"][1], b["tint"][2]))
	m.set_shader_parameter("bark_rough", b["rough"])
	m.set_shader_parameter("bark_patches", b["patches"])
	for what: String in ["streaks", "peel", "moss", "foot", "open"]:
		m.set_shader_parameter("bark_" + what, b.get(what, 0.0))
	return m


func _shade(t: Dictionary, twigs: Texture2D, bark: bool) -> ShaderMaterial:
	var m := _material(t, _shader("tree_shadow"))
	m.set_shader_parameter("twigs", twigs)
	m.set_shader_parameter("has_leaves", not bark)
	m.set_shader_parameter("grow", 0.0 if bark else t["grow"])      # trunk and boughs throw a shadow as wide as they are
	m.set_shader_parameter("fixed_keep", t["shade"]["keep"])
	m.set_shader_parameter("picture_from", twigs_to)
	m.set_shader_parameter("picture_band", SHADE_BAND)
	return m


## The same number for every model there may be, as the picture's shader wants it.
static func for_all(v: float) -> PackedFloat32Array:
	var list := PackedFloat32Array()
	list.resize(MOST)
	list.fill(v)
	return list


func _far(colour: String, relief: String, kind: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if trees.any(func(t: Dictionary) -> bool: return t.has("broad")):
		kind += "\n#define BROAD"
	if info.get("deep_turn", false):
		kind += "\n#define DEEP_TURN"
	m.shader = _shader("tree_far", kind)
	m.set_shader_parameter("picture", picture(colour))
	m.set_shader_parameter("relief", picture(relief))
	var broad := for_all(0.0)
	var each := {}                  # one number for every model there may be
	for what: String in ["picture_from", "bends", "bobs", "thins", "edges", "pales", "dense", "froms"]:
		each[what] = for_all(0.0)
	var forms := PackedVector3Array()
	forms.resize(MOST)
	var lets := PackedVector3Array()
	lets.resize(MOST)
	var leaves := PackedVector4Array()
	leaves.resize(MOST)
	for t: Dictionary in trees:
		for p: Array in [["picture_from", t["picture_from"]], ["bends", t["bend"]], ["bobs", t.get("boughs", 1.0)], ["thins", t["thin_far"]], ["edges", t.get("edge", 0.5)], ["pales", t.get("pale", 1.0)], ["dense", t.get("dense", 0.0)], ["froms", _leaves_from(t)]]:
			each[p[0]][int(t["row"])] = p[1]
		forms[int(t["row"])] = _form(t)
		broad[int(t["row"])] = 1.0 if t.get("broad", false) else 0.0
		var c := _leaf(t)
		leaves[int(t["row"])] = Vector4(c.x, c.y, c.z, t.get("deep_far", 1.0))
		var own: Array = t.get("lets", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		lets[int(t["row"])] = Vector3(own[1], own[3], own[5])
	var wide := PackedFloat32Array()
	for t: Dictionary in trees:
		for r: Array in t.get("outline", [[], [], []]):
			for k in CUTS + 1:
				wide.append(float(r[k]) if k < r.size() else 1.0)
	wide.resize(MOST * 3 * (CUTS + 1))
	m.set_shader_parameter("outline", wide)
	var sheet: Array = info.get("sheet", [1, trees.size()])
	m.set_shader_parameter("sheet", Vector2(sheet[0], sheet[1]))
	for what: String in each:
		m.set_shader_parameter(what, each[what])
	if kind.contains("BROAD"):
		m.set_shader_parameter("broad", broad)
	m.set_shader_parameter("lets", lets)
	m.set_shader_parameter("leaves", leaves)
	m.set_shader_parameter("crowns", forms)
	m.set_shader_parameter("picture_band", SHADE_BAND if kind.contains("SHADE") else BAND)
	m.set_shader_parameter("shade_band", SHADE_BAND)
	m.set_shader_parameter("shade_from", twigs_to)
	return _sways(m)


## A picture's card, cut across so that in the wind it bends in the curve the model does, and down its middle so that
## not all its boughs move alike.
static func _card(mat: Material) -> ArrayMesh:
	var at := PackedVector3Array()
	var up := PackedVector3Array()
	var uv := PackedVector2Array()
	var cut := PackedVector2Array()
	var tris := PackedInt32Array()
	for i in CUTS + 1:
		var y := float(i) / CUTS
		for k in 3:              # left, the trunk, right
			at.append(Vector3(-0.26 + 0.26 * k, y, 0))
			up.append(Vector3.UP)
			uv.append(Vector2(0.5 * k, 1.0 - y))
			cut.append(Vector2(i, 0))
			if i > 0 and k > 0:
				var b := i * 3 + k
				tris.append_array([b - 4, b - 3, b, b - 4, b, b - 1])
	# A batch further off than any bough is seen to move takes corners of its own, a third as many: every other cut and
	# no middle; and one that is very far off still fewer. UV2.y tells the shader how many cuts to both sides such a
	# corner speaks for: it is as wide as the widest of them.
	var lighter := {}
	for l: Array in [[2, CARD_FAR], [4, CARD_FAR * 4.0]]:
		var few := PackedInt32Array()
		for i in range(0, CUTS + 1, l[0]):
			var y := float(i) / CUTS
			for k in 2:
				at.append(Vector3(-0.26 + 0.52 * k, y, 0))
				up.append(Vector3.UP)
				uv.append(Vector2(k, 1.0 - y))
				cut.append(Vector2(i, l[0] - 1))
			if i > 0:
				var b := at.size() - 4
				few.append_array([b, b + 1, b + 3, b, b + 3, b + 2])
		lighter[l[1]] = few
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = at
	a[Mesh.ARRAY_NORMAL] = up
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = cut
	a[Mesh.ARRAY_INDEX] = tris
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lighter)
	mesh.surface_set_material(0, mat)
	return mesh


# ---------------------------------------------------------------- the sums of shaders/tree_detail.gdshaderinc
static func own_size(x: float, z: float) -> float:
	return 1.0 + 0.1 * sin(x * 2.31 + z * 3.17)


## Metres from the viewer to which there are models: as far as the tallest trees, 40 m, need them.
func reach(detail: float) -> float:
	var most := 0.0
	for t: Dictionary in trees:
		most = maxf(most, GrownCell.end(float(t["picture_from"]), BAND, 40.0))
	return metres(most, 40.0, 1.1, detail)


## Metres from the viewer to a tree's middle at which it is so many of its heights away.
static func metres(heights: float, tall: float, own: float, detail: float) -> float:
	return heights * tall * own / detail


## 1 for the view the trees were tuned for; more where they are smaller on the screen.
static func detail_for(fov: float, lines: float, fineness := 1.0) -> float:
	return tan(deg_to_rad(fov) * 0.5) / tan(deg_to_rad(31.0)) * 1440.0 / maxf(lines, 240.0) / fineness
