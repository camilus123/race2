class_name OpenLand
extends Forest
## The plants of a track without a map of its ground: a coast with few trees, scrub in patches and dry grass. The track
## asks for them in its scenery block, see "open_land" in MODDING.md.
## Trees stand where Scatter has always put them, as tall and as thick as they were, for a car runs into them there;
## this only draws the grown ones of TreeModels in their place. Scrub, grass and flowers are only to look at. They grow
## where the ground looks as if they did: look() works out the same colours, rock and sand as terrain.gdshader does.

enum CoastTwig { CYPRESS, CYPRESS_2, ICE_PLANT, DEAD, PINE, PINE_2, PINE_YOUNG, BUCKWHEAT, OAK, OAK_2, GUM, GUM_2, COYOTE, SAGE, LUPINE, FLOWERS }

# Which of the grown trees stand for each entry of Scatter.SPECIES.
const TREES := [["cypress", "cypress_b", "cypress_c"], ["cypress_old", "cypress_old_b"], ["pine", "pine_b", "pine_c"], ["oak", "oak_b", "oak_c"], ["gum", "gum_b", "gum_c"], ["pine_young"]]
const BY_WIND := ["cypress", "cypress_old"]        # kinds the wind has shaped: they all lean away from it
const TREES_SEEN := 1100.0         # metres
const SHADES_TO: Array[float] = [120.0, 200.0, 300.0, 400.0]      # metres to which trees throw shadows under a closed sky, by the plants setting
const LOW_TO: Array[float] = [260.0, 360.0, 540.0, 700.0]         # metres to which there is scrub
const LOW_SHARE: Array[float] = [0.45, 0.70, 1.0, 1.0]            # and how much of it
const LOW_STEP := 2.0              # metres between the places a bush may stand
# A bush, and a tuft of grass, is one and the same thing at every distance: from LOW_THIN metres on it has fewer and fewer
# twigs, which grow for the others, see `thinning` in LowPlants. Its meshes only leave out what has gone by then: [metres to
# which it is drawn, share of the twigs it has].
const LOW_THIN := Vector4(17.0, 1.1, 0.13, 0.5)
const LOW_MESHES := [[27.0, 1.0], [60.0, 0.68], [105.0, 0.28], [INF, 0.155]]
# From here on one bush in three stands for all of them, by the plants setting. Were it nearer, a slope seen from the road
# would be bare until one is close to it.
const LOW_ALONE: Array[float] = [150.0, 220.0, 310.0, 400.0]
const LOW_GO := Vector2(0.55, 0.95)        # and over which part of the way there the other two shrink away
const LOW_FADE := 80.0             # half the metres over which the last of them go
const LOW_SHADE := Vector2(75.0, 120.0)     # and over which the shadows of all end
const LAWN_THIN := Vector4(11.0, 0.658, 0.30, 0.63)
const LAWN_MESHES := [[16.0, 1.0], [32.0, 0.88], [60.0, 0.56], [LAWN_TO, 0.37]]
const LAWN_GO := Vector2(18.0, 46.0)        # every other tuft
const LAWN_TO := 105.0
const LAWN_FADE := 24.0            # half the metres over which the last tufts shrink away
const VERSIONS := ["", "-", "~", "="]      # what the names of a plant's meshes end in, from near to far
const LOW_WIDER := Vector2(1.55, 1.12)      # how much wider and taller the one in three gets
const LOW_BUSHES := [["coyote", [CoastTwig.COYOTE], 11], ["sage", [CoastTwig.SAGE], 23], ["lupine", [CoastTwig.LUPINE, CoastTwig.SAGE], 37]]
const HERBS_TO := 140.0            # stalks and mats
const CLUMPS_TO := 260.0           # loose clumps of tall grass
const ROAD_REACH := 24.0           # metres from the road's edge up to which it is known how far off it is
const VERGE_FROM := 1.15           # metres from the road's edge where grass begins: up to there is gravel

var reaches := {}
var _which := ""
var _wind := 0.0                    # which way trees lean
var _scatter: Scatter
var _own := {}                      # what Scatter leaves to this: kind -> true
var _nodes := {}                    # piece -> its batches of far trees
var _sea := 0.0
var _road_at := PackedInt32Array()  # for each corner of the ground near the road the nearest point of it + 1, else 0
var _railed := PackedByteArray()    # for each point of the road whether a guard rail stands there: 1 left, 2 right
var _broad: Image                   # the slow light and dark over the grass
var _shown_once := false
var _low_far: ShaderMaterial        # of the scrub far off
var _low_last: ShaderMaterial       # of the bushes just before that
var _low_near: Array[ShaderMaterial] = []        # of all bushes that are drawn one by one


