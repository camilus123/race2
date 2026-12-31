class_name StreetThings
extends Node3D
## What stands in the streets of a city: lamps, traffic lights, signs, fences, benches, parked cars, the railway. The
## track's "things" block names the file (tools/trackbuilder/ljubljana/build_things.py, which says how it is laid out).
##
## The light of the lamps is a picture worked out beforehand, which the shaders of ground, houses and cars read
## (shaders/street_light.gdshaderinc). Only the few lamps nearest the car are real lights, and those give no more than
## the shine on wet asphalt and paint.
##
## For traffic: StreetThings.signal_ahead(place, way, within) says what the next traffic light shows.

const WIRES_TO := 900.0
const LONG_TO := 1100.0            # walls and fences
const CLEAR_TO := 420.0
const MIRRORED := 40.0             # metres from the road to which the puddles show things
const CARS_FINE := 60.0            # metres to which parked cars are drawn in some detail,
const CARS_TO := 620.0             # and at all
const REAL_WITHIN := 24.0          # metres within which they are real cars that can be hit
const REAL := {"saloon": 5, "hatch": 8, "estate": 5, "city": 5, "offroader": 2, "van": 2, "camper": 1}
const LIGHTS := 10
const LIGHT_TO := 62.0
const SNOW_DIM := 0.60           # the lamps in a snowed-in street, as a camera has them that closes down for all the white
const CELL := 32.0
const NO_SHADOW := ["weed_a", "weed_b", "weed_c", "rail_arm", "bike", "bike_stand", "dock", "lamp_wall", "bollard", "city_bike", "city_dock", "yellow_post"]
const AMBER := 3.0                 # seconds; this and the next two as in things.gdshader
const RED_AMBER := 1.5
const BLINK := 4.0                 # the last seconds of green for those on foot

static var instance: StreetThings

var info: Dictionary
var clock := 0.0
var cycle := 80.0
var turn := Vector2(-1.0, 0.0)     # a junction that is held at a second of the cycle, by its number, instead of following the clock; -1: none
var counts := {}                   # kind -> how many, for the tests
var items: Array = []              # what falls over, for Breakables
var places := {}                   # kind -> where each stands, and what a car does to it; only for the tests
var acts := {}
var car_spots: PackedFloat32Array
var signals: PackedFloat32Array   # eight each: place, the way of those it is for, the second its green begins, how long that lasts, its junction
var walks: PackedFloat32Array     # the same for each crossing on foot, at its middle
var stops: Array = []             # [road of lanes.json, number of its lane, metre, light]: where the traffic's lanes stop
var kept_clear: Array = []        # [road, lane, from, to]: junctions, crossings and tracks, where nobody may come to a stand
var meets: Array = [[], []]       # pairs of lights, and of a crossing and a light, that never have green together
var _head: Dictionary
var _bytes: PackedByteArray
var _from := 0
var _made: Array = []
var _kinds := {}                   # kind -> {mesh, clear}
var _light: Image
var _faces: Image
var _job := -1
var _read := -1
var _materials: Array[ShaderMaterial] = []
var _signal_grid := {}
var _car_grid := {}
var _car_many: Array = []          # for each square of the map and model: [its instances, near and far; the number of the first; their places as the engine wants them]
var _car_square := PackedInt32Array()   # number of a car -> which of those it is in
var _names: Array = []
var _car_meshes := {}              # model -> how a parked one is drawn, near and far
var _pool := {}                    # model -> its real cars
var _at_spot := {}                 # number of a car -> the real one in its place
var _lamps: PackedFloat32Array
var _lamp_grid := {}
var _lights: Array[OmniLight3D] = []
var lit_here := 0.0               # 0..1, how brightly lamps light the place where the camera is
var _lit_at := Vector3.INF
var _white := 0.0                 # how much snow lies
var _night := -1.0
var _wait := 0.0
var _tested := OS.get_cmdline_user_args().has("--things-test") or OS.get_cmdline_user_args().has("--things-check")
var _dots: MultiMeshInstance3D
var _shining := 0.0                # how far the lamps are on
var _loose_look: ShaderMaterial
var _face_tex: ImageTexture
var _light_tex: ImageTexture
var _seen := true
var _tell := OS.get_cmdline_user_args().has("--timing")
var _looks := {}                   # kind -> [material, material of what is clear]
var _long_look: ShaderMaterial
var _clear_look: ShaderMaterial
var _wire_look: ShaderMaterial
static var _snow_look: ShaderMaterial       # the coat of snow on the parked cars that are real
var _snowed := false
var _car_at := PackedVector3Array()      # where each stands
var _to_take: Array = []
var _to_leave: Array[int] = []
var _swapped_in := -1               # the frame in which the last one changed
var _blinks: Array[ShaderMaterial] = []    # the materials of what shows a traffic light


