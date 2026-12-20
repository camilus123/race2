extends Node
## Data access with mod override.
## A file at <game folder>/mods/<relative path> wins over the game's own data/<relative path>.
## In the packaged game the data folder lies next to the program, as plain files anyone can read.


func mods_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://mods")
	return OS.get_executable_path().get_base_dir().path_join("mods")


func data_dir() -> String:
	if not OS.has_feature("editor"):
		var beside := OS.get_executable_path().get_base_dir().path_join("data")
		if DirAccess.dir_exists_absolute(beside):
			return beside
	return "res://data"


func resolve(rel: String) -> String:
	var modded := mods_dir().path_join(rel)
	if FileAccess.file_exists(modded):
		return modded
	return data_dir().path_join(rel)


func load_json(rel: String) -> Dictionary:
	var path := resolve(rel)
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Data: cannot read %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Data: %s is not a JSON object" % path)
		return {}
	return parsed


static func vec3(v: Variant, fallback := Vector3.ZERO) -> Vector3:
	if typeof(v) == TYPE_ARRAY and (v as Array).size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback
