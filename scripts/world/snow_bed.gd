class_name SnowBed
extends Node3D
## The snow on the road as something with a height, which wheels press ruts into.
##
## It is kept in metres along and across the road, for a stretch around the player that moves with the car: once here,
## coarsely, for what the tyres feel, and once as a picture on the graphics card, finely, for what is seen. Both are
## written by the same strokes, one for each piece of way of each wheel. Where the road comes into the stretch it gets
## the tracks of those who drove there before, the same ones every time. What leaves the stretch is forgotten.
##
## Heights are shares of the snow's depth: 1 as it fell, 0 pressed flat, above 1 pushed up beside a rut.

const LONG := 204.8              # metres of road that are kept, in a ring
const AHEAD := 140.0             # how far before the car it is made ready
const BEHIND := 56.0             # and how far behind it is kept
const ROW := 0.2                 # metres along and across for each value the tyres feel
const COL := 0.1
const PIXELS := Vector2i(640, 4096)          # of the picture
const SPAN := 12.8               # metres across that are kept, on a road up to 10 m wide; more on a wider one
const LIP := 0.10                # metres beside a tyre where the snow it pushes away piles up
const RIDGE := 1.35              # and how high
const STEP := 0.10               # metres a wheel rolls for each stroke
const OTHERS_TO := 170.0         # metres to which other cars press ruts
# The mesh over the road: rows this many metres apart up to so many metres from the camera.
const FINE: Array = [[0.1, 16.0], [0.2, 48.0], [0.4, 104.0]]
const MESH_BACK := 6.0
const ACROSS := [5, 9, 120, 9, 5]            # columns on the left verge, shoulder, the lanes, the right shoulder and verge
const HOME_STEP := 400.0         # the mesh's own middle is moved this seldom, as each move costs one frame of smoothing

var track: TrackData
var car: Car
var depth := 0.0                 # metres of loose snow; 0 = no more than a dusting, which has no height
var amount := 0.0                # 0..1, how much lies
var presses := 0                 # strokes so far, for the tests
var here := 0.0                  # where the car is along the road

var drag := 0.055                # see "drive" in data/weather/weather.json
var drag_fast := 0.05
var sideways := 2.0
var wall := 0.10
var packed := 1.05
var loose := 0.96

var _span := SPAN
var _rows := 0
var _cols := 0
var _h := PackedFloat32Array()
var _from := 0                   # rows that are ready: from this one up to but not with that one
var _to := 0
var _hint := -1
var _wheels: Array = []          # for each wheel of the car [had a place, along, across, strokes waiting]
var _others := {}                # KnockableCar -> [hint, tick it was last looked at, along and across of its wheels]
var _old: Array = []             # the ways of those who drove here before: [lane, side, phase, height, soft]
var _tick := 0
var _known := {}

var _view: SubViewport
var _item := RID()
var _pts := PackedVector2Array()
var _uvs := PackedVector2Array()
var _cls := PackedColorArray()
var _idx := PackedInt32Array()
var _late: Array = []            # strokes of the player's wheels, shown one step later, as the car itself is
var _drawn_at := -1
var _mats: Array[ShaderMaterial] = []
var _mesh: MeshInstance3D
var _mesh_mat: ShaderMaterial


func setup(track_data: TrackData, player: Car, road: ShaderMaterial) -> void:
	track = track_data
	car = player
	var widest := track.road_width
	for w in track.widths:
		widest = maxf(widest, w)
	_span = maxf(SPAN, ceilf(widest + 2.8))
	_rows = roundi(LONG / ROW)
	_cols = roundi(_span / COL)
	_h.resize(_rows * _cols)
	_h.fill(1.0)
	for k in 4:
		_wheels.append([false, 0.0, 0.0])
	if DisplayServer.get_name() == "headless" or road == null:
		return
	_view = SubViewport.new()
	_view.size = PIXELS
	_view.transparent_bg = true
	_view.use_hdr_2d = true
	_view.disable_3d = true
	_view.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	var brush := Node2D.new()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/snow_press.gdshader")
	brush.material = mat
	_view.add_child(brush)
	_item = brush.get_canvas_item()
	_mats.append(road)
	_make_mesh()
	for m in _mats:
		m.set_shader_parameter("ruts", _view.get_texture())
		m.set_shader_parameter("ruts_size", Vector2(_span, LONG))
	visible = false


