class_name LowPlants
extends PlantModels
## What grows below the trees of a track with a cover map: grass and flowers, ferns and bilberries, bushes and young
## spruces, and what they are all drawn with, the dwarf pines too. Built in code from the twigs that
## tools/plantbuilder/trees_twigs.py draws (data/trees/twigs.dds) and lit as the trees are. All are one unit tall and
## about two wide and scaled by their real size. COLOR.a of each point is how open it is to the sky, 0 to 1.

enum Twig { SPRUCE, SPRUCE_LONG, SPRUCE_YOUNG, SPRUCE_DEAD, BEECH, BEECH_2, BEECH_3, BEECH_4, LARCH, LARCH_2, LARCH_UP, PINE, FERN, BUSH, BILBERRY, HERB }

const COLUMNS := 4              # and rows, of the sheet of twigs
const WIDER_FROM := 7.0         # metres from which a blade is drawn wider than it is, so that it is never thinner than a dot

var corners := PackedInt32Array()       # three for each triangle, where points are shared; empty: every three points are one
var sides := PackedFloat32Array()       # CUSTOM0: for a blade of grass half its width there, as a direction; for a twig the place it grows and shrinks about and when its turn comes, 1 to 2
static var _shader: Shader


static func cell(twig: int, u: float, v: float) -> Vector2:
	return Vector2((twig % COLUMNS + clampf(u, 0.006, 0.994)) / COLUMNS, (twig / COLUMNS + clampf(1.0 - v, 0.006, 0.994)) / COLUMNS)


func done(mat: Material) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_COLOR] = colours
	if not corners.is_empty():
		a[Mesh.ARRAY_INDEX] = corners
	# All have the same columns, whether they need them or not, so that the driver makes one pipeline for all.
	sides.resize(verts.size() * 4)
	a[Mesh.ARRAY_CUSTOM0] = sides
	var none := PackedVector2Array()
	none.resize(verts.size())
	a[Mesh.ARRAY_TEX_UV2] = none
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, mat)
	return mesh


## A twig's picture: its foot at `foot`, pointing along `way`, `bend` metres lower at its tip than it would be. `hold`: what stays
## where it is when it grows for others that have gone: 0 its foot, 1 its tip, so that the plant gets no taller and no wider.
func twig(what: int, foot: Vector3, way: Vector3, long: float, roll: float, tint: Color, open_foot: float, open_tip: float, parts := 1, bend := 0.0, wide := 1.0, its_turn := -1.0, hold := 0.0) -> void:
	way = way.normalized()
	var side := way.cross(Vector3.UP)
	side = (side.normalized() if side.length() > 0.05 else Vector3.RIGHT).rotated(way, roll) * long * 0.5 * wide
	var out := (Vector3(foot.x, 0, foot.z) + way * long * 0.7 + Vector3.UP * 0.35).normalized()
	var held := foot + way * long * hold
	var first := verts.size()
	sides.resize(first * 4)
	var turn := 1.0 + (its_turn if its_turn >= 0.0 else fposmod(first * 0.6180339887 * 0.25, 1.0))
	for k in parts + 1:
		var t := float(k) / parts
		if k > 0:
			var j := first + k * 2
			corners.append_array([j - 2, j - 1, j + 1, j - 2, j + 1, j])
		for q: float in [-1.0, 1.0]:
			verts.append(foot + way * long * t + side * q - Vector3.UP * bend * t * t)
			sides.append_array([held.x, held.y, held.z, turn])
			normals.append(out)
			uvs.append(cell(what, 0.5 + 0.5 * q, t))
			var c := tint
			c.a = lerpf(open_foot, open_tip, t)
			colours.append(c)


## When a part of a plant goes as the plant gets smaller on the screen, 0 to 1, the last ones first: spread all over it, so
## that what is left has the same shape. A mesh with a smaller share of the parts just leaves out those that have gone.
static func rank(k: int) -> float:
	return fposmod(k * 0.6180339887 + 0.31, 1.0)


