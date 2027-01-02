class_name Forest
extends Node3D
## The plants of a track with a cover map: every tree where the laser scan and the aerial photo saw it, dwarf
## pine, grass and flowers where the map has them. Trees far off are pictures of the same models and reach
## over the whole near terrain, so the forest is closed on the slopes across the valley too.

const PIECE := 256.0            # metres, of the tree file and of the batches of far trees
const CELL := 64.0              # of the batches of everything near
const FULL := 46.0              # metres to which trees are drawn in full
const LIGHT := 150.0            # and then in a lighter version, before the pictures take over
const TREES_TO: Array[float] = [1300.0, 2200.0, 3400.0, 3400.0]     # by the plants setting
const SCRUB_KINDS := 2
const SCRUB_FULL := 30.0
const SCRUB_HALF := 95.0       # from here on half as many, and wider: it is only a few pixels each
const SCRUB_STEP := 2.0         # metres between the places a dwarf pine may stand
const SCRUB_STEEP := 0.40       # how much of upright the ground may lean and still carry one (1 is a wall; this is 53 degrees)
const SCRUB_TO := 380.0
const BUSH_TO := 200.0          # bushes and young spruces are lower and stand among trees
const GRASS_FULL := 11.0        # metres to which a tuft has all its blades
const GRASS_BESIDE := 3.0        # more places for a tuft on a square metre beside the road, where one looks at it
const GRASS_TO := 62.0
const GRASS_SHARE: Array[float] = [0.3, 0.6, 1.0, 1.25]
const SOLID_WITHIN := 60.0      # metres from the road within which trunks stop a car
const TRUNK_CLEAR := 1.5        # metres from the road's edge no trunk stands within
# Around a trunk's foot, for one unit of width: as far out as the thickest of them, see PlantModels.
const FOOT_RING: Array[Vector2] = [Vector2(0.0165, 0), Vector2(0.0117, 0.0117), Vector2(0, 0.0165), Vector2(-0.0117, 0.0117),
		Vector2(-0.0165, 0), Vector2(-0.0117, -0.0117), Vector2(0, -0.0165), Vector2(0.0117, -0.0117)]
const LAYERS := {"trees": LIGHT + 12.0, "scrub": SCRUB_TO, "grass": GRASS_TO}
const CARD_CUTS := 3            # parts the picture of a tree is cut into, one above the other
const COLUMNS := 8              # of the sheet with the pictures of the trees
const GROWN_YOUNG := 13.0       # metres up to which a tree is the young one of its kind
const GROWN_SHADE_TO: Array[float] = [90.0, 110.0, 130.0, 140.0]     # metres to which their pictures throw shadows, by the plants setting
# Trees whose shadow falls on the road or beside it throw it as far as the sun's shadows reach: see _fall_on_road().
const SHADE_BESIDE := 30.0       # metres beside the road's edge that count with it
const SHADE_LENGTH := 160.0     # metres from the road within which a tree is asked
const SHADE_STEP := 8.0         # metres of road between the places that are looked at
const LOWEST_SUN := 4.0         # degrees; below that whole slopes lie in the shade
const GROWN_SHADE_FADE := 20.0  # half of the stretch before that in which they end
const GROWN_FINE: Array[float] = [0.8, 0.88, 0.94, 1.0]       # and how finely the trees near by are drawn

var cover: GroundCover
var plants := 2                 # the plants setting, 0 to 3
var twig_shadows := true       # the shadow map is fine enough for them
var tree_count := 0
var _track: TrackData
var _raster: TerrainRaster
var _origin := Vector2.ZERO
var _bytes := PackedByteArray()
var _nx := 0
var _nz := 0
var _kinds: Array = []
var _beside := {}               # Vector2i of 16 m -> true near the road
var _trees := {}                # Vector2i piece -> PackedFloat32Array, 16 numbers a tree, in world coordinates
var _clear_of := {}             # Vector2i of 8 m -> Array of [x, z, half width, lowest and highest metre no branch may be at]
var _lock := Mutex.new()
var _job := -1
var _was_kept := false
var first := {}                 # [layer, cell] -> what grows there, kept from an earlier start for the first prime()
var keep_first := false         # whether the next prime() shall leave its cells in `first`
var _far: Array = []             # for each piece its trees as pictures, until they are put up
var _cards: Array[MultiMeshInstance3D] = []
var _card_mat: ShaderMaterial   # null while every tree is one of TreeModels
var _place_kept: Array = []
var _kept_shades: Array = []     # where it is kept which trees throw their shadow on the road, and that
var _shades_kept := false
var _models := {}               # name -> Mesh
var _cells := {}                # layer -> {Vector2i: Array of nodes}
var _busy := {}                 # [layer, cell] -> true
var _queue := []                # [layer, cell] still to be started, the nearest first
var _old := []                  # [layer, cell] to let go of
static var other_cores := not OS.get_cmdline_user_args().has("--one-core")     # off: looking is done on the main core, to compare
const PUT_UP := 350             # microseconds a frame spent putting up what has grown
const JUMP := 30.0              # metres in a frame: the picture is from somewhere else now, and its trees cannot wait for the next one
var _done: Array = []           # [layer, cell, its nodes, _round and _detail_round when it was begun]
var _to_put: Array = []         # nodes that are ready and wait to be put into the world
var _next_put := 0
var _round := 0                 # goes up when what is being worked out is of no use any more
var _detail_round := 0          # the same for how finely the trees are drawn
var _looking := -1              # the task that looks which cells are due and which are done with. While it runs _cells and _busy stay as they are
var _found: Array = []          # and what it found: [due, done with]
var _nearing := -1              # the task of _look_near(). While it runs the cells in _cells["grown"] are its own
var _near_round := -1           # _detail_round when it was last done: all trees start anew after a change, so that is not put off either
var _scenario: RID
var _tasks: Array[int] = []
var _looked := Vector3(INF, 0, 0)
var grown_name := ""            # "" while no tree is drawn by TreeModels: see _grown_setup()
var _grown: TreeModels
var _ready_to_draw := false     # after setup()
var _grown_rows := {}           # kind -> {what: row}
var _grown_far: Array = []
var _grown_shades: Array[MultiMeshInstance3D] = []
var _grown_road: Array = []      # for each piece those of its trees whose shadow falls on the road
var _road_shades: Array[MultiMeshInstance3D] = []
var _sun_reach := 0.0            # metres to which the sun throws shadows
var _open_sky := 1.0             # 1: it throws clear ones, 0: the sky is closed
var _road_reach := -1.0
var _sun_at := PackedFloat32Array()      # for each degree round about how steeply light falls from there, 0 where none ever does
var _road_near := {}             # Vector2i of SHADE_LENGTH -> places on the road
var _detail := 1.0
var _lines := 0.0
var _viewer := Vector3.ZERO
var _fov := 62.0


static func open(track: TrackData, ground: GroundCover) -> Forest:
	if ground == null or not ground.info.has("trees"):
		return null
	var f := Forest.new()
	f.name = "Forest"
	f.cover = ground
	f._track = track
	f._raster = track.near
	f._origin = Vector2(track.near.x, track.near.z)
	f._kinds = ground.info["trees"]["kinds"]
	f._bytes = FileAccess.get_file_as_bytes(Data.resolve(track.folder.path_join(String(ground.info["trees"]["file"]))))
	if f._bytes.size() < 16 or f._bytes.slice(0, 4).get_string_from_ascii() != "TREE" or f._bytes.decode_u32(4) != 1:
		push_error("Forest: the tree file of %s cannot be read" % track.id)
		return null
	f._nx = f._bytes.decode_u32(8)
	f._nz = f._bytes.decode_u32(12)
	for i in range(0, track.count(), track.steps(8.0)):
		var c := Vector2i((Vector2(track.points[i].x, track.points[i].z) / 16.0).floor())
		var n := int(SOLID_WITHIN / 16.0)
		for x in range(-n, n + 1):
			for y in range(-n, n + 1):
				f._beside[c + Vector2i(x, y)] = true
	f._grown_setup()
	for layer: String in f._layers():
		f._cells[layer] = {}
	f._keep_clear()
	return f


## The trees that tools/plantbuilder/build_trees.py makes stand where the track's cover.trees.grown is true, and with
## them the plants of LowPlants. --grown-trees=off shows those there were before.
func _grown_setup() -> void:
	var asked := "on"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grown-trees="):
			asked = a.get_slice("=", 1)
		if a.begins_with("--grown-without="):         # for measuring what each part costs: near, shade, far, farshade, or a name in _models
			GrownCell.without = a.get_slice("=", 1).split(",")
	if asked == "off" or not (cover.info["trees"] as Dictionary).get("grown", false) or DisplayServer.get_name() == "headless" or not TreeModels.exists():
		return
	grown_name = "_grown"
	_grown = TreeModels.load_all()
	for t: Dictionary in _grown.trees:
		_grown_rows[t["name"]] = int(t["row"])
	_fov = 90.0
	for m: Dictionary in Data.load_json("cameras/default.json").get("modes", []):
		_fov = minf(_fov, float(m.get("fov", 62.0)))


