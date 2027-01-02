class_name Cat
extends Node3D
## The CAT: a tabby a little bigger than an elephant, somewhere beside each track. "Giant CAT" in the settings brings it
## in and takes it away; without it nothing of it is loaded or drawn. Where it stands is in data/cat/places.json.
## It is built by tools/catbuilder, which makes everything from nothing: the skin as one mesh, and a million hairs that
## the graphics card grows on it (shaders/cat_fur.gdshader). Its body is moved by bones worked out here.

const SCALE := 0.142            # metres for each of its centimetres: 4 m at the shoulder
const FULL_TO := 4.0            # metres up to which every hair is drawn; beyond, there would be many to each dot of the picture
const THIN_FROM := 11.8         # and with this they get fewer in the distance
# Of a hair's corners: how far up, how wide, its share of the colour of the middle and of the tip.
const STRANDS := [
	[[0.0, 1.0, 0.62, 0.0], [0.36, 1.0, 0.989, 0.0], [0.72, 1.0, 0.68, 0.32], [1.0, 1.0, 0.0, 1.0]],
	[[0.0, 1.05, 0.72, 0.0], [0.6, 1.05, 0.91, 0.12], [1.0, 1.0, 0.02, 0.92]],
	[[0.0, 1.396, 0.80, 0.0], [1.0, 1.0, 0.68, 0.45]]]