## The numbers under "drive" in data/weather/weather.json.
func feel(says: Dictionary) -> void:
	drag = float(says.get("drag", drag))
	drag_fast = float(says.get("drag_fast", drag_fast))
	sideways = float(says.get("sideways", sideways))
	wall = float(says.get("wall", wall))
	packed = float(says.get("packed", packed))
	loose = float(says.get("loose", loose))


## How much lies and how deep. Picking another amount in the menu makes the road new.
func lay(how_much: float, metres: float) -> void:
	if how_much == amount and metres == depth:
		return
	amount = how_much
	depth = metres
	_old.clear()
	if depth <= 0.0:
		# A dusting: everybody's tracks go down to the road.
		for lane: float in [-1.0, 1.0]:
			for k in 3:
				_old.append([lane, k, 0.0, 0.015])
	elif depth < 0.1:
		for lane: float in [-1.0, 1.0]:
			for k in 2:
				_old.append([lane, k + 3, 0.12 + 0.12 * k, 0.03])
	else:
		# Deep snow has buried them, all but a hollow.
		for lane: float in [-1.0, 1.0]:
			_old.append([lane, 7, 0.55, 0.12])
	renew()


## Untouched snow again, for the start of a run.
func renew() -> void:
	_from = 0
	_to = 0
	_hint = -1
	_late.clear()
	_others.clear()
	_pts.clear()
	_uvs.clear()
	_cls.clear()
	_idx.clear()
	for w: Array in _wheels:
		w[0] = false
	visible = amount > 0.0 and depth > 0.0
	if amount > 0.0 and car != null and car.is_inside_tree():
		_follow()
	_tell()


# ---------------------------------------------------------------- places on the road
## [metres along the road, metres right of its middle, height over it, index]
func place(pos: Vector3, hint: int) -> Array:
	var i := _near(pos, hint)
	# Between which two cross-sections of the road it lies. In a bend these fan out, so what counts is how far it is
	# from each of them, not from the points in the middle of the road.
	var a := mini(i, track.count() - 2)
	var before := _past(pos, a)
	for turn in 3:
		if before >= 0.0 or a == 0:
			break
		a -= 1
		before = _past(pos, a)
	var after := _past(pos, a + 1)
	for turn in 3:
		if after < 0.0 or a >= track.count() - 2:
			break
		a += 1
		before = after
		after = _past(pos, a + 1)
	var part := clampf(before / maxf(before - after, 1e-6), 0.0, 1.0)
	var right := _aside(a).lerp(_aside(a + 1), part)         # a little short of a metre in a bend, as the road's own pieces are
	var off := pos - track.points[a].lerp(track.points[a + 1], part)
	return [(a + part) * track.spacing, off.dot(right) / right.length_squared(), off.y, i]


func _aside(i: int) -> Vector3:
	return track.tangent(i).cross(Vector3.UP).normalized()


## Metres that a place lies past the road's cross-section at a point.
func _past(pos: Vector3, i: int) -> float:
	var t := track.tangent(i)
	var off := pos - track.points[i]
	return (off.x * t.x + off.z * t.z) / maxf(Vector2(t.x, t.z).length(), 1e-6)


## The point of the road nearest a place, walked to from the one it was at last, which is a step or two away.
func _near(pos: Vector3, hint: int) -> int:
	if hint < 0 or hint >= track.count():
		return track.nearest_index(pos)
	var i := hint
	var best := track.points[i].distance_squared_to(pos)
	for way: int in [1, -1]:
		while i + way >= 0 and i + way < track.count():
			var d := track.points[i + way].distance_squared_to(pos)
			if d >= best:
				break
			best = d
			i += way
	return i if best < 144.0 else track.nearest_index(pos)


func _index(row: int, col: int) -> int:
	return posmod(row, _rows) * _cols + col


## How high the snow lies there, as a share of its depth. Nothing lies beside the stretch that is kept.
func height_at(along: float, across: float) -> float:
	var row := floori(along / ROW)
	var col := floori((across + _span * 0.5) / COL)
	if row < _from or row >= _to or col < 0 or col >= _cols:
		return 0.0
	return _h[_index(row, col)]


