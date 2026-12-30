extends SceneTree
## Work for the graphics card in building the trees; build_trees.py calls it, once for each kind of job:
##   godot --path . --offscreen --audio-driver Dummy -s res://tools/plantbuilder/tree_pictures.gd -- --job=<file.json>
## {"do": "pack", "files": [{"raw": .., "w": .., "h": .., "to": ..}]}   raw pictures with their smaller copies to .dds (BC7)
## {"do": "picture", "to": <folder>, "sides": 8, "rises": [..degrees], "cell": [w, h], "larger": n}   every tree from all round
## {"do": "compare", "to": <folder>, ...}   every level of every tree as the game draws it, for the comparison

## {"do": "follow", "to": <folder>, "settings": [..], "lights": [..], "step": 1.03}   one tree after the other from near to far
const DEEP := 0.40              # as in shaders/tree_far.gdshader
const SIZE := Vector2(0.52, 1.04)
var _which := ""                  # which trees: "" those of Vršič, or a folder in data/trees
var _view: SubViewport
var _cam: Camera3D
var _env: Environment


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var job := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--job="):
			job = JSON.parse_string(FileAccess.get_file_as_string(a.trim_prefix("--job=")))
	_which = job.get("set", "")
	match job.get("do", ""):
		"pack": _pack(job)
		"picture": await _picture(job)
		"compare": await _compare(job)
		"follow": await _follow(job)
	print("TREE PICTURES done ", job.get("do", ""))
	quit()


## By its path: a tool like this is compiled before the game's own names are known.
func _models() -> RefCounted:
	return load("res://scripts/track/tree_models.gd").load_all(_which)


func _pack(job: Dictionary) -> void:
	for f: Dictionary in job["files"]:
		var img := Image.create_from_data(int(f["w"]), int(f["h"]), true, Image.FORMAT_RGBA8, FileAccess.get_file_as_bytes(f["raw"]))
		img.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)
		print(f["to"], " ", img.get_format(), " ", img.save_dds(f["to"]))


func _stage(size: Vector2i, hdr: bool) -> void:
	_view = SubViewport.new()
	_view.size = size
	_view.transparent_bg = true
	_view.own_world_3d = true
	_view.use_hdr_2d = hdr
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF      # or camera and sun slide to their next place
	root.add_child(_view)
	_cam = Camera3D.new()
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_view.add_child(_cam)
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0, 0, 0, 0)
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_cam.environment = _env


func _shot() -> Image:
	for k in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return _view.get_texture().get_image()


func _picture(job: Dictionary) -> void:
	var models: RefCounted = _models()
	var cell := Vector2i(int(job["cell"][0]), int(job["cell"][1]))
	_stage(cell * int(job["larger"]), false)
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = SIZE.y
	_cam.near = 0.05
	_cam.far = 10.0
	RenderingServer.global_shader_parameter_set("wind", Vector4(1, 0, 0, 0))
	for k in 20:
		await process_frame
	for t in models.trees.size():
		var mi := MeshInstance3D.new()
		mi.mesh = models.near[t][0]
		_view.add_child(mi)
		for show in 3:
			for s in mi.mesh.get_surface_count():
				var from: ShaderMaterial = mi.mesh.surface_get_material(s)
				var m: ShaderMaterial = from.duplicate()
				m.shader = Shader.new()
				m.shader.code = _bare(from.shader.code, show)
				m.set_shader_parameter("fixed_keep", 1.0)
				m.set_shader_parameter("picture_from", 1e6)
				mi.set_surface_override_material(s, m)
			for r in (job["rises"] as Array).size():
				for k in int(job["sides"]):
					var a := TAU * k / float(job["sides"])
					var e := deg_to_rad(float(job["rises"][r]))
					var from := Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e))
					_cam.look_at_from_position(Vector3(0, 0.5, 0) + from * 5.0, Vector3(0, 0.5, 0), Vector3.UP)
					for s in mi.mesh.get_surface_count():
						(mi.get_surface_override_material(s) as ShaderMaterial).set_shader_parameter("looked_from", from)
					var img := await _shot()
					if k == 0 and r == 0:          # the driver may still be at work on the first
						for again in 40:
							var before := img.get_data()
							await create_timer(0.25).timeout
							img = await _shot()
							if again > 3 and img.get_data() == before:
								break
					img.convert(Image.FORMAT_RGBA8)
					img.save_png("%s/%s_%d_%d_%d.png" % [job["to"], models.trees[t]["name"], show, r, k])
		mi.queue_free()