static func open(track: TrackData) -> StreetThings:
	var about: Variant = track.info.get("things", null)
	if not about is Dictionary or OS.get_cmdline_user_args().has("--no-things"):
		return null
	var t := StreetThings.new()
	t.name = "StreetThings"
	t.info = about
	var path := Data.resolve(track.folder.path_join(String(t.info["file"])))
	if not FileAccess.file_exists(path):
		push_error("Track '%s': '%s' is missing" % [track.id, path])
		t.free()
		return null
	t._read = WorkerThreadPool.add_task(t._open_file.bind(path, track.folder), true)
	return t


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	_finish()
	if instance == self:
		instance = null
		RenderingServer.global_shader_parameter_set("street_light_on", 0.0)


func _finish() -> void:
	if _read >= 0:
		WorkerThreadPool.wait_for_task_completion(_read)
		_read = -1
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1


func _open_file(path: String, folder: String) -> void:
	_bytes = FileAccess.get_file_as_bytes(path)
	if _bytes.slice(0, 4).get_string_from_ascii() != "THNG" or _bytes.decode_u32(4) != 1:
		push_error("StreetThings: '%s' is not a file this game knows" % path)
		_bytes = PackedByteArray()
		return
	var length := _bytes.decode_u32(8)
	var text: Variant = JSON.parse_string(_bytes.slice(12, 12 + length).get_string_from_utf8())
	if not text is Dictionary:
		push_error("StreetThings: '%s' is damaged" % path)
		return
	_head = text
	_from = 12 + length
	if CloseLook.instance != null and CloseLook.instance.info.has("things"):
		_add_file(Data.resolve(folder.path_join(String(CloseLook.instance.info["things"]))))


## More of the same from a second file: what stands on the pavements where the track is drawn with all its wear.
func _add_file(path: String) -> void:
	var more := FileAccess.get_file_as_bytes(path)
	if more.slice(0, 4).get_string_from_ascii() != "THNG" or more.decode_u32(4) != 1:
		push_error("StreetThings: '%s' is missing or not a file this game knows" % path)
		return
	var length := more.decode_u32(8)
	var said: Dictionary = JSON.parse_string(more.slice(12, 12 + length).get_string_from_utf8())
	var by := _bytes.size() - _from + 12 + length        # its parts come to lie behind those of the first file
	_bytes.append_array(more)
	for kind: String in said["kinds"]:
		for part: Array in (said["kinds"][kind]["mesh"] as Dictionary).values():
			part[0] += by
		_head["kinds"][kind] = said["kinds"][kind]
	for c: Dictionary in said["chunks"]:
		for part: Array in (c["sets"] as Dictionary).values():
			part[0] += by
		if c.has("solid"):
			c["solid"][0] += by
		_head["chunks"].append(c)


func _part(place: Array) -> PackedByteArray:
	var at := _from + int(place[0])
	return _bytes.slice(at, at + int(place[1])).decompress(int(place[2]), FileAccess.COMPRESSION_DEFLATE)


## Unpacks everything on worker threads. Call when there is time for it, before build().
func begin(folder: String) -> void:
	if _read >= 0:
		WorkerThreadPool.wait_for_task_completion(_read)
		_read = -1
	if _head.is_empty():
		return
	_seen = DisplayServer.get_name() != "headless"
	cycle = float(_head["signals"]["cycle"])
	_names = _head["cars"]["models"]
	if _seen:
		for kind: String in _head["kinds"]:
			var said: Dictionary = _head["kinds"][kind]
			_looks[kind] = [_material("things", float(said["see"])), _material("things_clear", float(said["see"])) if said.has("clear") else null]
			if kind.begins_with("signal") or kind.begins_with("walk"):
				_blinks.append(_looks[kind][0])
		_loose_look = _material("things", 0.0)
		_blinks.append(_loose_look)
		_long_look = _material("things", 0.0, true)
		_clear_look = _material("things_clear", 0.0)
		_wire_look = ShaderMaterial.new()
		_wire_look.shader = load("res://shaders/wires.gdshader")
	_made.resize((_head["chunks"] as Array).size() + 3 + _names.size())
	# The shapes that are used many times are needed by all the rest.
	var kinds: Array = _head["kinds"].keys()
	for kind: String in kinds:
		_kinds[kind] = {}
	if _seen:
		var shapes := WorkerThreadPool.add_group_task(func(k: int) -> void:
			var said: Dictionary = _head["kinds"][kinds[k]]
			_kinds[kinds[k]]["mesh"] = _mesh(said["mesh"])
			if said.has("clear"):
				_kinds[kinds[k]]["clear"] = _mesh(said["clear"]), kinds.size(), -1, true)
		WorkerThreadPool.wait_for_group_task_completion(shapes)
	_job = WorkerThreadPool.add_group_task(_unpack.bind(folder), _made.size(), -1, true)