## Which of them a tree is, or -1. `t`: its 16 numbers from `i` on.
func _grown_row(t: PackedFloat32Array, i: int) -> int:
	if _grown == null:
		return -1
	var n := int(t[i + 15] * 16.0 + 0.5)
	match _kinds[n / 4]:
		"spruce":
			var bare := (n >> 1 & 1) == 1         # its boughs begin higher up, and the road may count on that: see crown()
			if t[i + 5] < GROWN_YOUNG and (not bare or room(t[i + 3], t[i + 11], t[i + 7], t[i + 5], Vector2(t[i], t[i + 8]).length(), "spruce", 0) >= 1.0):
				return _grown_rows["spruce_young"]
			return _grown_rows["spruce_old" if bare else "spruce_full"]
		"beech":
			return _grown_rows[["beech_young", "beech_young_b", "beech_young_c", "beech_young"][n & 3] if t[i + 5] < GROWN_YOUNG else "beech_tall" if (n >> 1 & 1) == 1 else "beech"]
		"larch":
			return _grown_rows["larch_young" if t[i + 5] < GROWN_YOUNG else "larch_old" if (n >> 1 & 1) == 1 else "larch"]
	return -1


func _layers() -> Dictionary:
	if _grown == null:
		return LAYERS
	var all := LAYERS.duplicate()
	all["grown"] = _grown.reach(_detail)
	return all


## How finely they are drawn follows the height of the picture and the plants setting. The wider view at speed is
## left out on purpose: no tree shall change because the car gets faster.
func _set_detail(anyway := false) -> void:
	var lines := float(get_viewport().size.y) if is_inside_tree() else 1440.0
	var want := TreeModels.detail_for(_fov, lines, GROWN_FINE[plants])
	if absf(want / _detail - 1.0) < 0.02 and _lines > 0.0 and not anyway:
		return
	_join_near()
	_lines = lines
	_detail = want
	_detail_round += 1
	RenderingServer.global_shader_parameter_set("tree_detail", _detail)
	for cell: Vector2i in _cells.get("grown", {}):
		for n: RefCounted in _cells["grown"][cell]:
			(n as GrownCell).clear()
			(n as GrownCell).begin(_detail)
	_looked.x = INF


## The cells with models near by get what they need for the viewer's next few metres: the ones that waited longest
## first, as many a frame as it takes to be round in time, and at once those for which it is time. Done on another core,
## so a tree has it one frame later, for which RESERVE has room.
func _look_near() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var from := cam.global_position
	var step := from.distance_to(_viewer)
	_viewer = from
	if other_cores and step < JUMP and _near_round == _detail_round:
		_nearing = WorkerThreadPool.add_task(_serve_near.bind(from, step), true, "trees near by")
		return
	var t0 := Perf.begin()
	_serve_near(from, step)
	_near_round = _detail_round
	Perf.end("trees near by", t0)


func _serve_near(from: Vector3, step: float) -> void:
	var due: Array = []
	for cell: Vector2i in _cells["grown"]:
		for c: GrownCell in _cells["grown"][cell]:
			var gone := c.seen_from.distance_to(from)
			if not gone < GrownCell.STEP:
				due.append([gone, c])
	due.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var most := maxi(1, ceili((_cells["grown"] as Dictionary).size() * step / (GrownCell.RESERVE - GrownCell.STEP) * 1.5))
	for i in due.size():
		if i < most or not float(due[i][0]) < GrownCell.RESERVE - 3.0:
			(due[i][1] as GrownCell).look(from)


func _join_near() -> void:
	if _nearing >= 0:
		var t0 := Perf.begin()
		WorkerThreadPool.wait_for_task_completion(_nearing)
		_nearing = -1
		Perf.end("waiting for the trees", t0)


## Moves the dots of the crossfades every frame where something averages over frames, so that they melt into an even
## mix; without that they stand still, and the stretch where they are seen is a short one.
func _move_dots() -> void:
	var how := get_viewport().scaling_3d_mode
	var melts: bool = how != Viewport.SCALING_3D_MODE_BILINEAR and how != Viewport.SCALING_3D_MODE_FSR and (how != Viewport.SCALING_3D_MODE_FSR2 or get_viewport().scaling_3d_scale < 1.0)
	RenderingServer.global_shader_parameter_set("dither_turn", fposmod((Engine.get_process_frames() % 1024) * 0.6180339887, 1.0) if melts else 0.0)
	if _grown != null:
		_grown.set_band(TreeModels.BAND if melts or _grown.by_leaves else TreeModels.BAND_DOTS)


## Notes the room over the road with its rails and posts, the gates, the barrier at the end and the second
## bridge, for no branch to grow into.
func _keep_clear() -> void:
	const RAILS := 1.0          # metres beside the road that rails and posts take
	for i in range(0, _track.count(), _track.steps(3.0)):
		_reserve(_track.points[i], _track.width_at(i) * 0.5 + RAILS, 5.2)
	for d: float in [_track.start_dist, _track.finish_dist] + _track.checkpoints:
		var i := _track.index_at(d)
		_reserve(_track.points[i], _track.width_at(i) * 0.5 + 2.2, 7.5)
	var last := _track.count() - 2
	var right := _track.tangent(last).cross(Vector3.UP).normalized()
	for k in range(-6, 7):
		_reserve(_track.points[last] + right * (_track.road_width * 0.5 + 8.0) * k / 6.0, 1.6, 4.0)
	var file := String(_track.info.get("places", ""))
	if file != "":
		for b: Dictionary in Data.load_json(_track.folder.path_join(file)).get("bridges", []):
			var y := _track.points[_track.index_at(float(b["level_at_m"][0]))].y
			var from := Vector3(b["from"][0], y, b["from"][1])
			var to := Vector3(b["to"][0], y, b["to"][1])
			var n := int(ceil(from.distance_to(to) / 3.0))
			for k in n + 1:
				_reserve(from.lerp(to, float(k) / n), float(b["width"]) * 0.5 + 0.5, 4.5)


func _reserve(p: Vector3, half: float, tall: float) -> void:
	var c := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
	if not _clear_of.has(c):
		_clear_of[c] = []
	(_clear_of[c] as Array).append([p.x, p.z, half, p.y - 1.5, p.y + tall])


## Half the width of a tree one unit tall and wide, between two heights: the outermost tips of its boughs.
static func crown(kind: String, variant: int, from: float, to: float) -> float:
	var foot: float = {"spruce": [0.03, 0.12], "larch": [0.16, 0.10], "beech": [0.14, 0.18]}[kind][variant]
	if to < foot or from > 1.0:
		return 0.02
	from = maxf(from, foot)
	if kind == "beech":
		return 0.27 if to > 0.24 else 0.19
	return (0.200 if kind == "spruce" else 0.215) * pow(1.0 - (from - foot) / (1.0 - foot), 0.72) + 0.02


## How much of its width a tree may keep where it stands: 1 all of it, 0 it cannot stand there.
func room(x: float, z: float, y: float, tall: float, wide: float, kind: String, variant: int) -> float:
	var share := 1.0
	var c := Vector2i(floori(x / 8.0), floori(z / 8.0))
	for cx in range(c.x - 2, c.x + 3):
		for cz in range(c.y - 2, c.y + 3):
			var list: Variant = _clear_of.get(Vector2i(cx, cz))
			if list == null:
				continue
			for q: Array in list:
				var gap := Vector2(x - float(q[0]), z - float(q[1])).length() - float(q[2])
				if gap > 9.0 or float(q[4]) < y or float(q[3]) > y + tall:
					continue
				if gap <= 0.0:
					return 0.0
				share = minf(share, gap / (crown(kind, variant, (float(q[3]) - y) / tall, (float(q[4]) - y) / tall) * wide))
	return share


