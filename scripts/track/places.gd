class_name Places
extends Node3D
## The real places beside a mountain road, from places.json in the track's folder (tools/trackbuilder/
## build_places.py): huts and houses with their footprints and heights, a chapel, car parks with cars, a
## second bridge and streams. A building is one mesh with one material, so it costs one draw call.

enum Of { PLAIN, PLASTER, STONE, BOARDS, ROOF, WINDOW }

const BUILDING_TO := 2600.0     # metres to which buildings are drawn
const PAD_TO := 420.0
const PAD_STEP := 1.0
const STREAM_TO := 330.0
const TIMBER: Array[Color] = [Color(0.135, 0.085, 0.052), Color(0.17, 0.115, 0.075), Color(0.11, 0.078, 0.055)]
const SHUTTERS: Array[Color] = [Color(0.075, 0.14, 0.085), Color(0.26, 0.06, 0.045), Color(0.15, 0.09, 0.05)]
const LAMP := Color(1.0, 0.62, 0.27)

var info: Dictionary
var building_count := 0
var car_count := 0
var _pad_shapes: Array = []
var _stream_shapes: Array = []
var _stream_job := -1
var _pads_kept: Array = []
var _job := -1
var stream_points: Array[PackedVector3Array] = []   # for the sound of water; only streams that always run
var _track: TrackData
var _placed: Array[Vector3] = []     # the parked cars, so that none stands in another
var _parks: Array = []          # [outline as PackedVector2Array, its box, the entry]
var _wall_mat: ShaderMaterial
var _night := -1.0


static func open(track: TrackData) -> Places:
	var file := String(track.info.get("places", ""))
	if file == "":
		return null
	var p := Places.new()
	p.name = "Places"
	p._track = track
	p.info = Data.load_json(track.folder.path_join(file))
	if p.info.is_empty():
		p.free()
		return null
	for park: Dictionary in p.info.get("car_parks", []):
		var outline := PackedVector2Array()
		var o: Array = park["outline"]
		for k in range(0, o.size(), 2):
			outline.append(Vector2(o[k], o[k + 1]))
		var box := Rect2(outline[0], Vector2.ZERO)
		for q in outline:
			box = box.expand(q)
		p._parks.append([outline, box, park])
	p._find_gaps()
	return p


## Marks where a car park joins the road, so that no wall, rail, stone or post is put across its entrance.
func _find_gaps() -> void:
	var open: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	open[0].resize(_track.count())
	open[1].resize(_track.count())
	for park: Array in _parks:
		var near: Rect2 = (park[1] as Rect2).grow(14.0)
		for i in _track.count():
			var p := _track.points[i]
			if not near.has_point(Vector2(p.x, p.z)) or _track.is_bridge(i):
				continue
			for k in 2:
				var right := _track.tangent(i).cross(Vector3.UP).normalized() * (-1.0 if k == 0 else 1.0)
				for out: float in [1.2, 2.6, 4.0, 5.5]:
					var q := p + right * (_track.width_at(i) * 0.5 + out)
					if Geometry2D.is_point_in_polygon(Vector2(q.x, q.z), park[0]):
						open[k][i] = 1
						break
	_track.joined = open


## Tells the plants what is taken, and paints the car parks into the map of the ground for whoever sees them
## from far away. Runs on a worker thread, before anything reads the map.
func mark(cover: GroundCover) -> void:
	cover.taken.resize(cover.road_dm.size())
	for park: Array in _parks:
		_fill(cover, park[0], (park[1] as Rect2), 1.6)
		var box: Rect2 = park[1]
		var z := box.position.y
		while z < box.end.y:
			var x := box.position.x
			while x < box.end.x:
				if Geometry2D.is_point_in_polygon(Vector2(x, z), park[0]):
					cover.paint(x, z, Color(0, 0, 1, 1))
				x += 2.0
			z += 2.0
	for b: Dictionary in info.get("buildings", []):
		for part: Dictionary in b["parts"]:
			var u := _u(part) * (float(part["along"]) * 0.5 + 1.2)
			var v := _v(part) * (float(part["across"]) * 0.5 + 1.2)
			var c := Vector3(part["x"], 0, part["z"])
			var outline := PackedVector2Array()
			for q: Vector3 in [c - u - v, c + u - v, c + u + v, c - u + v]:
				outline.append(Vector2(q.x, q.z))
			var box := Rect2(outline[0], Vector2.ZERO)
			for q in outline:
				box = box.expand(q)
			_fill(cover, outline, box, 1.0)


static func _fill(cover: GroundCover, outline: PackedVector2Array, box: Rect2, more: float) -> void:
	box = box.grow(more)
	var wide := Geometry2D.offset_polygon(outline, more)
	var z := box.position.y
	while z <= box.end.y:
		var x := box.position.x
		while x <= box.end.x:
			for part: PackedVector2Array in wide:
				if Geometry2D.is_point_in_polygon(Vector2(x, z), part):
					cover.take(x, z)
			x += 1.0
		z += 1.0


## Works out the paved grounds and the streams on worker threads. Call once the ground has its final shape.
func begin() -> void:
	var streams: Array = info.get("streams", [])
	_stream_shapes.resize(streams.size())
	if not streams.is_empty():
		_stream_job = WorkerThreadPool.add_group_task(func(k: int) -> void: _stream_shapes[k] = _stream_shape(streams[k]), streams.size())
	_pad_shapes.resize(_parks.size())
	_pads_kept = _track.kept("pads", [_track.info["terrain_near"]["file"], _track.info["places"]], [get_script(), RoadBuilder])
	var known: Variant = TrackData.load_kept(_pads_kept)
	if known is Array and (known as Array).size() == _parks.size():
		_pad_shapes = known
	elif not _parks.is_empty():
		_job = WorkerThreadPool.add_group_task(func(k: int) -> void: _pad_shapes[k] = _pad_shape(_parks[k]), _parks.size())


func _exit_tree() -> void:
	_finish_pads()
	if _stream_job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_stream_job)
		_stream_job = -1


func _finish_pads() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1
		TrackData.keep(_pads_kept, _pad_shapes)