## A tuft of grass. Each blade is there as itself: a narrow strip that ends in a point and bends over. `share`: how much of
## it is there, see rank().
static func grass(seed_value: int, blades: int, joints: int, wide: float, spread: float, mat: Material, share := 1.0) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for b in blades:
		var a := b * 2.399963 + rng.randf_range(-0.4, 0.4)
		var r := sqrt((b + 0.5) / blades) * spread
		var foot := Vector3(cos(a) * r, -0.06, sin(a) * r)
		var tall := rng.randf_range(0.55, 1.0) * (1.0 - 0.25 * r / spread)
		var way := a + rng.randf_range(-0.9, 0.9)
		var over := Vector3(cos(way), 0, sin(way)) * rng.randf_range(0.10, 0.55)
		var face := way + PI * 0.5 + rng.randf_range(-0.6, 0.6)
		var side := Vector3(cos(face), 0, sin(face))
		var light := rng.randf_range(0.82, 1.16)
		var warm := rng.randf_range(0.90, 1.08)
		var at := func(t: float) -> Vector3: return foot + Vector3.UP * tall * (t - 0.18 * t * t * over.length() * 2.0) + over * tall * t * t
		var turn := rank(b)
		if turn > share:
			continue
		var first := m.verts.size()
		for j in joints + 1:
			var t := float(j) / joints
			var p: Vector3 = at.call(t)
			var n := side.cross((at.call(t + 0.05) as Vector3) - p).normalized()
			for q: float in ([-1.0, 1.0] if j < joints else [0.0]):
				m.verts.append(p)
				m.normals.append(n)
				m.uvs.append(Vector2(0.0, t))
				m.colours.append(Color(light * warm * 0.8, light * 0.8, light * 0.8, lerpf(0.30, 1.0, t)))
				var s := side * q * wide * (1.0 - t * t)
				m.sides.append_array([s.x, s.y, s.z, 1.0 + turn])
		for j in joints:
			var k := first + j * 2
			m.corners.append_array([k, k + 1, k + 3, k, k + 3, k + 2] if j < joints - 1 else [k, k + 1, k + 2])
	return m.done(mat)