## What a tyre meets: x the snow in its way just before it, as a share of the depth, y how much higher it lies to its
## right than to its left.
func under(along: float, across: float, wide: float, ahead: float) -> Vector2:
	var half := wide * 0.5
	var at := along + ahead
	var load := (height_at(at, across) + height_at(at, across - half * 0.7) + height_at(at, across + half * 0.7)) / 3.0
	return Vector2(load, height_at(along, across + half + COL) - height_at(along, across - half - COL))


## What the snow does to a tyre at a place: x how strongly it holds it back and y pushes it to the right, both as
## shares of the wheel's load, z what is left of the grip.
func grasp(at: Vector3, wide: float, speed: float) -> Vector3:
	if depth <= 0.0 or _hint < 0:
		return Vector3(0.0, 0.0, 1.0)
	var p := place(at, _hint)
	_known[at] = p           # the wheel is asked after again in this step
	if absf(p[2]) > 1.2:
		return Vector3(0.0, 0.0, 1.0)
	var met := under(p[0], p[1], wide, 0.3 if speed >= 0.0 else -0.3)
	var full := depth / 0.10
	var fast := minf(absf(speed) / 27.8, 1.6)
	return Vector3(minf(met.x, RIDGE) * full * (drag + drag_fast * fast * fast), -wall * minf(full, 1.0) * clampf(met.y, -1.0, 1.0), lerpf(packed, loose, clampf(met.x, 0.0, 1.0)))


func right_of_road() -> Vector3:
	return track.tangent(maxi(_hint, 0)).cross(Vector3.UP).normalized()


# ---------------------------------------------------------------- every step
func _physics_process(_dt: float) -> void:
	_tick += 1
	if amount <= 0.0 or car == null or car.def == null:
		return
	_follow()
	# What the player's wheels did in the step before is seen now, as the car is.
	for q: Array in _late:
		_quad(q[0], q[1], q[2], q[3], q[4])
	_late.clear()
	var i := _hint
	for k in mini(car.wheels.size(), 4):
		var w := car.wheels[k]
		var was: Array = _wheels[k]
		if not w.grounded:
			was[0] = false
			continue
		var p: Array = _known[w.contact] if _known.has(w.contact) else place(w.contact, i)
		if absf(p[2]) > 1.2:
			was[0] = false
			continue
		var now := Vector2(p[1], p[0])
		if not was[0] or absf(now.y - float(was[1])) > 4.0:
			_wheels[k] = [true, now.y, now.x]
			_late.append(_press(now, now, car.def.wheel_width, 1.0, 0.0))
			continue
		var before := Vector2(was[2], was[1])
		if before.distance_to(now) < STEP:
			continue
		_late.append(_press(before, now, _footprint(before, now, w), 1.0 - w.skid, 0.0))
		_wheels[k] = [true, now.y, now.x]
	_known.clear()
	_press_others()


## A tyre that slides sideways sweeps a broader way than one that rolls.
func _footprint(before: Vector2, now: Vector2, w: Car.Wheel) -> float:
	var way := (now - before).normalized()
	var nose := -car.global_transform.basis.z
	var along := track.tangent(maxi(_hint, 0))
	var right := along.cross(Vector3.UP).normalized()
	var points := Vector2(nose.dot(right), nose.dot(along)).normalized()
	if w.front:
		points = points.rotated(-car.steer_angle)
	return car.def.wheel_width * absf(points.dot(way)) + 0.24 * absf(points.cross(way))


