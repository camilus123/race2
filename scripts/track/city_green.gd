class_name CityGreen
extends Forest
## The plants of a town: every street tree, park and wood where the map and the laser scan have it, with hedges, bushes, mown
## lawns and rough grass. The track names their files in its "green" block (see docs/TRACK_PIPELINE.md); the tools
## tools/trackbuilder/ljubljana/green_*.py write them and have already kept every bough clear of roads, houses and wires.
## Drawn just as the plants of a track with a cover map are: this only says what stands where.

const TREE_BYTES := 12
const LOW_BYTES := 8
# Hedges, bushes and grass are one and the same thing at every distance, as on the coast: see `thinning` in LowPlants and
# LOW_THIN in OpenLand. Meshes: [metres to which it is drawn, share of the twigs or blades it has].
const LOW_TO := 420.0             # metres to which hedges and bushes are drawn
const LOW_FADE := 80.0            # half the metres over which the last of them shrink away
const LOW_THIN := Vector4(17.0, 1.1, 0.13, 0.5)
const LOW_MESHES := [[27.0, 1.0], [60.0, 0.68], [105.0, 0.28], [LOW_TO, 0.155]]
const BUSH_THIN := Vector4(17.0, 1.1, 0.27, 0.5)          # a bush has far fewer twigs than a hedge: with less of them it came apart
const BUSH_MESHES := [[27.0, 1.0], [60.0, 0.68], [LOW_TO, 0.31]]
const HOLD := 0.95                # of a twig: where it is held when it grows for others, see LowPlants.twig(). Held at their feet, they made hedges and bushes a fifth taller from afar
const HEDGES := [["hedge", 1.25], ["hedge_high", 2.3]]        # metres of height each is made for, so that no twig is drawn out much
const HEDGE_TWIGS := 100.0        # a square metre
const HEDGE_CORE := Color(0.075, 0.125, 0.040, 0.45)       # as dark as leaves in the shade of others: nearly black, every gap was a hole
const HIGH_FROM := 1.7            # metres of height from which a hedge is a high one
const TURF_TO := 92.0
const TURF_FADE := 20.0
const TURF_THIN := Vector4(11.0, 0.658, 0.30, 0.63)
const TURF_MESHES := [[16.0, 1.0], [32.0, 0.88], [56.0, 0.56], [TURF_TO, 0.385]]
const TURF_GO := Vector2(16.0, 31.0)        # metres over which every other tuft shrinks away: from 32 on only the first half is there
const VERSIONS := ["", "-", "~", "="]
const LOW_SHADE := Vector2(80.0, 115.0)     # metres over which the shadows of hedges and bushes end
const LOW_BUSHES := [["bush0", [LowPlants.Twig.BUSH], 11], ["bush1", [LowPlants.Twig.BILBERRY, LowPlants.Twig.BEECH_3], 23]]       # the city's sheet has a hedge's twig in the place of the bilberry's
const TURF := 16.0                # metres of a batch of grass: small, for all of a batch is worked out as finely as its nearest part needs
const WIDER := 32.0               # and of grass further off, which needs no such care: fewer batches to draw
const PUT_UP := 350               # microseconds a frame spent putting up what has grown
const DOTS := 256                 # of a cell's map of what grows there, along each side
const COLOURS := 33
enum Low { BUSH, BUSH_2, HEDGE, FERN, HEDGE_END }
enum Grows { NOTHING, LAWN, ROUGH, FIELD, WOOD, STRIP }
const STRIP_UP := 0.13             # how far the raised strip between two directions stands above the road: STRIP_UP of build_streets.py
const SNOW_LIES := Vector2(0.45, 1.70)       # see snow_lies in low_plants.gd: bushes stay as green as the trees above them
const SNOW_CATCHES := 0.20         # and see shaders/tree_leaves.gdshader
const LAWN_WIDE := 0.34           # half the width of a tuft of lawn, metres

var _info: Dictionary
var _base := 0
var _rows: Array = []              # for each kind of tree: how wide its model is for a crown of one metre, and whether it has a trunk to run into
var _low := PackedByteArray()
var _grass_file := PackedByteArray()
var _grass_at := {}               # cell -> [where in the file, how long]
var _set := ""
var _reaches := {}
var _shown_once := false
var _to_put: Array = []           # batches that have grown and wait to be put up: see _place()
var _next_put := 0


static func used(track: TrackData) -> bool:
	return track.info.get("green") is Dictionary and not OS.get_cmdline_user_args().has("--grown-trees=off") and TreeModels.exists(String(track.info["green"]["set"]))