func _unpack(k: int, folder: String) -> void:
	var seen := _seen
	var chunks: Array = _head["chunks"]
	var extra := k - chunks.size()
	if extra == 0:
		if seen:
			var l: Dictionary = info["light"]
			var raw := FileAccess.get_file_as_bytes(Data.resolve(folder.path_join(String(l["file"])))).decompress(int(l["bytes"]), FileAccess.COMPRESSION_DEFLATE)
			_light = Image.create_from_data(int(l["cols"]), int(l["rows"]), true, Image.FORMAT_RGTC_RG, raw)
		return
	if extra == 1:
		if seen:
			var path := Data.resolve(folder.path_join(String(info["faces"])))
			_faces = Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
			_faces.generate_mipmaps()
		return
	if extra == 2:
		return
	if extra > 2:                  # a parked car: its model, which traffic will want too, and that in one piece
		var where := _car_file(_names[extra - 3])
		var model: CarModel = null if CarModel.is_known(where) else CarModel.from_file(where)
		var shown: CarModel = model if model != null else CarModel.read(where)
		_made[k] = [model]
		if _seen and shown != null:
			# The simpler versions take a third of a second for each model, so they are kept from one start to the next.
			var kept := ["user://cache/parked_%s" % _names[extra - 3], str([FileAccess.get_modified_time(where), FileAccess.get_size(where), FileAccess.get_modified_time((get_script() as Script).resource_path), OS.get_executable_path(), FileAccess.get_modified_time(OS.get_executable_path().get_basename() + ".pck")]).md5_text()]
			var known: Variant = TrackData.load_kept(kept)
			if not (known is Array and (known as Array).size() == 2):
				known = [_car_mesh(shown, "body_1", true), _car_mesh(shown, "body_2", false)]
				TrackData.keep(kept, known)
			for part: Array in known:
				var mesh := ArrayMesh.new()
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, part[0], [], part[1])
				_made[k].append(mesh)
		return
	_made[k] = _square(chunks[k])


## One square of the map with all that stands in it, ready to be put into the world: [node, what falls over, counts, places].
func _square(c: Dictionary) -> Array:
	var root := Node3D.new()
	var fall: Array = []
	var many_of := {}
	var spots := {}
	var at := Vector3(c["at"][0], c["at"][1], c["at"][2])
	var b: Array = c["box"]
	var bounds := AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))
	var half := Vector2(b[3], b[5]).length() * 0.5
	var by_road := float(c["road"]) < MIRRORED
	root.position = at
	if c.has("solid"):
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(_part(c["solid"]).to_vector3_array())
		shape.backface_collision = true
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var holds := CollisionShape3D.new()
		holds.shape = shape
		body.add_child(holds)
		root.add_child(body)
	for kind: String in c["sets"]:
		var said: Dictionary = _head["kinds"][kind]
		var act := String(said["act"])
		var falls := act == "fold" or act == "knock"
		if not (_seen or _tested or falls):
			continue
		var rows := _part(c["sets"][kind]).to_float32_array()
		many_of[kind] = rows.size() / 16
		var many := MultiMesh.new()
		many.transform_format = MultiMesh.TRANSFORM_3D
		many.use_custom_data = true
		if _seen:
			many.mesh = _kinds[kind]["mesh"]
		many.instance_count = rows.size() / 16
		many.buffer = rows
		# Their own box, not that of the whole square: with it each kind is left out as soon as none of it can be seen.
		var own := _box_of(rows, many.mesh.get_aabb()) if _seen else bounds
		var around := own.size.length() * 0.5
		many.custom_aabb = own
		if _tested:
			spots[kind] = []
			for n in rows.size() / 16:
				var xf := _row(rows, n, 16)
				spots[kind].append(Transform3D(xf.basis, xf.origin + at))
		if falls:
			_can_fall(fall, kind, many, rows, at, said)
		if not _seen:
			continue
		var it := _show(root, many, null, _looks[kind][0], float(said["see"]) + around, by_road)
		if NO_SHADOW.has(kind):
			it.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _looks[kind][1] != null:
			var panes := MultiMesh.new()
			panes.transform_format = MultiMesh.TRANSFORM_3D
			panes.use_custom_data = true
			panes.mesh = _kinds[kind]["clear"]
			panes.instance_count = many.instance_count
			panes.buffer = rows
			panes.custom_aabb = own
			_show(root, panes, null, _looks[kind][1], minf(float(said["see"]), CLEAR_TO) + around, by_road)
	if _seen:
		if c.has("mesh"):
			_show(root, null, _mesh(c["mesh"]), _long_look, LONG_TO + half, by_road)
		if c.has("clear"):
			_show(root, null, _mesh(c["clear"]), _clear_look, CLEAR_TO + half, false)
		if c.has("wires"):
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = _part(c["wires"]["verts"]).to_vector3_array()
			a[Mesh.ARRAY_COLOR] = _part(c["wires"]["colours"]).to_color_array()
			a[Mesh.ARRAY_TEX_UV] = _part(c["wires"]["uv"]).to_vector2_array()
			var wires := ArrayMesh.new()
			wires.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			_show(root, null, wires, _wire_look, WIRES_TO + half, false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return [root, fall, many_of, spots]


## What all of these together take up.
static func _box_of(rows: PackedFloat32Array, one: AABB) -> AABB:
	var box := _row(rows, 0, 16) * one
	for n in range(1, rows.size() / 16):
		box = box.merge(_row(rows, n, 16) * one)
	return box.grow(0.3)


func _car_file(name: String) -> String:
	return Data.resolve("traffic/%s/body.glb" % name)


func _mesh(from: Dictionary) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _part(from["verts"]).to_vector3_array()
	a[Mesh.ARRAY_NORMAL] = _part(from["normals"]).to_vector3_array()
	a[Mesh.ARRAY_COLOR] = _part(from["colours"]).to_color_array()
	a[Mesh.ARRAY_TEX_UV] = _part(from["uv"]).to_vector2_array()
	a[Mesh.ARRAY_TEX_UV2] = _part(from["what"]).to_vector2_array()
	a[Mesh.ARRAY_INDEX] = _part(from["index"]).to_int32_array()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


func _material(shader: String, seen_to: float, baked := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader)
	m.set_shader_parameter("seen_to", seen_to)
	if shader == "things":
		m.set_shader_parameter("baked", baked)
		m.set_shader_parameter("cycle", cycle)
		_materials.append(m)
	return m


## Puts it all into the world. Afterwards `items` holds what Breakables should know of.
func build(folder: String) -> void:
	if _job < 0:
		begin(folder)
	_finish()
	if _made.is_empty():
		return
	var count: int = (_head["chunks"] as Array).size()
	if _seen:
		_face_tex = ImageTexture.create_from_image(_faces)
		for m in _materials:
			m.set_shader_parameter("faces", _face_tex)
			Tex.bind(m, {"noise_tex": "noise_mix", "detail_tex": "facade_detail"})
		var l: Dictionary = info["light"]
		_light_tex = ImageTexture.create_from_image(_light)
		RenderingServer.global_shader_parameter_set("street_light_map", _light_tex)
		RenderingServer.global_shader_parameter_set("street_light_rect", Vector4(l["x"], l["z"], 1.0 / (float(l["cols"]) * float(l["res"])), 1.0 / (float(l["rows"]) * float(l["res"]))))
	for k in _names.size():
		var model: CarModel = _made[count + 3 + k][0]
		if model != null:
			CarModel.know(_car_file(_names[k]), model)
		if _seen:
			_car_meshes[_names[k]] = [_made[count + 3 + k][1], _made[count + 3 + k][2]]
	for k in count:
		var made: Array = _made[k]
		add_child(made[0])
		items.append_array(made[1])
		for kind: String in made[2]:
			counts[kind] = int(counts.get(kind, 0)) + int(made[2][kind])
		for kind: String in made[3]:
			acts[kind] = _head["kinds"][kind]["act"]
			places[kind] = places.get(kind, []) + made[3][kind]
	_put_signals()
	_put_cars(_seen)
	_put_lamps(_seen)
	_made = []
	_bytes = PackedByteArray()
	_head = {}
	set_night(maxf(_night, 0.0), true)


static func _show(into: Node, many: MultiMesh, mesh: Mesh, look: Material, to: float, mirrored: bool) -> GeometryInstance3D:
	var it: GeometryInstance3D
	if many != null:
		it = MultiMeshInstance3D.new()
		(it as MultiMeshInstance3D).multimesh = many
	else:
		it = MeshInstance3D.new()
		(it as MeshInstance3D).mesh = mesh
	it.material_override = look
	it.visibility_range_end = to
	it.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	into.add_child(it)
	if mirrored:
		Mirror.tag(it)
	return it


static func _row(rows: PackedFloat32Array, k: int, wide: int) -> Transform3D:
	var o := k * wide
	return Transform3D(Basis(Vector3(rows[o], rows[o + 4], rows[o + 8]), Vector3(rows[o + 1], rows[o + 5], rows[o + 9]), Vector3(rows[o + 2], rows[o + 6], rows[o + 10])),
			Vector3(rows[o + 3], rows[o + 7], rows[o + 11]))


func _can_fall(into: Array, kind: String, many: MultiMesh, rows: PackedFloat32Array, at: Vector3, said: Dictionary) -> void:
	var low: Array = said["low"]
	var top: Array = said["top"]
	var size := Vector3(top[0] - low[0], top[1], top[2] - low[2])
	var whole := [rows]            # shared by all of them, see Breakables._stand
	for k in rows.size() / 16:
		var local := _row(rows, k, 16)
		var o := k * 16 + 12
		into.append({"mm": many, "rows": whole, "index": k, "local": local, "xf": Transform3D(local.basis, local.origin + at), "h": float(top[1]), "fold": said["act"] == "fold", "size": size,
				"kind": kind, "make": _loose.bind(kind, Color(rows[o], rows[o + 1], rows[o + 2], rows[o + 3]))})


## One thing by itself, to be knocked about.
func _loose(kind: String, own: Color) -> Node3D:
	var it := MultiMeshInstance3D.new()
	if not _seen:
		return it
	var one := MultiMesh.new()
	one.transform_format = MultiMesh.TRANSFORM_3D
	one.use_custom_data = true
	one.mesh = _kinds[kind]["mesh"]
	one.instance_count = 1
	one.set_instance_transform(0, Transform3D.IDENTITY)
	one.set_instance_custom_data(0, own)
	it.multimesh = one
	it.material_override = _loose_look
	Mirror.tag(it)
	return it


# ---------------------------------------------------------------- traffic lights
func _put_signals() -> void:
	signals = _part(_head["signals"]["rows"]).to_float32_array()
	walks = _part(_head["signals"]["walks"]).to_float32_array()
	stops = _head["signals"]["stops"]
	kept_clear = _head["signals"]["clear"]
	meets = [_head["signals"]["conflicts"], _head["signals"]["walk_conflicts"]]
	for k in signals.size() / 8:
		var key := Vector2i(floori(signals[k * 8] / CELL), floori(signals[k * 8 + 2] / CELL))
		if not _signal_grid.has(key):
			_signal_grid[key] = []
		_signal_grid[key].append(k)


## What the traffic light with this number shows now: "red", "red_amber", "green" or "amber".
func colour_of(k: int) -> String:
	return colour_at(signals, k, turn.y if signals[k * 8 + 7] == turn.x else clock)


## For how many seconds more a traffic light is green; 0 when it is not.
func stays_green(k: int) -> float:
	return maxf(signals[k * 8 + 6] - fposmod((turn.y if signals[k * 8 + 7] == turn.x else clock) - signals[k * 8 + 5], cycle), 0.0)


## What a light, one of `signals`, or a crossing, one of `walks`, shows at a second of the cycle.
func colour_at(rows: PackedFloat32Array, k: int, second: float) -> String:
	var u := fposmod(second - rows[k * 8 + 5], cycle)
	var green := rows[k * 8 + 6]
	if u < green:
		return "green"
	return "amber" if u < green + AMBER else "red_amber" if u > cycle - RED_AMBER else "red"


## The next traffic light for a vehicle at `place` that goes `way` (both in the world), up to `within` metres ahead:
## {"colour": see colour_of, "distance": metres to where it has to stop, "at": that place}, or empty where there is none.
static func signal_ahead(place: Vector3, way: Vector3, within := 60.0) -> Dictionary:
	if instance == null or instance.signals.is_empty():
		return {}
	var s := instance.signals
	var go := Vector2(way.x, way.z).normalized()
	var best := -1
	var least := within
	var reach := ceili(within / CELL)
	var cx := floori(place.x / CELL)
	var cz := floori(place.z / CELL)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			for k: int in instance._signal_grid.get(Vector2i(cx + dx, cz + dz), []):
				var to := Vector2(s[k * 8] - place.x, s[k * 8 + 2] - place.z)
				var ahead := to.dot(go)
				if ahead < -0.5 or ahead > least or absf(to.cross(go)) > 9.0 or go.dot(Vector2(s[k * 8 + 3], s[k * 8 + 4])) < 0.8 or absf(s[k * 8 + 1] - place.y) > 4.0:
					continue
				least = ahead
				best = k
	if best < 0:
		return {}
	return {"colour": instance.colour_of(best), "distance": least, "at": Vector3(s[best * 8], s[best * 8 + 1], s[best * 8 + 2])}


# ---------------------------------------------------------------- parked cars
func _put_cars(seen: bool) -> void:
	car_spots = _part(_head["cars"]["rows"]).to_float32_array()
	_car_at.resize(car_spots.size() / 11)
	for k in car_spots.size() / 11:
		var o := k * 11
		_car_at[k] = Vector3(car_spots[o], car_spots[o + 1], car_spots[o + 2])
		var key := Vector2i(floori(car_spots[o] / CELL), floori(car_spots[o + 2] / CELL))
		if not _car_grid.has(key):
			_car_grid[key] = []
		_car_grid[key].append(k)
	counts["parked car"] = car_spots.size() / 11
	if seen:
		var look := _material("things", CARS_TO)
		var meshes := {}
		for name: String in _names:
			meshes[name] = _car_meshes[name]
		var rows := _part(_head["cars"]["drawn"]).to_float32_array()
		_car_square.resize(car_spots.size() / 11)
		for square: Dictionary in _head["cars"]["squares"]:
			var from := int(square["from"])
			var count := int(square["count"])
			var at := Vector3(square["at"][0], square["at"][1], square["at"][2])
			var b: Array = square["box"]
			var bounds := AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))
			var half := bounds.size.length() * 0.5
			var both: Array[MultiMesh] = []
			var own := rows.slice(from * 16, (from + count) * 16)
			for level in 2:
				var many := MultiMesh.new()
				many.transform_format = MultiMesh.TRANSFORM_3D
				many.use_custom_data = true
				many.mesh = meshes[_names[int(square["model"])]][level]
				many.instance_count = count
				many.buffer = own
				many.custom_aabb = bounds
				both.append(many)
				var it := _show(self, many, null, look, CARS_FINE + half if level == 0 else CARS_TO + half, level == 0)
				it.position = at
				if level == 1:
					it.visibility_range_begin = CARS_FINE + half
			for k in count:
				_car_square[from + k] = _car_many.size()
			_car_many.append([both, from, own])
	for name: String in _names:
		var kind := KnockableCar.named(name)
		var row: Array[KnockableCar] = []
		for k in int(REAL.get(name, 2)):
			var one := KnockableCar.create(kind["def"], Color(0.7, 0.7, 0.7), false, kind["style"], k % 2, false)
			one.position = Vector3(0, -500.0 - 5.0 * k, 0)
			one.visible = false
			add_child(one)
			one.collision_layer = 0
			_rest(one, true)
			row.append(one)
		_pool[name] = row


