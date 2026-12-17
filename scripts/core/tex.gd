class_name Tex
extends RefCounted
## Loads textures from data/textures at run time, so a file dropped into mods/textures/ with the
## same name (PNG or JPG) replaces it without any import step.

static var _cache: Dictionary = {}


static func get_tex(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var tex: Texture2D = null
	if DisplayServer.get_name() != "headless":
		for ext: String in [".png", ".jpg"]:
			var path: String = Data.resolve("textures/" + name + ext)
			if not FileAccess.file_exists(path):
				continue
			var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
			if img != null:
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
				break
		if tex == null:
			push_warning("Tex: texture '%s' not found" % name)
	if tex == null:
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(0.5, 0.5, 1.0) if name.ends_with("_nor") else Color(0.5, 0.5, 0.5))
		tex = ImageTexture.create_from_image(img)
	_cache[name] = tex
	return tex


## Assigns every listed texture to a shader material: {uniform_name: texture_name}.
static func bind(mat: ShaderMaterial, textures: Dictionary) -> void:
	for uniform: String in textures:
		mat.set_shader_parameter(uniform, get_tex(textures[uniform]))
