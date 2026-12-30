class_name CloseLook
extends RefCounted
## The stretch of a track that is drawn with all its wear: relief and patches on the road, dirt and pipes on the walls,
## rough ground and stones beside it, more things close to the road. The track's "close_look" block says from where to
## where, in metres along the road; a track without one looks as it always did. --no-close-look leaves it out.

const FADE := 40.0             # metres in which it comes and goes

static var instance: CloseLook

var info: Dictionary
var from := 0.0
var to := 0.0
var middle := Vector2.ZERO
var radius := 0.0
var spots := {}                 # "rock" and "tree" -> [Vector3(x, z, size), ...]: what stands close to the road here besides the rest
var _track: TrackData


static func open(track: TrackData) -> CloseLook:
	instance = null
	var about: Variant = track.info.get("close_look", null)
	if not about is Dictionary or OS.get_cmdline_user_args().has("--no-close-look"):
		return null
	var c := CloseLook.new()
	c.info = about
	c._track = track
	c.from = float(about["from"])
	c.to = float(about["to"])
	var a := track.points[track.index_at(c.from)]
	var b := track.points[track.index_at(c.to)]
	c.middle = Vector2(a.x + b.x, a.z + b.z) * 0.5
	for i in range(track.index_at(c.from), track.index_at(c.to) + 1):
		c.radius = maxf(c.radius, c.middle.distance_to(Vector2(track.points[i].x, track.points[i].z)))
	c.radius += FADE + 20.0
	c._find_spots()
	instance = c
	return c


## Stones that have come down to the foot of the slope, in groups, and single trees a little further out. All of them lie
## behind the verge, so nobody meets them who keeps to the road.
func _find_spots() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var edge := _track.road_width * 0.5 + _track.shoulder + _track.verge
	for kind: String in ["rock", "tree"]:
		var every := float(info.get("stones_every_m" if kind == "rock" else "trees_every_m", 0.0))
		spots[kind] = []
		if every <= 0.0:
			continue
		for side: float in [-1.0, 1.0]:
			var d := from + 20.0 + rng.randf() * every
			while d < to - 20.0:
				var i := _track.index_at(d)
				d += every * rng.randf_range(0.5, 1.5)
				var p := _track.points[i]
				var t := _track.tangent(i)
				var out := Vector2(-t.z, t.x) * side
				if _track.is_bridge(i):
					continue
				if kind == "tree":
					var at := Vector2(p.x, p.z) + out * (edge + rng.randf_range(4.0, 13.0))
					spots[kind].append(Vector3(at.x, at.y, rng.randf_range(0.42, 0.95)))
					continue
				var middle := Vector2(p.x, p.z) + out * (edge + rng.randf_range(2.0, 6.5))
				var largest := lerpf(0.35, 1.25, pow(rng.randf(), 1.6))
				for k in rng.randi_range(2, 7):
					var s := largest if k == 0 else largest * rng.randf_range(0.18, 0.6)
					var off := Vector2.ZERO if k == 0 else Vector2.from_angle(rng.randf() * TAU) * (largest * 0.9 + rng.randf() * 2.2)
					var at := middle + off
					if (at - Vector2(p.x, p.z)).dot(out) > edge + 1.0 + s:
						spots[kind].append(Vector3(at.x, at.y, s))


## Those of one kind in a square of the ground.
static func spots_in(kind: String, origin: Vector3, size: float) -> Array:
	if instance == null or not instance.spots.has(kind):
		return []
	return (instance.spots[kind] as Array).filter(func(s: Vector3) -> bool:
		return s.x >= origin.x and s.x < origin.x + size and s.y >= origin.z and s.y < origin.z + size)


## 1 within the stretch, 0 outside it, as close_at() in close_look.gdshaderinc.
static func at(x: float, z: float) -> float:
	if instance == null:
		return 0.0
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
	m.set_shader_parameter("town", 1.0 if town else 0.0)
	Tex.bind(m, {"relief_tex": "road_relief", "worn_tex": "road_wear"})
	Tex.bind(m, {"slab_n": "concrete_pavement_nor"} if town else {"grass_n": "sparse_grass_nor"})


## Pictures that only this needs.
const TEXTURES := ["road_relief", "road_wear", "facade_grain", "facade_dirt", "stone_heights"]


static func spare(town: bool) -> Array:
	if instance == null:
		return TEXTURES
	return ["stone_heights"] if town else ["facade_grain", "facade_dirt"]