## Where a parked car stands.
func car_place(k: int) -> Transform3D:
	var o := k * 11
	var up := Vector3(car_spots[o + 5], 1.0, car_spots[o + 6]).normalized()
	var along := Vector3(car_spots[o + 3], 0.0, car_spots[o + 4])
	along = (along - up * along.dot(up)).normalized()
	return Transform3D(Basis(along.cross(up), up, -along), Vector3(car_spots[o], car_spots[o + 1], car_spots[o + 2]))


## The body and wheels of a vehicle in one piece, its colours in the corners. With simpler versions for further away: a
## thousand parked cars can be in sight, and the simplest of the model itself has 7,000 triangles.
## Gives back the arrays of the mesh and its simpler versions: size of what they leave out -> triangles.
func _car_mesh(model: CarModel, node: String, wheels: bool) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var uv := PackedVector2Array()
	var what := PackedVector2Array()
	var index := PackedInt32Array()
	var pieces: Array = [[node if model.nodes.has(node) else "body", Transform3D.IDENTITY]]
	if wheels:
		var w: Dictionary = model.facts.get("wheels", {})
		var r := float(w.get("radius", 0.3))
		for k in 4:
			var x := float(w.get("half_track", 0.7)) * (-1.0 if k % 2 == 0 else 1.0)
			pieces.append(["wheel_a_1", Transform3D(Basis(Vector3.UP, PI if k % 2 == 0 else 0.0), Vector3(x, r, float(w.get("front_z" if k < 2 else "rear_z", 0.0))))])
	for p: Array in pieces:
		if not model.nodes.has(p[0]):
			continue
		var xf: Transform3D = p[1]
		for s: Array in model.nodes[p[0]]:
			var from: Array = s[1]
			var v: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = from[Mesh.ARRAY_NORMAL]
			var c: PackedColorArray = from[Mesh.ARRAY_COLOR] if from[Mesh.ARRAY_COLOR] != null else PackedColorArray()
			var first := verts.size()
			var made_of := 2.0
			match String(s[0]):
				"paint", "bumper":
					made_of = 11.0
				"glass", "window":
					made_of = 9.0
			for i in v.size():
				verts.append(xf * v[i])
				normals.append(xf.basis * n[i])
				what.append(Vector2(made_of, 0.0))
				uv.append(Vector2(-9.0, 0.0))
				if made_of == 9.0:
					colours.append(Color(0.13, 0.16, 0.17))
				elif s[0] == "lights":
					colours.append(Color(0.62, 0.62, 0.60) if v[i].z < 0.0 else Color(0.34, 0.03, 0.03))
				else:
					colours.append(c[i] if i < c.size() else Color.WHITE)
			for i: int in from[Mesh.ARRAY_INDEX]:
				index.append(first + i)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_COLOR] = colours
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_TEX_UV2] = what
	a[Mesh.ARRAY_INDEX] = index
	var made := ImporterMesh.new()
	made.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	made.generate_lods(60.0, 25.0, [])
	if _tell:
		print("parked car %s: %d triangles, then %s" % [node, index.size() / 3, range(made.get_surface_lod_count(0)).map(func(l: int) -> int: return made.get_surface_lod_indices(0, l).size() / 3)])
	var lods := {}
	for l in made.get_surface_lod_count(0):
		lods[made.get_surface_lod_size(0, l)] = made.get_surface_lod_indices(0, l)
	return [made.get_surface_arrays(0), lods]