static func make(track: TrackData, scatter: Scatter) -> OpenLand:
	var asked: Variant = track.scenery("open_land", null)
	if not asked is Dictionary or DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--grown-trees=off") or not TreeModels.exists(String((asked as Dictionary)["trees"])):
		return null
	var f := OpenLand.new()
	f.name = "OpenLand"
	f._track = track
	f._raster = track.near
	f._scatter = scatter
	f._which = String(asked["trees"])
	f._wind = deg_to_rad(float(asked.get("lean_deg", 0.0)))
	f._sea = float(track.info.get("sea_level", 0.0))
	f._origin = Vector2(track.near.x, track.near.z)
	f._nx = (track.near.cols - 1) / track.near.chunk_cells
	f._nz = (track.near.rows - 1) / track.near.chunk_cells
	for kind: String in ["tree", "bush", "tuft"]:          # a mod's own model of one of them stays Scatter's
		f._own[kind] = not FileAccess.file_exists(Data.resolve("props/%s.glb" % kind))
	f._grown = TreeModels.load_all(f._which)
	f.grown_name = "_open%s" % "".join(f._own.values().map(func(own: bool) -> String: return "1" if own else "0"))
	for t: Dictionary in f._grown.trees:
		f._grown_rows[t["name"]] = int(t["row"])
	f._fov = 90.0
	for m: Dictionary in Data.load_json("cameras/default.json").get("modes", []):
		f._fov = minf(f._fov, float(m.get("fov", 62.0)))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grown-without="):
			GrownCell.without = a.get_slice("=", 1).split(",")
	for layer: String in f._layers():
		f._cells[layer] = {}
	return f


## Whether Scatter shall not draw a kind of plant. Trees it still has to work out, for their trunks.
func grows(kind: String) -> bool:
	return kind != "tree" and _own.get(kind, false)


func _layers() -> Dictionary:
	var layers := {"grown": _grown.reach(_detail)}
	if _own["bush"]:
		layers["scrub"] = LOW_TO[plants]
	if _own["tuft"]:
		layers["grass"] = LAWN_TO
	return layers


func begin() -> void:
	_job = WorkerThreadPool.add_group_task(func(_i: int) -> void: _measure_road(), 1)


## Which point of the road each corner of the ground beside it is nearest to.
func _measure_road() -> void:
	var place := _track.kept("road_at", [_track.info["terrain_near"]["file"]], [OpenLand, Roadside])
	var known: Variant = TrackData.load_kept(place)
	if known is Array and (known[0] as PackedInt32Array).size() == _raster.rows * _raster.cols:
		_road_at = known[0]
		_railed = known[1]
	else:
		_road_at.resize(_raster.rows * _raster.cols)
		var best := PackedFloat32Array()
		best.resize(_road_at.size())
		best.fill(INF)
		var n := int(ceil((ROAD_REACH + _track.road_width * 0.5) / _raster.res))
		for i in range(0, _track.count(), _track.steps(2.0)):
			var p := _track.points[i]
			var c0 := roundi((p.x - _raster.x) / _raster.res)
			var r0 := roundi((p.z - _raster.z) / _raster.res)
			for row in range(maxi(r0 - n, 0), mini(r0 + n + 1, _raster.rows)):
				var dz := _raster.z + row * _raster.res - p.z
				for col in range(maxi(c0 - n, 0), mini(c0 + n + 1, _raster.cols)):
					var dx := _raster.x + col * _raster.res - p.x
					var k := row * _raster.cols + col
					if dx * dx + dz * dz < best[k]:
						best[k] = dx * dx + dz * dz
						_road_at[k] = i + 1
		_railed.resize(_track.count())
		for run: Array in Roadside.rail_runs(_track):
			for i in range(maxi(run[0] - _track.steps(12.0), 0), mini(run[1] + _track.steps(12.0) + 1, _track.count())):
				_railed[i] |= 1 if run[2] < 0.0 else 2
		TrackData.keep(place, [_road_at, _railed])


## Whether a guard rail stands at a point of the road, or close to it.
func railed(i: int, side: float) -> bool:
	return _railed[i] & (1 if side < 0.0 else 2) != 0


## Metres from the road's edge, and the height of the ground there: beside the road the verge lies on top of the
## terrain. x is 99 where the road is further off than ROAD_REACH, and -1 on it, beside a bridge or below one.
## z is 1 where a guard rail stands on that side of the road.
func beside_road(x: float, z: float) -> Vector3:
	var high := _raster.height_at(x, z)
	var c := clampi(roundi((x - _raster.x) / _raster.res), 0, _raster.cols - 1)
	var r := clampi(roundi((z - _raster.z) / _raster.res), 0, _raster.rows - 1)
	var i := _road_at[r * _raster.cols + c] - 1
	if i < 0:
		return Vector3(99.0, high, 0.0)
	var here := Vector2(x, z)
	# The map knows the point for the corner of a cell; the nearest for this very place is a few further on.
	for turn in 2:
		var t := _track.tangent(i)
		i = clampi(i + roundi(((here - Vector2(_track.points[i].x, _track.points[i].z)).dot(Vector2(t.x, t.z).normalized())) / _track.spacing), 0, _track.count() - 1)
	var p := _track.points[i]
	var half := _track.width_at(i) * 0.5
	var off := here - Vector2(p.x, p.z)
	var gap := off.length() - half
	var edge := _track.shoulder + _track.verge
	var t := _track.tangent(i)
	var side := signf(t.cross(Vector3.UP).dot(Vector3(off.x, 0.0, off.y)))
	if gap < edge + 1.5:
		if _track.is_bridge(i) or gap < 0.0:
			return Vector3(-1.0, high, 0.0)
		if gap < edge:
			var on_verge := p.y + side * half * tan(_track.bank[i]) - _track.shoulder_drop * minf(gap / _track.shoulder, 1.0) - _track.verge_drop * clampf((gap - _track.shoulder) / _track.verge, 0.0, 1.0)
			high = maxf(high, on_verge) if gap > edge - 1.0 else on_verge
	return Vector3(gap, high, 1.0 if _railed[i] & (1 if side < 0.0 else 2) else 0.0)