## A material's shader that shows a bare value instead of light: 0 colour, 1 facing, 2 depth and openness.
func _bare(code: String, show: int) -> String:
	code = code.replace("//KIND", "#define PICTURE").replace("render_mode cull_disabled;", "render_mode cull_disabled, unshaded;")
	if not code.contains("unshaded"):
		code = code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode unshaded;")
	code = code.replace("* own_tint * leaf_colour", "").replace("AO = sky_share(open, sky_deep);", "AO = open;")
	var i := code.rfind("}")
	var facing := "(INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz" if code.contains("tree_leaves.gdshaderinc") else "normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz)"
	var value: String = ["pow(clamp(ALBEDO, 0.0, 1.0), vec3(1.0 / 2.2))", facing + " * 0.5 + 0.5",
			"vec3(dot((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - vec3(0.0, 0.5, 0.0), looked_from) / %f * 0.5 + 0.5, AO, 0.0)" % DEEP][show]
	# The picture is stored as sRGB, so what goes in is turned round first.
	code = code.insert(i, "	vec3 bare = %s;\n	ALBEDO = mix(pow((bare + 0.055) / 1.055, vec3(2.4)), bare / 12.92, lessThan(bare, vec3(0.04045)));\n" % value)
	return code.insert(code.find("void fragment()"), "uniform vec3 looked_from = vec3(1.0, 0.0, 0.0);\n")


## Every level as the game draws it, at the size at which it takes over, next to the full tree and to the level before
## it (the full one in three times the size): <tree>_<heights away>_<side>_<rise>_<light>_<what>.png, `what` being full, mesh0.., or far.
func _compare(job: Dictionary) -> void:
	var models: RefCounted = _models()
	var only := String(job.get("tree", ""))
	Engine.time_scale = 0.0          # every level at the same moment of its rocking
	_stage(Vector2i(64, 64), false)
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.62, 0.74, 1.0)
	_env.ambient_light_energy = 0.55
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	sun.shadow_normal_bias = 1.6
	sun.shadow_bias = 0.06
	sun.light_color = Color(1.0, 0.95, 0.88)
	sun.light_energy = 2.2
	_view.add_child(sun)
	RenderingServer.global_shader_parameter_set("wind", Vector4(1, 0, 0, 0))
	RenderingServer.global_shader_parameter_set("tree_detail", 1.0)
	var cards := MultiMeshInstance3D.new()
	var dark := MultiMeshInstance3D.new()
	for c: Array in [[cards, models.card], [dark, models.card_shade]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = c[1]
		mm.instance_count = 1
		mm.custom_aabb = AABB(Vector3(-50, -5, -50), Vector3(100, 60, 100))
		(c[0] as MultiMeshInstance3D).multimesh = mm
		_view.add_child(c[0])
	dark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	cards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	models.far_material.set_shader_parameter("shown_to", 1e6)
	models.far_shade_material.set_shader_parameter("shown_to", 1e6)
	for t in models.trees.size():
		var info: Dictionary = models.trees[t]
		if only != "" and info["name"] != only:
			continue
		var tall := float(info["height_m"])
		var wide := float(info.get("wide", 1.0))
		var across := maxf(0.62, 0.56 * wide)
		var size := Transform3D(Basis.from_scale(Vector3(tall * wide, tall, tall * wide)), Vector3.ZERO)
		var nodes: Array = []
		for mesh: Mesh in models.near[t] + [models.near[t][0]]:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.transform = size
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.extra_cull_margin = 10.0
			_view.add_child(mi)
			nodes.append(mi)
		var full: MeshInstance3D = nodes.pop_back()
		for s in full.mesh.get_surface_count():
			var m: ShaderMaterial = full.mesh.surface_get_material(s).duplicate()
			m.set_shader_parameter("fixed_keep", 1.0)
			m.set_shader_parameter("picture_from", 1e6)
			full.set_surface_override_material(s, m)
		var shade := MeshInstance3D.new()
		shade.mesh = models.shade[t]
		shade.transform = size
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_view.add_child(shade)
		for c: MultiMeshInstance3D in [cards, dark]:
			c.multimesh.set_instance_transform(0, size)
			c.multimesh.set_instance_color(0, Color(1, 1, 1, int(info["row"]) / 16.0))
		var last: int = nodes.size() - 1
		var stops: Array = []
		for k in range(1, last + 1):
			stops.append([float(info["meshes"][k]["starts"]), [k - 1, k]])
		stops.append([float(info["picture_from"]), [last, "far"]])
		var turn := 0
		for stop: Array in stops:
			var away: float = stop[0]
			var lines := 1198.0 / away * 1.16          # as tall as it is on a 1440 line picture
			_view.size = Vector2i(int(lines * across) + 8, int(lines) + 8)
			_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
			_cam.fov = rad_to_deg(2.0 * atan(0.5 * _view.size.y / 1198.0 * 1.0))
			_cam.near = 0.5
			_cam.far = 2000.0
			for side: float in job["sides"]:
				for rise: float in job["rises"]:
					for light in 3:           # the third is a storm, for a picture has to bend as its model does
						root.get_node("WindClock").show_wind(Vector4(0.8, 0.6, 32.0 if light == 2 else 0.0, 0))
						var a := deg_to_rad(side)
						var e := deg_to_rad(rise)
						var mid := Vector3(0, tall * 0.5, 0)
						_cam.look_at_from_position(mid + Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e)) * away * tall, mid, Vector3.UP)
						RenderingServer.global_shader_parameter_set("view_origin", _cam.position)
						var b := a + (0.7 if light == 0 else 2.6)
						sun.look_at_from_position(Vector3(cos(b), 0.75, sin(b)) * 100.0, Vector3.ZERO, Vector3.UP)
						RenderingServer.global_shader_parameter_set("light_from", sun.basis.z)         # or the picture lies in its own shadow
						for what: Variant in ["full"] + stop[1]:
							for k in nodes.size():
								nodes[k].visible = what is int and what == k
							full.visible = what is String and what == "full"
							cards.visible = what is String and what == "far"
							var far := cards.visible
							dark.visible = far
							shade.visible = not far
							for m: ShaderMaterial in models.materials:
								if m.get_shader_parameter("fixed_keep") == null or float(m.get_shader_parameter("fixed_keep")) == 0.0:
									m.set_shader_parameter("picture_from", 1e6)
							models.far_material.set_shader_parameter("picture_from", models.for_all(0.0 if far else 1e6))
							# The full tree is drawn larger and made smaller afterwards: so it looks to an eye.
							_view.size = Vector2i(int(lines * across) + 8, int(lines) + 8) * (3 if full.visible else 1)
							var img := await _shot()
							if turn == 0:
								await create_timer(2.0, true, false, true).timeout
								img = await _shot()
							img.convert(Image.FORMAT_RGBA8)
							img.save_png("%s/%s_%.1f_%d_%d_%d_%s.png" % [job["to"], info["name"], away, side, rise, light, ("mesh%d" % what) if what is int else what])
						turn += 1
		for n: Node in nodes + [full, shade]:
			n.queue_free()


## Each tree alone on flat ground, drawn just as the game does it, with everything that takes turns: models, picture,
## and the shadows from twigs and from the picture. The camera goes back in small steps.
## <setting>_<tree>_<light>_<heights away * 1000>_tree.png: the tree alone; _ground.png: how light the ground round its foot is.
func _follow(job: Dictionary) -> void:
	var models: RefCounted = _models()
	Engine.time_scale = 0.0
	_stage(Vector2i(64, 64), false)
	_cam.near = 0.5
	_cam.far = 2000.0
	load("res://scripts/world/sky_env.gd").tone(_env)                        # what is dark, the game shows darker still
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.62, 0.74, 1.0)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	var game: Dictionary = (load("res://scripts/world/sky_env.gd") as Script).get_script_constant_map()
	sun.shadow_blur = float(game["SHADOW_BLUR"])
	sun.shadow_normal_bias = 1.6
	sun.shadow_bias = 0.06
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.8
	sun.layers = 3                           # the ground is looked at on its own, in layer 2
	sun.light_color = Color(1.0, 0.95, 0.88)
	_view.add_child(sun)
	var lamp := SpotLight3D.new()            # a car's, without getting weaker, so that distances can be compared
	lamp.shadow_enabled = false              # as CarVisual has it
	lamp.layers = 3
	lamp.spot_range = 4000.0
	lamp.spot_attenuation = 0.0
	lamp.spot_angle = 45.0
	lamp.spot_angle_attenuation = 0.1
	_view.add_child(lamp)
	root.get_node("WindClock").show_wind(Vector4(1, 0, 0, 0))
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	(ground.mesh as PlaneMesh).size = Vector2(400, 400)
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.5, 0.5, 0.5)
	grey.roughness = 1.0
	grey.metallic_specular = 0.0
	grey.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT       # equally light from everywhere
	ground.material_override = grey
	ground.layers = 2
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_view.add_child(ground)
	models.far_material.set_shader_parameter("shown_to", 1e6)
	var turn := 0
	for setting: Dictionary in job["settings"]:
		_view.msaa_3d = int(setting["msaa"]) as Viewport.MSAA
		if models.has_method("set_twig_shadows"):
			models.set_twig_shadows(bool(setting["twig_shadows"]))
		sun.directional_shadow_max_distance = float(setting["shadows_to"])
		sun.directional_shadow_mode = int(setting["splits"]) as DirectionalLight3D.ShadowMode
		var ends: Array = game["SHADOW_SPLITS"] if int(setting["splits"]) == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS else [0.1, 0.2, 0.5]
		for k in 3:
			sun.set("directional_shadow_split_%d" % (k + 1), ends[k])
		RenderingServer.directional_shadow_atlas_set_size(int(setting["shadow_size"]), true)
		var forest: Dictionary = (load("res://scripts/track/forest.gd") as Script).get_script_constant_map()
		var fade := float(forest.get("GROWN_SHADE_FADE", 40.0))
		var detail := 1.0 / float(forest["GROWN_FINE"][int(setting["plants"])])
		var shaded := float(forest["GROWN_SHADE_TO"][int(setting["plants"])] if _which != "coast" else load("res://scripts/track/open_land.gd").SHADES_TO[int(setting["plants"])])
		models.far_shade_material.set_shader_parameter("shown_to", shaded - fade)
		models.far_shade_material.set_shader_parameter("band_to", fade)
		RenderingServer.global_shader_parameter_set("tree_detail", detail)
		for t in models.trees.size():
			var info: Dictionary = models.trees[t]
			var tall := float(info["height_m"])
			var broad := tall * float(info.get("wide", 1.0))
			var made: Array = []
			var place := PackedFloat32Array([broad, 0, 0, 0, 0, tall, 0, 0, 0, 0, broad, 0, 1, 1, 1, float(info["row"]) / 16.0])
			for c: Array in [[models.card, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF], [models.card_shade, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY]]:
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.use_colors = true
				mm.mesh = c[0]
				mm.instance_count = 1
				mm.buffer = place
				mm.custom_aabb = AABB(Vector3(-50, -5, -50), Vector3(100, 60, 100))
				var mi := MultiMeshInstance3D.new()
				mi.multimesh = mm
				mi.cast_shadow = c[1]
				_view.add_child(mi)
				made.append(mi)
			var cell: RefCounted = load("res://scripts/track/grown_cell.gd").new()
			cell.trees = place
			cell.models = models
			cell.scenario = _view.find_world_3d().scenario
			cell.begin(detail)
			for light: Dictionary in job["lights"]:
				var away := float(setting["from"])
				while away < float(setting["to"]) * 1.001:
					var a := deg_to_rad(20.0)
					var e := deg_to_rad(12.0)
					var mid := Vector3(0, tall * 0.5, 0)
					var far := away * tall / detail
					_cam.look_at_from_position(mid + Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e)) * far, mid, Vector3.UP)
					_cam.fov = 92.74          # 858 dots to a height at one height away
					RenderingServer.global_shader_parameter_set("view_origin", _cam.position)
					cell.look(_cam.position)
					var b := a + float(light["round"])
					var h := deg_to_rad(float(light["high"]))
					sun.look_at_from_position(Vector3(cos(b) * cos(h), sin(h), sin(b) * cos(h)) * 100.0, Vector3.ZERO, Vector3.UP)
					RenderingServer.global_shader_parameter_set("light_from", sun.basis.z)
					sun.visible = float(light["sun"]) > 0.0
					sun.light_energy = float(light["sun"])
					lamp.visible = float(light["lamp"]) > 0.0
					lamp.light_energy = float(light["lamp"])
					lamp.look_at_from_position(_cam.position - Vector3(0, far * 0.08, 0), mid, Vector3.UP)
					_env.ambient_light_energy = float(light["sky"])
					_view.size = Vector2i(1300, 1800)
					var name := "%s/%s_%s_%s_%d" % [job["to"], setting["name"], info["name"], light["name"], roundi(away * 1000.0)]
					_cam.cull_mask = 1
					var img := await _shot()
					if turn == 0:
						await create_timer(3.0, true, false, true).timeout
						img = await _shot()
					turn += 1
					img.convert(Image.FORMAT_RGBA8)
					var half := int(858.0 / far * tall * 0.64)
					var side := maxi(half / 2, int(858.0 / far * broad * 0.28))
					var whole := img
					img = img.get_region(Rect2i(650 - side, 900 - half, side * 2, half * 2))
					img.save_png(name + "_tree.png")
					if float(light["lamp"]) <= 0.0:
						_cam.cull_mask = 3   # what the camera leaves out throws no shadow either
						img = await _shot()
						var spot := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
						for x in 128:
							for z in 128:
								var p := _cam.unproject_position(Vector3((x - 63.5) / 128.0, 0.0, (z - 63.5) / 128.0) * tall * 1.6)
								if p.x >= 0 and p.y >= 0 and p.x < 1300 and p.y < 1800 and whole.get_pixel(int(p.x), int(p.y)).a <= 0.0:
									spot.set_pixel(x, z, img.get_pixel(int(p.x), int(p.y)))
						spot.save_png(name + "_ground.png")
					away *= float(job["step"])
			for n: Node in made:
				n.queue_free()
			await process_frame
