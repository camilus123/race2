class_name Tex
extends RefCounted
## Loads textures from data/textures at run time, so a file dropped into mods/textures/ with the
## same name (PNG or JPG) replaces it without any import step.

static var _cache: Dictionary = {}
static var _jobs: Dictionary = {}       # name -> worker task still decoding it
static var _images: Dictionary = {}     # name -> decoded Image waiting to become a texture
static var _mutex := Mutex.new()


## Starts decoding every texture file but the ones in `without` on the worker threads, so that start-up
## does not wait for them one after another. get_tex() picks each up when it is first asked for.
static func preload_all(without: Array = []) -> void:
	if DisplayServer.get_name() == "headless" or not _jobs.is_empty():
		return
	var names := {}
	for dir: String in [Data.data_dir().path_join("textures"), Data.mods_dir().path_join("textures")]:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() in ["png", "jpg"]:
				names[file.get_basename()] = true
	for name: String in names:
		if _cache.has(name) or without.has(name):
			continue
		for ext: String in [".png", ".jpg"]:
			var path: String = Data.resolve("textures/" + name + ext)
			if FileAccess.file_exists(path):
				_jobs[name] = WorkerThreadPool.add_task(_decode.bind(name, path))
				break


static func _decode(name: String, path: String) -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	if img != null:
		img.generate_mipmaps()
		_mutex.lock()
		_images[name] = img
		_mutex.unlock()


## Waits for whatever is still being decoded (before quitting).
static func finish() -> void:
	for name: String in _jobs:
		WorkerThreadPool.wait_for_task_completion(_jobs[name])
	_jobs.clear()
	_images.clear()

static func get_tex(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var tex: Texture2D = null
	if _jobs.has(name):
		WorkerThreadPool.wait_for_task_completion(_jobs[name])
		_jobs.erase(name)
		_mutex.lock()
		var ready: Image = _images.get(name)
		_images.erase(name)
		_mutex.unlock()
		if ready != null:
			tex = ImageTexture.create_from_image(ready)
	if tex == null and DisplayServer.get_name() != "headless":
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