const STRANDS_FROM := [26.0, 9.0]     # how many dots of the picture a hair is long that has 7 corners, and 5
const LEAST := 0.06            # share of them that is drawn far away
const FAR := 2600.0             # beyond this it is not drawn
const SEES := 170.0             # metres at which it notices the car
const BONES := 34
const PARENT := [-1, 0, 1, 2, 3, 4, 4, 17, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0]       # of the trunk, neck, head, ears, tail, hips; the legs follow from the walk
const ORDER := [0, 17, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
const SITS := 0.52              # radians its trunk tips up when it sits
const SHOULDER := Vector3(0, 19.0, -12.0)
const SHY := 11.0               # metres to a car at which it stops and looks, if that is before it

static var here: Cat            # the one there is, if any
static var _read_job := -1
static var _file := {}

var car: Node3D
var sky: SkyEnv
var ready_to_show := false
var hold := false               # for pictures: it looks where `held` says and does not move about
var held := Vector2.ZERO
var share := 1.0                # of the hairs drawn now

var plain := false              # for tests: as it was before, every patch, with the most corners and more hairs
var fewer := Vector2(1.0, 1.0)  # for tests: of hairs, and of the lengths at which they get more corners

var _fur: Node3D
var _coat: Array[MultiMeshInstance3D] = []       # the patches its hairs are sorted into
var _middle := PackedVector3Array()              # of each
var _reach := PackedFloat32Array()               # how far its hairs are from there
var _long := PackedFloat32Array()                # how long they are
var _holds: Array[PackedInt32Array] = []         # the bones that move it, and how much each does
var _pulls: Array[PackedFloat32Array] = []
var _strands: Array[ArrayMesh] = []              # hairs with 7, 5 and 3 corners
var _strand := PackedInt32Array()                # those a patch has now
var _at := PackedVector3Array()                  # where the engine believes it to be
var _turn_of := 0
var _first := true
var _looks: Array[ShaderMaterial] = []
var _eyes: Array[MeshInstance3D] = []
var _lids: Array[MeshInstance3D] = []
var _eye_look: ShaderMaterial
var _joints := PackedVector3Array()
var _bones: Array[Transform3D] = []
var _was: Array[Transform3D] = []
var _breath := 0.0
var _breath_was := 0.0
var _clock := 0.0
var _turn := Vector2.ZERO       # of the head, radians: to the left, up
var _pace := Vector2.ZERO
var _gaze := Vector2.ZERO       # of the eyes in it
var _aim := Vector2.ZERO
var _next_look := 2.0
var _blink := 1.0               # 1 open, 0 shut
var _blink_at := 3.0
var _blink_long := 0.22
var _ear := [Vector2.ZERO, Vector2.ZERO]
var _flick := [0.0, 0.0]
var _next_flick := 4.0
var _pupil := 0.3
var _mood := 0.4                # how much the tail does
var walk := CatWalk.new()
var stay := false               # for tests and pictures: it does not walk
var _body: AnimatableBody3D
var _rods: Array[CollisionShape3D] = []        # two to a leg
var _trunk: Transform3D
var _tail: Transform3D
var _ticks := 0
var _bob := 0.0
var _dice := RandomNumberGenerator.new()


## Brings the CAT in or takes it away, as the setting is. Called when settings change and at the start.
static func follow(main: Node) -> void:
	var on: bool = bool(Save.settings.get("giant_cat", false)) or main._args.has("cat")
	if not on:
		if here != null and is_instance_valid(here):
			here.queue_free()
		here = null
		return
	if (here != null and is_instance_valid(here)) or main.world == null:
		return
	var place := place_on(main)
	if place.is_empty():
		return
	here = Cat.new()
	here.name = "Cat"
	here.car = main.car
	here.sky = main.track_world.sky if main.track_world != null else null
	main.world.add_child(here)
	here.stand(main, place)
	here.begin(main._booting)


## Where it stands on the track there is: {"at": metres along the road, "side": metres to the right of its middle, "turn": degrees}.
static func place_on(main: Node) -> Dictionary:
	if main._args.has("cat-at"):
		var v: PackedFloat64Array = String(main._args["cat-at"]).split_floats(",")
		return {"at": v[0], "side": v[1] if v.size() > 1 else 15.0, "turn": v[2] if v.size() > 2 else 0.0}
	if main.track_world == null:
		return {"at": 0.0, "side": 0.0, "turn": 0.0}
	return Data.load_json("cat/places.json").get(main.track_world.track.id, {})


func stand(main: Node, place: Dictionary) -> void:
	scale = Vector3.ONE * SCALE
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF         # it moves with the picture, not with the physics
	stay = stay or main._args.has("cat-stays")
	var side := float(place["side"])
	var yaw := deg_to_rad(float(place["turn"]))
	if main.track_world == null:
		walk.begin(Vector2(12.0 + side, -25.0), yaw, func(_x: float, _z: float) -> float: return 0.0)
		var rows := []
		rows.resize(60)
		rows.fill("#".repeat(60))
		walk.take_map({"x": -18.0 + side, "z": -55.0, "cell": 1.0, "rows": rows})
	else:
		var t: TrackData = main.track_world.track
		var f := t.frame_at(float(place["at"]))
		var o := f.origin + f.basis.x * side
		walk.begin(Vector2(o.x, o.z), f.basis.get_euler().y + yaw, func(x: float, z: float) -> float: return t.near.height_at(x, z))
		walk.take_map(place.get("walk", {}))
	if main._args.has("cat-sits"):
		walk.sits = true
		walk.rest = 1e9
	if main._args.has("cat-walks"):
		walk.rest = 0.0
	_go()
	_solid()


func _go() -> void:
	var p := walk.place()
	transform = Transform3D(p.basis.scaled(Vector3.ONE * SCALE), p.origin)


const PAWS := [Vector3(3.75, 0, -14.0), Vector3(-3.65, 0, -16.3), Vector3(4.25, 0, 12.2), Vector3(-4.25, 0, 8.1)]


## What the car runs into: legs, trunk, neck and head, tail. One can drive under its belly.
func _solid() -> void:
	if _body != null:
		_body.queue_free()
	_rods.clear()
	var body := AnimatableBody3D.new()
	body.sync_to_physics = false
	_body = body
	body.collision_layer = 1
	body.collision_mask = 0
	body.top_level = true
	body.global_transform = Transform3D(global_transform.basis.orthonormalized(), global_position)
	var rod := func(a: Vector3, b: Vector3, r: float) -> CollisionShape3D:
		var shape := CapsuleShape3D.new()
		shape.radius = r * SCALE
		shape.height = (a.distance_to(b) + 2.0 * r) * SCALE
		var one := CollisionShape3D.new()
		one.shape = shape
		var up := (b - a).normalized()
		var x := up.cross(Vector3(0.31, 0.2, 0.93)).normalized()
		one.transform = Transform3D(Basis(x, up, x.cross(up)), (a + b) * 0.5 * SCALE)
		body.add_child(one)
		return one
	for k in 4:
		var paw: Vector3 = PAWS[k]
		var top := Vector3(paw.x, 17.0, paw.z + (2.8 if k < 2 else -1.6))
		_rods.append(rod.call(Vector3(paw.x, 1.5, paw.z), top, 2.6))
		_rods.append(rod.call(Vector3(paw.x, 1.6, paw.z - 0.8), Vector3(paw.x, 1.6, paw.z + 1.8), 1.9))
	_rods.append(rod.call(Vector3(0, 21.0, -8.5), Vector3(0, 21.0, 10.5), 7.6))
	rod.call(Vector3(0, 24.0, -11.2), Vector3(0, 32.5, -19.0), 5.8)
	_rods.append(rod.call(Vector3(0.4, 16.4, 25.8), Vector3(2.4, 9.8, 37.6), 2.2))
	_trunk = _rods[8].transform
	_tail = _rods[9].transform
	add_child(body)
	_set_legs()


## The solid legs go where the paws are.
func _set_legs() -> void:
	var into := walk.place().affine_inverse()
	for k in 4:
		var p := into * walk.paws[k] / SCALE
		var top := Vector3((PAWS[k] as Vector3).x, 17.0, (PAWS[k] as Vector3).z + (2.8 if k < 2 else -1.6))
		var foot := p + Vector3(0, 1.5, 0)
		var up := (top - foot).normalized()
		var x := up.cross(Vector3(0.31, 0.2, 0.93)).normalized()
		_rods[k * 2].transform = Transform3D(Basis(x, up, x.cross(up)), (top + foot) * 0.5 * SCALE)
		_rods[k * 2 + 1].position = (p + Vector3(0, 1.6, 0.5)) * SCALE
	var s := walk.sat()
	var up := Basis(Vector3.RIGHT, SITS * s)
	var tip := Transform3D(up, (SHOULDER - up * SHOULDER) * SCALE)
	_rods[8].transform = tip * _trunk
	_rods[9].transform = _tail.translated(Vector3(0, -7.5 * s, -2.0 * s) * SCALE)


func _physics_process(_dt: float) -> void:
	if _body == null:
		return
	var p := walk.place()
	if not _body.global_transform.is_equal_approx(p):
		_body.global_transform = p
	if walk.going > 0.0 or (walk.down > 0.0 and walk.down < 1.0):
		_ticks += 1
		if _ticks % 4 == 0 and car != null and car.global_position.distance_to(p.origin) < 40.0:
			_set_legs()


## It walks on, unless a car is close before it.
func _walk_on(dt: float) -> void:
	var wait := false
	if car != null:
		var to := Vector2(car.global_position.x, car.global_position.z) - walk.at
		wait = to.length() < SHY and to.normalized().dot(CatWalk.ahead(walk.yaw)) > -0.2 or to.length() < 5.5
	walk.may = not stay and not hold
	walk.step(dt, wait)
	_go()


# ---------------------------------------------------------------- reading it
func begin(at_once: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _file.is_empty() and _read_job < 0:
		_read_job = WorkerThreadPool.add_task(_read)
	if at_once:
		_finish()


static func _read() -> void:
	var f := FileAccess.open(Data.resolve("cat/cat.bin"), FileAccess.READ)
	if f == null:
		push_error("The CAT's file is missing")
		return
	var head: Dictionary = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	var all := f.get_buffer(f.get_length() - f.get_position()).decompress(int(head["bytes"]), FileAccess.COMPRESSION_GZIP)
	var out := {"head": head}
	for p: Array in head["parts"]:
		out[p[0]] = all.slice(int(p[2]), int(p[2]) + int(p[3]))
	# Everything that can be made ready away from the main thread.
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = (out["skin_p"] as PackedByteArray).to_vector3_array()
	a[Mesh.ARRAY_NORMAL] = (out["skin_n"] as PackedByteArray).to_vector3_array()
	a[Mesh.ARRAY_INDEX] = (out["skin_i"] as PackedByteArray).to_int32_array()
	a[Mesh.ARRAY_COLOR] = _colours(out["skin_c"], true)
	a[Mesh.ARRAY_CUSTOM0] = out["skin_b"]
	a[Mesh.ARRAY_CUSTOM1] = out["skin_w"]
	a[Mesh.ARRAY_CUSTOM2] = (out["skin_x"] as PackedByteArray).to_float32_array()
	out["skin"] = a
	var w := []
	w.resize(Mesh.ARRAY_MAX)
	var n := (out["whisk_p"] as PackedByteArray).to_vector3_array()
	w[Mesh.ARRAY_VERTEX] = n
	w[Mesh.ARRAY_NORMAL] = (out["whisk_n"] as PackedByteArray).to_vector3_array()
	w[Mesh.ARRAY_INDEX] = (out["whisk_i"] as PackedByteArray).to_int32_array()
	var tint := PackedColorArray()
	for v in (out["whisk_c"] as PackedByteArray).to_vector3_array():
		tint.append(Color(v.x, v.y, v.z, 0.0))
	w[Mesh.ARRAY_COLOR] = tint
	var b := PackedByteArray()
	var s := PackedByteArray()
	b.resize(n.size() * 4)
	s.resize(n.size() * 4)
	for k in n.size():
		b[k * 4] = 4            # all of it on the head
		s[k * 4] = 255
	w[Mesh.ARRAY_CUSTOM0] = b
	w[Mesh.ARRAY_CUSTOM1] = s
	var x := PackedFloat32Array()
	x.resize(n.size() * 2)
	w[Mesh.ARRAY_CUSTOM2] = x
	out["whiskers"] = w
	for part: String in ["skin_p", "skin_n", "skin_i", "skin_c", "skin_b", "skin_w", "skin_x", "whisk_p", "whisk_n", "whisk_c", "whisk_i"]:
		out.erase(part)
	_file = out


static func _colours(bytes: PackedByteArray, to_light: bool) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(bytes.size() / 4)
	for k in out.size():
		var c := Color8(bytes[k * 4], bytes[k * 4 + 1], bytes[k * 4 + 2], bytes[k * 4 + 3])
		out[k] = c.srgb_to_linear() if to_light else c
	return out


func _finish() -> void:
	if _read_job >= 0:
		WorkerThreadPool.wait_for_task_completion(_read_job)
		_read_job = -1
	if _file.is_empty():
		set_process(false)
		return
	var head: Dictionary = _file["head"]
	for j: Array in head["joints"]:
		_joints.append(Vector3(j[0], j[1], j[2]))
	var form := (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	var room := AABB(Vector3(-26, -3, -44), Vector3(52, 52, 96))
	for part: String in ["skin", "whiskers"]:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _file[part], [], {}, form)
		var look := ShaderMaterial.new()
		look.shader = load("res://shaders/cat_skin.gdshader")
		look.set_shader_parameter("whisker", part == "whiskers")
		_looks.append(look)
		var one := MeshInstance3D.new()
		one.mesh = mesh
		one.material_override = look
		one.custom_aabb = room
		one.visibility_range_end = FAR if part == "skin" else 220.0
		one.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if part == "skin" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(one)
	_grow(head, room)
	_open_eyes(head)
	_bones.resize(BONES)
	_was.resize(BONES)
	_file = {}               # half a hundred megabytes that nobody needs any more; switched on again it is read anew
	ready_to_show = true
	_move(0.0)
	_move(0.0)
	Mirror.tag(self)
	reset_physics_interpolation()


func _grow(head: Dictionary, room: AABB) -> void:
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/cat_fur.gdshader")
	var wide := int(head["wide"])
	var many := int(head["hairs"])
	for p: Array in [["root_tex", "hair_p", Image.FORMAT_RGBAF], ["way_tex", "hair_d", Image.FORMAT_RGBAH], ["skin_tex", "hair_n", Image.FORMAT_RGBA8], ["mid_tex", "hair_m", Image.FORMAT_RGBA8],
			["tip_tex", "hair_t", Image.FORMAT_RGBA8], ["bone_tex", "hair_b", Image.FORMAT_RGBA8], ["weight_tex", "hair_w", Image.FORMAT_RGBA8]]:
		look.set_shader_parameter(p[0], ImageTexture.create_from_image(Image.create_from_data(wide, many / wide, false, p[2], _file[p[1]])))
	var each := int(head["each"])
	look.set_shader_parameter("each", each)
	_looks.append(look)
	for k in STRANDS.size():
		_strands.append(_strand_mesh(STRANDS[k], each))
	_fur = Node3D.new()
	add_child(_fur)
	for row: Array in head["patches"]:
		var all := MultiMesh.new()
		all.transform_format = MultiMesh.TRANSFORM_3D
		all.mesh = _strands[0]
		all.instance_count = int(row[1])
		for k in all.instance_count:
			all.set_instance_transform(k, Transform3D.IDENTITY)
		all.custom_aabb = room
		var patch := MultiMeshInstance3D.new()
		patch.multimesh = all
		patch.material_override = look
		patch.custom_aabb = room
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.visibility_range_end = FAR
		patch.set_instance_shader_parameter("first", int(row[0]))
		_fur.add_child(patch)
		_coat.append(patch)
		_middle.append(Vector3(row[2], row[3], row[4]))
		_reach.append(float(row[5]))
		_long.append(float(row[6]))
		_holds.append(PackedInt32Array([int(row[7]), int(row[8]), int(row[9]), int(row[10])]))
		_pulls.append(PackedFloat32Array([row[11], row[12], row[13], row[14]]))
		_strand.append(0)
		_at.append(Vector3.INF)


## Hairs as the shader wants them: of each corner how far up it is, its side, which hair; and how much of the colours of
## the hair's middle and tip it has. Those with fewer corners are a little wider and coloured so that they look the same on average.
func _strand_mesh(rows: Array, each: int) -> ArrayMesh:
	var at := PackedVector3Array()
	var shades := PackedVector2Array()
	var tri := PackedInt32Array()
	for h in each:
		var from := at.size()
		for k in rows.size():
			var r: Array = rows[k]
			for side: float in ([-1.0, 1.0] if k < rows.size() - 1 else [0.0]):
				at.append(Vector3(r[0], side * r[1], h))
				shades.append(Vector2(r[2], r[3]))
		for k in rows.size() - 1:
			var c := from + k * 2
			tri.append_array([c, c + 1, c + 2])
			if k < rows.size() - 2:
				tri.append_array([c + 2, c + 1, c + 3])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = at
	a[Mesh.ARRAY_TEX_UV] = shades
	a[Mesh.ARRAY_INDEX] = tri
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


## For each patch of the coat: where it is now, so that the engine leaves out those outside the picture, and how many
## corners its hairs need, as long as they are in it. Nothing of this is in a hurry: an eighth of them a frame.
func _choose(cam: Camera3D, all_of_them := false) -> void:
	var wider := pow(share, -0.62)
	var t := get_global_transform_interpolated()
	var eye := t.affine_inverse() * cam.global_position
	var dots := get_viewport().get_visible_rect().size.y * 0.5 / tan(deg_to_rad(cam.fov * 0.5))      # of something as long as it is far away
	_turn_of = (_turn_of + 1) % 8
	for k in range(0 if all_of_them else _turn_of, _coat.size(), 1 if all_of_them else 8):
		var patch := _coat[k]
		var mid := _middle[k]
		var holds := _holds[k]
		var pulls := _pulls[k]
		var at := Vector3.ZERO
		for m in 4:
			if pulls[m] > 0.0:
				at += _bones[holds[m]] * mid * pulls[m]
		if at.distance_squared_to(_at[k]) > 0.25:
			_at[k] = at
			var r := Vector3.ONE * (_reach[k] * 1.15 + 2.5)
			patch.custom_aabb = AABB(at - r, r * 2.0)
		var long := _long[k] * dots / maxf(at.distance_to(eye) - 7.0, 3.5) / fewer.y
		var was := _strand[k]
		var strand := 0
		while strand < 2 and long < STRANDS_FROM[strand] * (1.1 if was > strand else 1.0) and not plain:
			strand += 1
		if strand != was:
			_strand[k] = strand
			patch.multimesh.mesh = _strands[strand]
		var many := ceili(patch.multimesh.instance_count * share)
		if many != patch.multimesh.visible_instance_count:
			patch.multimesh.visible_instance_count = many
			patch.set_instance_shader_parameter("wider", wider)


func _open_eyes(head: Dictionary) -> void:
	_eye_look = ShaderMaterial.new()
	_eye_look.shader = load("res://shaders/cat_eye.gdshader")
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 96
	ball.rings = 64
	var cap := SphereMesh.new()
	cap.radius = 1.0
	cap.height = 1.0
	cap.is_hemisphere = true
	cap.radial_segments = 64
	cap.rings = 24
	var lid := StandardMaterial3D.new()
	lid.albedo_color = Color(0.30, 0.22, 0.15)
	lid.roughness = 0.9
	lid.cull_mode = BaseMaterial3D.CULL_DISABLED
	for sg: float in [1.0, -1.0]:
		var e := MeshInstance3D.new()
		e.mesh = ball
		e.material_override = _eye_look
		e.set_meta("at", Vector3(head["eyes"][int(sg < 0.0)][0], head["eyes"][int(sg < 0.0)][1], head["eyes"][int(sg < 0.0)][2]))
		e.set_meta("r", float(head["eye_r"]))
		e.set_meta("side", sg)
		e.visibility_range_end = 400.0
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(e)
		_eyes.append(e)
		var l := MeshInstance3D.new()
		l.mesh = cap
		l.material_override = lid
		l.visibility_range_end = 150.0
		l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(l)
		_lids.append(l)


func _exit_tree() -> void:
	if _read_job >= 0:
		WorkerThreadPool.wait_for_task_completion(_read_job)
		_read_job = -1
	_file = {}
	if here == self:
		here = null


## While the game is paused it holds still, also for the engine, which would smear what it thinks moves.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and ready_to_show:
		_was = _bones.duplicate()
		for m in _looks:
			m.set_shader_parameter("bones_was", _was)
			m.set_shader_parameter("breath", Vector2(_breath, _breath))


# ---------------------------------------------------------------- being alive
func _process(dt: float) -> void:
	_walk_on(minf(dt, 0.1))
	if not ready_to_show:
		if _read_job >= 0 and WorkerThreadPool.is_task_completed(_read_job):
			_finish()
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var away := cam.global_position.distance_to(global_position + Vector3.UP * 3.0) * tan(deg_to_rad(cam.fov * 0.5)) / tan(deg_to_rad(30.0))
	if away > FAR:
		return
	away = maxf(away - 3.0, 1.0)
	share = clampf(minf(pow(FULL_TO / away, 0.6), pow(THIN_FROM / away, 1.25)), LEAST, 1.0) if not plain else clampf(pow(24.0 / away, 1.25), LEAST, 1.0)
	share *= fewer.x
	_move(minf(dt, 0.1))
	_choose(cam, dt == 0.0 or _first)
	_looks[2].set_shader_parameter("mirrored", 1 if plain else 4)
	_first = false
	_looks[2].set_shader_parameter("per_second", 1.0 / maxf(dt, 0.001))
	_looks[0].set_shader_parameter("per_second", 1.0 / maxf(dt, 0.001))
	_looks[1].set_shader_parameter("per_second", 1.0 / maxf(dt, 0.001))


func _move(dt: float) -> void:
	_clock += dt
	_watch(dt)
	_breath_was = _breath
	# In a little faster than out, and a rest after it.
	var b := fposmod(_clock / 4.2, 1.0)
	_breath = 0.42 * (smoothstep(0.0, 0.40, b) - smoothstep(0.44, 0.92, b))
	for k in BONES:
		_was[k] = _bones[k]
	var turn := func(yaw: float, pitch: float, roll := 0.0) -> Basis: return Basis.from_euler(Vector3(pitch, yaw, roll))
	var own: Array[Basis] = []
	own.resize(BONES)
	own.fill(Basis.IDENTITY)
	var sway := Vector3(sin(_clock * 0.43) * 0.22 + sin(_clock * 0.19 + 1.0) * 0.16, _breath * 0.12, sin(_clock * 0.31 + 2.0) * 0.12)
	# In a walk the trunk sinks a little, rises and falls twice a round, and the spine swings from side to side with the hips.
	var g := walk.going
	var round := walk.phase * TAU
	sway += Vector3(sin(round + 0.6) * 0.45, -1.15 + sin(round * 2.0 + 0.9) * 0.28, 0.0) * g
	var bend := clampf(walk.spin / CatWalk.SPIN, -1.0, 1.0)
	var s := walk.sat()
	own[0] = turn.call(sin(round + 0.3) * 0.022 * g + bend * 0.07, walk.slope * 0.9, sin(round + 1.1) * 0.020 * g)
	var upright := Transform3D(Basis(Vector3.RIGHT, SITS * s), Vector3.ZERO)        # the trunk tips up about the shoulders
	upright.origin = SHOULDER - upright.basis * SHOULDER
	own[17] = turn.call(-sin(round + 0.3) * 0.060 * g - bend * 0.20, sin(round * 2.0 + 2.0) * 0.012 * g + 0.30 * s, sin(round - 0.5) * 0.055 * g)
	var shares := [0.14, 0.20, 0.26, 0.40]
	var nod := Vector2(-sin(round + 0.3) * 0.02 * g, (-0.30 + sin(round * 2.0 + 2.2) * 0.022) * g - walk.slope * 0.5)
	for k in 4:
		own[1 + k] = turn.call((_turn.x + nod.x) * shares[k], _turn.y * [0.15, 0.2, 0.25, 0.4][k] + nod.y * [0.95, 0.35, -0.35, -0.62][k] - SITS * s * [0.22, 0.26, 0.26, 0.16][k], _turn.x * -0.05)
	for k in 2:
		var e: Vector2 = _ear[k]
		var sg := 1.0 if k == 0 else -1.0
		own[5 + k] = turn.call(-sg * e.x, e.y - 0.25 * _flick[k], sg * 0.22 * _flick[k])
	for k in 10:
		var u := k / 9.0
		var a := (0.02 + 0.085 * u) * _mood
		own[7 + k] = turn.call(sin(_clock * 1.15 - u * 3.1) * a * 1.7 + sin(_clock * 0.47 - u * 1.7) * a, sin(_clock * 0.83 - u * 2.6 + 1.0) * a * 0.8)
	for k: int in ORDER:
		var j := _joints[k] if k > 0 else Vector3(0, 20.0, -2.0)
		var local := Transform3D(own[k], j - own[k] * j)
		_bones[k] = _bones[PARENT[k]] * local if PARENT[k] >= 0 else Transform3D(local.basis, local.origin + sway) * upright
		if s > 0.0 and k >= 7 and k <= 16:
			_lay_tail(k, s)
	walk.bend(_bones, _joints)
	if dt == 0.0:
		_was = _bones.duplicate()
		_breath_was = _breath
	for m in _looks:
		m.set_shader_parameter("bones", _bones)
		m.set_shader_parameter("bones_was", _was)
		m.set_shader_parameter("breath", Vector2(_breath, _breath_was))
	# Eyes and lids go with the head.
	for k in 2:
		var at: Vector3 = _eyes[k].get_meta("at")
		var r: float = _eyes[k].get_meta("r")
		var sg: float = _eyes[k].get_meta("side")
		_eyes[k].transform = _bones[4] * Transform3D(Basis.from_euler(Vector3(_gaze.y, _gaze.x - sg * 0.10, 0.0)).scaled(Vector3.ONE * r), at)
		var shut := 1.0 - _blink
		var tilt := lerpf(1.10, -0.62, shut)
		_lids[k].transform = _bones[4] * Transform3D((Basis(Vector3.UP, -sg * 0.20) * Basis(Vector3.BACK, sg * 0.27) * Basis(Vector3.RIGHT, tilt)).scaled(Vector3.ONE * (r + 0.045)), at)


## Sitting, its tail lies on the ground behind it and curls round to one side. One of its bones.
func _lay_tail(k: int, s: float) -> void:
	var from := _bones[k] * _joints[k]
	var d := (_joints[k + 1] - _joints[k]).normalized() if k < 16 else (_joints[16] - _joints[15]).normalized()
	var long := _joints[k].distance_to(_joints[k + 1]) if k < 16 else 3.0
	var fall := clampf((2.3 - from.y) / long, -0.75, 0.6)
	var round := 0.10 + 0.17 * (k - 7)
	var flat := sqrt(1.0 - fall * fall)
	var want := Vector3(sin(round) * flat, fall + 0.02 * sin(_clock * 0.9 - k * 0.6) * (k - 7) * 0.3, cos(round) * flat).normalized()
	var b := Basis(Quaternion(d, want))
	_bones[k].basis = Basis(_bones[k].basis.get_rotation_quaternion().slerp(b.get_rotation_quaternion(), s))
	_bones[k].origin = from - _bones[k].basis * _joints[k]


## Where it looks: at the car when that is near, or else at this and that. The eyes go first and the head follows.
func _watch(dt: float) -> void:
	if hold:
		_turn = held
		_gaze = Vector2.ZERO
		_blink = 1.0
		_pupil_for_light(1.0)
		return
	var want := _aim
	var to := Vector3.ZERO
	var sees := false
	if car != null:
		to = to_local(car.global_position + Vector3.UP * 0.8) - _joints[4]
		var flat := absf(atan2(-to.x, -to.z))
		sees = to.length() * SCALE < SEES and flat < 1.9
	if sees:
		want = Vector2(clampf(atan2(-to.x, -to.z), -1.35, 1.35), clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.75, 0.3))
		_mood = move_toward(_mood, 1.0, dt * 0.3)
	else:
		_mood = move_toward(_mood, 0.45, dt * 0.1)
		_next_look -= dt
		if _next_look <= 0.0:
			_next_look = _dice.randf_range(2.5, 8.0)
			_aim = Vector2(_dice.randf_range(-0.9, 0.9), _dice.randf_range(-0.18, 0.12))
	# The head is heavy: it starts and stops softly.
	var stiff := 9.0 if sees else 3.0
	_pace += ((want - _turn) * stiff - _pace * 2.0 * sqrt(stiff)) * dt
	_turn += _pace * dt
	var left := want - _turn
	var g := Vector2(clampf(left.x, -0.34, 0.34), clampf(left.y, -0.22, 0.22))
	_gaze = _gaze.lerp(g, 1.0 - exp(-dt * 16.0))
	_blink_at -= dt
	if _blink_at <= 0.0:
		_blink_long = 1.5 if _dice.randf() < 0.25 else 0.30       # now and then a slow one: it likes you
		_blink_at = _dice.randf_range(3.0, 8.0) + _blink_long
	var since := _blink_at - 0.0
	_blink = 1.0
	if since < _blink_long:
		_blink = absf(since / _blink_long * 2.0 - 1.0)
		_blink = smoothstep(0.0, 0.75, _blink)
	_next_flick -= dt
	if _next_flick <= 0.0:
		_next_flick = _dice.randf_range(3.0, 9.0)
		_flick[_dice.randi() % 2] = 1.0
	for k in 2:
		_flick[k] = maxf(_flick[k] - dt * 5.0, 0.0)
		var e := Vector2(0.18 * sin(_clock * 0.37 + k * 2.1) + (-0.12 if sees else 0.0), 0.05 * sin(_clock * 0.53 + k))
		_ear[k] = (_ear[k] as Vector2).lerp(e, 1.0 - exp(-dt * 5.0))
	_pupil_for_light(1.0 - exp(-dt * 1.5))


func _pupil_for_light(quick: float) -> void:
	var dark := 1.0 - (sky.daylight() * (1.0 - 0.45 * sky.overcast) if sky != null else 1.0)
	_pupil = lerpf(_pupil, lerpf(0.16, 0.95, dark), quick)
	_eye_look.set_shader_parameter("pupil", _pupil)
	_eye_look.set_shader_parameter("lid", 0.62)