# ---------------------------------------------------------------- trees
## One of the trees that Scatter has worked out, as Forest wants them. `at`: where its solid trunk stands, half a metre
## above the ground: there the drawn one stands as well, wherever its foot and its crown are.
func tree(species: int, size: float, yaw: float, vary: float, at: Vector2, col: Color) -> PackedFloat32Array:
	var names: Array = TREES[species]
	var own := fposmod(at.x * 12.9898 + at.y * 78.233, 1.0)
	var t: Dictionary = _grown.trees[_grown_rows[names[int(own * 997.0) % names.size()]]]
	if BY_WIND.has(t["kind"]) or names[0] == "cypress_old":
		yaw = _wind + (fposmod(own * 31.7, 1.0) - 0.5) * 0.9
	var c := cos(yaw)
	var s := sin(yaw)
	# How far off its foot the trunk is at that height: known for a tree of size 1 from 0.2 to 1 metre.
	var off: Array = t["trunk_off"]
	var h := clampf((0.5 / size - 0.2) * 10.0, 0.0, off.size() - 1.001)
	var x := lerpf(off[int(h)][0], off[int(h) + 1][0], h - int(h)) * size
	var z := lerpf(off[int(h)][1], off[int(h) + 1][1], h - int(h)) * size
	var foot := at - Vector2(c * x + s * z, -s * x + c * z)
	var low := INF
	for k in 4:
		var way := Vector2.from_angle(k * PI * 0.5) * 0.5 * size
		low = minf(low, _raster.height_at(foot.x + way.x, foot.y + way.y))
	var y := minf(_raster.height_at(foot.x, foot.y), low + 0.30 * size)
	var tall := float(t["height_m"]) * size
	var wide := tall * float(t.get("wide", 1.0))
	return PackedFloat32Array([c * wide, 0.0, s * wide, foot.x, 0.0, tall, 0.0, y, -s * wide, 0.0, c * wide, foot.y, col.r / 0.95, col.g / 0.975, col.b / 0.8 * (0.94 + 0.12 * vary), int(t["row"]) / 16.0])


func _grown_row(t: PackedFloat32Array, i: int) -> int:
	return int(t[i + 15] * 16.0 + 0.5)


func trees_of(piece: Vector2i) -> PackedFloat32Array:
	_lock.lock()
	var known: PackedFloat32Array = _trees.get(piece, PackedFloat32Array())
	_lock.unlock()
	return known


## What a car runs into comes from Scatter.
func solids(_piece: Vector2i, _origin_: Vector3) -> PackedFloat32Array:
	return PackedFloat32Array()


func piece_of(corner: Vector3) -> Vector2i:
	return Vector2i(((Vector2(corner.x, corner.z) - _origin) / PIECE).round())


## The trees of a piece of terrain as they are drawn from afar, ready for put_up(). Runs on any thread.
func far_batches(piece: Vector2i, trees: PackedFloat32Array) -> Array:
	var made := _centred(trees, _middle(piece))
	var nodes: Array = []
	if not GrownCell.without.has("far"):
		nodes.append(ready_batch(_grown.card, made, _middle(piece), PIECE, 30.0, false))
		_mirrored(nodes[-1])
	if not GrownCell.without.has("farshade"):
		nodes.append(ready_batch(_grown.card_shade, made, _middle(piece), PIECE, 30.0, true))
	return nodes


## The trees of a new piece of terrain. They go when it goes. `nodes`: what far_batches() made of them.
func put_up(parent: Node3D, trees: PackedFloat32Array, nodes: Array) -> void:
	var piece := piece_of(parent.position)
	take_down(piece)
	_lock.lock()
	_trees[piece] = trees
	_lock.unlock()
	_looked.x = INF                     # cells there may have waited for it
	tree_count += trees.size() / 16
	for n: MultiMeshInstance3D in nodes:
		var dark := n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		n.visibility_range_end = (shade_reach() if dark else TREES_SEEN) + PIECE * 0.75
		(_grown_shades if dark else _cards).append(n)
		fill(n)
		add_child(n)
	_nodes[piece] = nodes
	if not parent.tree_exited.is_connected(take_down.bind(piece)):
		parent.tree_exited.connect(take_down.bind(piece))


func take_down(piece: Vector2i) -> void:
	_lock.lock()
	_trees.erase(piece)
	_lock.unlock()
	for n: Node in _nodes.get(piece, []):
		_cards.erase(n)
		_grown_shades.erase(n)
		n.queue_free()
	_nodes.erase(piece)


