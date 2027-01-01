class_name PeopleModels
extends RefCounted
## The people who can be met in the streets: their meshes, their looks and the movements they know, as
## tools/peoplebuilder/bake.py wrote them to data/people. Read once, on worker threads, and kept.

const LEVELS := 4                       # of detail
const BIKES := 2
const TURN := 5.47                      # metres a bike goes with one turn of its pedals, as GEAR in people_bike.gdshader has it

class Model:
	var name := ""
	var woman := false
	var warm := false                   # dressed for snow
	var tall := 1.75
	var clips := {}                     # movement -> [number, rows, moments a second, metres a second]
	var meshes: Array = []              # for each level of detail
	var skin: ShaderMaterial
	var hair: ShaderMaterial

static var all: Array[Model] = []
static var moves: Array = []            # the names of the movements, in the order of their numbers
static var bikes: Array = []            # meshes, near and far
static var _job := -1
static var _bytes: PackedByteArray
static var _head := {}
static var _from := 0
static var _made: Array = []


## Starts reading. Call when a track has people; costs nothing when they are known already.
static func begin() -> void:
	if not all.is_empty() or _job >= 0:
		return
	_bytes = FileAccess.get_file_as_bytes(Data.resolve("people/people.bin"))
	if _bytes.slice(0, 4).get_string_from_ascii() != "PEOP" or _bytes.decode_u32(4) != 1:
		push_error("PeopleModels: data/people/people.bin is missing or not a file this game knows")
		return
	var length := _bytes.decode_u32(8)
	_head = JSON.parse_string(_bytes.slice(12, 12 + length).get_string_from_utf8())
	_from = 12 + length
	_made.resize((_head["people"] as Array).size() + 1)
	_job = WorkerThreadPool.add_group_task(_unpack, _made.size(), -1, true)


## Waits for the reading to end and makes the materials.
static func finish() -> void:
	if _job < 0:
		return
	WorkerThreadPool.wait_for_group_task_completion(_job)
	_job = -1
	moves = _head["moves"]
	bikes = _made[-1] if _made[-1] != null else []
	var seen := DisplayServer.get_name() != "headless"
	for k in (_head["people"] as Array).size():
		var said: Dictionary = _head["people"][k]
		var m := Model.new()
		m.name = said["name"]
		m.woman = said["woman"]
		m.warm = said["warm"]
		m.tall = said["tall"]
		var table := PackedVector4Array()
		for n in moves.size():
			var c: Array = said["clips"][moves[n]]
			var pace := float(c[2]) if moves[n] != "ride" else float(c[1]) / TURN
			m.clips[moves[n]] = [n, int(c[1]), pace, float(c[3])]
			table.append(Vector4(c[0], c[1], pace, 2.0 if String(moves[n]).ends_with("text") else 3.0 if String(moves[n]).ends_with("shelter") else 0.0))
		if seen:
			var made: Array = _made[k]
			m.meshes = made[0]
			var bones := ImageTexture.create_from_image(made[1])
			m.skin = _material("people", bones, table)
			m.skin.set_shader_parameter("colour_tex", ImageTexture.create_from_image(made[2]))
			m.skin.set_shader_parameter("relief_tex", ImageTexture.create_from_image(made[3]))
			if made[4] != null:
				m.hair = _material("people_hair", bones, table)
				m.hair.set_shader_parameter("colour_tex", ImageTexture.create_from_image(made[4]))
			for mesh: ArrayMesh in m.meshes:
				for s in mesh.get_surface_count():
					mesh.surface_set_material(s, m.skin if s == 0 else m.hair)
			if k == 0:
				var look := ShaderMaterial.new()
				look.shader = load("res://shaders/people_bike.gdshader")
				look.set_shader_parameter("clips", table)
				for mesh: ArrayMesh in bikes:
					mesh.surface_set_material(0, look)
		all.append(m)
	_made = []
	_bytes = PackedByteArray()
	_head = {}


static func _material(shader: String, bones: Texture2D, table: PackedVector4Array) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % shader)
	m.set_shader_parameter("table", bones)
	m.set_shader_parameter("clips", table)
	return m


static func _part(place: Array) -> PackedByteArray:
	var at := _from + int(place[0])
	return _bytes.slice(at, at + int(place[1])).decompress(int(place[2]), FileAccess.COMPRESSION_DEFLATE)


static func _unpack(k: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if k == _made.size() - 1:
		_made[k] = (_head["bike"] as Array).map(func(b: Dictionary) -> ArrayMesh:
			var a := _arrays(b)
			a[Mesh.ARRAY_CUSTOM0] = _part(b["colours"]).to_float32_array()
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
			mesh.custom_aabb = AABB(Vector3(-0.5, 0, -1.1), Vector3(1.0, 1.3, 2.2))
			return mesh)
		return
	var said: Dictionary = _head["people"][k]
	var meshes: Array = []
	for level: Array in said["levels"]:
		var mesh := ArrayMesh.new()
		for s: Variant in level:
			if s == null:
				continue
			var a := _arrays(s)
			a[Mesh.ARRAY_TANGENT] = _part(s["tangents"]).to_float32_array()
			a[Mesh.ARRAY_CUSTOM0] = _part(s["bones"])
			a[Mesh.ARRAY_CUSTOM1] = _part(s["weights"])
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {},
					(Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT))
		mesh.custom_aabb = AABB(Vector3(-0.9, 0, -0.9), Vector3(1.8, 2.3, 1.8))
		meshes.append(mesh)
	var rows := int(said["rows"])
	var table := Image.create_from_data(int(_head["bones"]) * 3, rows, false, Image.FORMAT_RGBAH, _part(said["table"]))
	var stem := "people/" + String(said["name"])
	_made[k] = [meshes, table, _picture(stem + "_colour.dds"), _picture(stem + "_relief.dds"), _picture(stem + "_hair.dds")]


static func _arrays(s: Dictionary) -> Array:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _part(s["verts"]).to_vector3_array()
	a[Mesh.ARRAY_NORMAL] = _part(s["normals"]).to_vector3_array()
	a[Mesh.ARRAY_TEX_UV] = _part(s["uv"]).to_vector2_array()
	a[Mesh.ARRAY_TEX_UV2] = _part(s["what"]).to_vector2_array()
	a[Mesh.ARRAY_INDEX] = _part(s["index"]).to_int32_array()
	return a


static func _picture(file: String) -> Image:
	var path := Data.resolve(file)
	if not FileAccess.file_exists(path):
		return null
	var img := Image.new()
	return img if img.load_dds_from_buffer(FileAccess.get_file_as_bytes(path)) == OK else null