static func make(track: TrackData) -> CityGreen:
	if not used(track):
		return null
	var f := CityGreen.new()
	f.name = "CityGreen"
	f._track = track
	f._raster = track.near
	f._origin = Vector2(track.near.x, track.near.z)
	f._info = track.info["green"]
	f._set = String(f._info["set"])
	f._bytes = f._file("trees", "GREE")
	if f._bytes.is_empty():
		return null
	f._nx = f._bytes.decode_u32(8)
	f._nz = f._bytes.decode_u32(12)
	f._base = 16 + (f._nx * f._nz + 1) * 4
	for t: Dictionary in Data.load_json(TreeModels.at(f._set) + "/trees.json")["trees"]:
		var most := 0.0
		for w: float in t["widest"]:
			most = maxf(most, w)
		f._rows.append([0.5 / most, t["kind"] != "shrub", t["name"]])
	f._note_beside()
	if DisplayServer.get_name() == "headless":
		return f
	f._low = f._file("low", "GREL")
	f._grass_file = f._file("grass", "GREG")
	for k in (0 if f._grass_file.is_empty() else f._grass_file.decode_u32(8)):
		var at := 12 + k * 16
		f._grass_at[Vector2i(f._grass_file.decode_s32(at), f._grass_file.decode_s32(at + 4))] = [f._grass_file.decode_u32(at + 8), f._grass_file.decode_u32(at + 12)]
	f._grown = TreeModels.load_all(f._set)
	for m: ShaderMaterial in f._grown.materials + [f._grown.far_material, f._grown.mirror_material]:
		m.set_shader_parameter("snow_catches", SNOW_CATCHES)
	f._grown.change_by_leaves()
	f.grown_name = "_green"
	f._fov = 90.0
	for m: Dictionary in Data.load_json("cameras/default.json").get("modes", []):
		f._fov = minf(f._fov, float(m.get("fov", 62.0)))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grown-without="):
			GrownCell.without = a.get_slice("=", 1).split(",")
	for layer: String in f._layers():
		f._cells[layer] = {}
	return f


func _file(what: String, mark: String) -> PackedByteArray:
	if not _info.has(what):
		return PackedByteArray()
	var b := FileAccess.get_file_as_bytes(Data.resolve(_track.folder.path_join(String(_info[what]))))
	if b.size() < 12 or b.slice(0, 4).get_string_from_ascii() != mark or b.decode_u32(4) != 1:
		push_error("CityGreen: %s of %s cannot be read" % [_info[what], _track.id])
		return PackedByteArray()
	return b


func _note_beside() -> void:
	for i in range(0, _track.count(), _track.steps(8.0)):
		var c := Vector2i((Vector2(_track.points[i].x, _track.points[i].z) / 16.0).floor())
		var n := int(SOLID_WITHIN / 16.0)
		for x in range(-n, n + 1):
			for y in range(-n, n + 1):
				_beside[c + Vector2i(x, y)] = true


func _layers() -> Dictionary:
	return {"grown": _grown.reach(_detail), "scrub": LOW_TO, "grass": TURF_TO}