func build(scatter: Scatter) -> void:
	_wall_mat = ShaderMaterial.new()
	_wall_mat.shader = load("res://shaders/building.gdshader")
	Tex.bind(_wall_mat, {"stone_d": "broken_wall_diff", "noise_tex": "noise_mix"})
	Roadside.house_spots = []
	var number := 0
	for b: Dictionary in info.get("buildings", []):
		add_child(_building(b, number))
		number += 1
		for part: Dictionary in b["parts"]:
			scatter.block(part["x"], part["z"], int(ceil(maxf(part["along"], part["across"]) * 0.6 / scatter.raster.res)))
	building_count = number
	_finish_pads()
	for k in _parks.size():
		_pad(_parks[k], _pad_shapes[k], scatter)
	for bridge: Dictionary in info.get("bridges", []):
		_steel_bridge(bridge)
	if _stream_job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_stream_job)
		_stream_job = -1
	for made: Array in _stream_shapes:
		if made[0]:
			stream_points.append(made[1])
		if made.size() > 2:
			_stream(made[2], made[3])
	_stream_shapes.clear()


## Lamps behind the windows come on at dusk. `dark` is 0 by day and 1 at night.
func set_night(dark: float) -> void:
	if _wall_mat != null and absf(dark - _night) > 0.01:
		_night = dark
		_wall_mat.set_shader_parameter("night", dark)


# ---------------------------------------------------------------- one mesh from flat pieces
class Pieces:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colours := PackedColorArray()
	var own := 0.0

	## Four corners in order round the piece, facing `out`. UV: metres from the first corner unless given.
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, of: int, col: Color, uv: Array = []) -> void:
		var n := (b - a).cross(c - a).normalized()
		if n == Vector3.ZERO:
			n = (c - a).cross(d - a).normalized()
		if n.dot(out) < 0.0:
			n = -n
		if uv.is_empty():
			var along := (b - a).normalized()
			if absf(along.y) > absf((d - a).normalized().y):
				along = (d - a).normalized()
			var up := n.cross(along).normalized()
			if up.y < 0.0:
				up = -up
			for q: Vector3 in [a, b, c, d]:
				uv.append(Vector2((q - a).dot(along), (q - a).dot(up)))
		# Godot shows the side from which the corners run clockwise.
		var order := [0, 1, 2, 0, 2, 3] if (b - a).cross(c - a).dot(n) < 0.0 else [0, 2, 1, 0, 3, 2]
		var q := [a, b, c, d]
		for k: int in order:
			verts.append(q[k])
			normals.append(n)
			uvs.append(uv[k])
			uv2s.append(Vector2(of, own))
			colours.append(col)

	## A box about `mid`; e are its three half axes.
	func box(mid: Vector3, e0: Vector3, e1: Vector3, e2: Vector3, of: int, col: Color) -> void:
		for f: Array in [[e0, e1, e2], [e1, e2, e0], [e2, e0, e1]]:
			for s: float in [-1.0, 1.0]:
				var m: Vector3 = mid + f[0] * s
				quad(m - f[1] - f[2], m + f[1] - f[2], m + f[1] + f[2], m - f[1] + f[2], f[0] * s, of, col)

	func commit(mat: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_COLOR] = colours
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mat)
		return mesh


static func _u(part: Dictionary) -> Vector3:
	var a := deg_to_rad(float(part["turn"]))
	return Vector3(cos(a), 0, sin(a))


static func _v(part: Dictionary) -> Vector3:
	var a := deg_to_rad(float(part["turn"]))
	return Vector3(-sin(a), 0, cos(a))


# ---------------------------------------------------------------- buildings
func _building(b: Dictionary, number: int) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + number
	var parts: Array = b["parts"]
	var first: Dictionary = parts[0]
	var origin := Vector3(first["x"], first["ground"][1], first["z"])
	var body := StaticBody3D.new()
	body.name = String(b["name"]) if String(b["name"]) != "" else "House%d" % number
	body.position = origin
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var road := _track.points[clampi(_track.nearest_index(origin), 0, _track.count() - 1)]
	var p := Pieces.new()
	p.own = rng.randf()
	var kind := String(b["kind"])
	for k in parts.size():
		var part: Dictionary = parts[k]
		var u := _u(part)
		var v := _v(part)
		var at := Vector3(part["x"], origin.y, part["z"])
		if (road - at).dot(v) < 0.0:
			v = -v              # +v looks at the road
			u = -u
		if kind == "roof":
			_open_roof(p, part, at - origin, u, v, Color(String(b["roof"])))
		else:
			_volume(p, b, parts, k, at - origin, origin, u, v, rng)
		if kind == "chapel":
			_towers(p, part, at - origin, u if (road - at).dot(u) > 0.0 else -u, v)
		var low := float(part["ground"][0]) - 1.5
		var top := lerpf(float(part["eaves"]), float(part["ridge"]), 0.6)
		var shape := BoxShape3D.new()
		shape.size = Vector3(part["along"], top - low, part["across"])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(Basis(u, Vector3.UP, u.cross(Vector3.UP)), Vector3(at.x, (low + top) * 0.5, at.z) - origin)
		body.add_child(cs)
		if k == 0 and kind != "roof":
			Roadside.house_spots.append([Transform3D(Basis(u, Vector3.UP, u.cross(Vector3.UP)), origin), Vector3(part["along"], top - origin.y, part["across"])])
	var mi := MeshInstance3D.new()
	mi.mesh = p.commit(_wall_mat)
	mi.visibility_range_end = BUILDING_TO
	body.add_child(mi)
	if b.has("sign"):
		_name_board(body, b, origin, road)
	return body


static func _roof_tint(c: Color, kind: String) -> Color:
	# The photo's colours are brighter and flatter than what the sun makes of a real surface here.
	var l := c.srgb_to_linear()
	var g := l.get_luminance()
	var out := Color(lerpf(g, l.r, 1.5), lerpf(g, l.g, 1.5), lerpf(g, l.b, 1.5)) * 0.72
	if kind == "chapel":
		out = Color(0.075, 0.058, 0.045)
	return Color(clampf(out.r, 0.025, 0.4), clampf(out.g, 0.022, 0.4), clampf(out.b, 0.02, 0.4))