func set_plants(level: int) -> void:
	super(level)                        # cells already there are made anew for another setting
	if _low_far == null:
		return
	var alone := LOW_ALONE[plants]
	_low_last.set_shader_parameter("shown_to", alone)
	_low_far.set_shader_parameter("shown_from", alone)
	_low_far.set_shader_parameter("shown_to", LOW_TO[plants] - LOW_FADE)
	for m in _low_near:
		m.set_shader_parameter("fewer", Vector4(alone * LOW_GO.x, alone * LOW_GO.y, LOW_WIDER.x, LOW_WIDER.y))
	for b: Array in LOW_BUSHES:
		reaches[b[0] + VERSIONS[-1]].y = alone + 13.0
	reaches["scrub"] = Vector2(alone - 13.0, LOW_TO[plants])


func tree_range() -> float:
	return TREES_SEEN


func shade_reach() -> float:
	return lerpf(SHADES_TO[plants], maxf(_sun_reach, SHADES_TO[plants]), _open_sky)


## Trees are few here: all of them throw their shadow as far as the sun's shadows reach.
func _reach_road() -> void:
	if not _ready_to_draw or absf(shade_reach() - _road_reach) < 1.0:
		return
	_road_reach = shade_reach()
	_grown.far_shade_material.set_shader_parameter("shown_to", _road_reach - GROWN_SHADE_FADE)
	for c in _grown_shades:
		c.visibility_range_end = _road_reach + PIECE * 0.75


## Everything that may grow here is shown once, too small to see, while the start is still being loaded: what the graphics
## card has not met before holds up the picture for a twentieth of a second, and patches are far apart here.
func prime(pos: Vector3) -> void:
	super(pos)
	if _shown_once or not _ready_to_draw or DisplayServer.get_name() == "headless":
		return
	_shown_once = true
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = pos + Vector3(0, 0.4, 0)
	var one := PackedFloat32Array([0.002, 0, 0, 0, 0, 0.002, 0, 0, 0, 0, 0.002, 0, 1, 1, 1, 1])
	var all: Array = [_grown.card, _grown.card_shade] + _models.values()
	for pair: Dictionary in _scatter.variants.get("rock", []):
		all.append_array([pair["near"], pair["far"]])
	for m: Mesh in all:
		for dark: bool in [false, true]:
			_batch(m, [one, 0.0, 0.0], Vector2.ZERO, 4.0, 4.0, dark).reparent(holder, false)
	for m: Mesh in (_grown.near[0] as Array) + [_grown.shade[0]]:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.scale = Vector3.ONE * 0.002
		mi.extra_cull_margin = 4.0
		holder.add_child(mi)
	for k in 8:
		await get_tree().process_frame
	holder.queue_free()


## A cell gets its trees once the terrain under it is there.
func _wanted(pos: Vector3) -> Array:
	var all := super(pos)
	_lock.lock()                        # this runs on another thread while terrain comes and goes
	var there := all.filter(func(w: Array) -> bool: return w[0] != "grown" or _trees.has(Vector2i(w[1].x / 4, w[1].y / 4)))
	_lock.unlock()
	return there


func setup(swap_radius: float) -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1
	_low_models()
	var path: String = Data.resolve("textures/aerial_grass_rock_diff.jpg")
	_broad = Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	_broad.resize(64, 64, Image.INTERPOLATE_TRILINEAR)
	for m: ShaderMaterial in [_grown.far_material, _grown.far_shade_material]:
		m.set_shader_parameter("swap_radius", swap_radius)
	_ready_to_draw = true
	set_twig_shadows(twig_shadows)
	set_plants(plants)


# ---------------------------------------------------------------- what the ground looks like
static func _hash(x: int, y: int) -> int:
	var n := (((x * 1597334673) & 0xffffffff) ^ ((y * 3812015801) & 0xffffffff)) * 1597334673 & 0xffffffff
	return ((n ^ (n >> 15)) * 2246822519 & 0xffffffff) >> 8


static func noise(x: float, y: float) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - ix
	var fy := y - iy
	fx *= fx * (3.0 - 2.0 * fx)
	fy *= fy * (3.0 - 2.0 * fy)
	var a := _hash(ix, iy) * (1.0 - fx) + _hash(ix + 1, iy) * fx
	var b := _hash(ix, iy + 1) * (1.0 - fx) + _hash(ix + 1, iy + 1) * fx
	return (a * (1.0 - fy) + b * fy) * (1.0 / 16777216.0)


static func fbm(x: float, y: float) -> float:
	return noise(x, y) * 0.5 + noise(x * 2.03, y * 2.03) * 0.25 + noise(x * 4.01, y * 4.01) * 0.125 + noise(x * 8.07, y * 8.07) * 0.125


static func fbm2(x: float, y: float) -> float:
	return noise(x, y) * 0.62 + noise(x * 2.03, y * 2.03) * 0.38