## Real cars take the places of the drawn ones around the player, and go on to others once they are left behind. Looks
## round and says which: [numbers of those to take, the nearest first; numbers of those to leave].
func _look_round(p: Vector3, going: Vector3) -> void:
	var ahead := p + going * 0.45
	_to_leave.clear()
	for k: int in _at_spot:
		var one: KnockableCar = _at_spot[k]
		if not one.crashed and not one.live and minf(_car_at[k].distance_to(p), _car_at[k].distance_to(ahead)) > REAL_WITHIN + 6.0:
			_to_leave.append(k)
	var near: Array = []
	var from := Vector2(minf(p.x, ahead.x) - REAL_WITHIN, minf(p.z, ahead.z) - REAL_WITHIN) / CELL
	var to := Vector2(maxf(p.x, ahead.x) + REAL_WITHIN, maxf(p.z, ahead.z) + REAL_WITHIN) / CELL
	for x in range(floori(from.x), floori(to.x) + 1):
		for z in range(floori(from.y), floori(to.y) + 1):
			for k: int in _car_grid.get(Vector2i(x, z), []):
				var d := minf(_car_at[k].distance_to(p), _car_at[k].distance_to(ahead))
				if d < REAL_WITHIN and not _at_spot.has(k):
					near.append([d, k])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_to_take = near


