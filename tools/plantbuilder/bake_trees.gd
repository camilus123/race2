extends SceneTree
## Takes the pictures of the mountain trees that stand for them at a distance: two models of each kind seen
## from two sides, colours and normals, into data/textures/alpine_trees.png and alpine_trees_nor.png.
##   godot --path . --offscreen --audio-driver Dummy -s res://tools/plantbuilder/bake_trees.gd
## Run it again after changing scripts/track/plant_models.gd or build_plants.py.

const CELL := Vector2i(256, 512)
const LARGER := 3
const COLUMNS := 8


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var colour := Image.create(CELL.x * COLUMNS, CELL.y * 2, false, Image.FORMAT_RGBA8)
	var relief := Image.create(CELL.x * COLUMNS, CELL.y * 2, false, Image.FORMAT_RGBA8)
	relief.fill(Color(0.5, 0.5, 1.0, 0.0))
	var plants := _picture("alpine_plants.png")
	var bark := _picture("pine_bark_diff.jpg")
	var view := SubViewport.new()
	view.size = CELL * LARGER
	view.transparent_bg = true
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = 1.04
	cam.position = Vector3(0, 0.5, 5)
	view.add_child(cam)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	cam.environment = env
	var mi := MeshInstance3D.new()
	view.add_child(mi)
	for kind in 3:
		for v in 2:
			for turn in 2:
				var n := kind * 4 + v * 2 + turn
				for pass_no in 2:
					var mat := ShaderMaterial.new()
					mat.shader = Shader.new()
					mat.shader.code = SHADER.replace("SHOW", "pow(normalize(NORMAL * (FRONT_FACING ? 1.0 : -1.0)) * 0.5 + 0.5, vec3(2.2))" if pass_no == 1 else "c")
					mat.set_shader_parameter("picture", plants)
					mat.set_shader_parameter("bark", bark)
					mi.mesh = [PlantModels.spruce(v, true, mat), PlantModels.larch(v, true, mat), PlantModels.beech(v, true, mat)][kind]
					mi.rotation.y = turn * 1.9
					for k in 4:
						await process_frame
					await RenderingServer.frame_post_draw
					var img := view.get_texture().get_image()
					img.convert(Image.FORMAT_RGBA8)
					_spread(img)
					img.resize(CELL.x, CELL.y, Image.INTERPOLATE_TRILINEAR)
					(relief if pass_no == 1 else colour).blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(n % COLUMNS, n / COLUMNS) * CELL)
	colour.save_png("res://data/textures/alpine_trees.png")
	relief.convert(Image.FORMAT_RGB8)
	relief.save_png("res://data/textures/alpine_trees_nor.png")
	print("trees pictured")
	quit()


func _picture(file: String) -> ImageTexture:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://data/textures/" + file))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Gives the clear parts the tree's average colour, so that no dark rim shows round it.
func _spread(img: Image) -> void:
	var data := img.get_data()
	var sum := Vector3.ZERO
	var n := 0
	for i in range(0, data.size(), 4 * 7):
		if data[i + 3] > 200:
			sum += Vector3(data[i], data[i + 1], data[i + 2])
			n += 1
	sum /= maxi(n, 1)
	for i in range(0, data.size(), 4):
		if data[i + 3] < 8:
			data[i] = int(sum.x)
			data[i + 1] = int(sum.y)
			data[i + 2] = int(sum.z)
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)


const SHADER := """shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 c = COLOR.rgb;
	if (UV.x > 1.5) {
		c *= 0.45 + 2.2 * texture(bark, vec2(UV.x, UV.y * 9.0)).g;
	} else {
		vec4 a = texture(picture, UV);
		if (a.a < 0.45) {
			discard;
		}
		c *= a.rgb;
	}
	ALBEDO = SHOW;
}
"""
