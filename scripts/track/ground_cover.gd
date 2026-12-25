class_name GroundCover
extends RefCounted
## What grows and lies on a track's ground, from the maps its folder carries (the "cover" block of
## track.json, made by tools/trackbuilder/build_cover.py): read by the ground's shaders and by whatever
## places plants and stones. Tracks without such a block have none and look as they always did.

# Textures only these tracks need; other tracks do not load them, and these do not load the others'.
const TEXTURES := ["alpine_plants", "alpine_trees", "alpine_trees_nor", "noise_mix", "leafy_grass_diff", "forest_leaves_02_diff",
	"rocks_ground_01_diff", "rocks_ground_01_nor", "marble_cliff_05_diff", "marble_cliff_05_nor", "broken_wall_diff", "broken_wall_nor"]
const NOT_NEEDED := ["sparse_grass_diff", "sparse_grass_nor", "aerial_grass_rock_diff", "aerial_grass_rock_nor",
	"coast_sand_01_diff", "coast_sand_01_nor"]
const ROAD_REACH := 9.0         # metres from the road's edge that road_dm knows about; 25.5 stands for further

var info: Dictionary
var rect := Rect2()             # of the near map, in metres
var road_dm := PackedByteArray()  # tenths of a metre from the road's edge, one for each corner of the near terrain but the last row and column
var built := {}                 # Vector2i in metres -> true where a wall or a house stands and nothing grows
var taken := PackedByteArray()    # like road_dm: 1 where a car park or a building stands
var _near: Image
var _lean := PackedByteArray()  # how far from level the ground lies, for the shaders; empty: the track has no map of it
var _lean_size := Vector2i.ZERO
var _images := {}               # file -> Image
var _px := Vector2.ONE
var _road_w := 0
var _track: TrackData


static func open(track: TrackData) -> GroundCover:
	if not track.info.has("cover"):
		return null
	var c := GroundCover.new()
	c.info = track.info["cover"]
	c._track = track
	c.rect = _rect_of(c.info["near"])
	for part: String in ["near", "far"]:
		for what: String in ["file", "tint"]:
			var file: String = c.info[part][what]
			if part == "far" and DisplayServer.get_name() == "headless":
				continue
			var path: String = Data.resolve(track.folder.path_join(file))
			var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
			if img == null:
				push_error("GroundCover: cannot read %s" % path)
				return null
			c._images[file] = img
	c._near = c._images[c.info["near"]["file"]]
	c._read_lean()
	c._near.convert(Image.FORMAT_RGBA8)
	c._px = Vector2(c._near.get_width(), c._near.get_height()) / c.rect.size
	return c


func _read_lean() -> void:
	var file := String((_track.info.get("ground", {}) as Dictionary).get("lean", ""))
	if file == "" or DisplayServer.get_name() == "headless":
		return
	var bytes := FileAccess.get_file_as_bytes(Data.resolve(_track.folder.path_join(file)))
	if bytes.size() < 16 or bytes.slice(0, 4).get_string_from_ascii() != "LEAN" or bytes.decode_u32(4) != 1:
		push_error("GroundCover: cannot read %s" % file)
		return
	_lean_size = Vector2i(bytes.decode_u32(8), bytes.decode_u32(12))
	_lean = bytes.slice(16).decompress(_lean_size.x * _lean_size.y, FileAccess.COMPRESSION_DEFLATE)


static func _rect_of(d: Dictionary) -> Rect2:
	return Rect2(float(d["x"]), float(d["z"]), float(d["size_x"]), float(d["size_z"]))


## Red: share under trees, green: under scrub, blue: bare stone, alpha: how much of the stone is loose.
func at(x: float, z: float) -> Color:
	var q := (Vector2(x, z) - rect.position) * _px
	return _near.get_pixel(clampi(int(q.x), 0, _near.get_width() - 1), clampi(int(q.y), 0, _near.get_height() - 1))


## Metres from the edge of the road up to ROAD_REACH, and 25.5 beyond.
func road_gap(x: float, z: float) -> float:
	var r := _track.near
	var c := clampi(roundi((x - r.x) / r.res), 0, _road_w - 1)
	var row := clampi(roundi((z - r.z) / r.res), 0, r.rows - 2)
	return road_dm[row * _road_w + c] * 0.1