## One car at a time, or the change would be felt as a hitch. Returns whether there was one.
func _swap_one(p: Vector3, going: Vector3) -> bool:
	var ahead := p + going * 0.45
	while not _to_take.is_empty():
		var e: Array = _to_take.pop_front()
		var k: int = e[1]
		if _at_spot.has(k) or _car_at[k].distance_to(p) < 4.5:      # never inside the player's own car
			continue
		var name: String = _names[int(car_spots[k * 11 + 7])]
		var one: KnockableCar = null
		for other: KnockableCar in _pool[name]:
			if not other.visible:
				one = other
				break
		if one == null:
			one = _farthest(name, p, ahead, minf(_car_at[k].distance_to(p), _car_at[k].distance_to(ahead)))
		if one != null:
			_take(k, one)
			return true
	while not _to_leave.is_empty():
		var k: int = _to_leave.pop_back()
		if _at_spot.has(k) and not (_at_spot[k] as KnockableCar).live:
			_leave(k)
			return true
	return false


## A real car of this model that is needed less than here: one that stands farther off, or a wreck long out of sight. Its
## old place gets its drawn one back.
func _farthest(name: String, p: Vector3, ahead: Vector3, than: float) -> KnockableCar:
	var most := 0.0
	var found := -1
	for k: int in _at_spot:
		var one: KnockableCar = _at_spot[k]
		if _names[int(car_spots[k * 11 + 7])] != name or (one.live and not one.crashed):
			continue
		var d := minf(one.global_position.distance_to(p), one.global_position.distance_to(ahead))
		if d > (300.0 if one.crashed else than + 6.0) and d > most:
			most = d
			found = k
	if found < 0:
		return null
	var one: KnockableCar = _at_spot[found]
	_at_spot.erase(found)
	if one.crashed:
		one.visual.repair()
	_draw_car(found, true)
	return one


## The real car that has the place of a parked one now, for the tests.
func real_at(k: int) -> KnockableCar:
	return _at_spot.get(k)


## A car waiting for its turn is nobody's business: traffic, spray, mirror and sound go through the whole list every frame.
func _rest(one: KnockableCar, on: bool) -> void:
	one.set_physics_process(not on)
	if on:
		KnockableCar.all.erase(one)
	elif not KnockableCar.all.has(one):
		KnockableCar.all.append(one)


func _take(k: int, one: KnockableCar) -> void:
	var xf := car_place(k)
	var o := k * 11 + 8
	_at_spot[k] = one
	var colour := Color(car_spots[o], car_spots[o + 1], car_spots[o + 2])
	if one.visual.paint_material.albedo_color != colour:
		one.visual.set_paint(colour)
	one.restore(xf)
	one.home = xf
	if not one.visible:
		one.collision_layer = 1
		one.visible = true
		_rest(one, false)
	_draw_car(k, false)


func _leave(k: int) -> void:
	var one: KnockableCar = _at_spot[k]
	_at_spot.erase(k)
	if one.crashed:
		one.visual.repair()
	one.restore(Transform3D(Basis.IDENTITY, Vector3(0, -500, 0)))
	one.home = one.global_transform
	one.collision_layer = 0
	one.visible = false
	_rest(one, true)
	_draw_car(k, true)


static func snow_look() -> ShaderMaterial:
	if _snow_look == null:
		_snow_look = ShaderMaterial.new()
		_snow_look.shader = load("res://shaders/car_snow.gdshader")
		_snow_look.render_priority = 1      # after the glass under it: both are see-through, and their order was left to chance
		Tex.bind(_snow_look, {"noise_tex": "noise_mix"})
	return _snow_look


## Snow lies on the real parked cars as it does on the drawn ones. Without snow there is no coat, and it costs nothing.
func _snow_on(on: bool) -> void:
	_snowed = on
	for name: String in _pool:
		for one: KnockableCar in _pool[name]:
			if on and one.visual is FleetVisual:
				(one.visual as FleetVisual).show_cabin()
			for it: MeshInstance3D in one.visual.find_children("*", "MeshInstance3D", true, false):
				if it.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and it != one.visual.contact_shadow:
					it.material_overlay = snow_look() if on else null


## The whole square is handed over anew. To change one alone, the engine would fetch the square back from the graphics card
## first and wait for it: 8 ms on average.
func _draw_car(k: int, on: bool) -> void:
	if _car_many.is_empty():
		return
	var m: Array = _car_many[_car_square[k]]
	var rows: PackedFloat32Array = m[2]
	var o := (k - int(m[1])) * 16
	var b := car_place(k).basis if on else Basis.IDENTITY.scaled(Vector3.ZERO)
	for i in 3:
		for c in 3:
			rows[o + i * 4 + c] = b[c][i]
	m[2] = rows
	for many: MultiMesh in m[0]:
		many.buffer = rows


