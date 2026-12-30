extends Node
## Data access with mod override.
## A file at <game folder>/mods/<relative path> wins over the game's own data/<relative path>.
## In the packaged game the data folder lies next to the program, as plain files anyone can read.


const CAR_CLASSES := ["Everyday", "Sport", "Supercar", "Electric"]      # in the order the menu shows them

var _endings := PackedStringArray()
var _model_car := {}
var _told := {}              # what has been said about cars that cannot be used, so that each is said once
var mods_at := ""            # another mods folder, for the tests


func mods_dir() -> String:
	if mods_at != "":
		return mods_at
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
	return _read_json(resolve(rel))


func _read_json(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Data: cannot read %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Data: %s is not a JSON object" % path)
		return {}
	return parsed


## Every track there is, from the track folders of the game and of the mods folder: the contents of its
## track.json, with "id" being the name of its folder. In order of their names.
func tracks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in _folders_with("tracks", "track.json"):
		var info := load_json("tracks/%s/track.json" % id)
		if info.has("centerline") and info.has("terrain_near"):
			info["id"] = id
			out.append(info)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("name", a["id"])).naturalnocasecmp_to(String(b.get("name", b["id"]))) < 0)
	return out


## The names of the folders under `kind`, of the game and of the mods folder, that hold this file.
func _folders_with(kind: String, file: String) -> Array:
	var ids := {}
	for base: String in [data_dir(), mods_dir()]:
		var dir := base.path_join(kind)
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for id in DirAccess.get_directories_at(dir):
			if FileAccess.file_exists(dir.path_join(id).path_join(file)):
				ids[id] = true
	return ids.keys()


## Every car one can choose, from the car folders of the game and of the mods folder: the contents of its
## car.json, with "id" being the name of its folder. By class, the lighter in power first.
func cars() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in _folders_with("cars", "car.json"):
		var info := car(id)
		if not info.is_empty():
			info["power"] = CarDefinition.most_power(info["engine"]["torque_curve"])
			out.append(info)
	var place := func(info: Dictionary) -> int:
		var k := CAR_CLASSES.find(String(info.get("class", "")))
		return k if k >= 0 else CAR_CLASSES.size()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if place.call(a) != place.call(b):
			return place.call(a) < place.call(b)
		if String(a.get("class", "")) != String(b.get("class", "")):
			return String(a.get("class", "")) < String(b.get("class", ""))
		return float(a["power"]) < float(b["power"]) if a["power"] != b["power"] else String(a["id"]) < String(b["id"]))
	return out


## What a car's car.json says, or nothing if there is no such car or it cannot be driven. If the one in the mods folder
## is no good, the game's own is taken, where there is one.
func car(id: String) -> Dictionary:
	if id == "" or not id.is_valid_filename() or id.contains("|"):
		return {}
	for ending: String in _board_endings():
		if id.ends_with(ending):
			# Its times on a dry road would be kept where another car's times in the wet are.
			_tell(id, "a car's folder cannot end in %s" % ending)
			return {}
	for base: String in [mods_dir(), data_dir()]:
		var path := base.path_join("cars/%s/car.json" % id)
		if not FileAccess.file_exists(path):
			continue
		var info := _read_json(path)
		var fault := _car_fault(info) if not info.is_empty() else "the file cannot be read"
		if fault == "":
			info["id"] = id
			return info
		_tell(path, fault)
	return {}


func _tell(what: String, why: String) -> void:
	if _told.get(what, "") != why:
		_told[what] = why
		push_warning("Data: %s is left out: %s" % [what, why])


## Why a car cannot be driven with this car.json, or nothing.
func _car_fault(info: Dictionary) -> String:
	for part: String in ["body", "wheels", "engine", "gearbox"]:
		if not info.get(part) is Dictionary:
			return "\"%s\" is missing or not a group of entries" % part
	for part: String in ["suspension", "tyres", "brakes", "steering", "aero", "sound", "figures", "measured"]:
		if info.has(part) and not info[part] is Dictionary:
			return "\"%s\" is not a group of entries" % part
	var curve: Variant = info["engine"].get("torque_curve")
	if not curve is Array or (curve as Array).size() < 2 or not (curve as Array).all(func(p: Variant) -> bool: return p is Array and (p as Array).size() == 2 and _is_number(p[0]) and _is_number(p[1])):
		return "engine.torque_curve needs at least two pairs of numbers"
	var ratios: Variant = info["gearbox"].get("ratios")
	if not ratios is Array or (ratios as Array).is_empty() or not (ratios as Array).all(_is_number):
		return "gearbox.ratios needs at least one number"
	# Every entry must be of the same sort as in the first car's file, or the car would stop the game.
	if _model_car.is_empty():
		_model_car = _read_json(data_dir().path_join("cars/%s/car.json" % Save.FIRST_CAR))
	for part: String in _model_car:
		if not info.has(part):
			continue
		if typeof(info[part]) != typeof(_model_car[part]):
			return "\"%s\" is of the wrong kind" % part
		if info[part] is Dictionary:
			for key: String in info[part]:
				var usual: Variant = _model_car[part].get(key)
				if usual != null and typeof(info[part][key]) != typeof(usual):
					return "%s.%s is of the wrong kind" % [part, key]
				if key in ["center_of_mass", "collision_size", "collision_center"] and not (info[part][key].size() == 3 and info[part][key].all(_is_number)):
					return "%s.%s needs three numbers" % [part, key]
	# And what a car cannot be without must be more than nothing.
	for one: Array in [["body", "mass"], ["wheels", "radius"], ["wheels", "radius_rear"], ["gearbox", "final_drive"]]:
		var value: Variant = info[one[0]].get(one[1], 1.0)
		if not _is_number(value) or float(value) <= 0.0:
			return "%s.%s must be more than 0" % one
	if (ratios as Array).any(func(r: Variant) -> bool: return float(r) <= 0.0):
		return "gearbox.ratios must be more than 0"
	return ""


static func _is_number(v: Variant) -> bool:
	return v is float or v is int


## "_wet", "_changing" and so on: what is put behind a car's name for its times in other weather.
func _board_endings() -> PackedStringArray:
	if _endings.is_empty():
		var weather := load_json("weather/weather.json")
		for kind: Variant in weather.get("kinds", []) + (weather.get("ground", {}) as Dictionary).get("kinds", []):
			if kind is Dictionary and String(kind.get("board", "dry")) != "dry" and not _endings.has("_" + String(kind["board"])):
				_endings.append("_" + String(kind["board"]))
	return _endings


static func vec3(v: Variant, fallback := Vector3.ZERO) -> Vector3:
	if typeof(v) == TYPE_ARRAY and (v as Array).size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback
