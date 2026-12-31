class_name Skyline
extends Node3D
## Mountains beyond the far terrain, on tracks that ship them ("skyline" in track.json: a mesh of what can be seen of
## them from the road). They have their own haze and are not cut off by any camera, see skyline.gdshader.

const SIDES := 12               # pieces the mesh is cut into by direction, so that only what is in view is drawn
const THICK := 0.000034         # share of the light lost each metre in fair weather
const GONE := 0.00075           # fog of the near land from which on nothing is seen of the mountains

var sky: SkyEnv
var thick := THICK               # "haze" of the track: how much of the light is lost each metre on a fair day
var blue := 0.0                 # "blue": how blue the air before them is by day; 0 = the colour of the horizon
var low := 0.0                  # "low_haze": how much of the near land's fog lies before the lower slopes; 0: haze is the same at all heights
var _mat: ShaderMaterial
var _pieces: Array = []
var _job := -1


static func open(track: TrackData, sky_env: SkyEnv) -> Skyline:
	var info: Dictionary = track.info.get("skyline", {})
	if info.is_empty() or DisplayServer.get_name() == "headless":
		return null
	var s := Skyline.new()
	s.name = "Skyline"
	s.sky = sky_env
	s._mat = ShaderMaterial.new()
	s._mat.shader = load("res://shaders/skyline.gdshader")
	s._mat.set_shader_parameter("noise_tex", sky_env.noise_texture)
	s.thick = float(info.get("haze", THICK))
	s.blue = float(info.get("blue", 0.0))
	s.low = float(info.get("low_haze", 0.0))
	s._mat.set_shader_parameter("old_snow", float(info.get("old_snow", 0.0)))
	var path := Data.resolve(track.folder.path_join(String(info["file"])))
	s._job = WorkerThreadPool.add_task(s._read.bind(path))
	return s


func _read(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "SKYL" or f.get_32() != 1:
		push_error("No mountains in " + path)
		return
	var corners := f.get_32()
	var count := f.get_32()
	var size := f.get_32()
	var body := f.get_buffer(f.get_length() - f.get_position()).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	var places := body.slice(0, corners * 12).to_float32_array()
	var facing := body.slice(corners * 12, corners * 16)
	var tri := body.slice(corners * 16).to_int32_array()
	var used: Array = []
	var verts: Array = []
	var normals: Array = []
	var index: Array = []
	for k in SIDES:
		used.append({})
		verts.append(PackedVector3Array())
		normals.append(PackedVector3Array())
		index.append(PackedInt32Array())
	for t in range(0, count, 3):
		var a := tri[t] * 3
		var side := posmod(int(atan2(places[a], places[a + 2]) / TAU * SIDES), SIDES)
		var known: Dictionary = used[side]
		for c in 3:
			var i := tri[t + c]
			var at: int = known.get(i, -1)
			if at < 0:
				at = known.size()
				known[i] = at
				verts[side].append(Vector3(places[i * 3], places[i * 3 + 1], places[i * 3 + 2]))
				normals[side].append(Vector3(facing[i * 4] - 128, facing[i * 4 + 1] - 128, facing[i * 4 + 2] - 128).normalized())
			index[side].append(at)
	for k in SIDES:
		if (index[k] as PackedInt32Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts[k]
		arrays[Mesh.ARRAY_NORMAL] = normals[k]
		arrays[Mesh.ARRAY_INDEX] = index[k]
		_pieces.append(arrays)


func _process(_dt: float) -> void:
	if _job >= 0:
		if not WorkerThreadPool.is_task_completed(_job):
			return
		_finish()
	var fog := sky.environment.fog_density
	var clear := 1.0 - smoothstep(GONE * 0.55, GONE, fog)
	visible = clear > 0.004 and Tunnels.here < 0.99
	if not visible:
		return
	_mat.set_shader_parameter("clear", clear)
	# Under a closed sky and at night the air is as thick as it always was: only a fair day is clear.
	var fair := (1.0 - sky.overcast) * smoothstep(-8.0, 2.0, sky.sun_elevation)
	_mat.set_shader_parameter("thick", lerpf(THICK, thick, fair) * maxf(fog / sky.base_fog, 0.5))
	_mat.set_shader_parameter("low_thick", fog * low * fair)
	var c := sky.environment.fog_light_color.srgb_to_linear() * sky.environment.fog_light_energy
	var air := Vector3(c.r, c.g, c.b)
	_mat.set_shader_parameter("haze_colour", air * Vector3.ONE.lerp(Vector3(0.42, 0.66, 1.0), blue * (1.0 - sky.overcast)))


func _finish() -> void:
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	for arrays: Array in _pieces:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		# Drawn nearer than it is, so the room it takes reaches back to the road.
		mi.custom_aabb = mesh.get_aabb().expand(mesh.get_aabb().get_center() * Vector3(0.3, 1.0, 0.3))
		add_child(mi)
	_pieces.clear()


func _exit_tree() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