## What the ground shows at a place, by the sums of ground_grass() in ground.gdshaderinc and fragment() in
## terrain.gdshader: whoever changes one has to change the other.
class Look:
	var col: Color              # of the grass, as it is close by; alpha: how much of it is rock, sand or bare earth
	var scrub: float            # 0 to 1: how much of the dark patches the ground is painted with for scrub
	var damp: float
	var dry: float
	var field: float            # flowers
	var bloom: float            # below 0.45 orange, then yellow, above 0.56 violet
	var shady: float
	var steep: float
	var high: float             # above the sea


func look(x: float, z: float, gap: float) -> Look:
	var l := Look.new()
	var big := fbm(x * 0.004, z * 0.004)
	var mid := fbm(x * 0.05, z * 0.05)
	var e := _raster.res
	var n := Vector3(_raster.height_at(x - e, z) - _raster.height_at(x + e, z), 2.0 * e, _raster.height_at(x, z - e) - _raster.height_at(x, z + e)).normalized()
	l.steep = 1.0 - n.y
	l.high = _raster.height_at(x, z) - _sea
	var coastal := 1.0 - smoothstep(8.0, 34.0, l.high + (big - 0.5) * 16.0)
	var rock := smoothstep(0.23 - 0.07 * coastal, 0.45 - 0.13 * coastal, l.steep + (mid - 0.5) * 0.36)
	rock = smoothstep(0.3, 0.8, rock)
	var sand := smoothstep(0.30, 0.70, 1.0 - smoothstep(2.0, 5.5, l.high + (mid - 0.5) * 5.5)) * (1.0 - smoothstep(0.30, 0.55, l.steep))
	if gap < 26.0:
		var by := 1.0 - smoothstep(15.0, 30.0, gap + _track.road_width * 0.5)
		by = smoothstep(0.3, 0.7, by + (mid - 0.5) * 2.4 * by * (1.0 - by))
		rock *= 1.0 - by
		sand *= 1.0 - by
	if maxf(rock, sand) > 0.6:
		l.col = Color(0, 0, 0, 1)
		return l
	l.dry = clampf(big * 1.5 - 0.25 + (mid - 0.5) * 0.6, 0.0, 1.0)
	l.damp = smoothstep(0.50, 0.64, fbm2(x * 0.0125 + 3.7, z * 0.0125 + 3.7))
	l.scrub = smoothstep(0.52, 0.66, fbm2(x * 0.021 + 7.3, z * 0.021 + 7.3))
	var bare := smoothstep(0.65, 0.75, fbm2(x * 0.034 + 11.7, z * 0.034 + 11.7)) * 0.7
	l.field = smoothstep(0.56, 0.68, fbm2(x * 0.017 + 41.0, z * 0.017 + 41.0)) * (1.0 - bare)
	l.bloom = noise(x * 0.009 + 90.0, z * 0.009 + 90.0)
	var m := _broad.get_pixel(posmod(floori(x / 190.0 * 64.0), 64), posmod(floori(z / 190.0 * 64.0), 64)).srgb_to_linear()
	var light := lerpf(1.0, (m.r + m.g + m.b) * 0.33 * 3.4, 0.5)
	var c := Vector3(0.0806, 0.0483, 0.0081) * light * Vector3(0.80, 1.36, 0.56).lerp(Vector3(1.55, 1.46, 0.90), l.dry)
	c = c.lerp(c * Vector3(0.52, 0.92, 0.46), l.damp * 0.85)
	c = c.lerp(c * Vector3(0.42, 0.55, 0.36), l.scrub * 0.35)
	c = c.lerp(Vector3(0.19, 0.145, 0.10) * 0.75, bare * 0.7)
	l.shady = clampf(-n.z * 3.0, 0.0, 1.0) * smoothstep(0.04, 0.25, l.steep)
	c = c.lerp(c * Vector3(0.58, 0.80, 0.52), l.shady * 0.55)
	c = c.lerp(c * Vector3(1.12, 1.0, 0.82), clampf(n.z * 3.0, 0.0, 1.0) * smoothstep(0.04, 0.25, l.steep) * 0.4)
	l.col = Color(c.x, c.y, c.z, maxf(maxf(rock, sand), bare * 0.8))
	return l


# ---------------------------------------------------------------- scrub and grass
## What grows in a cell, looked at every so many metres.
func _looks(cell: Vector2i, step: float) -> Array:
	var n := int(CELL / step) + 1
	var out: Array = []
	out.resize(n * n)
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	for i in n * n:
		var x := x0 + (i % n) * step
		var z := z0 + (i / n) * step
		out[i] = look(x, z, beside_road(x, z).x)
	return out


func _taken(x: float, z: float) -> bool:
	return _scatter.built.has(Vector2i(int((x - _raster.x) / _raster.res), int((z - _raster.z) / _raster.res)))


func _grow(layer: String, cell: Vector2i) -> Dictionary:
	if layer == "grown":
		return super(layer, cell)
	return _scrub(cell) if layer == "scrub" else _grass(cell)