func _press_others() -> void:
	var n := 0
	for other in KnockableCar.all:
		n += 1
		if (n + _tick) % 3 != 0:
			continue
		if not other.visible or other.def == null or other.global_position.distance_squared_to(car.global_position) > OTHERS_TO * OTHERS_TO:
			_others.erase(other)
			continue
		var known: Array = _others.get(other, [-1, []])
		var axle := other.global_transform
		if axle.basis.y.y < 0.6:
			continue
		var speed := other.cruise if not other.live else other.linear_velocity
		if not (known[1] as Array).is_empty() and speed.length_squared() < 0.04:
			continue                # it stands in its own ruts already
		var spots: Array = []
		var i: int = known[0]
		for z: float in ([other.def.front_z, other.def.rear_z] if speed.length_squared() < 4.0 or other.crashed else [other.def.rear_z]):
			for side: float in [-1.0, 1.0]:
				var p := place(axle * Vector3(side * other.def.half_track, 0.0, z), i)
				i = p[3]
				# The picture is a ring: what is pressed beyond the stretch it holds would show up elsewhere on the road.
				# A car on the leg above or below is near, but may be a kilometre away along the road.
				var on_it: bool = absf(p[2]) < 1.5 and p[0] > _from * ROW + 1.0 and p[0] < _to * ROW - 1.0
				spots.append(Vector2(p[1], p[0]) if on_it else Vector2.INF)
		var had: Array = known[1]
		for k in spots.size():
			var now: Vector2 = spots[k]
			if not now.is_finite():
				continue
			var before := now
			if had.size() == spots.size() and (had[k] as Vector2).is_finite() and (had[k] as Vector2).distance_to(now) < 4.0:
				before = had[k]
			var q := _press(before, now, 0.19, 1.0, 0.02)
			_quad(q[0], q[1], q[2], q[3], q[4])
		_others[other] = [i, spots]
	if _tick % 600 == 0:
		for key: Variant in _others.keys():
			if not is_instance_valid(key):
				_others.erase(key)


## Moves the stretch along with the car.
func _follow() -> void:
	var p := place(car.global_position, _hint)
	_hint = p[3]
	here = p[0]
	var from := floori((here - BEHIND) / ROW)
	var to := floori((here + AHEAD) / ROW)
	if _to <= _from or from >= _to or to <= _from:
		_from = from
		_to = from
		for w: Array in _wheels:
			w[0] = false
		_others.clear()
	if to > _to:
		var first := _to
		_to = to
		_from = maxi(_from, _to - _rows)
		_make(first, to)
	if from < _from and _from - from > 20:      # going back
		var last := _from
		_from = from
		_to = mini(_to, _from + _rows)
		_make(from, last)


## New snow on some rows, with the old tracks in it.
func _make(first: int, last: int) -> void:
	for r in range(first, last):
		var o := posmod(r, _rows) * _cols
		for c in _cols:
			_h[o + c] = 1.0
	var a := first * ROW
	var b := last * ROW
	_quad(Vector2(0.0, a), Vector2(0.0, b), _span * 0.5, -1.0, Color(1.0, 0.0, 0.0, 0.0))
	const PIECE := 1.0
	for way: Array in _old:
		for side: float in [-1.0, 1.0]:
			var d := a
			var before := _old_place(way, side, d)
			while d < b - 0.001:
				var next := minf((floorf(d / PIECE + 0.001) + 1.0) * PIECE, b)
				var now := _old_place(way, side, next)
				# Wind and new snow have filled them here more, there less.
				var filled := clampf(float(way[2]) + 0.22 * (Puddles._noise(next * 0.35, float(way[1]) * 7.0 + way[0]) - 0.35), 0.0, 0.8) if way[2] > 0.0 else 0.0
				var q := _press(before, now, 0.20, 0.7 if depth > 0.0 else 0.5, way[3], filled, first, last)
				_quad(q[0], q[1], q[2], q[3], q[4])
				before = now
				d = next


func _old_place(way: Array, side: float, d: float) -> Vector2:
	var wide := track.width_at(track.index_at(d))
	var n := float(way[1])
	# They all wander together, and each a little from the others, so that the tracks lie over each other.
	var strays := 0.13 * sin(d * 0.031 + way[0]) + 0.07 * sin(d * 0.083 + 2.0) + 0.045 * sin(d * 0.057 + n * 2.1) + 0.03 * sin(d * 0.17 + n * 4.7)
	return Vector2(float(way[0]) * wide * 0.25 + strays + side * 0.71, d)


