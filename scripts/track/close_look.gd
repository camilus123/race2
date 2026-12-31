class_name CloseLook
extends RefCounted
## What keeps a track from looking flat close by: relief and patches on the road, dirt and pipes on the walls, rough ground
## and stones beside it, more things close to the road. It is there where a track has a "close_look" block, all along the
## road or only on the stretch "from" to "to", in metres. A track without one looks as it always did, and --no-close-look
## leaves it out.

const FADE := 40.0             # metres in which it comes and goes
const SQUARE := 64.0           # metres: the spots are kept by squares of this size

static var instance: CloseLook

var info: Dictionary
var from := 0.0
var to := 0.0
var middle := Vector2.ZERO
var radius := 0.0
var whole := false              # all along the road
var spots := {}                 # "rock" and "tree" -> square -> [Vector3(x, z, size), ...]: what stands close to the road besides the rest
var _track: TrackData


static func open(track: TrackData) -> CloseLook:
	instance = null
	var about: Variant = track.info.get("close_look", null)
	if not about is Dictionary or OS.get_cmdline_user_args().has("--no-close-look"):
		return null
	var c := CloseLook.new()
	c.info = about
	c._track = track
	c.whole = not (about as Dictionary).has("from")
	c.from = float(about.get("from", 0.0))
	c.to = float(about.get("to", track.length))
	var a := track.points[track.index_at(c.from)]
	var b := track.points[track.index_at(c.to)]
	c.middle = Vector2(a.x + b.x, a.z + b.z) * 0.5
	for i in range(track.index_at(c.from), track.index_at(c.to) + 1):
		c.radius = maxf(c.radius, c.middle.distance_to(Vector2(track.points[i].x, track.points[i].z)))
	c.radius += FADE + 20.0
	if c.whole:
		c.radius = 1e6
	c._find_spots()
	instance = c
	return c


## Stones that have come down to the foot of the slope, in groups, and single trees a little further out. All of them lie
## behind the verge, so nobody meets them who keeps to the road.
func _find_spots() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var edge := _track.road_width * 0.5 + _track.shoulder + _track.verge
	var road := {}                                      # which points of the road lie in a square of 32 m
	if info.has("stones_every_m") or info.has("trees_every_m"):
		for i in range(0, _track.count(), _track.steps(4.0)):
			var q := Vector2i(floori(_track.points[i].x / 32.0), floori(_track.points[i].z / 32.0))
			if not road.has(q):
				road[q] = []
			(road[q] as Array).append(i)
	for kind: String in ["rock", "tree"]:
		var every := float(info.get("stones_every_m" if kind == "rock" else "trees_every_m", 0.0))
		spots[kind] = {}
		if every <= 0.0:
			continue
		for side: float in [-1.0, 1.0]:
			var d := from + 20.0 + rng.randf() * every
			while d < to - 20.0:
				var i := _track.index_at(d)
				d += every * rng.randf_range(0.5, 1.5)
				if whole:              # thick here, sparse there
					d += every * 2.2 * smoothstep(0.45, 0.75, OpenLand.noise(d / 260.0, side * 9.0 + (40.0 if kind == "tree" else 0.0)))
				var p := _track.points[i]
				var t := _track.tangent(i)
				var out := Vector2(-t.z, t.x) * side
				if _track.is_bridge(i):
					continue
				if kind == "tree":
					var at := Vector2(p.x, p.z) + out * (edge + rng.randf_range(4.0, 13.0))
					var tall := rng.randf_range(0.42, 0.95)
					if not _on_other_leg(road, at, i, edge + 4.0):
						_add(kind, Vector3(at.x, at.y, tall))
					continue
				var middle := Vector2(p.x, p.z) + out * (edge + rng.randf_range(2.0, 6.5))
				if _on_other_leg(road, middle, i, edge + 6.0):
					continue
				var largest := lerpf(0.5, 1.7, pow(rng.randf(), 1.6))
				for k in rng.randi_range(2, 7):
					var s := largest if k == 0 else largest * rng.randf_range(0.18, 0.6)
					var off := Vector2.ZERO if k == 0 else Vector2.from_angle(rng.randf() * TAU) * (largest * 0.9 + rng.randf() * 2.2)
					var at := middle + off
					if (at - Vector2(p.x, p.z)).dot(out) > edge + 1.0 + s:
						_add(kind, Vector3(at.x, at.y, s))


func _add(kind: String, s: Vector3) -> void:
	var q := Vector2i(floori(s.x / SQUARE), floori(s.y / SQUARE))
	if not spots[kind].has(q):
		spots[kind][q] = []
	(spots[kind][q] as Array).append(s)


## Whether a place lies too close to another part of the road than the one it belongs to.
func _on_other_leg(road: Dictionary, at: Vector2, i: int, clear: float) -> bool:
	var q := Vector2i(floori(at.x / 32.0), floori(at.y / 32.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for j: int in road.get(q + Vector2i(dx, dz), []):
				if absi(j - i) * _track.spacing > 60.0 and at.distance_squared_to(Vector2(_track.points[j].x, _track.points[j].z)) < clear * clear:
					return true
	return false


## Those of one kind in a square of the ground.
static func spots_in(kind: String, origin: Vector3, size: float) -> Array:
	if instance == null or not instance.spots.has(kind):
		return []
	var found := []
	for qz in range(floori(origin.z / SQUARE), floori((origin.z + size) / SQUARE) + 1):
		for qx in range(floori(origin.x / SQUARE), floori((origin.x + size) / SQUARE) + 1):
			for s: Vector3 in instance.spots[kind].get(Vector2i(qx, qz), []):
				if s.x >= origin.x and s.x < origin.x + size and s.y >= origin.z and s.y < origin.z + size:
					found.append(s)
	return found


## 1 within the stretch, 0 outside it, as close_at() in close_look.gdshaderinc.
static func at(x: float, z: float) -> float:
	if instance == null:
		return 0.0
	if instance.whole:
		return 1.0
	return 1.0 - smoothstep(instance.radius - FADE, instance.radius, instance.middle.distance_to(Vector2(x, z)))


## For everything that knows its place in the world.
static func bind(m: ShaderMaterial, textures := {}) -> void:
	if instance == null:
		return
	m.set_shader_parameter("close_place", Vector4(instance.middle.x, instance.middle.y, instance.radius, 1.0))
	Tex.bind(m, textures)


static func bind_road(m: ShaderMaterial, town: bool) -> void:
	if instance == null:
		return
	m.set_shader_parameter("close_range", Vector4(instance.from, instance.to, FADE, 1.0))
	m.set_shader_parameter("town_from", float(instance.info.get("town_from", 1e9)))
	if instance.info.has("edges"):
		var path := Data.resolve(instance._track.folder.path_join(String(instance.info["edges"])))
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		m.set_shader_parameter("edge_tex", ImageTexture.create_from_image(img))
		m.set_shader_parameter("has_joints", img.get_format() != Image.FORMAT_L8)
		m.set_shader_parameter("has_edges", true)
	m.set_shader_parameter("waves", float(instance.info.get("waves", 2.4)))
	Tex.bind(m, {"relief_tex": "road_relief", "worn_tex": "road_wear"})
	Tex.bind(m, {"slab_n": "concrete_pavement_nor"} if town else {"grass_n": "sparse_grass_nor"})


## Pictures that only this needs.
const TEXTURES := ["road_relief", "road_wear", "facade_grain", "facade_dirt", "stone_heights"]


static func spare(town: bool) -> Array:
	if instance == null:
		return TEXTURES
	return ["stone_heights"] if town else ["facade_grain", "facade_dirt"]