func _volume(p: Pieces, b: Dictionary, parts: Array, which: int, at: Vector3, origin: Vector3, u: Vector3, v: Vector3, rng: RandomNumberGenerator) -> void:
	var part: Dictionary = parts[which]
	var kind := String(b["kind"])
	var hu := float(part["along"]) * 0.5
	var hv := float(part["across"]) * 0.5
	var low := float(part["ground"][0]) - origin.y - 1.0
	var high := float(part["ground"][1]) - origin.y
	var eaves := float(part["eaves"]) - origin.y
	var ridge := float(part["ridge"]) - origin.y
	var small: bool = kind in ["shed", "hut", "garage", "service", "chapel"] or hu * hv < 9.0
	var timber: Color = TIMBER[int(p.own * 97.0) % TIMBER.size()]
	var shutters: Color = SHUTTERS[int(p.own * 61.0) % SHUTTERS.size()]
	var under := String(b.get("ground_floor", "white" if p.own < 0.5 else "stone"))
	var over := String(b.get("upper_floor", "timber"))
	var looks := {"white": [Of.PLASTER, Color(0.66, 0.64, 0.59)], "stone": [Of.STONE, Color(0.95, 0.94, 0.90)], "timber": [Of.BOARDS, timber]}
	var storeys := 1 if small else maxi(roundi((eaves - high) / 2.75), 1)
	var step := (eaves - high) / storeys
	var band := high + step if storeys > 1 else eaves
	if small:
		under = "timber"
	# The foot of the wall is stone wherever the ground falls away below the ground floor.
	var corners: Array[Vector3] = [at - u * hu - v * hv, at + u * hu - v * hv, at + u * hu + v * hv, at - u * hu + v * hv]
	for s in 4:
		var a := corners[s]
		var c := corners[(s + 1) % 4]
		var out := ((a + c) * 0.5 - at).normalized()
		_wall(p, a, c, out, low, high + 0.15, Of.STONE, Color(0.80, 0.79, 0.76))
		_wall(p, a, c, out, high + 0.15, band, looks[under][0], looks[under][1])
		if eaves > band + 0.1:
			_wall(p, a + out * 0.07, c + out * 0.07, out, band, eaves, looks[over][0], looks[over][1])
	# Gables, boarded.
	var gable: Array = looks["timber"] if over == "timber" else looks[over]
	for s: float in [-1.0, 1.0]:
		var m := at + u * hu * s * 1.004
		var l := m - v * hv + Vector3.UP * eaves
		var r := m + v * hv + Vector3.UP * eaves
		var t := m + Vector3.UP * ridge
		var w := hv * 2.0
		p.quad(l, r, t, t, u * s, gable[0], gable[1], [Vector2(0, 0), Vector2(w, 0), Vector2(hv, ridge - eaves), Vector2(hv, ridge - eaves)])
	_roof(p, at, u, v, hu, hv, eaves, ridge, 0.45 if small else 0.85, _roof_tint(Color(String(b["roof"])), kind), timber)
	# Windows, storey by storey, wherever the ground is below them and no other part of the house stands.
	var lit := kind != "shed" and kind != "garage" and kind != "service"
	var size := Vector2(0.85, 1.1) if not small else Vector2(0.6, 0.7)
	for side: Array in [[v, u, hu, hv], [-v, u, hu, hv], [u, v, hv, hu], [-u, v, hv, hu]]:
		var out: Vector3 = side[0]
		var along: Vector3 = side[1]
		var half: float = side[2]
		var floors := storeys + (1 if out.is_equal_approx(u) or out.is_equal_approx(-u) else 0)
		for f in floors:
			var y := high + (f + 0.5) * step + 0.1
			var reach := half - 0.9
			if f == storeys:            # in the gable
				y = eaves + 0.9
				if ridge - eaves < 2.6:
					continue
				reach = half * (1.0 - 1.7 / (ridge - eaves)) - 0.3
			var many := maxi(int(reach * 2.0 / (2.5 if not small else 3.2)) + 1, 1)
			if reach < 0.0:
				continue
			for k in many:
				var x := 0.0 if many == 1 else lerpf(-reach, reach, float(k) / (many - 1))
				var proud := 0.10 if f > 0 else 0.03
				var c: Vector3 = at + along * x + out * (float(side[3]) + proud) + Vector3.UP * y
				if out.is_equal_approx(v) and f == 0 and absf(x) < 1.2 and not small:
					continue            # the door is there
				if _in_other(parts, which, origin + c + out * 0.5) or _track.near.height_at(origin.x + c.x + out.x, origin.z + c.z + out.z) - origin.y > y - size.y * 0.5 - 0.15:
					continue
				_window(p, c, along, out, size, shutters, not small, lit and rng.randf() < 0.42)
	var door := at + v * (hv + 0.04)
	var foot := maxf(_track.near.height_at(origin.x + door.x + v.x, origin.z + door.z + v.z) - origin.y, low + 1.0)
	if which == 0 and foot < band - 1.0:
		foot = maxf(foot, high - 1.2) if foot < high else foot
		p.box(door + Vector3.UP * (foot + 1.05), u * 0.62, Vector3.UP * 1.12, v * 0.05, Of.PLAIN, Color(0.42, 0.38, 0.32))
		p.box(door + Vector3.UP * (foot + 1.0) + v * 0.03, u * 0.5, Vector3.UP * 1.02, v * 0.05, Of.BOARDS, timber * 1.25)
		p.box(door + Vector3.UP * (foot - 0.35) + v * 0.5, u * 0.9, Vector3.UP * 0.4, v * 0.55, Of.STONE, Color(0.85, 0.84, 0.8))
	if small:
		return
	# A chimney, and on the bigger houses a balcony along the side that looks at the road.
	var ch := at + u * hu * 0.35 - v * hv * 0.22
	p.box(ch + Vector3.UP * (ridge - 0.2), u * 0.38, Vector3.UP * 1.1, v * 0.38, Of.STONE, Color(0.9, 0.88, 0.84))
	p.box(ch + Vector3.UP * (ridge + 0.95), u * 0.5, Vector3.UP * 0.06, v * 0.5, Of.PLAIN, Color(0.3, 0.29, 0.28))
	if kind == "lodge" and storeys > 1 and which == 0:
		var edge := at + v * (hv + 1.25) + Vector3.UP * band
		var long := hu * 0.86
		p.box(at + v * (hv + 0.65) + Vector3.UP * (band - 0.06), u * long, Vector3.UP * 0.08, v * 0.65, Of.PLAIN, timber * 1.2)
		p.box(edge + Vector3.UP * 1.0, u * long, Vector3.UP * 0.06, v * 0.05, Of.PLAIN, timber * 1.3)
		p.box(edge + Vector3.UP * 0.5, u * long, Vector3.UP * 0.34, v * 0.02, Of.BOARDS, timber * 1.5)
		for s: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			p.box(edge + u * long * s + Vector3.UP * 0.5, u * 0.05, Vector3.UP * 0.52, v * 0.05, Of.PLAIN, timber)
			p.box(at + v * (hv + 0.6) + u * long * s + Vector3.UP * (band - 0.45), u * 0.06, (Vector3.UP * 0.35 + v * 0.45), (Vector3.UP * 0.05 - v * 0.04), Of.PLAIN, timber)