## Presses the snow down along a piece of way. Returns the stroke, for _draw().
func _press(before: Vector2, now: Vector2, wide: float, clean: float, soft: float, down := 0.0, first := -0x7fffffff, last := 0x7fffffff) -> Array:
	presses += 1
	var half := wide * 0.5
	var way := now - before
	var long := way.length()
	var dir := way / long if long > 0.001 else Vector2(0.0, 1.0)
	var reach := half + LIP
	var slant := absf(dir.x) * 0.1
	var r0 := maxi(floori((minf(before.y, now.y) - slant) / ROW), maxi(_from, first))
	var r1 := mini(floori((maxf(before.y, now.y) + slant) / ROW), mini(_to, last) - 1)
	for r in range(r0, r1 + 1):
		var y := (r + 0.5) * ROW
		# Where the way crosses this row.
		var part := clampf((y - before.y) / way.y, 0.0, 1.0) if absf(way.y) > 0.01 else 0.5
		var x := before.x + way.x * part
		var spread := half + absf(way.x) * (0.5 if absf(way.y) <= 0.01 else 0.0)
		var c0 := maxi(floori((x - spread - LIP + _span * 0.5) / COL), 0)
		var c1 := mini(floori((x + spread + LIP + _span * 0.5) / COL), _cols - 1)
		var o := posmod(r, _rows) * _cols
		for c in range(c0, c1 + 1):
			var off := absf((c + 0.5) * COL - _span * 0.5 - x)
			var i := o + c
			if off <= spread + 0.02:
				_h[i] = minf(_h[i], down)
			elif off < spread + LIP and _h[i] >= 0.6:
				_h[i] = maxf(_h[i], RIDGE - 0.15)
	return [before - dir * 0.03, now + dir * 0.05, reach, half, Color(down, clean, soft, 1.0)]


# ---------------------------------------------------------------- the picture
## One stroke. The picture is a ring along the road, so what runs over its end is drawn at its beginning too.
func _quad(before: Vector2, now: Vector2, reach: float, half: float, what: Color) -> void:
	if _view == null:
		return
	var way := now - before
	var out := Vector2(way.y, -way.x).normalized() * reach if way.length() > 0.001 else Vector2(reach, 0.0)
	var scale := Vector2(PIXELS) / Vector2(_span, LONG)
	var base := floorf(minf(before.y, now.y) / LONG) * LONG
	for turn in 2:
		var shift := Vector2(_span * 0.5, -base - turn * LONG)
		if turn == 1 and maxf(before.y, now.y) + absf(out.y) + shift.y < 0.0:
			break
		var n := _pts.size()
		for p: Vector2 in [before - out, before + out, now + out, now - out]:
			_pts.append((p + shift) * scale)
			_cls.append(what)
		_uvs.append(Vector2(-reach, half))
		_uvs.append(Vector2(reach, half))
		_uvs.append(Vector2(reach, half))
		_uvs.append(Vector2(-reach, half))
		_idx.append_array(PackedInt32Array([n, n + 1, n + 2, n, n + 2, n + 3]))


func _process(_dt: float) -> void:
	if _view == null:
		return
	if amount > 0.0 and not _idx.is_empty() and Engine.get_frames_drawn() != _drawn_at:
		_drawn_at = Engine.get_frames_drawn()
		RenderingServer.canvas_item_clear(_item)
		RenderingServer.canvas_item_add_triangle_array(_item, _idx, _pts, _cls, _uvs)
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE
		_pts.clear()
		_uvs.clear()
		_cls.clear()
		_idx.clear()
	_tell()


## Where the snow is, for the shaders of the road and of the mesh over it.
func _tell() -> void:
	RenderingServer.global_shader_parameter_set("snow_depth", depth)
	if _view == null:
		return
	var stretch := Vector4(_from * ROW, _to * ROW, 0.0, 0.0)
	var laid := Vector4.ZERO         # the mesh: from where, which way, how far; w 1 while there is one
	if amount > 0.0 and depth > 0.0:
		var cam := get_viewport().get_camera_3d()
		var t := track.tangent(maxi(_hint, 0))
		var at := here
		var way := 1.0
		if cam != null:
			var off := (cam.global_position - car.global_position).dot(t)
			at += clampf(off, -30.0, 30.0)
			way = 1.0 if -cam.global_transform.basis.z.dot(t) >= 0.0 else -1.0
		laid = Vector4(snappedf(at, 0.4), way, float(FINE[-1][1]), 1.0)
		var home := (car.global_position / HOME_STEP).round() * HOME_STEP
		if home != _mesh.global_position:
			_mesh.global_position = home
			_mesh.reset_physics_interpolation()
			_mesh_mat.set_shader_parameter("home", home)
	for m in _mats:
		m.set_shader_parameter("ruts_stretch", stretch if amount > 0.0 else Vector4.ZERO)
		m.set_shader_parameter("bed_laid", laid)