## Bushes in patches: coyote brush in the hollows and on the shady sides, sage on the dry ones, lupines between, mats of
## ice plant above the cliffs, dry stalks and clumps of tall grass where it is open.
func _scrub(cell: Vector2i) -> Dictionary:
	var out := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + 4711
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	var looks := _looks(cell, 4.0)
	var n := int(CELL / LOW_STEP)
	var share := LOW_SHARE[plants]
	for i in n * n:
		var x := x0 + (i % n + rng.randf()) * LOW_STEP
		var z := z0 + (i / n + rng.randf()) * LOW_STEP
		var roll := rng.randf()
		var own := rng.randf()
		var tint := rng.randf()
		var what := rng.randf()
		if tint * 7.0 - floorf(tint * 7.0) > share:
			continue
		var l: Look = looks[roundi((z - z0) / 4.0) * 17 + roundi((x - x0) / 4.0)]
		if l.col.a > 0.45 or l.high < 3.0:
			continue
		var group := sin(x * 0.091 + sin(z * 0.053) * 2.3) * sin(z * 0.083 + sin(x * 0.047) * 2.1)       # -1 to 1, some 35 m across
		var by_sea := 1.0 - smoothstep(20.0, 60.0, l.high)
		var thick := clampf(l.scrub * 0.85 + l.shady * 0.35 + l.damp * 0.12 + group * 0.28 + 0.55 * smoothstep(0.30, 0.62, group) - 0.14, 0.0, 0.88) + 0.022
		if roll >= thick and roll < thick + 0.09:              # some more close to the road
			thick += 0.09 * CloseLook.at(x, z) * (1.0 - smoothstep(20.0, 45.0, beside_road(x, z).x))
		var name := ""
		if roll < thick:
			name = "coyote" if what < 0.52 + 0.3 * l.shady - 0.4 * l.dry * (1.0 - l.scrub) else "sage" if what < 0.90 else "lupine"
		elif by_sea > 0.3 and roll < thick + by_sea * 0.35 * smoothstep(0.1, 0.5, -group):
			name = "ice"
		elif roll > 0.955:
			name = "stalks"
		elif roll > 0.955 - 0.16 * smoothstep(0.0, 0.5, l.dry + group * 0.4) and l.shady < 0.5:
			name = "clump"
		else:
			continue
		var gap := beside_road(x, z)
		if gap.x < 2.2 or _taken(x, z) or gap.y - _sea < 2.5:
			continue
		var wide := 0.0
		var tall := 0.0
		var col := Color.WHITE
		match name:
			"coyote":
				wide = lerpf(0.75, 1.9, own * own)
				tall = wide * lerpf(0.52, 0.82, tint)
				col = Color(0.62 + 0.16 * tint, 0.62 + 0.09 * what, 0.58)
			"sage":
				wide = lerpf(0.55, 1.2, own)
				tall = wide * lerpf(0.60, 0.90, tint)
				col = Color(0.56 + 0.10 * tint, 0.58 + 0.08 * what, 0.54)
			"lupine":
				wide = lerpf(0.45, 0.85, own)
				tall = wide * lerpf(0.75, 1.0, tint)
				col = Color(0.7, 0.7, 0.72)
			"ice":
				wide = lerpf(0.7, 1.5, own)
				tall = lerpf(0.16, 0.26, tint)
				col = Color(1.0 + 0.35 * tint, 1.0, 0.9)
			"stalks":
				wide = lerpf(0.26, 0.44, own)
				tall = lerpf(0.36, 0.62, own)
			"clump":
				wide = lerpf(0.45, 0.85, own)
				tall = lerpf(0.50, 0.95, tint)
				col = Color(l.col.r * (1.2 + 0.35 * own), l.col.g * (1.2 + 0.32 * own), l.col.b * 1.3)
		# Low beside the road, so that one looks over it into a bend.
		var most := (0.35 + 0.055 * gap.x) * (1.0 + 0.35 * CloseLook.at(x, z) * smoothstep(3.0, 7.0, gap.x))
		if tall > most:
			wide *= maxf(most / tall, 0.45)
			tall = most
		# Nothing hides a guard rail: in front of it only what is as low as the grass.
		if gap.x < wide * 0.9 + (1.0 if tall < 0.27 or gap.z == 0.0 else _track.shoulder + _track.verge):
			continue
		var buf: PackedFloat32Array = out.get(name, PackedFloat32Array())
		if not _lay(buf, x, z, roll * 40.0 + own * 9.0, wide, tall, col):
			continue
		if gap.x < _track.shoulder + _track.verge:         # there the verge lies on the terrain
			for k: int in [4, 6]:
				buf[buf.size() - 16 + k] = 0.0
			buf[buf.size() - 9] = gap.y - 0.05
		out[name] = buf
		# Far off a third of them, wider, stand for all. The red of the others is below 0, by which the shader knows them.
		if name in ["coyote", "sage", "lupine"] and i % 3 != 0:
			buf[buf.size() - 4] *= -1.0
		elif name in ["coyote", "sage", "lupine"]:
			var far: PackedFloat32Array = out.get("scrub", PackedFloat32Array())
			far.append_array(buf.slice(buf.size() - 16))
			for k: int in [0, 2, 4, 5, 6, 8, 10]:
				far[far.size() - 16 + k] *= LOW_WIDER.y if k == 5 else LOW_WIDER.x
			var c: Color = {"coyote": Color(1, 1, 1), "sage": Color(1.50, 1.18, 1.85), "lupine": Color(1.10, 1.0, 1.35)}[name]
			for k in 3:
				far[far.size() - 4 + k] *= c[k]
			out["scrub"] = far
	return out