static func _wall(p: Pieces, a: Vector3, b: Vector3, out: Vector3, y0: float, y1: float, of: int, col: Color) -> void:
	if y1 - y0 > 0.05:
		p.quad(a + Vector3.UP * y0, b + Vector3.UP * y0, b + Vector3.UP * y1, a + Vector3.UP * y1, out, of, col)


static func _in_other(parts: Array, which: int, q: Vector3) -> bool:
	for k in parts.size():
		if k == which:
			continue
		var part: Dictionary = parts[k]
		var rel := q - Vector3(part["x"], q.y, part["z"])
		if absf(rel.dot(_u(part))) < float(part["along"]) * 0.5 + 0.3 and absf(rel.dot(_v(part))) < float(part["across"]) * 0.5 + 0.3 and q.y < float(part["ridge"]):
			return true
	return false


static func _roof(p: Pieces, at: Vector3, u: Vector3, v: Vector3, hu: float, hv: float, eaves: float, ridge: float, over: float, tint: Color, timber: Color) -> void:
	var fall := (ridge - eaves) / hv
	var thick := Vector3.UP * 0.2
	var lu := u * (hu + over * 0.8)
	var top := at + Vector3.UP * (ridge + 0.12)
	for s: float in [-1.0, 1.0]:
		var foot := at + v * s * (hv + over) + Vector3.UP * (eaves - fall * over + 0.12)
		var up := (Vector3.UP * hv + v * s * (ridge - eaves)).normalized()
		var a := foot - lu
		var b := foot + lu
		var c := top + lu
		var d := top - lu
		var l := (d - a).length()
		p.quad(a, b, c, d, up, Of.ROOF, tint, [Vector2(0, 0), Vector2((hu + over) * 2.0, 0), Vector2((hu + over) * 2.0, l), Vector2(0, l)])
		p.quad(a - thick, b - thick, c - thick, d - thick, -up, Of.PLAIN, timber * 0.8)
		p.quad(a - thick, b - thick, b, a, v * s, Of.PLAIN, timber * 1.2)
		for e: Array in [[a, d, -u], [b, c, u]]:
			p.quad(e[0] - thick * 1.3, e[1] - thick * 1.3, e[1], e[0], e[2], Of.PLAIN, timber * 1.3)