## Works out all trees on worker threads. Call once the ground has its final shape.
func begin() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var files: Array = ["track.json", cover.info["trees"]["file"], _track.info["terrain_near"]["file"], _track.info.get("ground", {}).get("file", "track.json"), _track.info.get("places", "track.json")]
	_place_kept = _track.kept("trees", files, [get_script(), GroundCover, Places, RoadBuilder])
	var known: Variant = TrackData.load_kept(_place_kept)
	if known is Dictionary and (known as Dictionary).size() == _nx * _nz:
		_trees = known
		_was_kept = true
		for piece: Vector2i in _trees:
			tree_count += (_trees[piece] as PackedFloat32Array).size() / 16
	_far.resize(_nx * _nz)
	_grown_far.resize(_nx * _nz)
	_grown_road.resize(_nx * _nz)
	var kept_shades: Array = _track.kept("shades", files, [get_script(), GroundCover, Places, RoadBuilder, SkyEnv], SHADE_BESIDE)
	var falls: Variant = TrackData.load_kept(kept_shades) if _grown != null else null
	if not (falls is Dictionary and _was_kept):
		falls = {}
		_look_at_sun()
	else:
		_shades_kept = true
	_kept_shades = [kept_shades, falls]
	_job = WorkerThreadPool.add_group_task(func(i: int) -> void:
		var piece := Vector2i(i % _nx, i / _nx)
		var t := trees_of(piece)
		if not t.is_empty():
			var old := t
			var new := PackedFloat32Array()
			var road := PackedFloat32Array()
			var rest := PackedFloat32Array()
			if _grown != null:
				old = PackedFloat32Array()
				_lock.lock()
				var on_road: PackedFloat32Array = falls.get(piece, PackedFloat32Array())
				_lock.unlock()
				if on_road.size() != t.size() / 16:
					on_road = _fall_on_road(t)
					_lock.lock()
					falls[piece] = on_road
					_lock.unlock()
				for k in range(0, t.size(), 16):
					var row := _grown_row(t, k)
					var one := t.slice(k, k + 16)
					if row < 0:
						old.append_array(one)
					else:
						one[15] = row / 16.0
						new.append_array(one)
						if on_road[k / 16] > 0.0:
							one[12] = on_road[k / 16]            # for tree_far.gdshader in the place of the tint
							road.append_array(one)
						else:
							rest.append_array(one)
			var made: Variant = null if old.is_empty() else _centred(old, _middle(piece))
			var grown: Variant = null if new.is_empty() else _centred(new, _middle(piece))
			var dark: Array = [null if rest.is_empty() else _centred(rest, _middle(piece)), null if road.is_empty() else _centred(road, _middle(piece))]
			_lock.lock()
			_far[i] = made
			_grown_far[i] = grown
			_grown_road[i] = dark
			_lock.unlock(), _nx * _nz, 6)


## The trees of a piece of terrain: transform (4 by 3 numbers), tint, and in the last number which picture.
func trees_of(piece: Vector2i) -> PackedFloat32Array:
	_lock.lock()
	var known: Variant = _trees.get(piece)
	_lock.unlock()
	if known != null:
		return known
	var out := PackedFloat32Array()
	if piece.x >= 0 and piece.y >= 0 and piece.x < _nx and piece.y < _nz:
		var at := 16 + (piece.y * _nx + piece.x) * 4
		var a := _bytes.decode_u32(at)
		var b := _bytes.decode_u32(at + 4)
		var base := 16 + (_nx * _nz + 1) * 4
		out.resize((b - a) * 16)
		var k := 0
		var x0 := _origin.x + piece.x * PIECE
		var z0 := _origin.y + piece.y * PIECE
		for i in range(a, b):
			var p := base + i * 6
			var x := x0 + _bytes.decode_u16(p) / 256.0
			var z := z0 + _bytes.decode_u16(p + 2) / 256.0
			if cover.road_gap(x, z) < TRUNK_CLEAR or cover.taken_at(x, z):
				continue
			var tall := _bytes[p + 4] * 0.2
			var kind := _bytes[p + 5] & 7
			var own := _bytes[p + 5] >> 3
			var mix := (i * 7919 + own * 31) % 1000 / 1000.0       # another number of its own
			var wide := tall * lerpf(0.82, 1.22, mix) * (1.25 if tall < 9.0 else 1.0)
			var y := _raster.height_at(x, z) - 0.004 * tall
			if _beside.has(Vector2i(floori(x / 16.0), floori(z / 16.0))):
				# Trees by the road grow narrow, down to a point; those with still less room are not there.
				var share := room(x, z, y, tall, wide, _kinds[kind], own & 1)
				if share < 0.5:
					continue
				wide *= minf(share, 1.0)
			# The trunk ends 0.03 of its height down: that end lies in the ground all round, downhill too.
			var low := y
			for v in FOOT_RING:
				low = minf(low, _raster.height_at(x + v.x * wide, z + v.y * wide))
			y = minf(y, low + (0.03 * tall - 0.15))
			var yaw := own * 0.2 + mix * 5.0
			var c := cos(yaw) * wide
			var s := sin(yaw) * wide
			out[k] = c; out[k + 1] = 0.0; out[k + 2] = s; out[k + 3] = x
			out[k + 4] = 0.0; out[k + 5] = tall; out[k + 6] = 0.0; out[k + 7] = y
			out[k + 8] = -s; out[k + 9] = 0.0; out[k + 10] = c; out[k + 11] = z
			var light := 0.82 + 0.36 * own / 31.0
			out[k + 12] = light * (0.94 + 0.16 * mix); out[k + 13] = light; out[k + 14] = light * (1.06 - 0.16 * mix)
			out[k + 15] = (kind * 4 + (own & 1) * 2 + (own >> 1 & 1)) / 16.0
			k += 16
		out.resize(k)
	_lock.lock()
	if not _trees.has(piece):           # another thread may have been as quick
		tree_count += out.size() / 16
	_trees[piece] = out
	_lock.unlock()
	return out


## Trunks beside the road a car cannot pass, as Scatter wants them: x, y, z in the piece, radius, height.
func solids(piece: Vector2i, origin: Vector3) -> PackedFloat32Array:
	var t := trees_of(piece)
	var out := PackedFloat32Array()
	for i in range(0, t.size(), 16):
		if _beside.has(Vector2i((Vector2(t[i + 3], t[i + 11]) / 16.0).floor())):
			out.append_array([t[i + 3] - origin.x, t[i + 7] + 1.1, t[i + 11] - origin.z, clampf(0.0100 * t[i + 5], 0.12, 0.38), 3.0])
	return out