## Dry grass everywhere, in tufts that share places, taller in stands; green in the damp folds, with flowers where the
## ground is painted with them. Close beside the road, where one looks at it, more.
func _grass(cell: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell) + 4712
	var out := {}
	var x0 := _origin.x + cell.x * CELL
	var z0 := _origin.y + cell.y * CELL
	var looks := _looks(cell, 2.0)
	var loose := int(15000.0 * GRASS_SHARE[plants])
	var beside := PackedVector2Array()
	var step := _raster.res
	for i in int(CELL / step):
		for k in int(CELL / step):
			var corner := Vector2(x0 + (i + 0.5) * step, z0 + (k + 0.5) * step)
			var off := beside_road(corner.x, corner.y).x
			if off > -0.5 and off < 11.0:
				for m in int(GRASS_BESIDE * GRASS_SHARE[plants] * step * step * (1.0 - smoothstep(5.0, 11.0, off)) + rng.randf()):
					beside.append(corner + Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * step)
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
			x = beside[i - loose].x
			z = beside[i - loose].y
		var roll := rng.randf()
		var own := rng.randf()
		var l: Look = looks[clampi(roundi((z - z0) / 2.0), 0, 32) * 33 + clampi(roundi((x - x0) / 2.0), 0, 32)]
		if l.col.a > 0.25 + 0.3 * roll or l.high < 2.0:
			continue
		var gap := beside_road(x, z)
		if gap.x < VERGE_FROM + own * 0.6 or _taken(x, z):
			continue
		var stand := sin(x * 0.11 + sin(z * 0.07) * 2.0) * sin(z * 0.13 + sin(x * 0.05) * 2.0)
		var what := "grass"
		var close := CloseLook.at(x, z) * smoothstep(2.5, 6.0, gap.x) * (1.0 - smoothstep(15.0, 30.0, gap.x))      # a wilder verge
		var s := lerpf(0.20, 0.52, own * own) * lerpf(0.78, 1.1, near_middle)
		var col := Color(l.col.r * (1.42 + 0.35 * own), l.col.g * (1.52 + 0.24 * roll), l.col.b * 2.2)
		if l.field > 0.3 and roll < 0.05 * l.field and gap.x > 1.8:
			what = "poppies" if l.bloom < 0.54 else "lupines"
			s = lerpf(0.17, 0.30, own)
			col = Color.WHITE
		elif stand > 0.40 - 0.45 * close and roll < 0.34 + 0.12 * close and gap.x > 3.0:
			what = "tall"
			s *= 1.6
		s = minf(s * (1.0 + 0.45 * close), (0.22 + 0.05 * gap.x) * (1.0 + 0.4 * close))
		if gap.z > 0.0 and gap.x < _track.shoulder + _track.verge + 0.2:       # in front of a guard rail
			s = minf(s, 0.13)
		var blades := what == "grass" or what == "tall"
		if what == "grass":
			what = "grass/%d" % ((2 if x - x0 > CELL * 0.5 else 1) + (2 if z - z0 > CELL * 0.5 else 0))
		var other := blades and i % 2 == 1          # every other one shrinks away sooner: the shader knows it by a red below 0
		var buf: PackedFloat32Array = out.get(what, PackedFloat32Array())
		_add(buf, x, z, own * 40.0 + roll * 7.0, s * (1.0 if what != "tall" else 0.8), s, 0.03, col)
		if other:
			buf[buf.size() - 4] *= -1.0
		buf[buf.size() - 9] = gap.y - 0.03 * s
		if gap.x > _track.shoulder + _track.verge:         # it stands on the slope, not on steps in it, and has its light
			var east := clampf((_raster.height_at(x + 1.0, z) - _raster.height_at(x - 1.0, z)) * 0.5, -1.2, 1.2)
			var south := clampf((_raster.height_at(x, z + 1.0) - _raster.height_at(x, z - 1.0)) * 0.5, -1.2, 1.2)
			var q := buf.size() - 16
			buf[q + 4] = east * buf[q] + south * buf[q + 8]
			buf[q + 6] = east * buf[q + 2] + south * buf[q + 10]
		out[what] = buf
	return out