## What is kept of it from one start to the next is of no use once one of its files is another.
func made_from() -> Variant:
	var files := {}
	for what: String in ["trees", "low", "grass"]:
		var path: String = Data.resolve(_track.folder.path_join(String(_info.get(what, "track.json"))))
		files[what] = [FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	return [_grown.info if _grown != null else null, files]


# ---------------------------------------------------------------- trees
func begin() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_was_kept = true                    # nothing has to be worked out that would be worth keeping
	_shades_kept = true
	_far.resize(_nx * _nz)
	_grown_far.resize(_nx * _nz)
	_grown_road.resize(_nx * _nz)
	_job = WorkerThreadPool.add_group_task(func(i: int) -> void:
		var piece := Vector2i(i % _nx, i / _nx)
		var t := trees_of(piece)
		if t.is_empty():
			return
		var road := PackedFloat32Array()
		var rest := PackedFloat32Array()
		var at := _base + _nx * _nz * 4 + _bytes.decode_u32(16 + i * 4) * TREE_BYTES
		for k in t.size() / 16:
			var far := _bytes[at + k * TREE_BYTES + 10] * 2.0
			if far > 0.0:
				road.append_array(t.slice(k * 16, k * 16 + 16))
				road[road.size() - 4] = far            # for tree_far.gdshader in the place of the tint
			else:
				rest.append_array(t.slice(k * 16, k * 16 + 16))
		var all := _centred(t, _middle(piece))
		var dark: Array = [null if rest.is_empty() else _centred(rest, _middle(piece)), null if road.is_empty() else _centred(road, _middle(piece))]
		_lock.lock()
		_grown_far[i] = all
		_grown_road[i] = dark
		_lock.unlock(), _nx * _nz, 6)


func _grown_row(t: PackedFloat32Array, i: int) -> int:
	return int(t[i + 15] * 16.0 + 0.5)


func trees_of(piece: Vector2i) -> PackedFloat32Array:
	_lock.lock()
	var known: Variant = _trees.get(piece)
	_lock.unlock()
	if known != null:
		return known
	var out := PackedFloat32Array()
	if piece.x >= 0 and piece.y >= 0 and piece.x < _nx and piece.y < _nz:
		var i := piece.y * _nx + piece.x
		var a := _bytes.decode_u32(16 + i * 4)
		var b := _bytes.decode_u32(20 + i * 4)
		var low := _bytes.decode_float(_base + i * 4)
		var p := _base + _nx * _nz * 4 + a * TREE_BYTES
		out.resize((b - a) * 16)
		var x0 := _origin.x + piece.x * PIECE
		var z0 := _origin.y + piece.y * PIECE
		for k in range(0, out.size(), 16):
			var row := _bytes[p + 8]
			var own := _bytes[p + 9]
			var wide: float = _bytes[p + 7] * 0.1 * float(_rows[row][0])
			var c := cos(own * 0.77) * wide
			var s := sin(own * 0.77) * wide
			out[k] = c; out[k + 2] = s; out[k + 3] = x0 + _bytes.decode_u16(p) / 256.0
			out[k + 5] = _bytes[p + 6] * 0.2; out[k + 7] = low + _bytes.decode_u16(p + 4) * 0.01
			out[k + 8] = -s; out[k + 10] = c; out[k + 11] = z0 + _bytes.decode_u16(p + 2) / 256.0
			var light := 0.86 + 0.28 * own / 255.0
			var warm := (own * 37 % 256) / 255.0
			out[k + 12] = light * (0.93 + 0.17 * warm); out[k + 13] = light; out[k + 14] = light * (1.05 - 0.14 * warm)
			out[k + 15] = row / 16.0
			p += TREE_BYTES
	_lock.lock()
	if not _trees.has(piece):
		tree_count += out.size() / 16
	_trees[piece] = out
	_lock.unlock()
	return out


func solids(piece: Vector2i, origin: Vector3) -> PackedFloat32Array:
	var t := trees_of(piece)
	var out := PackedFloat32Array()
	for i in range(0, t.size(), 16):
		if _rows[_grown_row(t, i)][1] and _beside.has(Vector2i((Vector2(t[i + 3], t[i + 11]) / 16.0).floor())):
			out.append_array([t[i + 3] - origin.x, t[i + 7] + 1.1, t[i + 11] - origin.z, clampf(0.0115 * t[i + 5], 0.10, 0.38), 3.0])
	return out


# ---------------------------------------------------------------- hedges, bushes and grass
func _grow(layer: String, cell: Vector2i) -> Dictionary:
	if layer == "grown":
		return super(layer, cell)
	return _bush_row(cell) if layer == "scrub" else _turf(cell)


func _bush_row(cell: Vector2i) -> Dictionary:
	var out := {}
	if _low.is_empty() or cell.x < 0 or cell.y < 0 or cell.x >= _nx * 4 or cell.y >= _nz * 4:
		return out
	var i := cell.y * _nx * 4 + cell.x
	var base := 12 + (_nx * _nz * 16 + 1) * 4
	for k in range(_low.decode_u32(12 + i * 4), _low.decode_u32(16 + i * 4)):
		var p := base + k * LOW_BYTES
		var x := _origin.x + cell.x * CELL + _low.decode_u16(p) / 1024.0
		var z := _origin.y + cell.y * CELL + _low.decode_u16(p + 2) / 1024.0
		var tall := _low[p + 4] * 0.02
		var wide := _low[p + 5] * 0.02
		var own := _low[p + 7]
		var light := 0.86 + 0.28 * ((own * 57 + k * 13) % 256) / 255.0
		var name: String = ["bush0", "bush1", "hedge", "fern", "hedge_end"][_low[p + 6]]
		var buf: PackedFloat32Array = out.get(name, PackedFloat32Array())
		if _low[p + 6] == Low.HEDGE or _low[p + 6] == Low.HEDGE_END:
			# A metre of hedge: along its line it follows the ground, across it stands upright.
			var a := own * (PI if _low[p + 6] == Low.HEDGE else TAU) / 256.0
			if tall > HIGH_FROM:
				name = name.replace("hedge", "hedge_high")
				buf = out.get(name, PackedFloat32Array())
			if _low[p + 6] == Low.HEDGE and k % 2 == 1:
				a += PI          # every other one the other way round: or a hedge was the same metre again and again
			var way := Vector2(cos(a), sin(a))
			var rise := _raster.height_at(x + way.x * 0.5, z + way.y * 0.5) - _raster.height_at(x - way.x * 0.5, z - way.y * 0.5)
			buf.append_array([way.x, 0.0, -way.y * wide, x, clampf(rise, -1.0, 1.0), tall, 0.0, _raster.height_at(x, z) - 0.05, way.y, 0.0, way.x * wide, z, light, light, light, 1.0])
		elif name == "fern":
			_add(buf, x, z, own * 0.31, wide, tall, 0.03, Color(light, light, light))
		else:
			_lay(buf, x, z, own * 0.31, wide * 0.5, tall, Color(light * 0.70, light * 0.64, light * 0.62))
		out[name] = buf
	return out


## Lawns are short and even, banks and meadows have longer grass in clumps with flowers. The map says what grows on every
## quarter of a metre, and the colour is that of the ground there, so that the grass ends without a line.
func _turf(cell: Vector2i) -> Dictionary:
	var out := {}
	var place: Variant = _grass_at.get(cell)
	if place == null:
		return out
	var raw := _grass_file.slice(place[0], int(place[0]) + int(place[1])).decompress(DOTS * DOTS + COLOURS * COLOURS * 3, FileAccess.COMPRESSION_DEFLATE)
	if raw.size() < DOTS * DOTS:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + 4713
	var odd := {}
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	var share := GRASS_SHARE[plants]
	var many := int(CELL * CELL * 6.6 * share)
	var spot := Vector2.ZERO
	var thick := 1.0
	for i in many:
		var u := rng.randf() * CELL
		var v := rng.randf() * CELL
		if i % 7 == 0:
			spot = Vector2(u, v)
			thick = rng.randf_range(0.35, 1.3)
		var roll := rng.randf()
		var own := rng.randf()
		var kind := raw[int(v * 4.0) * DOTS + int(u * 4.0)]
		if kind == 0:
			continue
		if kind != Grows.LAWN and kind != Grows.STRIP:          # in clumps: a few tufts share a place
			u = clampf(spot.x + (u / CELL - 0.5) * thick * 2.4, 0.0, CELL - 0.01)
			v = clampf(spot.y + (v / CELL - 0.5) * thick * 2.4, 0.0, CELL - 0.01)
			kind = raw[int(v * 4.0) * DOTS + int(u * 4.0)]
			if kind == 0:
				continue
		var x := x0 + u
		var z := z0 + v
		var q := DOTS * DOTS + (int(v * 0.5 + 0.5) * COLOURS + int(u * 0.5 + 0.5)) * 3
		var col := Color(pow(raw[q] / 400.0, 2.0), pow(raw[q + 1] / 400.0, 2.0), pow(raw[q + 2] / 400.0, 2.0))
		var light := 0.92 + 0.16 * own
		var what := "lawn"
		var wide := LAWN_WIDE * (0.85 + 0.3 * roll)
		var tall := 0.050 + 0.022 * own
		if kind == Grows.STRIP:          # seldom mown, and no tuft hangs far over the kerb
			wide *= 0.6
			tall = 0.07 + 0.07 * own * own
		elif kind == Grows.LAWN:
			if roll < 0.010 and own < 0.6:
				what = "flowers"
				wide = 0.11
				tall = 0.10 + 0.04 * own
				col = Color.WHITE
		else:
			what = "grass"
			tall = lerpf(0.16, 0.46, own * own) if kind == Grows.ROUGH else lerpf(0.10, 0.24, own)
			var stand := sin(x * 0.11 + sin(z * 0.07) * 2.0) * sin(z * 0.13 + sin(x * 0.05) * 2.0)
			if kind == Grows.WOOD and roll > 0.16:
				continue
			if kind == Grows.FIELD and roll > 0.5:
				continue
			if kind == Grows.ROUGH and stand > 0.35 and roll < 0.22:
				what = "tall"
				tall *= 1.5
			elif kind == Grows.ROUGH and stand < 0.1 and roll < 0.045:
				what = "flowers"
				tall = 0.22 + 0.14 * own
				col = Color.WHITE
			wide = tall
		if what != "flowers":
			col = Color(col.r * light * (0.88 + 0.10 * roll), col.g * light * 1.03, col.b * light)
		var blades := what != "flowers"
		if what == "grass" or what == "lawn":
			what += "/%d" % (int(v / TURF) * int(CELL / TURF) + int(u / TURF) + 1)
		var list: Dictionary = odd if blades and i % 2 == 1 else out          # every other one first: see _place()
		if not list.has(what):
			list[what] = PackedFloat32Array()
		var buf: PackedFloat32Array = list[what]
		_add(buf, x, z, own * 40.0 + roll * 7.0, wide, tall, 0.0, col)
		var k := buf.size() - 16
		buf[k + 7] += STRIP_UP - 0.012 if kind == Grows.STRIP else -0.012
		# It stands on the slope and has its light.
		var east := clampf(_raster.height_at(x + 0.6, z) - _raster.height_at(x - 0.6, z), -1.4, 1.4) / 1.2
		var south := clampf(_raster.height_at(x, z + 0.6) - _raster.height_at(x, z - 0.6), -1.4, 1.4) / 1.2
		buf[k + 4] = east * buf[k] + south * buf[k + 8]
		buf[k + 6] = east * buf[k + 2] + south * buf[k + 10]
		list[what] = buf
	for what: String in odd:
		var all: PackedFloat32Array = out.get(what, PackedFloat32Array())
		all.append_array(odd[what])
		out[what] = all
	# Further off the blades are drawn in larger batches. Every other tuft comes first in these too.
	var across := int(CELL / TURF)
	var wider := int(CELL / WIDER)
	for what: String in out.keys():
		if not what.contains("/"):
			continue
		var k := int(what.get_slice("/", 1)) - 1
		var to := "far %s/%d" % [what.get_slice("/", 0), (k / across) * wider / across * wider + (k % across) * wider / across + 1]
		var all: PackedFloat32Array = out[what]
		var half := (all.size() / 16 + 1) / 2 * 16
		_mark(all, half)
		out[what] = all
		var first: PackedFloat32Array = out.get(to, PackedFloat32Array())
		first.append_array(all.slice(0, half))
		out[to] = first
	if out.has("tall"):
		var all: PackedFloat32Array = out["tall"]
		_mark(all, (all.size() / 16 + 1) / 2 * 16)
		out["tall"] = all
	return out


## A red below 0 tells the shader which tufts shrink away first.
static func _mark(all: PackedFloat32Array, from: int) -> void:
	for k in range(from + 12, all.size(), 16):
		all[k] *= -1.0


# ---------------------------------------------------------------- what they are drawn with
func _put(name: String, mesh: Mesh, from: float, to: float) -> void:
	_models[name] = mesh
	_reaches[name] = Vector2(from, to)


## A name's versions follow each other with distance: "", "-", "~"; "#" is what throws its shadow.
func _low_models() -> void:
	var made := func(kind: String, bend: float, flutter: float, from: float, to: float, band_from: float, band_to: float) -> ShaderMaterial:
		var m := LowPlants.material(kind, _sway_code(), _grown.twigs, _grown.twigs_relief)
		m.set_shader_parameter("snow_lies", SNOW_LIES)
		m.set_shader_parameter("by_twigs", true)
		return _set_range(m, false, bend, flutter, from, to, band_from, band_to)
	for stiff: bool in [false, true]:
		var bend := 0.10 if stiff else 0.30
		var dark := _shade_material(bend)
		dark.set_shader_parameter("ends", LOW_SHADE)
		var from := 0.0
		var meshes: Array = LOW_MESHES if stiff else BUSH_MESHES
		for k in meshes.size():
			var to: float = meshes[k][0]
			var share: float = meshes[k][1]
			var last := k == meshes.size() - 1
			var m: ShaderMaterial = made.call("", bend, 0.4, from, to - (LOW_FADE if last else 0.0), 0.01, LOW_FADE if last else 0.01)
			m.set_shader_parameter("thinning", LOW_THIN if stiff else BUSH_THIN)
			m.set_shader_parameter("plain", k > 0)
			m.set_shader_parameter("steady", true)
			if stiff:
				for h: Array in HEDGES:
					_put(h[0] + VERSIONS[k], _hedge(h[1], 0.26, share, m), from, to)
					_put(h[0] + "_end" + VERSIONS[k], _hedge_end(h[1], 0.27, share, m), from, to)
			else:
				for b: Array in LOW_BUSHES:
					_put(b[0] + VERSIONS[k], LowPlants.heaps(b[2], b[1], 2, m, false, 1.0, share, true, HOLD), from, to)
			from = to
		if stiff:
			for h: Array in HEDGES:
				_put(h[0] + "#", _hedge(0.0, 0.0, 1.0, dark), 0.0, LOW_SHADE.y)
		else:
			for b: Array in LOW_BUSHES:
				_put(b[0] + "#", LowPlants.heaps(b[2], b[1], 0, dark, true), 0.0, LOW_SHADE.y)
	var leafy: ShaderMaterial = made.call("", 1.0, 0.3, 0.0, TURF_TO - TURF_FADE, 0.0, TURF_FADE)
	_put("flowers", LowPlants.stalks(LowPlants.Twig.HERB, 3, leafy), 0.0, TURF_TO)
	_put("fern", LowPlants.fern(5, leafy), 0.0, TURF_TO)
	var start := 0.0
	for k in TURF_MESHES.size():
		var to: float = TURF_MESHES[k][0]
		var share: float = TURF_MESHES[k][1]
		var last := k == TURF_MESHES.size() - 1
		var m: ShaderMaterial = made.call("GRASS", 1.4, 0.3, start, to - (TURF_FADE if last else 0.0), 0.01, TURF_FADE if last else 0.01)
		m.set_shader_parameter("tip", Vector3(1.0, 1.06, 0.90))
		m.set_shader_parameter("airy", 0.7)
		m.set_shader_parameter("thinning", TURF_THIN)
		m.set_shader_parameter("fewer", Vector4(TURF_GO.x, TURF_GO.y, 1.0, 1.0))
		m.set_shader_parameter("others", 0.5)
		var far := "far " if start >= 32.0 else ""          # larger batches, without the other half: see _turf()
		_put(far + "grass" + VERSIONS[k], LowPlants.grass(3, 24, 2 if k < 3 else 1, 0.0065, 0.42, m, share), start, to)
		_put(far + "lawn" + VERSIONS[k], _lawn(5, 46, 0.0034, m, share), start, to)
		_put("tall" + VERSIONS[k], LowPlants.grass(9, 18, [3, 3, 2, 1][k], 0.0050, 0.24, m, share), start, to)
		start = to


## Mown grass: many short blades cut at one height. One unit is half its width and its height.
func _lawn(seed_value: int, blades: int, wide: float, mat: Material, share: float) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for b in blades:
		var a := b * 2.399963 + rng.randf_range(-0.5, 0.5)
		var r := sqrt((b + 0.5) / blades)
		var foot := Vector3(cos(a) * r, -0.1, sin(a) * r)
		var way := rng.randf() * TAU
		var over := Vector3(cos(way), 0, sin(way)) * rng.randf_range(0.02, 0.13)
		var side := Vector3(cos(way + PI * 0.5 + rng.randf_range(-0.6, 0.6)), 0, sin(way + PI * 0.5))
		var tall := rng.randf_range(0.8, 1.1)
		var light := rng.randf_range(0.84, 1.14)
		var warm := rng.randf_range(0.92, 1.08)
		var n := side.normalized().cross(Vector3.UP + over).normalized()
		var turn := LowPlants.rank(b)
		if turn > share:
			continue
		var k := m.verts.size()
		for j in 3:
			var t := j / 2.0
			for q: float in ([-1.0, 1.0] if j < 2 else [0.0]):
				m.verts.append(foot + Vector3.UP * tall * t + over * t * t)
				m.normals.append(n)
				m.uvs.append(Vector2(0.0, t))
				m.colours.append(Color(light * warm * 0.8, light * 0.8, light * 0.8, lerpf(0.45, 1.0, t)))
				var s := side * q * wide * (1.0 - 0.45 * t)
				m.sides.append_array([s.x, s.y, s.z, 1.0 + turn])
		m.corners.append_array([k, k + 1, k + 3, k, k + 3, k + 2, k + 2, k + 3, k + 4])
	return m.done(mat)


## A metre of clipped hedge along X, one unit wide and tall: twigs that stand out of a dark core. `high`: metres of height it is
## made for, 0 for its shadow. `share`: how much of them is there. Each twig has its place from a series that is spread evenly
## over the hedge wherever it is cut off, and the last of it goes first: so the twigs left never stand in bunches with the bare
## core between them.
func _hedge(high: float, long: float, share: float, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var many := roundi(HEDGE_TWIGS * (2.0 * high + 0.7)) if high > 0.0 else 0
	var core := 0.36 if many > 0 else 0.42
	var top := 0.86 if many > 0 else 0.92
	for f: Array in [[Vector3(0, 0, core), Vector3.RIGHT, Vector3.UP], [Vector3(0, 0, -core), Vector3.LEFT, Vector3.UP], [Vector3(0, top, 0), Vector3.RIGHT, Vector3.FORWARD],
			[Vector3(0.5, 0, 0), Vector3.FORWARD, Vector3.UP], [Vector3(-0.5, 0, 0), Vector3.BACK, Vector3.UP]]:
		var out: Vector3 = (f[0] as Vector3).normalized() if (f[0] as Vector3).y == 0.0 else Vector3.UP
		var a: Vector3 = f[1] * (0.52 if absf((f[1] as Vector3).x) > 0.5 else core)
		var up: Vector3 = f[2]
		var lo: Vector3 = f[0] - (Vector3.UP * 0.1 if up == Vector3.UP else up * core)
		var hi: Vector3 = f[0] + (up * top if up == Vector3.UP else up * core)
		for p: Array in [[lo - a, 0.0], [lo + a, 0.0], [hi + a, 0.3], [lo - a, 0.0], [hi + a, 0.3], [hi - a, 0.3]]:
			m.corners.append(m.verts.size())
			m.verts.append(p[0])
			m.normals.append(out)
			m.uvs.append(Vector2(2.0 + (p[0] as Vector3).x * 0.5, p[1]))
			m.colours.append(HEDGE_CORE)
	for k in many:
		# Both sides and the top, each spot as likely as the next.
		var u := (fposmod(k * 0.7548776662 + 0.5, 1.0) - 0.5) * 1.06
		var w := fposmod(k * 0.5698402910 + 0.5, 1.0) * (2.0 * high + 0.7)
		var at: Vector3
		var out: Vector3
		if w < 2.0 * high:
			var side := 1.0 if w < high else -1.0
			at = Vector3(u, (fposmod(w, high) / high * 0.92 + 0.02) * high, side * 0.46)
			out = Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0.2, 1.0), side * 0.75)
		else:
			at = Vector3(u, 0.97 * high, ((w - 2.0 * high) / 0.7 - 0.5) * 0.92)
			out = Vector3(rng.randf_range(-0.7, 0.7), 0.9, rng.randf_range(-0.7, 0.7))
		var first := m.normals.size()
		_hedge_twig(m, rng, k, many, at, out.normalized(), long, high, share)
		# Lit as part of a long hedge: not rounded off at the ends of its metre, or light and snow lay on it in stripes.
		for i in range(first, m.normals.size()):
			m.normals[i] = (Vector3(0.0, 0.35, at.z) + out.normalized() * Vector3(0.4, 1.0, 1.0) * long * 0.7).normalized()
	return _pressed(m, high).done(mat)