static func herb(mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	for k in 3:
		var a := k * PI / 3.0 + 0.2
		m.twig(Twig.HERB, Vector3(cos(a), 0, sin(a)) * 0.10 - Vector3.UP * 0.04, Vector3(cos(a + 1.0) * 0.16, 1.0, sin(a + 1.0) * 0.16), 1.04, a, Color(1.05, 1.05, 1.05), 0.35, 1.0)
	return m.done(mat)


## Pictures that stand upright in each other, of what grows from one foot.
static func stalks(what: int, many: int, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	for k in many:
		var a := k * PI / many + 0.2
		m.twig(what, Vector3(cos(a), 0, sin(a)) * 0.08 - Vector3.UP * 0.04, Vector3(cos(a + 1.0) * 0.14, 1.0, sin(a + 1.0) * 0.14), 1.04, a, Color(1.0, 1.0, 1.0), 0.35, 1.0)
	return m.done(mat)


## A low mat of short upright pictures, about two wide.
static func mat_of(what: int, seed_value: int, many: int, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for k in many:
		var a := k * 2.399963
		var r := sqrt((k + 0.5) / many) * 0.80
		var turn := rng.randf() * TAU
		m.twig(what, Vector3(cos(a) * r, -0.10, sin(a) * r), Vector3(cos(turn) * 0.5, 1.0, sin(turn) * 0.5), rng.randf_range(0.9, 1.25), rng.randf() * TAU, Color.WHITE * rng.randf_range(0.86, 1.12), 0.4, 1.0)
	return m.done(mat)


static func fern(seed_value: int, mat: Material, many := 9, spread := 1.0, long := 1.0) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	long *= 0.55
	for k in many:
		var a := TAU * (k + rng.randf_range(-0.25, 0.25)) / many
		var steep := rng.randf_range(0.75, 1.5) * (1.5 if k % 3 == 0 else 1.0) / spread
		var light := rng.randf_range(0.85, 1.12)
		m.twig(Twig.FERN, Vector3(cos(a), 0, sin(a)) * 0.05 - Vector3.UP * 0.03, Vector3(cos(a), steep, sin(a)), rng.randf_range(1.05, 1.35) * long * rng.randf_range(0.6 if many > 9 else 1.0, 1.0), rng.randf_range(-0.25, 0.25), Color(light * 0.42, light * 0.44, light * 0.42), 0.12, 1.0, 3, rng.randf_range(0.30, 0.55))
	return m.done(mat)


static func bilberry(seed_value: int, twigs: int, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for k in twigs:
		var a := k * 2.399963
		var r := sqrt((k + 0.5) / twigs) * 0.62
		var light := rng.randf_range(0.82, 1.14)
		m.twig(Twig.BILBERRY, Vector3(cos(a) * r, -0.05, sin(a) * r), Vector3(cos(a) * 0.45 * r + rng.randf_range(-0.2, 0.2), 1.0, sin(a) * 0.45 * r + rng.randf_range(-0.2, 0.2)), rng.randf_range(0.72, 1.06) * sqrt(sqrt(11.0 / twigs)), rng.randf() * TAU, Color(light * 0.50 * rng.randf_range(0.95, 1.15), light * 0.50, light * 0.60), 0.25, 0.95)
	return m.done(mat)


func _stem(from: Vector3, to: Vector3, r0: float, r1: float, colour: Color) -> void:
	var way := (to - from).normalized()
	var side := way.cross(Vector3(0.31, 0.2, 0.93)).normalized()
	var up := side.cross(way)
	for s in 3:
		var d0 := side * cos(TAU * s / 3.0) + up * sin(TAU * s / 3.0)
		var d1 := side * cos(TAU * (s + 1) / 3.0) + up * sin(TAU * (s + 1) / 3.0)
		for v: Array in [[from, d0, r0, 0.0], [from, d1, r0, 0.0], [to, d1, r1, 1.0], [from, d0, r0, 0.0], [to, d1, r1, 1.0], [to, d0, r1, 1.0]]:
			corners.append(verts.size())
			verts.append((v[0] as Vector3) + (v[1] as Vector3) * float(v[2]))
			normals.append(v[1])
			uvs.append(Vector2(2.0 + s / 3.0, float(v[3]) * 0.4))
			colours.append(Color(colour, 0.5))


## A bush of several stems, with leaves of its own or a beech's. `detail`: 2 near by, 1, 0 far off: fewer, larger twigs.
static func bush(seed_value: int, twigs: Array, detail: int, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var heaps: Array = []
	for k in 6:
		var a := TAU * (k + rng.randf_range(-0.3, 0.3)) / 6.0
		heaps.append(Vector3(cos(a) * rng.randf_range(0.28, 0.50), rng.randf_range(0.42, 0.68), sin(a) * rng.randf_range(0.28, 0.50)))
	heaps.append(Vector3(rng.randf_range(-0.1, 0.1), 0.74, rng.randf_range(-0.1, 0.1)))
	if detail > 0:
		for h: Vector3 in heaps:
			m._stem(Vector3(h.x * 0.15, -0.05, h.z * 0.15), h, 0.016, 0.006, Color(0.17, 0.14, 0.11))
	var many: int = [9, 30, 78][detail]
	var long: float = [0.74, 0.46, 0.31][detail]
	for k in many:
		var h: Vector3 = heaps[k % heaps.size()]
		var i := k / heaps.size()
		var a := i * 2.399963 + k
		var up := 1.0 - 1.45 * (i + 0.5) * heaps.size() / many
		var flat := sqrt(maxf(1.0 - up * up, 0.0))
		var out := Vector3(cos(a) * flat, up, sin(a) * flat)
		var size := long * rng.randf_range(0.8, 1.2)
		var foot := h * 0.96 + out * Vector3(0.30, 0.26, 0.30) - out * size * 0.72
		foot.y = maxf(foot.y, 0.0)
		var open := clampf(0.30 + 0.75 * (foot.y + out.y * size), 0.25, 1.0)
		var light := rng.randf_range(0.86, 1.14)
		m.twig(twigs[k % twigs.size()], foot, out + Vector3(rng.randf_range(-0.3, 0.3), 0.25, rng.randf_range(-0.3, 0.3)), size, rng.randf() * TAU, Color(light * 0.80 * rng.randf_range(0.94, 1.08), light * 0.64, light * 0.80), open * 0.6, open)
	return m.done(mat)


## A shrub in the open: several unequal heaps grown into each other, and twigs that lie on the ground round about, so that
## it has no edge below. `dark`: for its shadow, drawn in so far that none of it falls outside or into the shrub. `share`:
## how many of its twigs are there, see rank(). With `hold` they go by outline() instead, so that it stays as tall and as wide
## as it was however few are left.
static func heaps(seed_value: int, twigs: Array, detail: int, mat: Material, dark := false, fewer := 1.0, share := 1.0, by_rank := false, hold := 0.0) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var parts: Array = []
	for k in 5:
		var a := TAU * (k + rng.randf_range(-0.35, 0.35)) / 5.0
		var off := rng.randf_range(0.30, 0.62) if k > 0 else 0.12
		parts.append([Vector3(cos(a) * off, 0.0, sin(a) * off), rng.randf_range(0.60, 0.84), rng.randf_range(0.66, 1.06) if k > 0 else 1.18])
	var many := roundi([24, 78, 165][detail] * fewer)
	var long: float = [0.88, 0.57, 0.39][detail] * (0.8 if dark else 1.0) / sqrt(fewer)
	var all: Array = []
	for k in many:
		var heap: Array = parts[k % 5]
		var size := long * rng.randf_range(0.7, 1.25)
		var a := (k / 5) * 2.399963 + k * 0.7
		var side := Vector3(cos(a), 0.0, sin(a))
		var up := 1.0 - (k / 5 + 0.5) * 5.0 / many              # from the top of its heap down to the ground
		var flat := sqrt(maxf(1.0 - up * up, 0.0))
		var at: Vector3
		var way: Vector3
		if rng.randf() < 0.18:
			at = (heap[0] as Vector3) * 1.1 + side * float(heap[1]) * rng.randf_range(0.9, 1.35) + Vector3.UP * rng.randf_range(0.02, 0.14)
			way = Vector3(at.x, 0.0, at.z).normalized() + Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.05, 0.45), rng.randf_range(-0.4, 0.4))
		else:
			at = (heap[0] as Vector3) + side * flat * float(heap[1]) + Vector3.UP * up * float(heap[2])
			way = side * flat * 0.8 + Vector3(rng.randf_range(-0.55, 0.55), up * 0.8 + 0.45 + rng.randf_range(-0.1, 0.4), rng.randf_range(-0.55, 0.55))
		way = way.normalized()
		var open := clampf(0.50 + 0.50 * at.y, 0.3, 1.0)
		var foot := (at * 0.8 if dark else at) - way * size * 0.75
		foot.y = maxf(foot.y, -0.12)
		var light := rng.randf_range(0.78, 1.16)
		var roll := rng.randf() * TAU
		var tint := Color(light * rng.randf_range(0.92, 1.12), light, light * rng.randf_range(0.9, 1.05))
		all.append([foot, way, size, roll, tint, open])
	var turns := outline(all) if hold > 0.0 else PackedFloat32Array()
	for k in many:
		var t: Array = all[k]
		var turn := turns[k] if hold > 0.0 else rank(k)
		if turn <= share:
			m.twig(twigs[k % twigs.size()], t[0], t[1], t[2], t[3], t[4], t[5] * 0.55, t[5], 1, 0.0, 1.15, turn if by_rank else -1.0, hold)
	return m.done(mat)


## The turns of twigs, 0 to 1, by where their tips are: the highest first, then always the one furthest from all before it.
## The first of them mark the outline, and any first part of them is spread over the whole plant.
static func outline(all: Array) -> PackedFloat32Array:
	var tips := PackedVector3Array()
	var gap := PackedFloat32Array()
	var next := 0
	for t: Array in all:
		tips.append((t[0] as Vector3) + (t[1] as Vector3) * float(t[2]))
		gap.append(INF)
		if tips[tips.size() - 1].y > tips[next].y:
			next = tips.size() - 1
	var turns := PackedFloat32Array()
	turns.resize(all.size())
	for n in all.size():
		var at := tips[next]
		turns[next] = (n + 0.5) / all.size()
		gap[next] = -1.0
		for k in tips.size():
			if gap[k] >= 0.0:
				gap[k] = minf(gap[k], at.distance_squared_to(tips[k]))
		for k in tips.size():
			if gap[k] > gap[next]:
				next = k
	return turns


## A spruce too young to be one of the trees: whorls of twigs round a thin stem down to the ground.
static func sapling(seed_value: int, detail: int, mat: Material) -> ArrayMesh:
	var m := LowPlants.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if detail > 0:
		m._stem(Vector3(0, -0.05, 0), Vector3(0, 0.97, 0), 0.016, 0.004, Color(0.16, 0.12, 0.09))
	var floors: int = [4, 7, 11][detail]
	var round_it: int = [3, 5, 7][detail]
	for f in floors:
		var k := (f + 0.35) / floors
		for b in round_it:
			var a := TAU * (b + rng.randf_range(-0.25, 0.25)) / round_it + f * 1.1
			var long := (0.50 * pow(1.0 - k, 0.85) + 0.09) * rng.randf_range(0.82, 1.15)
			var light := rng.randf_range(0.88, 1.12)
			m.twig(Twig.SPRUCE_YOUNG if rng.randf() < 0.7 else Twig.SPRUCE, Vector3(0, 0.06 + 0.84 * k, 0), Vector3(cos(a), 0.10 + 0.75 * k, sin(a)), long, rng.randf_range(-0.7, 0.7), Color(light, light, light), 0.25 + 0.25 * k, 0.55 + 0.45 * k, 1, long * 0.16, 1.0 + 0.25 * (2 - detail))
	for k in 2:
		m.twig(Twig.SPRUCE_YOUNG, Vector3(0, 0.84, 0), Vector3.UP, 0.19, k * PI * 0.5, Color(1.1, 1.1, 1.0), 0.9, 1.0, 1, 0.0, 0.7)
	return m.done(mat)


# ---------------------------------------------------------------- what they are drawn with
# One shader for all of them, with two switches: each one more takes the driver seconds on the very first start.
const CODE := """shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/plants.gdshaderinc"
#include "res://shaders/tree_light.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
%s
uniform bool grass = false;           // blades that are there as themselves, without a picture
uniform vec3 tip = vec3(0.94, 1.08, 0.85);        // what the colour of a blade's tip is times that of its foot
uniform float airy = 0.0;             // 1: grass so thin that all of it sees the whole sky
uniform vec2 snow_lies = vec2(-0.30, 0.50);       // how far a twig has to face the sky for snow to begin to lie on it, and to be covered
uniform bool puffs = false;           // a dwarf pine: the ends of its twigs turn to the viewer
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D picture_plain : source_color, filter_linear_mipmap, repeat_disable;     // the same without the dear filter, for plants further off
uniform bool plain = false;
uniform bool by_twigs = false;        // one version gives way to the next twig by twig instead of dot by dot
// One and the same plant at every distance: the smaller it is on the screen, the fewer of its twigs and blades are there,
// and those that stay grow for the others. The meshes for further off only leave out what has gone by then.
uniform vec4 thinning = vec4(0.0);        // metres to which it is whole (0: none of this), how fast it gets thinner from there, the least share of it, how much the rest grows
uniform vec4 fewer = vec4(0.0);       // from and to how many metres every plant with a red below 0 shrinks away, and how much wider and taller the others grow for it
uniform float others = 0.0;           // the share of those plants
uniform bool steady = false;          // at the end of its stretch it goes twig by twig and keeps its height, instead of sinking into the ground
uniform bool dotted = false;          // at the ends of its stretch it changes with another plant, dot by dot. If not, each shrinks into the ground in its turn
global uniform float dither_turn;
uniform sampler2D relief : filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 normal_v;
varying vec3 lamps_here;             // the light of the street lamps
varying float up_w;                  // how far the spot faces the sky
varying flat vec3 slope_w;          // which way the ground faces below a tuft of grass
void vertex() {
	slope_w = normalize(cross(MODEL_MATRIX[2].xyz, MODEL_MATRIX[0].xyz));
	float d = distance(MODEL_MATRIX[3].xz, view_origin.xz);
	shown = shown_at(d);
	if (shown.x <= 0.0 || shown.y <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		float tall = length(MODEL_MATRIX[1].xyz);      // the models are one unit tall
		float blade = 1.0;
		if (thinning.x > 0.0) {
			float keep = clamp(pow(thinning.x / max(d, thinning.x), thinning.y), thinning.z, 1.0);
			float turn = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(1.29898, 7.8233))) * 437.585453);
			float gone = fewer.y > 0.0 ? smoothstep(fewer.x, fewer.y, d) : 0.0;
			float size = dotted ? 1.0 : clamp((shown.y * 1.3 - turn) / 0.3, 0.0, 1.0);
			bool other = COLOR.r < 0.0;
			COLOR.r = abs(COLOR.r);
			if (other) {
				size *= clamp(((1.0 - gone) * 1.3 - turn) / 0.3, 0.0, 1.0);
			}
			float there = 1.0;
			if (steady && CUSTOM0.w > 0.5) {
				there = size;
				size = 1.0;
			}
			float whole = clamp((keep * there * 1.12 - (CUSTOM0.w - 1.0)) / 0.12, 0.0, 1.0);
			float grown = pow(keep * (1.0 - others * gone * (grass ? 1.0 : 0.0)), -thinning.w);
			blade = whole * grown * size;
			if (!grass) {
				if (CUSTOM0.w > 0.5) {          // what has no twigs, such as the core of a hedge, stays as it is
					VERTEX = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * whole * grown;
				}
				VERTEX *= other ? vec3(1.0) : mix(vec3(1.0), fewer.zwz, gone);
			}
			VERTEX *= size;
		}
		if (by_twigs && thinning.x <= 0.0) {
			// The next one is nearly whole before the last one goes. What has no twigs is alike in both.
			vec2 there = min(shown * 1.7, vec2(1.0));
			if (grass) {
				VERTEX *= there.x * there.y;
			} else if (CUSTOM0.w > 0.5) {
				vec2 left = clamp((there * 1.35 - (CUSTOM0.w - 1.0)) / 0.35, vec2(0.0), vec2(1.0));
				VERTEX = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * left.x * left.y;
			}
		}
		if (puffs) {
			// The end of a twig: a picture that stands on its foot, points where the twig points and turns about
			// that to whoever looks; seen from its tip it leans over, so one never looks along it.
			mat3 m = mat3(MODEL_MATRIX);
			mat3 back = inverse(m);
			float wide = max(length(m[0].xz), length(m[2].xz));
			if (CUSTOM0.w > 0.0) {
				vec3 to = normalize(view_origin - (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
				vec3 axis = normalize(m * CUSTOM0.xyz);
				vec3 side = normalize(cross(axis, to) + vec3(1e-4, 0.0, 0.0));
				vec3 up = normalize(axis + 0.8 * cross(to, side));
				VERTEX += back * ((side * UV2.x * 0.5 + up * UV2.y) * CUSTOM0.w * wide);
			}
			NORMAL = normalize(vec3(NORMAL.x, NORMAL.y * tall / wide, NORMAL.z) * back);
		} else if (grass) {
			// Metres are the same for every tuft: a small one has blades as wide as a large one's.
			VERTEX += CUSTOM0.xyz * blade * max(1.0, d / %f) / length(MODEL_MATRIX[0].xyz);
		}
%s
	}
	up_w = puffs ? NORMAL.y : normalize(mat3(MODEL_MATRIX) * NORMAL).y;
	lamps_here = vec3(0.0);
	if (street_light_on > 0.0 && shown.x > 0.0) {
		vec3 up = mat3(MODEL_MATRIX) * VERTEX;
		vec2 out_there = grass ? vec2(0.0) : normalize(mat3(MODEL_MATRIX) * NORMAL).xz * 0.6;
		lamps_here = lamps_on_leaves(street_lamps(MODEL_MATRIX[3].xz + up.xz + out_there), 0.0) * (grass ? 1.176 : mix(0.4, 1.0, COLOR.a));
	}
	normal_v = ((puffs ? VIEW_MATRIX : MODELVIEW_MATRIX) * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	if (thinning.x > 0.0 ? dotted && hidden_now(shown, FRAGCOORD.xy, dither_turn) : !by_twigs && hidden(shown, FRAGCOORD.xy)) {
		discard;
	}
	vec3 c = COLOR.rgb;
	vec3 n = normalize(normal_v);
	through = 0.0;
	AO_LIGHT_AFFECT = 0.35;
	if (grass) {
		// The foot has the colour of the ground it stands on (see GroundCover.looks), so that a tuft neither starts
		// nor ends in a line.
		c *= mix(0.80, 1.50, UV.y) * mix(vec3(1.0), tip, UV.y);
		// The meadow as a whole faces up, a blade to one of its sides, and the one that is seen is the one a lamp beside
		// the viewer shines on. Facing up alone, every tuft stood black in the headlights before a bright bank.
		vec3 up_v = (VIEW_MATRIX * vec4(slope_w, 0.0)).xyz;
		n = normalize(up_v * 0.80 + n * (dot(n, VERTEX) > 0.0 ? -0.60 : 0.60));
		// On a bank that faces away from the light the ground is dark, and no light comes through the grass on it either.
		float to_light = smoothstep(-0.10, 0.25, dot(slope_w, light_from));
		through = 0.85 * to_light;
		n = normalize(mix(up_v, n, 0.25 + 0.75 * to_light));
		AO_LIGHT_AFFECT = 0.45;
	} else if (UV.x > 1.5) {
		c *= 0.45 + 2.2 * textureGrad(bark, vec2(UV.x, UV.y * 9.0), dx, dy).g;
	} else {
		vec4 a = plain ? textureGrad(picture_plain, UV, dx, dy) : textureGrad(picture, UV, dx, dy);
		if (a.a < 0.5) {
			discard;
		}
		c *= a.rgb;
		vec3 r = textureGrad(relief, UV, dx, dy).xyz;
		through = (1.0 - 0.75 * r.z) * mix(0.55, 1.0, COLOR.a);
		// A twig that is seen is lit from the viewer's side as well: half way between its plant's facing and its own.
		n = normalize(n * 0.72 - normalize(VERTEX) * 0.40 + vec3((r.xy * 2.0 - 1.0) * 0.35, 0.0));
	}
	ALBEDO = c * (1.0 - 0.18 * wetness);
	vec3 lamps = lamps_here;
	if (snow > 0.0) {
		if (grass) {                // no brighter and no yellower than the snow it stands in, see street_light_on_snow()
			float around = 0.85 * snow_on_ground(slope_w.y, 0.4);
			lamps = mix(lamps, dot(lamps, vec3(0.40)) * vec3(1.0, 0.88, 0.74) * LAMP_SNOW, around);
		}
		// Grass is half buried: white at the foot, and its tips stand out of the snow.
		float white = grass ? snow_on_ground(slope_w.y, 0.4) * mix(0.95, 0.35, UV.y)
				: snow_on_plant(mix(-0.30, 0.50, (up_w - snow_lies.x) / (snow_lies.y - snow_lies.x)), COLOR.a);
		if (by_twigs && UV.x > 1.5) {
			white = max(white, 0.12 * snow);        // some lies between the twigs too: or a hedge had black holes
		}
		ALBEDO = mix(in_winter(ALBEDO), SNOW_COLOUR, white);
		through *= 1.0 - white;
	}
	EMISSION = ALBEDO * lamps;
	NORMAL = n;
	own_shade = 0.0;
	openness = COLOR.a;
	AO = mix(sky_share(COLOR.a, 1.0), 1.0, airy);
	ROUGHNESS = mix(0.9, 0.6, wetness);
	SPECULAR = 0.15;
}
"""


## `kind`: GRASS for blades, PUFFS for a dwarf pine, "" for the others.
static func material(kind: String, sway: String, twigs: Texture2D, relief: Texture2D) -> ShaderMaterial:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE % [Scatter.SWAY_UNIFORMS, WIDER_FROM, sway]
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("grass", kind == "GRASS")
	m.set_shader_parameter("puffs", kind == "PUFFS")
	m.set_shader_parameter("picture", twigs)
	m.set_shader_parameter("picture_plain", twigs)
	m.set_shader_parameter("relief", relief)
	Tex.bind(m, {"bark": "pine_bark_diff"})
	return m