static func _window(p: Pieces, c: Vector3, along: Vector3, out: Vector3, size: Vector2, shutters: Color, with_shutters: bool, lit: bool) -> void:
	var w := along * size.x * 0.5
	var h := Vector3.UP * size.y * 0.5
	var f := along * 0.07
	var g := Vector3.UP * 0.07
	p.quad(c - w - f - h - g, c + w + f - h - g, c + w + f + h + g, c - w - f + h + g, out, Of.PLAIN, Color(0.60, 0.58, 0.53))
	var glass := c + out * 0.02
	var col := Color(LAMP.r, LAMP.g, LAMP.b, 1.0 if lit else 0.0)
	p.quad(glass - w - h, glass + w - h, glass + w + h, glass - w + h, out, Of.WINDOW, col, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	if with_shutters:
		for s: float in [-1.0, 1.0]:
			var m := c + along * s * (size.x * 0.5 + 0.07 + size.x * 0.25) + out * 0.03
			var q := along * size.x * 0.24
			p.quad(m - q - h, m + q - h, m + q + h, m - q + h, out, Of.PLAIN, shutters)
	p.box(c - h - g + out * 0.08, along * (size.x * 0.5 + 0.1), Vector3.UP * 0.03, out * 0.1, Of.PLAIN, Color(0.5, 0.48, 0.44))


## A roof on posts.
static func _open_roof(p: Pieces, part: Dictionary, at: Vector3, u: Vector3, v: Vector3, col: Color) -> void:
	var hu := float(part["along"]) * 0.5 - 0.3
	var hv := float(part["across"]) * 0.5 - 0.3
	var base := float(part["ground"][1])
	var eaves := float(part["eaves"]) - base
	for x: float in [-1.0, 0.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			p.box(at + u * hu * x + v * hv * y + Vector3.UP * (eaves * 0.5 - 0.6), u * 0.09, Vector3.UP * (eaves * 0.5 + 0.6), v * 0.09, Of.PLAIN, TIMBER[1])
	_roof(p, at, u, v, hu, hv, eaves, float(part["ridge"]) - base, 0.4, _roof_tint(col, "roof"), TIMBER[0])


## The chapel's two slender towers either side of its door, with onion domes and crosses, and a smaller
## dome on the ridge.
static func _towers(p: Pieces, part: Dictionary, at: Vector3, front: Vector3, v: Vector3) -> void:
	var hu := float(part["along"]) * 0.5
	var hv := float(part["across"]) * 0.5
	var base := float(part["ground"][1])
	var ridge := float(part["ridge"]) - base
	var timber := Color(0.15, 0.10, 0.065)
	for s: float in [-1.0, 1.0]:
		var foot := at + front * (hu + 0.1) + v * s * (hv - 0.35)
		p.box(foot + Vector3.UP * (ridge * 0.5 - 0.5), front * 0.72, Vector3.UP * (ridge * 0.5 + 0.7), v * 0.72, Of.BOARDS, timber)
		_dome(p, foot + Vector3.UP * (ridge + 0.2), 0.86)
		_window(p, foot + front * 0.74 + Vector3.UP * ridge * 0.66, v, front, Vector2(0.4, 0.7), timber, false, false)
	_dome(p, at + Vector3.UP * ridge, 0.6)


static func _dome(p: Pieces, at: Vector3, r: float) -> void:
	var rings := [[0.0, 1.15], [0.12, 1.15], [0.2, 0.62], [0.55, 0.60], [0.75, 0.98], [1.1, 1.08], [1.5, 0.78], [1.9, 0.32], [2.4, 0.06], [2.6, 0.05]]
	var col := Color(0.055, 0.085, 0.07)
	for k in rings.size() - 1:
		for s in 8:
			var q: Array[Vector3] = []
			for e: Array in [[k, s], [k, s + 1], [k + 1, s + 1], [k + 1, s]]:
				var a := TAU * float(e[1]) / 8.0
				q.append(at + Vector3(cos(a), 0, sin(a)) * float(rings[e[0]][1]) * r + Vector3.UP * float(rings[e[0]][0]) * r)
			p.quad(q[0], q[1], q[2], q[3], (q[0] + q[1]) * 0.5 - at - Vector3.UP * float(rings[k][0]) * r, Of.PLAIN, col)
	var top := at + Vector3.UP * 2.6 * r
	var gold := Color(0.50, 0.36, 0.10)
	p.box(top + Vector3.UP * 0.4, Vector3.RIGHT * 0.03, Vector3.UP * 0.45, Vector3.BACK * 0.03, Of.PLAIN, gold)
	for y: Array in [[0.55, 0.24], [0.70, 0.12]]:
		p.box(top + Vector3.UP * float(y[0]), Vector3.RIGHT * float(y[1]), Vector3.UP * 0.03, Vector3.BACK * 0.03, Of.PLAIN, gold)


func _name_board(body: Node3D, b: Dictionary, origin: Vector3, road: Vector3) -> void:
	var part: Dictionary = b["parts"][0]
	var v := _v(part)
	var at := Vector3(part["x"], origin.y, part["z"])
	if (road - at).dot(v) < 0.0:
		v = -v
	var high := float(part["ground"][1])
	var y := high - origin.y + 2.35
	var proud := 1.34
	if float(part["eaves"]) - high < 4.2:      # no balcony to hang it on
		y = float(part["eaves"]) - origin.y - 1.45
		proud = 0.12
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis(Vector3.UP.cross(v), Vector3.UP, v), at - origin + v * (float(part["across"]) * 0.5 + proud) + Vector3.UP * (y + 0.9))
	body.add_child(holder)
	var wide := String(b["sign"]).length() * 0.30 + 0.6
	var mesh := BoxMesh.new()
	mesh.size = Vector3(wide, 0.62, 0.06)
	var board := MeshInstance3D.new()
	board.mesh = mesh
	board.material_override = RoadFurniture._mat(Color(0.13, 0.075, 0.04), 0.8)
	board.visibility_range_end = 260.0
	holder.add_child(board)
	RoadFurniture._label(holder, String(b["sign"]), Vector3(0, 0, 0.05), 0.42, Color(0.86, 0.80, 0.62))


# ---------------------------------------------------------------- car parks
## The point of the road a place in a car park belongs to, -1 where none is near.
func _road_by(x: float, z: float, hint: int, reach: int) -> int:
	var near := -1
	var least := 14.0 * 14.0
	for i in range(maxi(hint - reach, 0), mini(hint + reach, _track.count() - 1), 2):
		var d := Vector2(_track.points[i].x - x, _track.points[i].z - z).length_squared()
		if d < least:
			least = d
			near = i
	return near


## Height of the paved ground at a place: the land's, but level with the road where it joins it.
func _pad_height(x: float, z: float, i: int) -> float:
	var g := _track.near.height_at(x, z) + 0.11
	if _track.near.fine_cols > 0:       # finer than the pavement is: none of it may come through
		for q: Vector2 in [Vector2(0.5, 0), Vector2(-0.5, 0), Vector2(0, 0.5), Vector2(0, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]:
			g = maxf(g, _track.near.height_at(x + q.x, z + q.y) + 0.06)
	if i < 0:
		return g
	var p := _track.points[i]
	var right := _track.tangent(i).cross(Vector3.UP).normalized()
	var s := Vector2(x - p.x, z - p.z).dot(Vector2(right.x, right.z))
	var hw := _track.width_at(i) * 0.5
	var y := p.y + clampf(s, -hw, hw) * tan(_track.bank[i]) - 0.03
	# Ground that comes with the track in detail has been brought up to the road already.
	var share := smoothstep(hw + 0.4, hw + (2.0 if _track.near.fine_cols > 0 else 5.5), Vector2(x - p.x, z - p.z).length())
	y = lerpf(y, g, share)
	return maxf(y, g - 0.02) if _track.near.fine_cols > 0 and share > 0.0 else y


## The numbers of one: middle, arrays of the mesh, triangles to drive on, and where along the road it lies.
func _pad_shape(park: Array) -> Array:
	var outline: PackedVector2Array = park[0]
	var box: Rect2 = (park[1] as Rect2).grow(5.0)
	var entry: Dictionary = park[2]
	var hard := 1.0 if String(entry.get("surface", "gravel")) == "asphalt" else 0.0
	var nx := int(box.size.x / PAD_STEP) + 1
	var nz := int(box.size.y / PAD_STEP) + 1
	var inside := PackedFloat32Array()      # metres in from the edge, 0 outside
	inside.resize(nx * nz)
	var gaps := PackedFloat32Array()        # metres from the road's asphalt
	gaps.resize(nx * nz)
	gaps.fill(4.0)
	var heights := PackedFloat32Array()
	heights.resize(nx * nz)
	var hint := _track.nearest_index(Vector3(box.get_center().x, _track.near.height_at(box.get_center().x, box.get_center().y), box.get_center().y))
	var reach := _track.steps(box.size.length() * 0.5 + 12.0)
	for iz in nz:
		for ix in nx:
			var q := box.position + Vector2(ix, iz) * PAD_STEP
			var near := _road_by(q.x, q.y, hint, reach)
			var edge := INF
			for k in outline.size():
				edge = minf(edge, q.distance_to(Geometry2D.get_closest_point_to_segment(q, outline[k], outline[(k + 1) % outline.size()])))
			var within := Geometry2D.is_point_in_polygon(q, outline)
			var depth := edge if within else 0.0
			var under := 0.0
			if near >= 0:
				var right := _track.tangent(near).cross(Vector3.UP).normalized()
				var gap := absf((q.x - _track.points[near].x) * right.x + (q.y - _track.points[near].z) * right.z) - _track.width_at(near) * 0.5
				# It goes on over the shoulder and just under the asphalt, and further down only from more than
				# one step in, or its triangles would dip below the shoulder. The shader ends it in a clean line.
				under = clampf(-1.45 * PAD_STEP - gap, 0.0, 3.0) * 0.25
				gaps[iz * nx + ix] = clampf(gap, -2.0, 4.0)
				if gap < -2.0:
					depth = 0.0
				elif gap < 5.0 and (within or edge < 4.5):
					# The strip that joins it to the road.
					depth = maxf(depth, minf(_between(q, near, outline), 2.0 if within else (4.5 - edge) * 0.8))
			inside[iz * nx + ix] = depth
			heights[iz * nx + ix] = _pad_height(q.x, q.y, near) - under
	var centre := Vector3(box.get_center().x, _track.near.height_at(box.get_center().x, box.get_center().y), box.get_center().y)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	verts.resize(nx * nz)
	normals.resize(nx * nz)
	colours.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			var k := iz * nx + ix
			var q := box.position + Vector2(ix, iz) * PAD_STEP
			verts[k] = Vector3(q.x, heights[k], q.y) - centre
			normals[k] = Vector3(heights[iz * nx + maxi(ix - 1, 0)] - heights[iz * nx + mini(ix + 1, nx - 1)], 2.0 * PAD_STEP, heights[maxi(iz - 1, 0) * nx + ix] - heights[mini(iz + 1, nz - 1) * nx + ix]).normalized()
			colours[k] = Color(hard, minf(inside[k] / 3.0, 1.0), (gaps[k] + 2.0) / 6.0)
	var indices := PackedInt32Array()
	var faces := PackedVector3Array()
	for iz in nz - 1:
		for ix in nx - 1:
			var a := iz * nx + ix
			if maxf(maxf(inside[a], inside[a + 1]), maxf(inside[a + nx], inside[a + nx + 1])) <= 0.0:
				continue
			indices.append_array([a, a + 1, a + nx + 1, a, a + nx + 1, a + nx])
			for k: int in [a, a + 1, a + nx + 1, a, a + nx + 1, a + nx]:
				faces.append(verts[k])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	return [centre, arrays, faces, hint, reach]


## How far a place lies in the strip between the road and a car park, 0 beside the two.
func _between(q: Vector2, near: int, outline: PackedVector2Array) -> float:
	var p := _track.points[near]
	var out := (q - Vector2(p.x, p.z)).normalized()
	var most := 0.0
	for k in 6:
		var at := q + out * (k + 0.6)
		if Geometry2D.is_point_in_polygon(at, outline):
			var edge := INF
			for j in outline.size():
				edge = minf(edge, at.distance_to(Geometry2D.get_closest_point_to_segment(at, outline[j], outline[(j + 1) % outline.size()])))
			most = maxf(most, edge)
	return most


func _pad(park: Array, made: Array, scatter: Scatter) -> void:
	var outline: PackedVector2Array = park[0]
	var centre: Vector3 = made[0]
	var faces: PackedVector3Array = made[2]
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.position = centre
	body.collision_layer = 1 | Breakables.GROUND
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made[1])
	mesh.surface_set_material(0, _pad_material())
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.visibility_range_end = PAD_TO + (park[1] as Rect2).grow(5.0).size.length() * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	add_child(body)
	for q in range(0, outline.size()):
		scatter.block(outline[q].x, outline[q].y, 2)
	scatter.block(centre.x, centre.z, int(minf((park[1] as Rect2).size.x, (park[1] as Rect2).size.y) * 0.4 / scatter.raster.res))
	_park_cars(park, made[3], made[4])


static var _pad_mat: ShaderMaterial


static func _pad_material() -> ShaderMaterial:
	if _pad_mat == null:
		_pad_mat = ShaderMaterial.new()
		_pad_mat.shader = load("res://shaders/pad.gdshader")
		Tex.bind(_pad_mat, {"asphalt_d": "asphalt_02_diff", "gravel_d": "gravel_floor_02_diff", "gravel_n": "gravel_floor_02_nor", "noise_tex": "noise_mix"})
	return _pad_mat


var _road_here := PackedInt32Array()     # the points of the road around the car park being filled


## Metres from the edge of the road to a place in that car park.
func _off_road(c: Vector2) -> float:
	var at := Vector3(c.x, _track.near.height_at(c.x, c.y), c.y)
	var best := -1
	var least := INF
	for i in _road_here:
		var d := at.distance_squared_to(_track.points[i])
		if d < least:
			least = d
			best = i
	return INF if best < 0 else Vector2(_track.points[best].x - c.x, _track.points[best].z - c.y).length() - _track.width_at(best) * 0.5


## Cars in a car park: a row along its far edges, noses out, or behind each other where it is only a strip.
func _park_cars(park: Array, hint: int, reach: int) -> void:
	var entry: Dictionary = park[2]
	var want := int(entry.get("cars", 0))
	if want <= 0:
		return
	var outline: PackedVector2Array = park[0]
	var around := (park[1] as Rect2).grow(16.0)
	_road_here.clear()
	for i in _track.count():
		if around.has_point(Vector2(_track.points[i].x, _track.points[i].z)):
			_road_here.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(entry["at_m"]) + 5
	var slots: Array = []           # [place, direction the nose points]
	if entry.get("lengthwise", false):
		var i := maxi(hint - reach, 0)
		while i < mini(hint + reach, _track.count() - 1):
			var p := _track.points[i]
			var t := _track.tangent(i)
			for side: float in [-1.0, 1.0]:
				var right := t.cross(Vector3.UP).normalized() * side
				var from := INF
				var to := 0.0
				for d in range(2, 26):
					var q := p + right * (d * 0.5 + _track.width_at(i) * 0.5)
					if Geometry2D.is_point_in_polygon(Vector2(q.x, q.z), outline):
						from = minf(from, d * 0.5)
						to = maxf(to, d * 0.5)
				if to - from > 1.2:
					var out := clampf((from + to) * 0.5, 1.7, 5.0) + _track.width_at(i) * 0.5
					slots.append([p + right * out, Vector3(t.x, 0, t.z).normalized() * (side if rng.randf() < 0.85 else -side)])
			i += _track.steps(6.6)
	else:
		for k in outline.size():
			var a := outline[k]
			var b := outline[(k + 1) % outline.size()]
			var mid := (a + b) * 0.5
			var long := a.distance_to(b)
			if long < 2.6:
				continue
			var along := (b - a) / long
			var inward := Vector2(-along.y, along.x)
			if not Geometry2D.is_point_in_polygon(mid + inward * 1.0, outline):
				inward = -inward
			var x := 1.5
			while x < long - 1.2:
				var c := a + along * x + inward * 2.7
				if _off_road(c) > 3.6 and Geometry2D.is_point_in_polygon(c, outline):
					slots.append([Vector3(c.x, 0, c.y), Vector3(-inward.x, 0, -inward.y) * (1.0 if rng.randf() < 0.75 else -1.0)])
				x += 2.7
		if entry.get("rows", false):
			_rows(outline, slots, rng)
	while want > 0 and not slots.is_empty():
		var s: Array = slots.pop_at(rng.randi() % slots.size())
		var at: Vector3 = s[0]
		at.y = 0.0
		var free := true
		for q in _placed:
			# Side by side they need 2.5 m, one behind another 5.6, across each other something between.
			if q.distance_to(at) < (2.5 if not entry.get("lengthwise", false) else 5.6):
				free = false
			elif entry.get("rows", false) and q.distance_to(at) < 5.0 and absf((q - at).dot(s[1])) > 1.0:
				free = false
		var nose: Vector3 = (s[1] as Vector3).rotated(Vector3.UP, rng.randf_range(-0.05, 0.05))
		var i := _road_by(at.x, at.z, hint, reach)
		var fore := at + nose * 1.3
		var aft := at - nose * 1.3
		var y0 := _pad_height(fore.x, fore.z, i)
		var y1 := _pad_height(aft.x, aft.z, i)
		# Only where the ground is flat enough for all four wheels.
		for q: float in [-0.8, 0.0, 0.8]:
			var over := at + nose.cross(Vector3.UP) * q
			if absf(_pad_height(over.x, over.z, i) - (y0 + y1) * 0.5) > 0.13:
				free = false
		if not free or absf(y0 - y1) > 0.4:
			continue
		_placed.append(at)
		# On its four wheels: tilted lengthwise and to the side as the ground is under them.
		var right := nose.cross(Vector3.UP) * 0.72
		var y := PackedFloat32Array()
		for q: Vector3 in [fore - right, fore + right, aft - right, aft + right]:
			y.append(_pad_height(q.x, q.z, i))
		var back := (-nose * 2.6 + Vector3.UP * (y[2] + y[3] - y[0] - y[1]) * 0.5).normalized()
		var up := back.cross(right * 2.0 + Vector3.UP * (y[1] + y[3] - y[0] - y[2]) * 0.5).normalized()
		var holder := Node3D.new()
		holder.transform = Transform3D(Basis(up.cross(back), up, back), Vector3(at.x, (y[0] + y[1] + y[2] + y[3]) * 0.25 + 0.02, at.z))
		add_child(holder)
		var car := RoadFurniture._parked_car(holder, Transform3D.IDENTITY, rng)
		if car != null:
			car.visual.draw_as_one(60.0, 450.0)      # full car parks are a lot of small parts
		car_count += 1
		want -= 1


## Rows across the middle of a wide car park, two and two nose to nose, along its longest side.
func _rows(outline: PackedVector2Array, slots: Array, rng: RandomNumberGenerator) -> void:
	var a := Vector2.ZERO
	var along := Vector2.RIGHT
	var longest := 0.0
	for k in outline.size():
		var b := outline[(k + 1) % outline.size()]
		if outline[k].distance_to(b) > longest:
			longest = outline[k].distance_to(b)
			a = outline[k]
			along = (b - a) / longest
	var inward := Vector2(-along.y, along.x)
	if not Geometry2D.is_point_in_polygon(a + along * longest * 0.5 + inward, outline):
		inward = -inward
	for row in 6:
		var deep := 13.6 + (row / 2) * 16.4 + (row % 2) * 5.2
		var x := -60.0
		while x < longest + 60.0:
			var c := a + along * x + inward * deep
			x += 2.7
			var room := true
			for q: Vector2 in [c, c + inward * 3.4, c - inward * 3.4, c + along * 2.0, c - along * 2.0]:
				room = room and Geometry2D.is_point_in_polygon(q, outline)
			if room and _off_road(c) > 3.6:
				var nose := inward * (1.0 if row % 2 == 0 else -1.0) * (1.0 if rng.randf() < 0.8 else -1.0)
				slots.append([Vector3(c.x, 0, c.y), Vector3(nose.x, 0, nose.y)])


# ---------------------------------------------------------------- the second bridge
## A temporary-looking bridge of bolted steel panels, as stands beside the road's own.
func _steel_bridge(b: Dictionary) -> void:
	var i0 := _track.index_at(float(b["level_at_m"][0]))
	var i1 := _track.index_at(float(b["level_at_m"][1]))
	var a := Vector3(b["from"][0], _track.points[i0].y + 0.05, b["from"][1])
	var c := Vector3(b["to"][0], _track.points[i1].y + 0.05, b["to"][1])
	var t := (c - a).normalized()
	var long := a.distance_to(c)
	var right := t.cross(Vector3.UP).normalized()
	var up := right.cross(t).normalized()
	var half := float(b["width"]) * 0.5
	var mid := (a + c) * 0.5
	var p := Pieces.new()
	var steel := Color(0.075, 0.09, 0.082)
	p.box(-up * 0.12, t * long * 0.5, up * 0.12, right * (half - 0.35), Of.BOARDS, Color(0.085, 0.075, 0.062))
	for s: float in [-1.0, 1.0]:
		var m := right * s * (half - 0.15)
		for y: float in [-0.25, 1.35]:
			p.box(m + up * y, t * long * 0.5, up * 0.07, right * 0.06, Of.PLAIN, steel)
		var bays := maxi(roundi(long / 3.05), 1)
		for k in bays + 1:
			var x := -long * 0.5 + long * k / bays
			p.box(m + t * x + up * 0.55, t * 0.05, up * 0.8, right * 0.05, Of.PLAIN, steel * 0.9)
			if k < bays:
				var bay := long / bays
				for d: float in [-1.0, 1.0]:
					var arm := (t * bay * 0.5 + up * 0.8 * d)
					p.box(m + t * (x + bay * 0.5) + up * 0.55, arm, arm.cross(right).normalized() * 0.035, right * 0.03, Of.PLAIN, steel * 1.1)
	for x in range(0, int(long / 3.05) + 1):
		p.box(t * (-long * 0.5 + x * 3.05) - up * 0.34, t * 0.08, up * 0.12, right * half, Of.PLAIN, steel * 0.8)
	var body := StaticBody3D.new()
	body.name = "SteelBridge"
	body.position = mid
	body.collision_layer = 1 | Breakables.GROUND
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mi := MeshInstance3D.new()
	mi.mesh = p.commit(_wall_mat)
	mi.visibility_range_end = 700.0
	body.add_child(mi)
	var basis := Basis(right, up, -t)
	for e: Array in [[Vector3(0, -0.3, 0), Vector3(half * 2.0, 0.6, long)], [Vector3(half - 0.15, 0.7, 0), Vector3(0.2, 1.7, long)], [Vector3(0.15 - half, 0.7, 0), Vector3(0.2, 1.7, long)]]:
		var box := BoxShape3D.new()
		box.size = e[1]
		var cs := CollisionShape3D.new()
		cs.shape = box
		cs.transform = Transform3D(basis, basis * (e[0] as Vector3))
		body.add_child(cs)
	add_child(body)


# ---------------------------------------------------------------- streams
func _stream_line(s: Dictionary) -> PackedVector3Array:
	var line := PackedVector3Array()
	var l: Array = s["line"]
	for k in range(0, l.size(), 2):
		var x := float(l[k])
		var z := float(l[k + 1])
		# In the lowest ground within two metres of the line on the map.
		var best := Vector3(x, _track.near.height_at(x, z), z)
		for a in 8:
			var q := Vector2(x, z) + Vector2.from_angle(a * TAU / 8.0) * 2.0
			var y := _track.near.height_at(q.x, q.y)
			if y < best.y:
				best = Vector3(q.x, y, q.y)
		line.append(best)
	return line


## Whether it always runs, its line, and where it is seen the middle and the mesh of its water. Runs on a
## worker thread.
func _stream_shape(s: Dictionary) -> Array:
	var line := _stream_line(s)
	var known := [bool(s["always"]), line.duplicate()]
	if line.size() < 4 or DisplayServer.get_name() == "headless":
		return known
	if line[0].y < line[line.size() - 1].y:
		line.reverse()
	var always := bool(s["always"])
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var centre := line[line.size() / 2]
	var run := 0.0
	var half := 1.3 if always else 0.8
	var fine: PackedVector3Array = []
	for k in line.size() - 1:
		for q: float in [0.0, 0.5]:
			fine.append(line[k].lerp(line[k + 1], q))
	for k in fine.size():
		var p := fine[k]
		var t := fine[mini(k + 1, fine.size() - 1)] - fine[maxi(k - 1, 0)]
		var flat := Vector3(t.x, 0, t.z).normalized()
		var right := flat.cross(Vector3.UP).normalized()
		if k > 0:
			run += p.distance_to(fine[k - 1])
		var steep := clampf(-t.y / maxf(Vector2(t.x, t.z).length(), 0.1) * 2.0, 0.0, 1.0)
		for side: float in [-1.0, 0.0, 1.0]:
			var q := p + right * side * half
			verts.append(Vector3(q.x, _track.near.height_at(q.x, q.z) + 0.10, q.z) - centre)
			normals.append(Vector3.UP)
			tangents.append_array([right.x, right.y, right.z, 1.0])
			uvs.append(Vector2(side * 0.5 + 0.5, run))
			colours.append(Color(steep, 1.0 if always else 0.0, 0))
		var i := _track.nearest_index(p)
		var at := _track.points[i]
		# Not across the road or under a wall: it runs in a culvert there.
		if k > 0 and (Vector2(at.x - p.x, at.z - p.z).length() > _track.width_at(i) * 0.5 + 2.4 or p.y < at.y - 2.0):
			var b := (k - 1) * 3
			for e in 2:
				indices.append_array([b + e, b + e + 1, b + e + 4, b + e, b + e + 4, b + e + 3])
	if indices.is_empty():
		return known
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	return known + [centre, arrays]


func _stream(centre: Vector3, arrays: Array) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _stream_material())
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = centre
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = STREAM_TO + mesh.get_aabb().size.length() * 0.5
	add_child(mi)


static var _stream_mat: ShaderMaterial


static func _stream_material() -> ShaderMaterial:
	if _stream_mat == null:
		_stream_mat = ShaderMaterial.new()
		_stream_mat.shader = load("res://shaders/stream.gdshader")
		Tex.bind(_stream_mat, {"noise_tex": "noise_mix"})
	return _stream_mat