## Whether a car park or a building stands there.
func taken_at(x: float, z: float) -> bool:
	if taken.is_empty():
		return false
	var r := _track.near
	return taken[clampi(roundi((z - r.z) / r.res), 0, r.rows - 2) * _road_w + clampi(roundi((x - r.x) / r.res), 0, _road_w - 1)] != 0


func take(x: float, z: float) -> void:
	var r := _track.near
	taken[clampi(roundi((z - r.z) / r.res), 0, r.rows - 2) * _road_w + clampi(roundi((x - r.x) / r.res), 0, _road_w - 1)] = 1


## Writes into the map itself, before the shaders get it.
func paint(x: float, z: float, col: Color) -> void:
	var q := (Vector2(x, z) - rect.position) * _px
	_near.set_pixel(clampi(int(q.x), 0, _near.get_width() - 1), clampi(int(q.y), 0, _near.get_height() - 1), col)


## How far every corner of the ground is from the road's edge. Takes a moment, so it runs on a worker thread.
func measure_road() -> void:
	var r := _track.near
	_road_w = r.cols - 1
	var place := _track.kept("road", [], [get_script()])
	var known: Variant = TrackData.load_kept(place)
	if known is PackedByteArray and (known as PackedByteArray).size() == _road_w * (r.rows - 1):
		road_dm = known
		return
	road_dm.resize(_road_w * (r.rows - 1))
	road_dm.fill(255)
	for i in range(0, _track.count(), _track.steps(2.0)):
		var p := _track.points[i]
		var hw := _track.width_at(i) * 0.5
		var reach := int(ceil((ROAD_REACH + hw) / r.res))
		var c0 := roundi((p.x - r.x) / r.res)
		var r0 := roundi((p.z - r.z) / r.res)
		for row in range(maxi(r0 - reach, 0), mini(r0 + reach + 1, r.rows - 1)):
			var dz := r.z + row * r.res - p.z
			for col in range(maxi(c0 - reach, 0), mini(c0 + reach + 1, _road_w)):
				var dx := r.x + col * r.res - p.x
				var v := clampi(int((sqrt(dx * dx + dz * dz) - hw) * 10.0), 0, 255)
				var k := row * _road_w + col
				if v < road_dm[k]:
					road_dm[k] = v
	TrackData.keep(place, road_dm)


# ---------------------------------------------------------------- for the shaders
var _shared := {}


## Gives a material with alpine.gdshaderinc everything that needs.
func bind(mat: ShaderMaterial) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _shared.is_empty():
		for part: String in ["near", "far"]:
			_shared["cover_" + part] = _texture(info[part]["file"])
			_shared["tint_" + part] = _texture(info[part]["tint"])
			var q := _rect_of(info[part])
			_shared[part + "_rect"] = Vector4(q.position.x, q.position.y, q.size.x, q.size.y)
		var road := Image.create_from_data(_road_w, _track.near.rows - 1, false, Image.FORMAT_R8, road_dm)
		_shared["road_near_tex"] = ImageTexture.create_from_image(road)
		if not _lean.is_empty():
			_shared["lean_tex"] = ImageTexture.create_from_image(Image.create_from_data(_lean_size.x, _lean_size.y, false, Image.FORMAT_R8, _lean))
			_shared["has_lean"] = true
			_lean = PackedByteArray()
	for key: String in _shared:
		mat.set_shader_parameter(key, _shared[key])
	Tex.bind(mat, {"noise_tex": "noise_mix", "meadow_d": "leafy_grass_diff", "floor_d": "forest_leaves_02_diff", "scree_d": "rocks_ground_01_diff",
		"scree_n": "rocks_ground_01_nor", "cliff_d": "marble_cliff_05_diff", "cliff_n": "marble_cliff_05_nor"})


func _texture(file: String) -> ImageTexture:
	var img: Image = _images[file].duplicate()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## The far terrain's heights as a texture, for what has to stand on it (see far_height.gdshaderinc).
## Red is the height, green the normal's east and south parts packed into one number.
static func far_ground(verts: PackedVector3Array, normals: PackedVector3Array) -> PackedByteArray:
	var h := PackedFloat32Array()
	h.resize(verts.size() * 2)
	for i in verts.size():
		h[i * 2] = verts[i].y
		h[i * 2 + 1] = floorf(normals[i].x * 1000.0 + 1000.5) * 2048.0 + floorf(normals[i].z * 1000.0 + 1000.5)
	return h.to_byte_array()