# ---------------------------------------------------------------- the mesh over the road
## One flat grid of rows and columns that the shader lays over the road wherever the camera is. The road's
## cross-sections are handed to it as a picture of numbers.
func _make_mesh() -> void:
	const WIDE := 1024
	var n := track.count()
	var tall := (n + WIDE - 1) / WIDE
	var data := PackedFloat32Array()
	data.resize(WIDE * tall * 7 * 4)
	var paint: Dictionary = track.info.get("paint", {})
	var centre := 1.0 if paint.get("centre", true) else 0.0
	for i in n:
		var p := track.points[i]
		var right := track.tangent(i).cross(Vector3.UP).normalized()
		var hw := track.width_at(i) * 0.5
		var up := Vector3.UP * (hw * tan(track.bank[i]))
		var l := p - right * hw - up
		var r := p + right * hw + up
		var bridge := track.is_bridge(i)
		var el := Vector3(hw + 0.6, hw + 0.61, 0.0) if bridge else track.edges_at(i, -1.0)
		var er := Vector3(hw + 0.6, hw + 0.61, 0.0) if bridge else track.edges_at(i, 1.0)
		var drop := Vector3.ZERO if bridge else Vector3.UP * track.shoulder_drop
		var deep := Vector3.ZERO if bridge else Vector3.UP * (track.shoulder_drop + track.verge_drop)
		var row := [[l - right * (el.y - hw) - deep, hw - el.y], [l - right * (el.x - hw) - drop, hw - el.x], [l, 0.0], [r, hw * 2.0],
				[r + right * (er.x - hw) - drop, hw + er.x], [r + right * (er.y - hw) - deep, hw + er.y]]
		var x := i % WIDE
		var y := (i / WIDE) * 7
		for k in 6:
			var o := ((y + k) * WIDE + x) * 4
			var at: Vector3 = row[k][0]
			data[o] = at.x
			data[o + 1] = at.y
			data[o + 2] = at.z
			data[o + 3] = row[k][1]
		var o := ((y + 6) * WIDE + x) * 4
		data[o] = hw * 2.0
		data[o + 1] = 1.0 if track.surface_at(i) == "sett" else 0.0
		data[o + 2] = 1.0 if RoadBuilder._painted(paint, i * track.spacing) else 0.0
		data[o + 3] = centre
	var rows_tex := ImageTexture.create_from_image(Image.create_from_data(WIDE, tall * 7, false, Image.FORMAT_RGBAF, data.to_byte_array()))

	var xs := PackedFloat32Array()
	for part in ACROSS.size():
		for c in int(ACROSS[part]):
			xs.append(part + float(c) / float(ACROSS[part]))
	xs.append(5.0)
	var ys := PackedFloat32Array()
	var d := -MESH_BACK
	for part: Array in FINE:
		while d < float(part[1]) - 0.001:
			ys.append(d)
			d += float(part[0])
	ys.append(d)
	var verts := PackedVector3Array()
	for y in ys:
		for x in xs:
			verts.append(Vector3(x, 0.0, y))
	var idx := PackedInt32Array()
	var w := xs.size()
	for y in ys.size() - 1:
		for x in w - 1:
			var a := y * w + x
			idx.append_array(PackedInt32Array([a, a + w, a + w + 1, a, a + w + 1, a + 1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_mesh_mat = ShaderMaterial.new()
	_mesh_mat.shader = load("res://shaders/snow_bed.gdshader")
	Tex.bind(_mesh_mat, {"asphalt_d": "asphalt_02_diff"})
	_mesh_mat.set_shader_parameter("road_rows", rows_tex)
	_mesh_mat.set_shader_parameter("rows_wide", WIDE)
	_mesh_mat.set_shader_parameter("rows_count", n)
	_mesh_mat.set_shader_parameter("rows_apart", track.spacing)
	_mesh_mat.set_shader_parameter("home", Vector3.ZERO)
	_mats.append(_mesh_mat)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = mesh
	_mesh.material_override = _mesh_mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh.custom_aabb = AABB(Vector3(-700, -400, -700), Vector3(1400, 800, 1400))
	_mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_mesh)