# ---------------------------------------------------------------- what they are drawn with
## The models of everything lower than a tree: name -> [mesh, metres from and to which it is shown]. The versions of one name
## follow each other: "", "-" and "~"; "#" is its shadow.
func _low_models() -> void:
	var give := func(kind: String, bend: float, flutter: float, from: float, to: float, band: float, thin: Vector4) -> ShaderMaterial:
		var m := _set_range(LowPlants.material(kind, _sway_code(), _grown.twigs, _grown.twigs_relief), false, bend, flutter, from, to, 0.01, band)
		if kind == "GRASS":
			m.set_shader_parameter("tip", Vector3(1.10, 1.06, 0.95))
			m.set_shader_parameter("airy", 0.7)
		m.set_shader_parameter("thinning", thin)
		return m
	const WHOLE := Vector4(1.0, 0.0, 1.0, 0.0)
	var dark := _shade_material(0.5)
	dark.set_shader_parameter("ends", LOW_SHADE)
	var from := 0.0
	for k in LOW_MESHES.size():
		var to: float = LOW_MESHES[k][0]
		var last := k == LOW_MESHES.size() - 1
		var m: ShaderMaterial = give.call("", 0.5, 0.7, from, to, 13.0 if last else 0.01, LOW_THIN)
		_low_near.append(m)
		if last:
			_low_last = m
		m.set_shader_parameter("others", 0.667)
		m.set_shader_parameter("dotted", last)
		for b: Array in LOW_BUSHES:
			_put(b[0] + VERSIONS[k], LowPlants.heaps(b[2], b[1], 2, m, false, 1.0, float(LOW_MESHES[k][1]), true), from, to + (13.0 if last else 0.0))
		from = to
	for b: Array in LOW_BUSHES:
		_put(b[0] + "#", LowPlants.heaps(b[2], b[1], 1, dark, true), 0.0, LOW_SHADE.y)
	_low_far = give.call("", 0.5, 0.7, LOW_ALONE[3], LOW_TO[3] - LOW_FADE, LOW_FADE, WHOLE)          # see set_plants() for these distances
	_low_far.set_shader_parameter("band_from", 13.0)
	_low_far.set_shader_parameter("dotted", true)
	_put("scrub", LowPlants.heaps(11, [CoastTwig.COYOTE], 0, _low_far), LOW_ALONE[3] - 13.0, LOW_TO[3])
	var herbs: ShaderMaterial = give.call("", 1.0, 0.4, 0.0, HERBS_TO - 35.0, 35.0, WHOLE)
	_put("ice", LowPlants.mat_of(CoastTwig.ICE_PLANT, 7, 14, herbs), 0.0, HERBS_TO)
	_put("stalks", LowPlants.stalks(CoastTwig.BUCKWHEAT, 3, herbs), 0.0, HERBS_TO)
	const BEND := 2.2
	from = 0.0
	for k in LAWN_MESHES.size():
		var to: float = LAWN_MESHES[k][0]
		var last := k == LAWN_MESHES.size() - 1
		var m: ShaderMaterial = give.call("GRASS", BEND, 0.35, from, to - (LAWN_FADE if last else 0.0), LAWN_FADE if last else 0.01, LAWN_THIN)
		m.set_shader_parameter("fewer", Vector4(LAWN_GO.x, LAWN_GO.y, 1.0, 1.0))
		m.set_shader_parameter("others", 0.5)
		var share: float = LAWN_MESHES[k][1]
		_put("grass" + VERSIONS[k], LowPlants.grass(3, 18, 2 if k < 2 else 1, 0.0076, 0.44, m, share), from, to)
		_put("tall" + VERSIONS[k], LowPlants.grass(9, 17, [3, 2, 1, 1][k], 0.0063, 0.30, m, share), from, to)
		from = to
	var clumps: ShaderMaterial = give.call("GRASS", BEND, 0.35, 0.0, CLUMPS_TO - 60.0, 60.0, Vector4(14.0, 0.5, 0.25, 0.6))
	_put("clump", LowPlants.grass(17, 34, 3, 0.0070, 0.55, clumps), 0.0, CLUMPS_TO)
	var blooms: ShaderMaterial = give.call("", 1.4, 0.3, 0.0, LAWN_TO - LAWN_FADE, LAWN_FADE, WHOLE)
	_put("poppies", LowPlants.stalks(CoastTwig.FLOWERS, 3, blooms), 0.0, LAWN_TO)
	_put("lupines", LowPlants.stalks(CoastTwig.LUPINE, 3, blooms), 0.0, LAWN_TO)


func _put(name: String, mesh: Mesh, from: float, to: float) -> void:
	_models[name] = mesh
	reaches[name] = Vector2(from, to)


func _dress(layer: String, cell: Vector2i, grown: Dictionary) -> Array:
	if layer == "grown":
		return super(layer, cell, grown)
	var nodes: Array = []
	for key: String in grown:
		var name := key.get_slice("/", 0)
		var side := CELL if name == key else CELL * 0.5
		for model: String in [name, name + "-", name + "~", name + "=", name + "#"]:
			if not _models.has(model) or GrownCell.without.has(model):
				continue
			var n := ready_batch(_models[model], grown[key], _part_middle(cell, key), side, 2.5, model.ends_with("#"))
			var r: Vector2 = reaches[model]
			n.visibility_range_begin = maxf(r.x - side * 0.75, 0.0)
			n.visibility_range_end = minf(r.y, LOW_TO[plants]) + side * 0.75
			nodes.append(n)
	return nodes