# ---------------------------------------------------------------- what is drawn
func setup(swap_radius: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var bends := {"spruce": 0.14, "larch": 0.17, "beech": 0.15}      # see sway_bend in tree_sway.gdshaderinc
	for k in _kinds.size() if _grown == null else 0:
		var kind: String = _kinds[k]
		for v in 2:
			for fine: bool in [true, false]:
				var mat := _material(bends[kind], 0.0, 0.0 if fine else FULL, FULL if fine else LIGHT, 4.0, 4.0 if fine else 6.0, "TREE")
				var mesh: ArrayMesh
				match kind:
					"spruce": mesh = PlantModels.spruce(v, fine, mat)
					"larch": mesh = PlantModels.larch(v, fine, mat)
					_: mesh = PlantModels.beech(v, fine, mat)
				_models["%d%s" % [k * 2 + v, "" if fine else "-"]] = mesh
			_models["%d#" % (k * 2 + v)] = PlantModels.shade(kind, v, _shade_material(bends[kind], true))
	var pine: Array = [] if _grown != null else [_material(0.12, 0.5, SCRUB_HALF, SCRUB_TO - 60.0, 14.0, 55.0, "PUFFS"),
			_material(0.12, 0.5, SCRUB_FULL, SCRUB_HALF, 7.0, 14.0, "PUFFS"), _material(0.12, 0.5, 0.0, SCRUB_FULL, 0.0, 7.0, "PUFFS")]
	if _grown != null:
		_low_models()
	for v in (SCRUB_KINDS if _grown == null else 0):
		_models["pine%d" % v] = PlantModels.dwarf_pine(v, 2, pine[2])
		_models["pine%d-" % v] = PlantModels.dwarf_pine(v, 1, pine[1])
		_models["pine%d#" % v] = PlantModels.pine_shade(v, _shade_material(0.12))
	if _grown == null:
		_models["pine~"] = PlantModels.dwarf_pine(0, 0, pine[0])
	for g: Array in [] if _grown != null else [["grass", PlantModels.Pic.GRASS], ["flowers", PlantModels.Pic.FLOWERS], ["tall", PlantModels.Pic.TALL]]:
		_models[g[0]] = PlantModels.tuft(g[1], _material(1.4, 0.3, 0.0, GRASS_TO - 16.0, 0.0, 15.0))

	var quad: ArrayMesh = _old_card(swap_radius, bends) if _grown == null else null
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1
		if not _was_kept:
			TrackData.keep(_place_kept, _trees)
		if _grown != null and not _shades_kept:
			TrackData.keep(_kept_shades[0], _kept_shades[1])
		_kept_shades = []
		_road_near = {}
	for i in _far.size():
		if _far[i] != null:
			_cards.append(_batch(quad, _far[i], _middle(Vector2i(i % _nx, i / _nx)), PIECE, 45.0, false))
	_far.clear()
	for i in _grown_far.size():
		if _grown_far[i] != null:
			var middle := _middle(Vector2i(i % _nx, i / _nx))
			if not GrownCell.without.has("far"):
				_cards.append(_batch(_grown.card, _grown_far[i], middle, PIECE, 45.0, false))
				_mirrored(_cards[-1])
			if not GrownCell.without.has("farshade"):
				var dark: Array = _grown_road[i]
				if dark[0] != null:
					_grown_shades.append(_batch(_grown.card_shade, dark[0], middle, PIECE, 45.0, true))
				if dark[1] != null:
					_road_shades.append(_batch(_grown.card_shade, dark[1], middle, PIECE, 45.0, true))
					_road_shades[-1].material_override = _grown.road_shade_material
	_grown_far.clear()
	_grown_road.clear()
	if _grown != null:
		_grown.far_material.set_shader_parameter("swap_radius", swap_radius)
		for m: ShaderMaterial in [_grown.far_shade_material, _grown.road_shade_material]:
			m.set_shader_parameter("swap_radius", swap_radius)
	_ready_to_draw = true
	set_twig_shadows(twig_shadows)
	set_plants(plants)


## The same trees once more, for the puddles' mirror only.
func _mirrored(cards: MultiMeshInstance3D) -> void:
	if GrownCell.without.has("mirror"):
		return
	var m := MultiMeshInstance3D.new()
	m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	m.multimesh = cards.multimesh
	m.material_override = _grown.mirror_material
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visibility_range_end = Mirror.TREES_TO + PIECE * 0.75
	Mirror.only(m)
	cards.add_child(m)


## The picture of a tree of PlantModels further off.
func _old_card(swap_radius: float, bends: Dictionary) -> ArrayMesh:
	_card_mat = ShaderMaterial.new()
	_card_mat.shader = load("res://shaders/tree_cards.gdshader")
	Tex.bind(_card_mat, {"picture": "alpine_trees", "relief": "alpine_trees_nor"})
	_card_mat.set_shader_parameter("shown_from", LIGHT)
	_card_mat.set_shader_parameter("band_from", 6.0)
	_card_mat.set_shader_parameter("swap_radius", swap_radius)
	_card_mat.set_shader_parameter("cells", Vector2(COLUMNS, 2))
	var by_kind := Vector4.ZERO
	for k in _kinds.size():
		by_kind[k] = bends[_kinds[k]]
	_card_mat.set_shader_parameter("bends", by_kind)
	# Cut across in three, so that in the wind the picture bends in the curve its model does.
	var at := PackedVector3Array()
	var up := PackedVector3Array()
	var uv := PackedVector2Array()
	var tris := PackedInt32Array()
	for i in CARD_CUTS + 1:
		var y := float(i) / CARD_CUTS
		at.append_array([Vector3(-0.5, y, 0), Vector3(0.5, y, 0)])
		up.append_array([Vector3.UP, Vector3.UP])
		uv.append_array([Vector2(0, 1.0 - y), Vector2(1, 1.0 - y)])
		if i > 0:
			var b := i * 2 - 2
			tris.append_array([b, b + 1, b + 3, b, b + 3, b + 2])
	var quad := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = at
	a[Mesh.ARRAY_NORMAL] = up
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = tris
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	quad.surface_set_material(0, _card_mat)
	return quad


## For the far terrain's shape, once it is there.
func set_far(heights: Texture2D, grid: Vector4) -> void:
	for m: ShaderMaterial in [_card_mat, _grown.far_material if _grown != null else null]:
		if m != null:
			m.set_shader_parameter("far_height", heights)
			m.set_shader_parameter("far_grid", grid)
			m.set_shader_parameter("has_far", true)


## What is kept of it from one start to the next is of no use once this is another: the list of its trees.
func made_from() -> Variant:
	return _grown.info if _grown != null else null


func tree_range() -> float:
	return TREES_TO[plants]


## Metres to which the pictures of trees throw shadows.
func shade_reach() -> float:
	return GROWN_SHADE_TO[plants]


## `reach`: metres to which the sun throws shadows. `overcast`: 0 a fair sky, 1 a closed one. Under a closed sky no
## shadow is seen, so none is drawn farther than those beside the car.
func set_sun(reach: float, overcast: float) -> void:
	var open := 1.0 - smoothstep(0.9, 1.0, overcast)
	if reach != _sun_reach or open != _open_sky:
		_sun_reach = reach
		_open_sky = open
		_reach_road()


func _reach_road() -> void:
	if _grown == null or not _ready_to_draw:
		return
	var to := lerpf(shade_reach(), maxf(_sun_reach, shade_reach()), _open_sky)
	if absf(to - _road_reach) < 1.0:
		return
	_road_reach = to
	_grown.road_shade_material.set_shader_parameter("shown_to", to - GROWN_SHADE_FADE)
	_grown.road_shade_material.set_shader_parameter("band_to", GROWN_SHADE_FADE)
	for c in _road_shades:
		c.visibility_range_end = to + PIECE * 0.75


## Where the light comes from in the course of a day, and the places on the road, for _fall_on_road().
func _look_at_sun() -> void:
	_sun_at.resize(360)
	_sun_at.fill(0.0)
	var lat := float(_track.info.get("latitude", SkyEnv.LATITUDE))
	for minute in 1440:
		_note_light(SkyEnv.sun_at(minute / 60.0, lat))
	_note_light(SkyEnv.MOON.normalized())
	_road_near = {}
	for i in range(0, _track.count(), _track.steps(SHADE_STEP)):
		var c := Vector2i((Vector2(_track.points[i].x, _track.points[i].z) / SHADE_LENGTH).floor())
		if not _road_near.has(c):
			_road_near[c] = []
		(_road_near[c] as Array).append(_track.points[i])


func _note_light(to: Vector3) -> void:
	if to.y > sin(deg_to_rad(LOWEST_SUN)):
		_sun_at[int(fposmod(rad_to_deg(atan2(to.z, to.x)), 360.0))] = to.y / Vector2(to.x, to.z).length()


## For each tree how many metres off the farthest place on the road is that its shadow falls on at some hour, or 0. Runs
## on the worker threads.
func _fall_on_road(t: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(t.size() / 16)
	var beside := _track.road_width * 0.5 + SHADE_BESIDE + SHADE_STEP * 0.5
	for k in out.size():
		var x := t[k * 16 + 3]
		var y := t[k * 16 + 7]
		var z := t[k * 16 + 11]
		var tall := t[k * 16 + 5]
		var c := Vector2i(floori(x / SHADE_LENGTH), floori(z / SHADE_LENGTH))
		for n in 9:
			for p: Vector3 in _road_near.get(c + Vector2i(n % 3 - 1, n / 3 - 1), []):
				var dx := x - p.x
				var dz := z - p.z
				var away := sqrt(dx * dx + dz * dz)
				if away > SHADE_LENGTH or away <= out[k]:
					continue
				var half := beside + tall * 0.2
				if away < half:
					out[k] = maxf(out[k], half)
					continue
				# How steeply light comes down from the lowest boughs to the far edge of the road, and from the top to the near one.
				var low := (y + tall * 0.1 - p.y) / (away + half)
				var high := (y + tall - p.y) / (away - half)
				if high <= 0.0:
					continue
				var middle := rad_to_deg(atan2(dz, dx))
				var wide := rad_to_deg(asin(half / away))
				for a in range(floori(middle - wide), ceili(middle + wide) + 1):
					var steep := _sun_at[posmod(a, 360)]
					if steep > 0.0 and steep > low and steep < high:
						out[k] = away + half
						break
	return out


func set_twig_shadows(on: bool) -> void:
	twig_shadows = on
	if _grown != null and (_grown.shade_to == _grown.twigs_to) != on:
		_grown.set_twig_shadows(on)
		_set_detail(true)


func set_plants(level: int) -> void:
	var changed := level != plants
	plants = clampi(level, 0, 3)
	if not _ready_to_draw:
		return
	var to := tree_range()
	if _card_mat != null:
		_card_mat.set_shader_parameter("shown_to", to * 0.86)
		_card_mat.set_shader_parameter("band_to", to * 0.14)
	for c in _cards:
		c.visibility_range_end = to + PIECE * 0.75
	if _grown != null:
		_grown.far_material.set_shader_parameter("shown_to", to * 0.86)
		_grown.far_material.set_shader_parameter("band_to", to * 0.14)
		var dark := shade_reach()
		_grown.far_shade_material.set_shader_parameter("shown_to", dark - GROWN_SHADE_FADE)
		_grown.far_shade_material.set_shader_parameter("band_to", GROWN_SHADE_FADE)
		for c in _grown_shades:
			c.visible = dark > 0.0
			c.visibility_range_end = dark + PIECE * 0.75
		_road_reach = -1.0
		_reach_road()
		_set_detail()
	if changed:
		_clear("grass")
		if _grown != null:
			_clear("scrub")
		_looked.x = INF


func _middle(piece: Vector2i) -> Vector2:
	return _origin + (Vector2(piece) + Vector2(0.5, 0.5)) * PIECE


## Plants as a batch wants them: placed from its middle, with the lowest and the highest of them. This takes
## longer than putting them into the world, so it is done on the worker threads.
static func _centred(buf: PackedFloat32Array, centre: Vector2) -> Array:
	var lo := INF
	var hi := -INF
	var b := buf.duplicate()
	for i in range(0, b.size(), 16):
		b[i + 3] -= centre.x
		b[i + 11] -= centre.y
		lo = minf(lo, b[i + 7])
		hi = maxf(hi, b[i + 7])
	return [b, lo, hi]


func _batch(mesh: Mesh, made: Array, centre: Vector2, size: float, tall: float, shadow: bool) -> MultiMeshInstance3D:
	var mi := ready_batch(mesh, made, centre, size, tall, shadow)
	fill(mi)
	add_child(mi)
	return mi


## Hands what grows in a batch to the graphics card, on the main thread just before the batch is added to the world. Asked for
## on another core it would only be queued, and the main core would do all of it at once at the next thing it asks of the drawing.
static func fill(n: Node) -> void:
	if not n.has_meta("fill"):
		return
	var mm := (n as MultiMeshInstance3D).multimesh
	var buf: PackedFloat32Array = n.get_meta("fill")
	n.remove_meta("fill")
	mm.instance_count = buf.size() / 16
	mm.buffer = buf
	if n.has_meta("half"):
		n.remove_meta("half")
		mm.visible_instance_count = (mm.instance_count + 1) / 2


## A batch that only has to be filled and added to the world: see fill(). Runs on any thread.
static func ready_batch(mesh: Mesh, made: Array, centre: Vector2, size: float, tall: float, shadow: bool) -> MultiMeshInstance3D:
	var lo: float = made[1]
	var hi: float = made[2]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.custom_aabb = AABB(Vector3(-size * 0.5 - 4.0, lo - 25.0, -size * 0.5 - 4.0), Vector3(size + 8.0, hi - lo + 25.0 + tall, size + 8.0))
	var mi := MultiMeshInstance3D.new()
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.multimesh = mm
	mi.set_meta("fill", made[0])
	mi.position = Vector3(centre.x, 0.0, centre.y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# ---------------------------------------------------------------- near cells
func prime(pos: Vector3) -> void:
	if not _ready_to_draw:
		return
	_scenario = get_world_3d().scenario
	_forget_looking()
	_join_near()
	_wait()
	_queue = []
	_collect()
	var wanted := _wanted(pos)
	var grown: Array = []
	grown.resize(wanted.size())
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(func(i: int) -> void:
		var g: Variant = first.get(wanted[i])
		if g == null:
			g = _cell(wanted[i][0], wanted[i][1])
		_lock.lock()
		grown[i] = g
		_lock.unlock(), wanted.size(), 8))
	first = {}
	for i in wanted.size():
		if keep_first:
			first[wanted[i]] = grown[i]
		_place(wanted[i][0], wanted[i][1], _dress(wanted[i][0], wanted[i][1], grown[i]))
	keep_first = false
	_put_up(1 << 30)


## Every six metres it looks which cells are due and which are done with. What can be done on other cores is: looking,
## working out what grows in a cell, and making it ready for the engine. Here it is only put into the world and let go
## of, a little at a time.
func follow(pos: Vector3) -> void:
	if not _ready_to_draw:
		return
	_join_near()
	if _grown != null:
		_set_detail()
		_move_dots()
	_tend(pos)
	if _grown != null:
		_look_near()


func _tend(pos: Vector3) -> void:
	var busy := _put_up(PUT_UP if _to_put.size() - _next_put < 400 else PUT_UP * 3)
	if _looking >= 0:
		if not WorkerThreadPool.is_task_completed(_looking):
			return
		WorkerThreadPool.wait_for_task_completion(_looking)
		_looking = -1
		_queue = _found[0]
		_old = _found[1]
		_found = []
	_collect()
	while _busy.size() < 4 and not _queue.is_empty():
		_start(_queue.pop_front())
	var p := Vector2(pos.x, pos.z)
	if not busy and not _old.is_empty():
		var t0 := Perf.begin()
		var cell: Array = _old.pop_back()
		if (_cells[cell[0]] as Dictionary).has(cell[1]) and _is_too_far(cell[0], cell[1], p, _layers()):
			_drop(cell[0], cell[1])
			_cells[cell[0]].erase(cell[1])
		Perf.end("letting go of plants", t0)
	if not p.distance_to(Vector2(_looked.x, _looked.z)) < 6.0:
		_looked = pos
		if other_cores:
			_looking = WorkerThreadPool.add_task(_look.bind(pos), true, "looking for plants")
			return
		var t0 := Perf.begin()
		_queue = _wanted(pos)
		_old = _too_far(p)
		Perf.end("looking for plants", t0)


func _look(pos: Vector3) -> void:
	_found = [_wanted(pos), _too_far(Vector2(pos.x, pos.z))]


## Waits for a look that is under way; what it finds is not wanted any more.
func _forget_looking() -> void:
	if _looking >= 0:
		WorkerThreadPool.wait_for_task_completion(_looking)
		_looking = -1
		_found = []
		_looked.x = INF


func _start(want: Array) -> void:
	var layer: String = want[0]
	var cell: Vector2i = want[1]
	if _busy.has(want) or (_cells[layer] as Dictionary).has(cell):
		return
	_busy[want] = true
	_tasks.append(WorkerThreadPool.add_task(_grow_cell.bind(layer, cell, _round, _detail_round)))


func _grow_cell(layer: String, cell: Vector2i, its_round: int, detail_round: int) -> void:
	var nodes := _dress(layer, cell, _cell(layer, cell))
	_lock.lock()
	_done.append([layer, cell, nodes, its_round, detail_round])
	_lock.unlock()


func _is_too_far(layer: String, cell: Vector2i, p: Vector2, layers: Dictionary) -> bool:
	return _centre(cell).distance_to(p) > float(layers[layer]) + CELL * 1.6


func _too_far(p: Vector2) -> Array:
	var out := []
	var layers := _layers()
	for layer: String in _cells:
		for cell: Vector2i in _cells[layer] as Dictionary:
			if _is_too_far(layer, cell, p, layers):
				out.append([layer, cell])
	return out


func _centre(cell: Vector2i) -> Vector2:
	return _origin + (Vector2(cell) + Vector2(0.5, 0.5)) * CELL


func _wanted(pos: Vector3) -> Array:
	var out := []
	var p := Vector2(pos.x, pos.z)
	var c := Vector2i(((p - _origin) / CELL).floor())
	var layers := _layers()
	for layer: String in layers:
		var reach := float(layers[layer]) + CELL * 1.1
		var n := int(ceil(reach / CELL))
		for x in range(-n, n + 1):
			for z in range(-n, n + 1):
				var cell := c + Vector2i(x, z)
				if cell.x < 0 or cell.y < 0 or cell.x >= _nx * 4 or cell.y >= _nz * 4 or (_cells[layer] as Dictionary).has(cell) or _busy.has([layer, cell]):
					continue
				if _centre(cell).distance_to(p) < reach:
					out.append([layer, cell])
	out.sort_custom(func(a: Array, b: Array) -> bool: return _centre(a[1]).distance_squared_to(p) / float(layers[a[0]]) < _centre(b[1]).distance_squared_to(p) / float(layers[b[0]]))
	return out


## Takes over the cells that are ready.
func _collect() -> void:
	_lock.lock()
	var ready := _done
	_done = []
	_lock.unlock()
	if ready.is_empty():
		return
	for r: Array in ready:
		_busy.erase([r[0], r[1]])
		if r[0] == "grown":
			if r[4] != _detail_round:
				for g: GrownCell in r[2]:
					g.begin(_detail)
		elif r[3] != _round:
			_let_go_of(r[2])
			_looked.x = INF
			continue
		_place(r[0], r[1], r[2])
	if _busy.is_empty():
		_wait()


## Puts up what waits, for at most so many microseconds. Whether there was anything.
func _put_up(budget: int) -> bool:
	if _next_put >= _to_put.size():
		return false
	var began := Time.get_ticks_usec()
	while _next_put < _to_put.size():
		var n: Variant = _to_put[_next_put]
		_to_put[_next_put] = null
		_next_put += 1
		if not is_instance_valid(n):
			continue                    # let go of in the meantime
		fill(n)
		add_child(n)
		if Time.get_ticks_usec() - began >= budget:
			break
	if _next_put >= _to_put.size():
		_to_put.clear()
		_next_put = 0
	Perf.end("putting up plants", began)
	return true


func _wait() -> void:
	for id in _tasks:
		WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()


func _exit_tree() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1
	_forget_looking()
	_join_near()
	_wait()
	for r: Array in _done:              # what never came into the world goes with nobody
		_let_go_of(r[2])
	_done = []
	for n: Variant in _to_put:
		if is_instance_valid(n):
			(n as Node).free()
	_to_put = []
	_next_put = 0


func _clear(layer: String) -> void:
	_round += 1
	if not _cells.has(layer):        # a mod has its own model of these
		return
	_forget_looking()
	_queue = []
	_looked.x = INF
	for cell: Vector2i in _cells[layer]:
		_drop(layer, cell)
	(_cells[layer] as Dictionary).clear()


func _drop(layer: String, cell: Vector2i) -> void:
	_let_go_of(_cells[layer][cell])


func _let_go_of(nodes: Array) -> void:
	for n: Variant in nodes:
		if n is Node:
			if (n as Node).get_parent() != null:
				(n as Node).queue_free()
			else:
				(n as Node).free()


## A cell has its nodes from now on. _put_up() puts them into the world.
func _place(layer: String, cell: Vector2i, nodes: Array) -> void:
	if (_cells[layer] as Dictionary).has(cell):
		_let_go_of(nodes)
		return
	_cells[layer][cell] = nodes
	if layer != "grown":
		_to_put.append_array(nodes)


## What _cell() gave, made ready for the engine. Runs on any thread.
func _dress(layer: String, cell: Vector2i, grown: Dictionary) -> Array:
	var nodes: Array = []
	if layer == "grown":
		if grown.has("grown"):
			var g := GrownCell.new()
			g.trees = grown["grown"]
			g.models = _grown
			g.scenario = _scenario
			g.begin(_detail)
			nodes.append(g)
		return nodes
	for key: String in grown:
		# "grass/3": the third quarter of the cell, so that what is too far away to be seen is left out sooner
		var name := key.get_slice("/", 0)
		var side := CELL if name == key else CELL * 0.5
		var middle := _part_middle(cell, key)
		var levels: Array = [name, name + "-", name + "#", name + "~"].filter(func(m: String) -> bool: return _models.has(m) and not GrownCell.without.has(m))
		for model: String in levels:
			var n := ready_batch(_models[model], grown[key], middle, side, 42.0 if layer == "trees" else 2.5, model.ends_with("#"))
			var fine := not model.ends_with("-") and not model.ends_with("#") and not model.ends_with("~")
			if layer == "trees":
				n.visibility_range_end = (FULL + 8.0 if fine else LIGHT + 12.0) + CELL * 0.75
			elif layer == "scrub":
				var to := SCRUB_FULL + 8.0
				if model.ends_with("~"):
					to = SCRUB_TO if model.begins_with("pine") else BUSH_TO
					n.visibility_range_begin = SCRUB_HALF - 14.0 - CELL * 0.75
				elif not fine:
					to = SCRUB_HALF + 14.0
				n.visibility_range_end = to + CELL * 0.75
			else:
				n.visibility_range_end = (GRASS_FULL + 6.0 if _models.has(name + "-") and fine else GRASS_TO) + side * 0.75
			if name == "grass" and not fine:
				# From here on half as many, with wider blades. _low_grass() lists every other one first.
				n.set_meta("half", true)
			nodes.append(n)
	return nodes


## The middle of a cell, or of the quarter of it that the name of its plants ends in.
func _part_middle(cell: Vector2i, key: String) -> Vector2:
	var c := _centre(cell)
	if key.contains("/"):
		var k := int(key.get_slice("/", 1)) - 1
		c += Vector2(k % 2 - 0.5, k / 2 - 0.5) * CELL * 0.5
	return c


## The same as its batches want it. Runs on a worker thread.
func _cell(layer: String, cell: Vector2i) -> Dictionary:
	var grown := _grow(layer, cell)
	if layer == "grown":
		return grown
	for name: String in grown:
		grown[name] = _centred(grown[name], _part_middle(cell, name))
	return grown


## What stands in a cell: name of the model -> instances. Runs on a worker thread.
func _grow(layer: String, cell: Vector2i) -> Dictionary:
	var out := {}
	if layer == "trees" or layer == "grown":
		var t := trees_of(Vector2i(cell.x / 4, cell.y / 4))
		var lo := _origin + Vector2(cell) * CELL
		for i in range(0, t.size(), 16):
			if t[i + 3] >= lo.x and t[i + 3] < lo.x + CELL and t[i + 11] >= lo.y and t[i + 11] < lo.y + CELL:
				var row := _grown_row(t, i)
				if (row >= 0) != (layer == "grown"):
					continue
				var name := "grown" if row >= 0 else str(int(t[i + 15] * 16.0 + 0.5) / 2)
				var buf: PackedFloat32Array = out.get(name, PackedFloat32Array())
				buf.append_array(t.slice(i, i + 16))
				if row >= 0:
					buf[buf.size() - 1] = row / 16.0
				out[name] = buf
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + (5 if layer == "scrub" else 9)
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	if layer == "scrub":
		var n := int(CELL / SCRUB_STEP)
		var far := PackedFloat32Array()
		for i in n * n:
			var x := x0 + (i % n + rng.randf()) * SCRUB_STEP
			var z := z0 + (i / n + rng.randf()) * SCRUB_STEP
			var roll := rng.randf()
			var own := rng.randf()
			var tint := rng.randf()
			if cover.at(x, z).g < 0.18 + 0.55 * roll or cover.taken_at(x, z):
				continue
			# Beside the road only the small ones have room.
			var wide := minf(lerpf(1.05, 2.15, own), (cover.road_gap(x, z) - 1.0) / 1.15)
			if wide < 0.75:
				continue
			var buf: PackedFloat32Array = out.get("pine%d" % (i % SCRUB_KINDS), PackedFloat32Array())
			if not _lay(buf, x, z, roll * 40.0, wide, wide * lerpf(0.44, 0.74, tint), Color(1.05 + 0.40 * tint, 1.10 + 0.26 * roll, 1.02)):
				continue
			out["pine%d" % (i % SCRUB_KINDS)] = buf
			if fposmod(x * 12.99 + z * 78.23, 1.0) < 0.5:
				far.append_array(buf.slice(buf.size() - 16))
				for k: int in [0, 2, 4, 5, 6, 8, 10]:
					far[far.size() - 16 + k] *= 1.18 if k == 5 else 1.34
		if not far.is_empty():
			out["pine~"] = far
		if _grown != null:
			_bushes(cell, out)
		return out
	if _grown != null:
		return _low_grass(cell)
	var many := int(15000.0 * GRASS_SHARE[plants])
	var bufs := {"grass": PackedFloat32Array(), "flowers": PackedFloat32Array(), "tall": PackedFloat32Array()}
	var spot := Vector2.ZERO
	var thick := 1.0
	for i in many:
		# Grass grows in clumps: a few tufts share a place, close together in its middle, loose round it.
		if i % 7 == 0:
			spot = Vector2(rng.randf(), rng.randf()) * CELL
			thick = rng.randf_range(0.35, 1.3)
		var off := Vector2.from_angle(rng.randf() * TAU) * thick * rng.randf() * 1.5
		var x := x0 + clampf(spot.x + off.x, 0.0, CELL)
		var z := z0 + clampf(spot.y + off.y, 0.0, CELL)
		var roll := rng.randf()
		var own := rng.randf()
		var gap := cover.road_gap(x, z)
		if gap < 0.55 + own * 0.5 or cover.taken_at(x, z) or cover.built.has(Vector2i(floori(x), floori(z))):
			continue
		var c := cover.at(x, z)
		var edge := gap < 5.0
		var meadow := (1.0 - c.b * (0.35 if edge else 1.0)) * (1.0 - c.r * (0.45 if edge else 0.88)) * (1.0 - c.g * 0.7)
		if meadow < 0.25 + roll * 0.6:
			continue
		if _steep(x, z) > 0.30:
			continue
		var patch := sin(x * 0.11 + sin(z * 0.07) * 2.0) * sin(z * 0.13 + sin(x * 0.05) * 2.0)
		var what := "grass"
		if patch > 0.45 and roll < 0.16:
			what = "tall"
		elif patch < 0.1 and roll < 0.16 and c.r < 0.4:
			what = "flowers"
		var s := lerpf(0.17, 0.52, own * own) * (1.35 if what == "tall" else 1.0) * lerpf(1.1, 0.75, off.length() / 1.95)
		_add(bufs[what], x, z, own * 40.0, s * 1.3, s, 0.03, Color(0.40 + 0.20 * own, 0.56 + 0.20 * roll, 0.36))
	for name: String in bufs:
		if not (bufs[name] as PackedFloat32Array).is_empty():
			out[name] = bufs[name]
	return out


## Bushes and young spruces where the forest ends and in its gaps, in groups. Not solid.
func _bushes(cell: Vector2i, out: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + 77
	var far := PackedFloat32Array()
	for i in int(520.0 * GRASS_SHARE[plants]):
		var x := _origin.x + (cell.x + rng.randf()) * CELL
		var z := _origin.y + (cell.y + rng.randf()) * CELL
		var roll := rng.randf()
		var own := rng.randf()
		var what := rng.randf()
		var tint := rng.randf()
		var c := cover.at(x, z)
		var group := sin(x * 0.083 + sin(z * 0.051) * 2.3) * sin(z * 0.097 + sin(x * 0.043) * 2.1)
		var edge := smoothstep(0.06, 0.30, c.r) * (1.0 - 0.75 * smoothstep(0.55, 0.95, c.r)) * (1.0 - c.b)
		if roll > edge * clampf(0.30 + 0.9 * group, 0.02, 1.0) * 0.62 or cover.taken_at(x, z) or cover.built.has(Vector2i(floori(x), floori(z))):
			continue
		var gap := cover.road_gap_fine(x, z)
		var tall := lerpf(0.55, 2.3, own * own)
		if gap < 6.0:
			tall = minf(tall, 0.5 + 0.20 * gap)
		var spruce := what < 0.45
		var wide := tall * (0.80 if spruce else lerpf(0.75, 1.05, tint))
		if gap < wide * 0.75 + 0.9:
			continue
		var high := _raster.height_at(x, z)
		if _steep(x, z) > 0.26 or cover.looks(x, high, z, c, gap, false).a > 0.35:
			continue
		if high > 1560.0 and not spruce:
			continue
		var name := "young" if spruce else "bush0" if what < 0.80 or high > 1250.0 else "bush1"
		var buf: PackedFloat32Array = out.get(name, PackedFloat32Array())
		_add(buf, x, z, own * 40.0, wide, tall, 0.03, Color(0.90 + 0.20 * tint, 0.92 + 0.16 * what, 0.92))
		out[name] = buf
		if not spruce:
			far.append_array(buf.slice(-16))
	if not far.is_empty():
		out["bush~"] = far


## Grass, flowers, ferns and bilberries: everywhere a loose cover in clumps, and close beside the road, where one
## looks at it, a dense one.
func _low_grass(cell: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + 9
	var out := {}
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	var loose := int(15000.0 * GRASS_SHARE[plants])
	# Beside the road: how many more in each square of the map of how far it is.
	var beside := PackedVector2Array()
	var step := _raster.res
	for i in int(CELL / step):
		for k in int(CELL / step):
			var corner := Vector2(x0 + (i + 0.5) * step, z0 + (k + 0.5) * step)
			var off := cover.road_gap(corner.x, corner.y)
			if off < GroundCover.ROAD_REACH:
				var many := GRASS_BESIDE * GRASS_SHARE[plants] * step * step * (1.0 - smoothstep(GroundCover.ROAD_REACH * 0.5, GroundCover.ROAD_REACH, off))
				for m in int(many + rng.randf()):
					beside.append(corner + Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * step)
	var odd := {}
	var looks := PackedColorArray()
	looks.resize(65 * 65)
	looks.fill(Color(0, 0, 0, -1))
	var spot := Vector2.ZERO
	var thick := 1.0
	for i in loose + beside.size():
		var x: float
		var z: float
		var near_middle := 0.6
		if i < loose:
			if i % 7 == 0:
				spot = Vector2(rng.randf(), rng.randf()) * CELL
				thick = rng.randf_range(0.35, 1.3)
			var off := Vector2.from_angle(rng.randf() * TAU) * thick * rng.randf() * 1.5
			near_middle = 1.0 - off.length() / 1.95
			x = x0 + clampf(spot.x + off.x, 0.0, CELL)
			z = z0 + clampf(spot.y + off.y, 0.0, CELL)
		else:
			x = clampf(beside[i - loose].x, x0, x0 + CELL)
			z = clampf(beside[i - loose].y, z0, z0 + CELL)
		var gap := cover.road_gap_fine(x, z)
		var roll := rng.randf()
		var own := rng.randf()
		if gap < 0.70 + own * 0.4 or cover.taken_at(x, z) or cover.built.has(Vector2i(floori(x), floori(z))):
			continue
		var c := cover.at(x, z)
		var edge := gap < 5.0
		var meadow := (1.0 - c.b * (0.35 if edge else 1.0)) * (1.0 - c.g * 0.7)
		var wood := clampf(c.r * (0.60 if edge else 1.15), 0.0, 1.0)
		if meadow < 0.25 + roll * 0.6:
			continue
		var patch := sin(x * 0.11 + sin(z * 0.07) * 2.0) * sin(z * 0.13 + sin(x * 0.05) * 2.0)
		var damp := sin(x * 0.047 + 1.0 + sin(z * 0.061) * 1.7) * sin(z * 0.053 + sin(x * 0.037) * 1.9)
		var pick := rng.randf()
		var what := "grass"
		var s := lerpf(0.17, 0.50, own * own) * lerpf(0.78, 1.1, near_middle)
		var col := Color(0.92 + 0.22 * own, 0.95 + 0.16 * roll, 0.95)
		if wood > 0.30 and pick < wood:
			# Under trees ferns stand in the damp places, bilberries on the banks, and little else.
			if damp > 0.12 and pick < wood * 0.10:
				what = ["fern", "fern_b", "fern_c"][int(own * 997.0) % 3]
				s = lerpf(0.30, 0.62, own) * (0.7 if gap < 1.8 else 1.0)
			elif damp < 0.05 and pick < wood * 0.17:
				what = "berry"
				s = lerpf(0.20, 0.42, own)
			elif pick < wood * (0.72 if gap > 9.0 else 0.30):
				continue
			if gap < s * 1.1 + 0.8:
				continue
		elif patch > 0.45 and roll < 0.24:
			what = "tall"
			s *= 1.55
		elif patch < 0.1 and roll < 0.09 and c.r < 0.4 and gap > 1.0:
			what = "flowers"
			s = lerpf(0.20, 0.36, own)
		var blades := what == "grass" or what == "tall"
		# What the ground looks like is worked out once for each square metre: it takes longer than all the rest.
		var spot_i := int(z - z0) * 65 + int(x - x0)
		var ground := looks[spot_i]
		if ground.a < 0.0:
			ground = cover.looks(x, _raster.height_at(x, z), z, c, gap, true)
			looks[spot_i] = ground
		# `a` is how much of it is bare rock. Where rock begins, a square metre is too coarse to say on which side a tuft is.
		if ground.a < 0.96 and (ground.a > 0.04 or cover.near_rock(x, z, c)):
			ground = cover.looks(x, _raster.height_at(x, z), z, c, gap, true)
		if ground.a > (0.12 if what.begins_with("fern") else 0.22):
			continue
		if blades:
			col = Color(col.r * ground.r, col.g * ground.g, col.b * ground.b)
		if what == "grass":
			what = "grass/%d" % ((2 if x - x0 > CELL * 0.5 else 1) + (2 if z - z0 > CELL * 0.5 else 0))
		var buf: PackedFloat32Array = out.get(what, PackedFloat32Array())
		if blades and i % 2 == 1:
			buf = odd.get(what, PackedFloat32Array())
		_add(buf, x, z, own * 40.0 + roll * 7.0, s * (1.0 if what != "tall" else 0.8), s, 0.03, col)
		(odd if blades and i % 2 == 1 else out)[what] = buf
	for what: String in odd:
		var all: PackedFloat32Array = out.get(what, PackedFloat32Array())
		all.append_array(odd[what])
		out[what] = all
	return out


func _steep(x: float, z: float) -> float:
	var e := _raster.res if _raster.fine_cols == 0 else 0.7
	return 1.0 - Vector3(_raster.height_at(x - e, z) - _raster.height_at(x + e, z), 2.0 * e,
			_raster.height_at(x, z - e) - _raster.height_at(x, z + e)).normalized().y


## Sets a bush on the ground: upright, its foot following the slope both ways, its +X side down the slope. False
## where the ground is too steep for it.
func _lay(buf: PackedFloat32Array, x: float, z: float, yaw: float, wide: float, tall: float, col: Color) -> bool:
	var e := wide * 0.6
	var west := _raster.height_at(x - e, z)
	var east := _raster.height_at(x + e, z)
	var north := _raster.height_at(x, z - e)
	var south := _raster.height_at(x, z + e)
	var fall := Vector2(west - east, north - south) / (2.0 * e)     # down the slope, metres a metre
	if 1.0 - 1.0 / sqrt(1.0 + fall.length_squared()) > SCRUB_STEEP or _steep(x, z) > SCRUB_STEEP:
		return false
	if fall.length() > 0.12:
		yaw = -fall.angle() + sin(yaw) * 0.7
	# As long down the slope as on the level, so shorter seen from above.
	var way := fall.normalized()
	var less := 1.0 - 1.0 / sqrt(1.0 + fall.length_squared())
	var i := Vector2(cos(yaw), -sin(yaw)) * wide
	var k := Vector2(sin(yaw), cos(yaw)) * wide
	i -= way * way.dot(i) * less
	k -= way * way.dot(k) * less
	var y := minf(_raster.height_at(x, z), (west + east + north + south) * 0.25)
	buf.append_array([i.x, 0.0, k.x, x, -fall.dot(i), tall, -fall.dot(k), y - 0.03,
			i.y, 0.0, k.y, z, col.r, col.g, col.b, 1.0])
	return true


func _add(buf: PackedFloat32Array, x: float, z: float, yaw: float, wide: float, tall: float, sink: float, col: Color) -> void:
	var c := cos(yaw) * wide
	var s := sin(yaw) * wide
	buf.append_array([c, 0.0, s, x, 0.0, tall, 0.0, _raster.height_at(x, z) - sink * tall, -s, 0.0, c, z, col.r, col.g, col.b, 1.0])


## The models of everything lower than a tree: see LowPlants. A name with "-" is the lighter one that follows, "~" the
## one after that, "#" what throws the shadow.
func _low_models() -> void:
	cover.open_noise()
	var made := func(kind: String, bend: float, flutter: float, from: float, to: float, band_from: float, band_to: float) -> ShaderMaterial:
		var m := LowPlants.material(kind, _sway_code(), _grown.twigs, _grown.twigs_relief)
		return _set_range(m, kind == "TREE", bend, flutter, from, to, band_from, band_to)
	for kind: String in ["PUFFS", ""]:
		var near: ShaderMaterial = made.call(kind, 0.12 if kind != "" else 0.30, 0.5, 0.0, SCRUB_FULL, 0.0, 7.0)
		var mid: ShaderMaterial = made.call(kind, 0.12 if kind != "" else 0.30, 0.5, SCRUB_FULL, SCRUB_HALF, 7.0, 14.0)
		var far: ShaderMaterial = made.call(kind, 0.12 if kind != "" else 0.30, 0.5, SCRUB_HALF, SCRUB_TO - 60.0, 14.0, 55.0)
		var dark := _shade_material(0.12 if kind != "" else 0.30)
		if kind == "PUFFS":
			for v in SCRUB_KINDS:
				_models["pine%d" % v] = PlantModels.dwarf_pine(v, 2, near, true)
				_models["pine%d-" % v] = PlantModels.dwarf_pine(v, 1, mid, true)
				_models["pine%d#" % v] = PlantModels.pine_shade(v, dark)
			_models["pine~"] = PlantModels.dwarf_pine(0, 0, far, true)
			continue
		var beech := [LowPlants.Twig.BEECH, LowPlants.Twig.BEECH_2, LowPlants.Twig.BEECH_3]
		for b: Array in [["bush0", [LowPlants.Twig.BUSH], 11], ["bush1", beech, 23]]:
			_models[b[0]] = LowPlants.bush(b[2], b[1], 2, near)
			_models[b[0] + "-"] = LowPlants.bush(b[2], b[1], 1, mid)
			_models[b[0] + "#"] = LowPlants.bush(b[2], b[1], 0, dark)
		var leave: ShaderMaterial = made.call(kind, 0.30, 0.5, SCRUB_HALF, BUSH_TO - 40.0, 14.0, 40.0)
		_models["bush~"] = LowPlants.bush(11, [LowPlants.Twig.BUSH], 0, leave)      # of both, as with the pines
		_models["young"] = LowPlants.sapling(31, 2, near)
		_models["young-"] = LowPlants.sapling(31, 1, mid)
		_models["young~"] = LowPlants.sapling(31, 0, leave)
		_models["young#"] = LowPlants.sapling(31, 1, dark)
	var close: ShaderMaterial = made.call("GRASS", 1.4, 0.3, 0.0, GRASS_FULL, 0.0, 5.0)
	var further: ShaderMaterial = made.call("GRASS", 1.4, 0.3, GRASS_FULL, GRASS_TO - 16.0, 5.0, 15.0)
	_models["grass"] = LowPlants.grass(3, 24, 2, 0.0065, 0.42, close)
	_models["grass-"] = LowPlants.grass(3, 10, 2, 0.0170, 0.46, further)
	_models["tall"] = LowPlants.grass(9, 18, 3, 0.0050, 0.24, close)
	_models["tall-"] = LowPlants.grass(9, 7, 2, 0.0090, 0.24, further)
	var leafy: ShaderMaterial = made.call("", 1.0, 0.3, 0.0, GRASS_TO - 16.0, 0.0, 15.0)
	_models["flowers"] = LowPlants.herb(leafy)
	_models["fern"] = LowPlants.fern(5, leafy)
	_models["fern_b"] = LowPlants.fern(23, leafy, 6, 0.55, 1.15)       # a young one, upright and with few fronds
	_models["fern_c"] = LowPlants.fern(41, leafy, 12, 1.45, 0.8)       # an old one, broad and low
	var leafy_near: ShaderMaterial = made.call("", 1.0, 0.3, 0.0, GRASS_FULL, 0.0, 5.0)
	var leafy_far: ShaderMaterial = made.call("", 1.0, 0.3, GRASS_FULL, GRASS_TO - 16.0, 5.0, 15.0)
	_models["berry"] = LowPlants.bilberry(8, 11, leafy_near)
	_models["berry-"] = LowPlants.bilberry(8, 5, leafy_far)


# ---------------------------------------------------------------- the plants' material
static var _shaders := {}
static var _shades := {}

const CODE := """shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://shaders/plants.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 normal_v;
//KIND
%s
void vertex() {
	float d = distance(MODEL_MATRIX[3].xz, view_origin.xz);
	shown = shown_at(d);
	if (shown.x <= 0.0 || shown.y <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		float tall = length(MODEL_MATRIX[1].xyz);      // the models are one unit tall
#ifdef PUFFS
		// The end of a twig: a picture that stands on its foot, points where the twig points and turns about
		// that to whoever looks; seen from its tip it leans over, so one never looks along it.
		mat3 m = mat3(MODEL_MATRIX);
		mat3 back = inverse(m);
		float wide = max(length(m[0].xz), length(m[2].xz));
		if (CUSTOM0.w > 0.0) {
			vec3 to = normalize(view_origin - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
			vec3 axis = normalize(m * CUSTOM0.xyz);
			vec3 side = normalize(cross(axis, to) + vec3(1e-4, 0.0, 0.0));
			vec3 up = normalize(axis + 0.8 * cross(to, side));
			VERTEX += back * ((side * UV2.x * 0.5 + up * UV2.y) * CUSTOM0.w * wide);
		}
		NORMAL = normalize(vec3(NORMAL.x, NORMAL.y * tall / wide, NORMAL.z) * back);
#endif
#ifdef TREE
		VERTEX = tree_sway(VERTEX, MODEL_MATRIX, d, TIME);
#else
%s
#endif
	}
#ifdef PUFFS
	normal_v = (VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
#else
	normal_v = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
#endif
}

void fragment() {
	if (hidden(shown, FRAGCOORD.xy)) {
		discard;
	}
	vec3 c = COLOR.rgb;
	if (UV.x > 1.5) {
		c *= 0.45 + 2.2 * texture(bark, vec2(UV.x * 1.0, UV.y * 9.0)).g;
	} else {
		vec4 a = texture(picture, UV);
		if (a.a * (1.0 + 0.25 * textureQueryLod(picture, UV).x) < 0.45) {
			discard;
		}
		c *= a.rgb;
		BACKLIGHT = c * 0.55;
	}
	NORMAL = normalize(normal_v);
	float white = snow_on_plant((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, 0.8);
	ALBEDO = mix(in_winter(c), SNOW_COLOUR, white);
	ROUGHNESS = 0.92;
}
"""


## For the shapes that only throw shadows.
func _shade_material(bend: float, tree := false) -> ShaderMaterial:
	if not _shades.has(tree):
		_shades[tree] = Shader.new()
		_shades[tree].code = """shader_type spatial;
#include "res://shaders/tree_sway.gdshaderinc"
global uniform vec3 view_origin;
void vertex() {
	VERTEX = tree_sway(VERTEX, MODEL_MATRIX, distance(MODEL_MATRIX[3].xz, view_origin.xz), TIME);
}
""" if tree else "shader_type spatial;\n%s\nuniform vec2 ends = vec2(1e6, 2e6);\nglobal uniform vec3 view_origin;\nvoid vertex() {\n\tfloat tall = length(MODEL_MATRIX[1].xyz);\n\tVERTEX *= 1.0 - smoothstep(ends.x, ends.y, distance(MODEL_MATRIX[3].xz, view_origin.xz));\n%s\n}\n" % [Scatter.SWAY_UNIFORMS, _sway_code()]
	var m := ShaderMaterial.new()
	m.shader = _shades[tree]
	m.set_shader_parameter("sway_bend", bend)
	return m


## The wind that moves the plants that are no trees, for models whose height comes with the instance.
static func _sway_code() -> String:
	return Scatter.SWAY_CODE.replace("VERTEX.y / sway_height", "VERTEX.y").replace("float tall =", "float slow =").replace("tall)", "slow)") \
			.replace("sway_height", "tall").replace("float leaf = VERTEX.x * 2.3 + VERTEX.z * 1.9 + VERTEX.y * 1.1", "float leaf = (VERTEX.x * 2.3 + VERTEX.z * 1.9 + VERTEX.y * 1.1) * tall")


func _material(bend: float, flutter: float, from: float, to: float, band_from: float, band_to: float, kind := "") -> ShaderMaterial:
	if not _shaders.has(kind):
		_shaders[kind] = Shader.new()
		_shaders[kind].code = (CODE % ['#include "res://shaders/tree_sway.gdshaderinc"' if kind == "TREE" else Scatter.SWAY_UNIFORMS,
				_sway_code()]).replace("//KIND", "#define " + kind if kind != "" else "")
	var m := ShaderMaterial.new()
	m.shader = _shaders[kind]
	Tex.bind(m, {"picture": "alpine_plants", "bark": "pine_bark_diff"})
	return _set_range(m, kind == "TREE", bend, flutter, from, to, band_from, band_to)


func _set_range(m: ShaderMaterial, tree: bool, bend: float, flutter: float, from: float, to: float, band_from: float, band_to: float) -> ShaderMaterial:
	for p: Array in ([["sway_bend", bend]] if tree else [["sway_bend", bend], ["sway_flutter", flutter]]) + [["shown_from", from], ["shown_to", to],
			["band_from", band_from], ["band_to", maxf(band_to, 0.01)]]:
		m.set_shader_parameter(p[0], p[1])
	return m
