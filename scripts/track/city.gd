class_name City
extends Node3D
## The buildings of a city, from the file that the track's "city" block names (tools/trackbuilder/ljubljana/
## build_city.py, which says how the file is laid out). They come as finished meshes in squares of the map: walls and
## roofs in one, larger things on them (balconies, chimneys) and small ones (sills, gutters) as boxes. Windows, doors
## and shop fronts are drawn into the walls by shaders/city.gdshader. The signs are boxes with pictures: real names, all in
## one picture beside the file, drawn by shaders/city_signs.gdshader.

const LARGE_TO := 900.0         # metres to which balconies and chimneys are drawn; further off they are finer than a dot
const SMALL_TO := 120.0         # and sills, gutters and the like
const MIRRORED := 170.0         # metres from the road to which the puddles show buildings
const LAYER := 1 << 4           # as in tunnels.gd: the lamps' real lights leave these out, their light is in the walls already
const TEXTURES := ["facade_detail", "facade_relief"]

var info: Dictionary
var built := false
var building_parts := 0
var _head: Dictionary
var _bytes: PackedByteArray
var _from := 0
var _made: Array = []
var _looks: Image
var _job := -1
var _read := -1
var _walls: ShaderMaterial
var _boxes: ShaderMaterial
var _signs: ShaderMaterial
var _picture: Image           # all signs side by side
var _folder := ""
var _night := -1.0


static func open(track: TrackData) -> City:
	var about: Variant = track.info.get("city", null)
	if not about is Dictionary or OS.get_cmdline_user_args().has("--no-city"):
		return null
	var path := Data.resolve(track.folder.path_join(String((about as Dictionary)["file"])))
	if not FileAccess.file_exists(path):
		push_error("Track '%s': its city '%s' is missing" % [track.id, path])
		return null
	var c := City.new()
	c.name = "City"
	c.info = about
	c._folder = path.get_base_dir()
	c._read = WorkerThreadPool.add_task(c._open_file.bind(path), true)
	return c


func _exit_tree() -> void:
	_wait()


func _wait() -> void:
	if _read >= 0:
		WorkerThreadPool.wait_for_task_completion(_read)
		_read = -1
	if _job >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_job)
		_job = -1


func _open_file(path: String) -> void:
	_bytes = FileAccess.get_file_as_bytes(path)
	if _bytes.slice(0, 4).get_string_from_ascii() != "CITY" or _bytes.decode_u32(4) != 2:
		push_error("City: '%s' is not a city this game knows" % path)
		_bytes = PackedByteArray()
		return
	var length := _bytes.decode_u32(8)
	var text: Variant = JSON.parse_string(_bytes.slice(12, 12 + length).get_string_from_utf8())
	if not text is Dictionary:
		push_error("City: '%s' is damaged" % path)
		return
	_head = text
	_from = 12 + length


func _part(place: Array) -> PackedByteArray:
	var at := _from + int(place[0])
	return _bytes.slice(at, at + int(place[1])).decompress(int(place[2]), FileAccess.COMPRESSION_DEFLATE)


## Unpacks the pieces on worker threads. Call when there is time for it, before build().
func begin() -> void:
	if _read >= 0:
		WorkerThreadPool.wait_for_task_completion(_read)
		_read = -1
	if _head.is_empty():
		return
	_made.resize((_head["chunks"] as Array).size() + 2)
	_job = WorkerThreadPool.add_group_task(_unpack, _made.size(), -1, true)


func _unpack(k: int) -> void:
	var seen := DisplayServer.get_name() != "headless"
	var chunks: Array = _head["chunks"]
	if k == chunks.size() + 1:
		if seen and _head.has("picture"):
			_picture = _open_picture(_folder.path_join(String(_head["picture"])))
		return
	if k == chunks.size():
		if seen:
			var t: Array = _head["looks"]
			_looks = Image.create_from_data(int(t[1]), int(t[0]), false, Image.FORMAT_RGBAF, _part(t.slice(2)))
		return
	var c: Dictionary = chunks[k]
	var out := {}
	if c.has("solid"):
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(_part(c["solid"]).to_vector3_array())
		shape.backface_collision = true        # or a fast car that is a little way in goes right through
		out["solid"] = shape
	if seen:
		var s: Dictionary = c["shell"]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _part(s["verts"]).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = _part(s["normals"]).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = _part(s["uv"]).to_vector2_array()
		arrays[Mesh.ARRAY_TEX_UV2] = _part(s["uv2"]).to_vector2_array()
		arrays[Mesh.ARRAY_CUSTOM0] = _part(s["own"]).to_float32_array()
		arrays[Mesh.ARRAY_INDEX] = _part(s["index"]).to_int32_array()
		out["shell"] = arrays
		for what: String in ["large", "small", "signs"]:
			if c.has(what):
				out[what] = _part(c[what]).to_float32_array()
	_made[k] = out