## Twigs for the end of a hedge, over the bare core of its last metre.
func _hedge_end(high: float, long: float, share: float, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	var many := roundi(HEDGE_TWIGS * 1.1 * high)
	for k in many:
		var at := Vector3(0.52, (fposmod(k * 0.5698402910 + 0.5, 1.0) * 0.94 + 0.02) * high, (fposmod(k * 0.7548776662 + 0.5, 1.0) - 0.5) * 0.90)
		_hedge_twig(m, rng, k, many, at, Vector3(0.75, rng.randf_range(0.2, 1.0), rng.randf_range(-0.7, 0.7)).normalized(), long, high, share)
	return _pressed(m, high).done(mat)


func _hedge_twig(m: LowPlants, rng: RandomNumberGenerator, k: int, many: int, at: Vector3, out: Vector3, long: float, high: float, share: float) -> void:
	var size := long * rng.randf_range(0.8, 1.2)
	var light := rng.randf_range(0.80, 1.14)
	var roll := rng.randf() * TAU
	var open := clampf(0.42 + 0.6 * at.y / high, 0.4, 1.0)
	var turn := (k + 0.5) / many
	if turn <= share:
		m.twig(LowPlants.Twig.BILBERRY if k % 3 else LowPlants.Twig.BUSH, at - out * size * 0.72, out, size, roll, Color(light * 0.92, light * 0.90, light * 0.86), open * 0.5, open, 1, 0.0, 1.2, turn, HOLD)


## Twigs made in metres for a hedge that high, in a model of one unit.
func _pressed(m: LowPlants, high: float) -> LowPlants:
	for i in m.verts.size():
		if i * 4 + 3 < m.sides.size() and m.sides[i * 4 + 3] > 0.5:
			m.verts[i].y /= high
			m.sides[i * 4 + 1] /= high
	return m


## The middle of a cell, or of the part of it that the name of its plants ends in.
func _part_middle(cell: Vector2i, key: String) -> Vector2:
	if not key.contains("/"):
		return _centre(cell)
	var k := int(key.get_slice("/", 1)) - 1
	var side := _side(key)
	var n := int(CELL / side)
	return _origin + Vector2(cell) * CELL + Vector2(k % n + 0.5, k / n + 0.5) * side


func _side(key: String) -> float:
	return CELL if not key.contains("/") else WIDER if key.begins_with("far ") else TURF


## Notes what has to be put up for a cell. Doing it takes milliseconds, so follow() does it a little at a time.
func _place(layer: String, cell: Vector2i, grown: Dictionary) -> void:
	if layer == "grown":
		super(layer, cell, grown)
		return
	if (_cells[layer] as Dictionary).has(cell):
		return
	var nodes: Array = []
	_cells[layer][cell] = nodes
	for key: String in grown:
		if (grown[key][0] as PackedFloat32Array).is_empty():
			continue
		var name := key.get_slice("/", 0)
		for model: String in [name, name + "-", name + "~", name + "=", name + "#"]:
			if _models.has(model) and not GrownCell.without.has(model):
				_to_put.append([nodes, layer, cell, model, grown[key], _part_middle(cell, key), _side(key)])


## Puts up what waits, for at most so many microseconds. Whether there was anything.
func _put_up(budget: int) -> bool:
	if _next_put >= _to_put.size():
		return false
	var began := Time.get_ticks_usec()
	var t0 := Perf.begin()
	while _next_put < _to_put.size():
		var w: Array = _to_put[_next_put]
		_to_put[_next_put] = null
		_next_put += 1
		var held: Variant = (_cells[w[1]] as Dictionary).get(w[2])
		if held == null or not is_same(held, w[0]):
			continue                    # let go of in the meantime
		var model: String = w[3]
		var side: float = w[6]
		var n := _batch(_models[model], w[4], w[5], side, 5.0, model.ends_with("#"))
		var r: Vector2 = _reaches[model]
		n.visibility_range_begin = maxf(r.x - side * 0.75, 0.0)
		n.visibility_range_end = r.y + side * 0.75
		if model == "tall~" or model == "tall=":        # half as many as "far grass" and "far lawn" are from the start
			n.multimesh.visible_instance_count = (n.multimesh.instance_count + 1) / 2
		(w[0] as Array).append(n)
		if Time.get_ticks_usec() - began >= budget:
			break
	if _next_put >= _to_put.size():
		_to_put.clear()
		_next_put = 0
	Perf.end("putting up plants", t0)
	return true


func follow(pos: Vector3) -> void:
	if _ready_to_draw and _put_up(PUT_UP if _to_put.size() - _next_put < 400 else PUT_UP * 3):
		_set_detail()
		_look_near()
		_move_dots()
		return
	super(pos)


## Everything that grows anywhere here is shown once, too small to see, while the start is still being loaded: a street's kind of
## tree may be seen for the first time kilometres on, and that would hold up the picture.
func prime(pos: Vector3) -> void:
	super(pos)
	_put_up(1 << 30)
	if _shown_once or not _ready_to_draw or DisplayServer.get_name() == "headless":
		return
	_shown_once = true
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = pos + Vector3(0, 0.4, 0)
	var one := PackedFloat32Array([0.002, 0, 0, 0, 0, 0.002, 0, 0, 0, 0, 0.002, 0, 1, 1, 1, 1])
	for m: Mesh in _models.values():
		_batch(m, [one, 0.0, 0.0], Vector2.ZERO, 4.0, 4.0, false).reparent(holder, false)
	for row in _grown.near.size():
		for m: Mesh in (_grown.near[row] as Array) + [_grown.shade[row]]:
			var mi := MeshInstance3D.new()
			mi.mesh = m
			mi.scale = Vector3.ONE * 0.002
			mi.extra_cull_margin = 4.0
			holder.add_child(mi)
	for k in 8:
		await get_tree().process_frame
	holder.queue_free()