# ---------------------------------------------------------------- lamps
func _put_lamps(seen: bool) -> void:
	_lamps = _part(_head["lamps"]).to_float32_array()
	counts["lamp"] = _lamps.size() / 8
	if not seen:
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = _lamps.size() / 8
	for k in _lamps.size() / 8:
		var p := Vector3(_lamps[k * 8], _lamps[k * 8 + 1], _lamps[k * 8 + 2])
		many.set_instance_transform(k, Transform3D(Basis.IDENTITY, p))
		many.set_instance_custom_data(k, Color(_lamps[k * 8 + 6], sqrt(_lamps[k * 8 + 5]), 0.0, 0.0))
		var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not _lamp_grid.has(key):
			_lamp_grid[key] = []
		_lamp_grid[key].append(k)
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/lamp_glow.gdshader")
	_dots = _show(self, many, null, look, 0.0, true)
	_dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for k in LIGHTS:
		var l := OmniLight3D.new()
		l.omni_range = 26.0
		l.omni_attenuation = 1.0
		l.light_specular = 12.0
		l.light_cull_mask = 1             # not the houses (City.LAYER): the shine made for a wet road drew round spots on them
		l.light_energy = 0.0
		l.shadow_enabled = false
		l.visible = false
		l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(l)
		_lights.append(l)


## The real lights follow the camera: the strength of each depends on how far its lamp is, and is nothing by the time
## another lamp is nearer, so none of them ever comes on or goes out to be seen.
func _light_up(p: Vector3) -> void:
	var near: Array = []
	var reach := ceili(LIGHT_TO / CELL)
	var cx := floori(p.x / CELL)
	var cz := floori(p.z / CELL)
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			for k: int in _lamp_grid.get(Vector2i(cx + dx, cz + dz), []):
				var d := Vector2(_lamps[k * 8] - p.x, _lamps[k * 8 + 2] - p.z).length()
				if d < LIGHT_TO:
					near.append([d, k])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var sum := 0.0
	for one: Array in near:
		sum += 1.0 - float(one[0]) / LIGHT_TO
	var lit := smoothstep(0.2, 1.4, sum)
	lit_here = lit if p.distance_to(_lit_at) > 40.0 else move_toward(lit_here, lit, 0.4 * get_process_delta_time())
	_lit_at = p
	var edge: float = near[LIGHTS][0] if near.size() > LIGHTS else LIGHT_TO
	for n in LIGHTS:
		var l := _lights[n]
		l.visible = n < near.size()
		if not l.visible:
			continue
		var k: int = near[n][1]
		l.position = Vector3(_lamps[k * 8], _lamps[k * 8 + 1] - 0.15, _lamps[k * 8 + 2])
		l.light_color = Color(0.86, 0.93, 1.0) if _lamps[k * 8 + 6] > 0.5 else Color(1.0, 0.70, 0.40)
		l.light_specular = lerpf(2.0, 12.0, smoothstep(12.0, 34.0, near[n][0]))      # one right above flashed on the car's own boot
		l.light_energy = 0.16 * _lamps[k * 8 + 5] * _shining * lerpf(1.0, 0.4, _white) * (1.0 - smoothstep(edge * 0.6, edge, near[n][0]))


## 0 by day, 1 at night.
func set_night(amount: float, anyway := false, white := 0.0) -> void:
	white = minf(white * 2.0, 1.0)
	if absf(amount - _night) < 0.004 and absf(white - _white) < 0.004 and not anyway:
		return
	_night = amount
	_white = white
	_shining = smoothstep(0.2, 0.7, amount)
	RenderingServer.global_shader_parameter_set("street_light_on", _shining * lerpf(1.0, SNOW_DIM, white))
	for m in _materials:
		m.set_shader_parameter("night", amount)


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_each_frame(dt)
	Perf.end("street things", t0)


func _each_frame(dt: float) -> void:
	clock = fposmod(clock + dt, cycle)
	for m in _blinks:
		m.set_shader_parameter("clock", clock)
		m.set_shader_parameter("turn", turn)
	if _shining > 0.0 and not _lights.is_empty():
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			_light_up(cam.global_position)
	elif not _lights.is_empty() and _lights[0].visible:
		lit_here = 0.0
		for l in _lights:
			l.visible = false


func _physics_process(dt: float) -> void:
	_wait -= dt
	if KnockableCar.player == null or not is_instance_valid(KnockableCar.player):
		return
	var frame := Engine.get_process_frames()
	if _wait > 0.0 and (frame == _swapped_in or _to_take.is_empty() and _to_leave.is_empty()):
		return
	var t0 := Perf.begin()
	var body := KnockableCar.player as RigidBody3D
	var p := KnockableCar.player.global_position
	var going := body.linear_velocity if body != null else Vector3.ZERO
	if _wait <= 0.0:
		_wait = 0.1
		if _seen and SnowCaps.lies() != _snowed:
			_snow_on(SnowCaps.lies())
		_look_round(p, going)
	elif _swap_one(p, going):
		_swapped_in = frame
	Perf.end("parked cars", t0)