static func _open_picture(path: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	if img == null:
		push_error("City: '%s' is missing" % path)
		return null
	img.generate_mipmaps()
	return img


## Puts the city into the world.
func build() -> void:
	if _job < 0:
		begin()
	_wait()
	if _made.is_empty():
		return
	var seen := DisplayServer.get_name() != "headless"
	var chunks: Array = _head["chunks"]
	var cube := BoxMesh.new()
	if seen:
		_walls = ShaderMaterial.new()
		_walls.shader = load("res://shaders/city.gdshader")
		_walls.set_shader_parameter("looks", ImageTexture.create_from_image(_looks))
		_boxes = ShaderMaterial.new()
		_boxes.shader = load("res://shaders/city_parts.gdshader")
		_signs = ShaderMaterial.new()
		_signs.shader = load("res://shaders/city_signs.gdshader")
		Tex.bind(_signs, {"noise_tex": "noise_mix"})
		if _picture != null:
			_signs.set_shader_parameter("signs", ImageTexture.create_from_image(_picture))
			_picture = null
		for m: ShaderMaterial in [_walls, _boxes]:
			Tex.bind(m, {"detail_tex": "facade_detail", "relief_tex": "facade_relief", "noise_tex": "noise_mix"})
		CloseLook.bind(_walls, {"grain_tex": "facade_grain", "dirt_tex": "facade_dirt"})
	for k in chunks.size():
		var c: Dictionary = chunks[k]
		var made: Dictionary = _made[k]
		var at := Vector3(c["at"][0], c["at"][1], c["at"][2])
		if made.has("solid"):
			var body := StaticBody3D.new()
			body.collision_layer = 1        # cars only, as walls are elsewhere
			body.collision_mask = 0
			body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			var holds := CollisionShape3D.new()
			holds.shape = made["solid"]
			body.add_child(holds)
			body.position = at
			add_child(body)
		if not seen:
			continue
		var mirrored := float(c["road"]) < MIRRORED
		if not (made["shell"][Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made["shell"], [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			mesh.surface_set_material(0, _walls)
			_show(mesh, null, at, mirrored)
		var b: Array = c["box"]
		var bounds := AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))
		for what: String in ["large", "small", "signs"]:
			if not made.has(what):
				continue
			var many := MultiMesh.new()
			many.transform_format = MultiMesh.TRANSFORM_3D
			many.use_colors = true
			many.use_custom_data = true
			many.mesh = cube
			many.instance_count = (made[what] as PackedFloat32Array).size() / 20
			many.buffer = made[what]
			many.custom_aabb = bounds
			var near := what == "small"
			var it := _show(null, many, at, mirrored and not near)
			it.material_override = _signs if what == "signs" else _boxes
			it.visibility_range_end = (SMALL_TO if near else LARGE_TO) + bounds.size.length() * 0.5
			if near or what == "signs":
				it.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	building_parts = int(_head["looks"][0])
	_made = []
	_bytes = PackedByteArray()
	_head = {}
	built = true
	set_night(maxf(_night, 0.0), true)


func _show(mesh: Mesh, many: MultiMesh, at: Vector3, mirrored: bool) -> GeometryInstance3D:
	var it: GeometryInstance3D
	if many != null:
		it = MultiMeshInstance3D.new()
		(it as MultiMeshInstance3D).multimesh = many
	else:
		it = MeshInstance3D.new()
		(it as MeshInstance3D).mesh = mesh
	it.position = at
	it.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	it.layers = LAYER
	add_child(it)
	if mirrored:
		Mirror.tag(it)
	return it


## How far the lamps in the houses are on: 0 by day, 1 at night.
func set_night(amount: float, anyway := false) -> void:
	if absf(amount - _night) < 0.004 and not anyway:
		return
	_night = amount
	if _walls != null:
		_walls.set_shader_parameter("night", amount)
		_boxes.set_shader_parameter("night", amount)
		_signs.set_shader_parameter("night", amount)
