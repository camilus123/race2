class_name PlantModels
extends RefCounted
## The mountain plants, built in code from cards that carry the pictures in alpine_plants.png.
## Trees are one unit tall and scaled by their real height; the others are in metres.

enum Pic { SPRUCE, SPRUCE_OLD, LARCH, BEECH, PINE, GRASS, FLOWERS, TALL }

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colours := PackedColorArray()
var new_twigs := false


func commit(mat: Material) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.surface_set_material(0, mat)
	return mesh


static func _uv(pic: int, u: float, v: float) -> Vector2:
	return Vector2((pic % 4 + clampf(u, 0.006, 0.994)) / 4.0, (pic / 4 + clampf(v, 0.006, 0.994)) / 2.0)


## A strip along `line`, `side` to both sides of it. The picture runs along it from left to right.
func strip(line: Array, side: Vector3, pic: int, n0: Vector3, n1: Vector3, c0: Color, c1: Color) -> void:
	var m := line.size() - 1
	for k in m:
		var t0 := float(k) / m
		var t1 := float(k + 1) / m
		for q: Array in [[k, t0, -1.0], [k + 1, t1, -1.0], [k + 1, t1, 1.0], [k, t0, -1.0], [k + 1, t1, 1.0], [k, t0, 1.0]]:
			verts.append((line[q[0]] as Vector3) + side * float(q[2]))
			normals.append(n0.lerp(n1, q[1]).normalized())
			uvs.append(_uv(pic, q[1], 0.5 + 0.5 * float(q[2])))
			colours.append(c0.lerp(c1, q[1]))


## A bough: like a strip, but its two sides hang from its middle as a roof does, so it is no flat board.
func roof(line: Array, side: Vector3, sag: Vector3, pic: int, n0: Vector3, n1: Vector3, c0: Color, c1: Color) -> void:
	var m := line.size() - 1
	for k in m:
		var t0 := float(k) / m
		var t1 := float(k + 1) / m
		for half: float in [-1.0, 1.0]:
			for q: Array in [[k, t0, 0.0], [k + 1, t1, 0.0], [k + 1, t1, 1.0], [k, t0, 0.0], [k + 1, t1, 1.0], [k, t0, 1.0]]:
				verts.append((line[q[0]] as Vector3) + (side * half + sag) * float(q[2]))
				normals.append((n0.lerp(n1, q[1]).normalized() + side.normalized() * half * 0.45 * float(q[2])).normalized())
				uvs.append(_uv(pic, q[1], 0.5 + 0.5 * half * float(q[2])))
				colours.append(c0.lerp(c1, q[1]) * lerpf(1.0, 0.88, q[2]))


## An upright picture standing on `foot`, `across` its half width, `up` its height.
func upright(foot: Vector3, across: Vector3, up: Vector3, pic: int, n: Vector3, low: Color, high: Color) -> void:
	for q: Array in [[-1.0, 0.0], [1.0, 0.0], [1.0, 1.0], [-1.0, 0.0], [1.0, 1.0], [-1.0, 1.0]]:
		verts.append(foot + across * float(q[0]) + up * float(q[1]))
		normals.append(n)
		uvs.append(_uv(pic, 0.5 + 0.5 * float(q[0]), 1.0 - float(q[1])))
		colours.append(low if q[1] == 0.0 else high)


## A round body through rings of [centre, radius, colour]. UV.x of 2 and more marks it as bark: no picture's edge.
func tube(rings: Array, sides: int, flat := 1.0) -> void:
	for r in rings.size() - 1:
		for s in sides:
			for q: Array in [[r, s], [r, s + 1], [r + 1, s + 1], [r, s], [r + 1, s + 1], [r + 1, s]]:
				var ring: Array = rings[q[0]]
				var a := TAU * float(q[1]) / sides
				var out := Vector3(cos(a), 0.0, sin(a))
				verts.append((ring[0] as Vector3) + out * float(ring[1]))
				normals.append((out + Vector3.UP * (1.0 - flat)).normalized())
				uvs.append(Vector2(2.0 + float(q[1]) / sides, (ring[0] as Vector3).y))
				colours.append(ring[2])


const BARK := Color(0.165, 0.130, 0.100)
const BEECH_BARK := Color(0.175, 0.172, 0.150)


static func spruce(variant: int, fine: bool, mat: Material) -> ArrayMesh:
	return _conifer(mat, 40 + variant, fine, [Pic.SPRUCE, Pic.SPRUCE_OLD][variant], 0.155 if variant == 0 else 0.135,
			0.07 if variant == 0 else 0.16, 28, 7, 0.55, 0.36)


## Larch: thin, light green and airy. Few boughs of very different length that bend down and up again at their
## ends, with twigs hanging from them; the trunk shows between them.
static func larch(variant: int, fine: bool, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 60 + variant
	var lean := Vector3(0.010, 0, 0.006) * (1.0 if variant == 0 else -1.0)
	var bark := Color(0.215, 0.160, 0.120)
	m.tube([[Vector3(0, -0.03, 0), 0.0150, bark * 0.8], [Vector3(0, 0.025, 0), 0.0100, bark], [lean + Vector3(0, 0.35, 0), 0.0074, bark],
			[lean * 0.5 + Vector3(0, 0.70, 0), 0.0045, bark * 0.9], [Vector3(0, 0.98, 0), 0.0012, bark * 0.7]], 7 if fine else 4)
	var foot := 0.22 if variant == 0 else 0.15
	var many := 88 if fine else 27
	for k in many:
		var t := (k + rng.randf()) / many
		var y := lerpf(foot, 0.975, pow(t, 0.95))
		var a := k * 2.399963 + rng.randf_range(-0.5, 0.5)
		var out := Vector3(cos(a), 0, sin(a))
		var l := ((0.165 if variant == 0 else 0.145) * pow(1.0 - t, 0.80) * minf(1.0, 0.66 + t * 3.0) + 0.018) * rng.randf_range(0.55, 1.22)
		var p := Vector3(0, y, 0) + lean * (1.0 - absf(y - 0.35))
		var hang := l * rng.randf_range(0.30, 0.52) * (1.0 - t * 0.7)
		var line := [p, p + out * l * 0.36 - Vector3.UP * hang * 0.55, p + out * l * 0.72 - Vector3.UP * hang, p + out * l - Vector3.UP * hang * 0.82] if fine \
				else [p, p + out * l * 0.95 - Vector3.UP * hang * 0.9]
		var side := Vector3(-sin(a), 0, cos(a)) * l * (0.34 if fine else 0.50)
		var light := rng.randf_range(0.86, 1.12) * lerpf(0.88, 1.08, t)
		var inner := Color(0.72, 0.72, 0.68) * light
		var tip := Color(1.10, 1.12, 1.02) * light
		m.roof(line, side, Vector3.DOWN * l * 0.16, Pic.LARCH, out * 0.35 + Vector3.UP, out + Vector3.UP * 0.7, inner, tip)
		m.strip(line, Vector3.UP * l * (0.30 if fine else 0.42) + side * 0.2, Pic.LARCH, out + Vector3.UP * 0.4, out + Vector3.UP * 0.5, inner * 0.95, tip * 0.95)
	for a: float in [0.3, 1.87]:
		m.strip([Vector3(0, 0.91, 0), Vector3(0, 1.0, 0)], Vector3(cos(a), 0, sin(a)) * 0.016, Pic.LARCH, Vector3(0, 0.4, 0.6), Vector3.UP, Color.WHITE * 0.85, Color.WHITE)
	return m.commit(mat)


static func _conifer(mat: Material, seed_value: int, fine: bool, pic: int, wide: float, foot: float, levels: int, boughs: int, droop: float, core: float) -> ArrayMesh:
	var m := PlantModels.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	m.tube([[Vector3(0, -0.03, 0), 0.0150, BARK * 0.8], [Vector3(0, 0.025, 0), 0.0098, BARK], [Vector3(0, 0.30, 0), 0.0074, BARK], [Vector3(0, 0.94, 0), 0.002, BARK * 0.7]], 7 if fine else 4)
	var dark := Color(0.055, 0.070, 0.035)
	# Thin and dark enough to pass for the shade between the boughs, or it shows as a smooth pole.
	core *= 0.70 if fine else 0.62
	dark *= 0.40
	m.tube([[Vector3(0, foot + 0.02, 0), wide * core * 0.55, dark * 0.5], [Vector3(0, foot + 0.12, 0), wide * core, dark * 0.8],
			[Vector3(0, 0.62, 0), wide * core * 0.55, dark], [Vector3(0, 0.95, 0), 0.0, dark * 1.2]], 8 if fine else 6, 0.7)
	if not fine:
		levels = 15
		boughs = 5
	for k in levels:
		var t := (k + 0.5) / levels
		var y := lerpf(foot, 0.965, pow(t, 0.92))
		var reach := wide * pow(1.0 - t, 0.72) * minf(1.0, 0.62 + t * 4.0) + 0.012
		var turn := rng.randf() * TAU
		for b in boughs:
			var a := turn + TAU * (b + rng.randf_range(-0.25, 0.25)) / boughs
			var out := Vector3(cos(a), 0, sin(a))
			var l := reach * rng.randf_range(0.80, 1.18)
			var p := Vector3(0, y + rng.randf_range(-0.012, 0.012), 0)
			var hang := l * droop * (1.0 - t * 0.9)
			var line := [p, p + out * l * 0.55 - Vector3.UP * hang * 0.35, p + out * l - Vector3.UP * hang * 0.75]
			if fine:        # down from the trunk, and up again at the tip
				line = [p, p + out * l * 0.36 - Vector3.UP * hang * 0.38, p + out * l * 0.72 - Vector3.UP * hang * 0.80, p + out * l - Vector3.UP * hang * 0.72]
			var side := Vector3(-sin(a), 0, cos(a)) * l * (0.50 if fine else 0.85)
			var light := rng.randf_range(0.80, 1.10) * lerpf(0.72, 1.08, t)
			var inner := Color(0.42, 0.42, 0.42) * light
			var tip := Color(1.12, 1.12, 1.08) * light
			var n0 := out * 0.35 + Vector3.UP
			var n1 := out + Vector3.UP * 0.65
			if fine:
				m.roof(line, side, Vector3.DOWN * l * rng.randf_range(0.12, 0.30), pic, n0, n1, inner, tip)
			else:
				m.strip([line[0], line[2]], side + Vector3.UP * l * 0.10, pic, n0, n1, inner, tip)
			# What hangs below the bough, which is what one sees from the side.
			m.strip(line if fine else [line[0], line[2]], Vector3.UP * l * (0.30 if fine else 0.42) + side * 0.25, pic, out + Vector3.UP * 0.2, out + Vector3.UP * 0.3, inner * 0.85, tip * 0.86)
	for a: float in [0.3, 1.87]:
		var s := Vector3(cos(a), 0, sin(a)) * 0.022
		m.strip([Vector3(0, 0.90, 0), Vector3(0, 1.0, 0)], s, pic, Vector3(0, 0.4, 0.6), Vector3.UP, Color.WHITE * 0.8, Color.WHITE)
	return m.commit(mat)


static func beech(variant: int, fine: bool, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 80 + variant
	var bend := Vector3(0.012, 0.0, -0.008) if variant == 0 else Vector3(-0.014, 0.0, 0.010)
	m.tube([[Vector3(0, -0.03, 0), 0.0165, BEECH_BARK * 0.75], [Vector3(0, 0.025, 0), 0.0105, BEECH_BARK * 0.9], [bend + Vector3(0, 0.30, 0), 0.0080, BEECH_BARK],
			[bend * 0.4 + Vector3(0, 0.62, 0), 0.0050, BEECH_BARK * 0.8], [Vector3(0, 0.90, 0), 0.0012, BEECH_BARK * 0.6]], 8 if fine else 5)
	# Many small clouds of leaves, each at the end of a limb, with gaps of sky between them.
	var clouds := 17
	var dark := Color(0.030, 0.042, 0.016)
	for k in clouds:
		var t := (k + 0.5) / clouds
		var y := lerpf(0.25 if variant == 0 else 0.30, 0.93, t)
		var out := sin(PI * clampf(lerpf(0.20, 0.97, t), 0.0, 1.0)) * 0.155 * rng.randf_range(0.65, 1.20)
		var a := k * 2.399963 + rng.randf_range(-0.5, 0.5) + variant
		var c := Vector3(cos(a) * out, y, sin(a) * out)
		var size := lerpf(0.098, 0.066, t) * rng.randf_range(0.85, 1.2)
		var r := Vector3(size, size * 0.80, size)
		var root := Vector3(0, y - 0.10 - out * 0.55, 0) + bend * 0.7
		m.tube([[root, 0.0036, BEECH_BARK * 0.8], [root.lerp(c, 0.55) - Vector3(0, 0.008, 0), 0.0024, BEECH_BARK * 0.7], [c, 0.0008, BEECH_BARK * 0.5]], 4 if fine else 3)
		if not fine:        # close up one would see its flat sides between the leaves
			m.tube([[c - Vector3(0, r.y * 0.45, 0), 0.0, dark * 0.6], [c, r.x * 0.42, dark], [c + Vector3(0, r.y * 0.5, 0), 0.0, dark * 1.3]], 5, 0.8)
		var many := 40 if fine else 9
		for j in many:
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.75, 1), rng.randf_range(-1, 1)).normalized()
			var deep := rng.randf_range(0.45, 1.12)
			var p := c + dir * r * deep
			# Lit as part of the whole crown first and of its own cloud second.
			var n := (dir * 0.75 + Vector3(p.x, (p.y - 0.55) * 0.5, p.z) * 5.0 + Vector3.UP * 0.35).normalized()
			# Beech leaves lie in flat layers, one above another.
			var face := (Vector3.UP * rng.randf_range(0.2, 1.0) + dir * 0.6 + Vector3(rng.randf_range(-0.7, 0.7), 0.0, rng.randf_range(-0.7, 0.7))).normalized()
			var u := face.cross(Vector3.UP if absf(face.y) < 0.9 else Vector3.RIGHT).normalized().rotated(face, rng.randf() * TAU)
			var h := (0.036 if fine else 0.070) * rng.randf_range(0.75, 1.25)
			var light := lerpf(0.45, 1.12, inverse_lerp(0.45, 1.12, deep)) * lerpf(0.72, 1.1, dir.y * 0.5 + 0.5) * lerpf(0.82, 1.08, t)
			var col := Color(light * rng.randf_range(0.94, 1.08), light, light * 0.95)
			m.strip([p - u * h, p + u * h], face.cross(u) * h, Pic.BEECH, n, n, col, col)
	return m.commit(mat)


## What throws a tree's shadow: closed shapes without pictures, many times cheaper than the tree itself.
static func shade(kind: String, variant: int, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	var c := Color.WHITE
	m.tube([[Vector3(0, -0.03, 0), 0.014, c], [Vector3(0, 0.45, 0), 0.008, c]], 4)
	if kind == "beech":
		for e: Array in [[Vector3(0, 0.62, 0), Vector3(0.17, 0.38, 0.17)], [Vector3(0.09, 0.46, 0.05), Vector3(0.14, 0.24, 0.13)],
				[Vector3(-0.08, 0.36, 0.07), Vector3(0.13, 0.21, 0.13)], [Vector3(-0.02, 0.33, -0.10), Vector3(0.14, 0.19, 0.12)]]:
			var at: Vector3 = e[0]
			var r: Vector3 = e[1]
			m.tube([[at - Vector3(0, r.y * 0.95, 0), 0.0, c], [at - Vector3(0, r.y * 0.4, 0), r.x * 0.95, c], [at + Vector3(0, r.y * 0.4, 0), r.x * 0.9, c], [at + Vector3(0, r.y, 0), 0.0, c]], 6)
		return m.commit(mat)
	var foot: float = {"spruce": [0.07, 0.16], "larch": [0.22, 0.15]}[kind][variant]
	var wide := (0.15 if variant == 0 else 0.13) * (0.8 if kind == "larch" else 1.0)
	var tiers := 9
	for k in tiers:
		var t := float(k) / tiers
		var y := lerpf(foot, 0.93, pow(t, 0.92))
		var r := wide * pow(1.0 - t, 0.72) * minf(1.0, 0.7 + t * 4.0)
		m.tube([[Vector3(0, y - r * 0.25, 0), r, c], [Vector3(0, y + 0.13 * (1.0 - t * 0.4), 0), 0.0, c]], 7)
	return m.commit(mat)


## Dwarf pine: a bush wider than tall, made of several rounded heaps of unequal height. The ends of its twigs stand
## all over them, each a picture that turns to whoever looks (see PUFFS in Forest), so none is ever seen edge-on.
## A few stems creep out over the ground on one side, +X, which is laid down the slope, and turn up at their ends.
## One unit is the bush's half width across, and its full height upwards. `detail`: 2 near, 1 further off, 0 far.
const PINE_TALL := 0.62      # its usual height as a share of its half width; the shape below is worked out with that


## A bush's shape: its outline, and the heaps its crown is made of, as [x, z, reach, height].
class PineShape:
	var heaps := []
	var turn := PackedFloat32Array()

	func _init(variant: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 107 + variant * 13
		turn = PackedFloat32Array([rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU])
		var many := 8 + variant
		for k in many:
			var a := TAU * (k + rng.randf_range(-0.3, 0.3)) / many
			var far := rng.randf_range(0.38, 0.66)
			heaps.append([cos(a) * far, sin(a) * far, rng.randf_range(0.24, 0.36), rng.randf_range(0.06, 0.20)])
		heaps.append([rng.randf_range(-0.15, 0.10), rng.randf_range(-0.12, 0.12), 0.34, 0.17])

	## Metres to the edge that way; longer on the side that lies down the slope.
	func edge(a: float) -> float:
		return 0.84 + 0.07 * sin(a * 2.0 + turn[0]) + 0.08 * sin(a * 3.0 + turn[1]) + 0.05 * sin(a * 5.0 + turn[2]) + 0.10 * maxf(cos(a), 0.0)

	func top(x: float, z: float) -> float:
		var t := Vector2(x, z).length() / edge(atan2(z, x))
		if t >= 1.0:
			return 0.0
		var up := 0.40 * sqrt(1.0 - t * t)
		for h: Array in heaps:
			up += float(h[3]) * smoothstep(1.0, 0.0, Vector2(x - h[0], z - h[1]).length() / float(h[2])) * minf(1.0, (1.0 - t) * 5.0)
		return up


## A closed skin `share` of the way out to the bush's surface, with its foot in the ground. It wears the needles
## from the middle of the widest tuft, where the picture has no holes.
func _pine_skin(shape: PineShape, share: float, sides: int, colour: Color) -> void:
	var steps := [[1.0, -0.30], [0.96, 0.0], [0.70, 0.0], [0.36, 0.0], [0.0, 0.0]] if sides > 6 else [[1.0, -0.30], [0.90, 0.0], [0.42, 0.0], [0.0, 0.0]]
	var at := func(ring: int, s: int) -> Vector3:
		var a := TAU * (s % sides) / sides
		var r := shape.edge(a) * float(steps[ring][0])
		return Vector3(cos(a) * r * share, float(steps[ring][1]) if ring == 0 else shape.top(cos(a) * r, sin(a) * r) * share, sin(a) * r * share)
	for ring in steps.size() - 1:
		for s in sides:
			var q: Array = [at.call(ring, s), at.call(ring, s + 1), at.call(ring + 1, s + 1), at.call(ring + 1, s)]
			for k: int in [0, 1, 2, 0, 2, 3] if ring < steps.size() - 2 else [0, 1, 2]:      # the last ring is a point
				var p: Vector3 = q[k]
				verts.append(Vector3(p.x, p.y / PINE_TALL, p.z))
				normals.append((Vector3(p.x, 0.0, p.z) + Vector3.UP * 0.55).normalized())
				var across := float((s + int(k == 1 or k == 2)) % 2)
				var along := float((ring + int(k >= 2)) % 2)
				if new_twigs:
					uvs.append(LowPlants.cell(LowPlants.Twig.PINE, 0.43 + 0.14 * across, 0.42 + 0.20 * along))
					colours.append(Color(colour, 0.30))
				else:
					uvs.append(_uv(Pic.PINE, 0.655 + 0.225 * across, 0.94 - 0.225 * along))
					colours.append(colour)


## `new_twigs`: with the needles of LowPlants, for its shader.
static func dwarf_pine(variant: int, detail: int, mat: Material, new_twigs := false) -> ArrayMesh:
	var m := PlantModels.new()
	m.new_twigs = new_twigs
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + variant * 5
	var shape := PineShape.new(variant)
	m._pine_skin(shape, 0.74, [6, 8, 10][detail], Color(0.36, 0.36, 0.36))
	var bark := Color(0.150, 0.118, 0.092)
	var twigs := []             # foot, axis, height, light
	if detail == 2:
		for k in 5:
			var a := (k - 2) * 0.42 + rng.randf_range(-0.12, 0.12)
			var out := Vector3(cos(a), 0, sin(a))
			var root := Vector3(-0.30, 0.02, 0.05 * (k - 2))
			var far := rng.randf_range(0.88, 1.06)
			var line := [root, root.lerp(out * far * 0.75, 0.55) + Vector3.UP * 0.05, out * far * 0.80 + Vector3.UP * 0.02, out * far * 0.94 + Vector3.UP * 0.07, out * far + Vector3.UP * 0.17]
			var thick := [0.024, 0.020, 0.015, 0.011, 0.006]
			for j in 4:
				var p: Vector3 = line[j]
				var q: Vector3 = line[j + 1]
				var side := (q - p).cross(Vector3.UP).normalized()
				var up := side.cross((q - p).normalized())
				for s in 3:
					var d0 := side * cos(TAU * s / 3.0) + up * sin(TAU * s / 3.0)
					var d1 := side * cos(TAU * (s + 1) / 3.0) + up * sin(TAU * (s + 1) / 3.0)
					for v: Array in [[p, d0, j], [p, d1, j], [q, d1, j + 1], [p, d0, j], [q, d1, j + 1], [q, d0, j + 1]]:
						var w: Vector3 = v[0] + (v[1] as Vector3) * float(thick[v[2]])
						m.verts.append(Vector3(w.x, w.y / PINE_TALL, w.z))
						m.normals.append(v[1])
						m.uvs.append(Vector2(2.0 + s / 3.0, float(v[2]) * 0.1))
						m.colours.append(bark)
			twigs.append([line[3], (out * 0.45 + Vector3.UP).normalized(), 0.25, 0.80])
			twigs.append([line[2] as Vector3 + Vector3.UP * 0.02, (out * 0.7 + Vector3.UP).normalized(), 0.21, 0.66])
	# All over the bush, evenly spread, each with its end at the surface and pointing out of it and upwards.
	var many: int = [16, 42, 128][detail]
	var tall: float = [0.58, 0.39, 0.29][detail]
	for k in many:
		var a := k * 2.399963 + rng.randf_range(-0.10, 0.10)
		var t := pow((k + 0.5) / many, 0.52) * 0.985
		var r := shape.edge(a) * t
		var x := cos(a) * r
		var z := sin(a) * r
		var y := shape.top(x, z)
		const E := 0.07
		var out := Vector3(shape.top(x - E, z) - shape.top(x + E, z), 2.0 * E, shape.top(x, z - E) - shape.top(x, z + E)).normalized()
		out = out.lerp(Vector3(cos(a), 0.25, sin(a)), smoothstep(0.80, 1.0, t))
		var axis := (out + Vector3.UP * 0.55 + Vector3(rng.randf_range(-0.25, 0.25), 0, rng.randf_range(-0.25, 0.25))).normalized()
		var size := tall * rng.randf_range(0.80, 1.22)
		var foot := Vector3(x, y, z) - axis * size * 0.72
		foot.y = maxf(foot.y, -0.03)
		# Hollows between the heaps lie in the shade of their neighbours, and so does the foot.
		var around := (shape.top(x - 0.2, z) + shape.top(x + 0.2, z) + shape.top(x, z - 0.2) + shape.top(x, z + 0.2)) * 0.25
		twigs.append([foot, axis, size, clampf(0.62 + 0.62 * y + 1.5 * (y - around), 0.42, 1.18)])
	# And low down round its sides, or one would look under its skirts into the dark.
	var round_it: int = [0, 10, 30][detail]
	for k in round_it:
		var a := TAU * (k + rng.randf_range(-0.35, 0.35)) / round_it
		var r := shape.edge(a) * rng.randf_range(0.70, 0.84)
		var axis := Vector3(cos(a), rng.randf_range(0.25, 0.70), sin(a)).normalized()
		twigs.append([Vector3(cos(a) * r, rng.randf_range(-0.02, 0.10), sin(a) * r), axis, tall * rng.randf_range(0.80, 1.10), 0.60])
	return m._puffs(twigs, rng, detail, mat)


## Puts the twigs' ends on the mesh and closes it: four corners each, all of them at the twig's foot, and in
## CUSTOM0 where it points and its size, in UV2 which corner it is.
func _puffs(twigs: Array, rng: RandomNumberGenerator, detail: int, mat: Material) -> ArrayMesh:
	var index := PackedInt32Array(range(verts.size()))
	var corner := PackedVector2Array()
	var way := PackedFloat32Array()
	corner.resize(verts.size())
	way.resize(verts.size() * 4)
	for t: Array in twigs:
		var foot: Vector3 = t[0]
		var axis: Vector3 = t[1]
		var light: float = float(t[3]) * rng.randf_range(0.88, 1.12)
		var pic := Vector2i.ZERO        # one of the four pictures of a twig there were before
		if not new_twigs:
			pic = Vector2i(rng.randi() % 2, 0) if rng.randf() < 0.7 else Vector2i(0, 1)
			if detail == 0 or (detail == 1 and rng.randf() < 0.5):
				pic = Vector2i(1, 1)
		var flip := rng.randf() < 0.5
		var tip := foot + axis * float(t[2])
		var n := (Vector3(tip.x, 0.0, tip.z) * 0.9 + axis * 0.7 + Vector3.UP * 0.35).normalized()
		var tint := Color(rng.randf_range(0.92, 1.10), 1.0, rng.randf_range(0.88, 1.04))
		var first := verts.size()
		for q: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(1, 1), Vector2(-1, 1)]:
			verts.append(Vector3(foot.x, foot.y / PINE_TALL, foot.z))
			normals.append(n)
			var u := (0.5 - 0.5 * q.x if flip else 0.5 + 0.5 * q.x) * 0.98 + 0.01
			if new_twigs:
				uvs.append(LowPlants.cell(LowPlants.Twig.PINE, u, q.y))
				colours.append(Color(tint * Color(0.90, 0.76, 0.95) * (0.42 + 0.14 * light), clampf(light * (0.45 if q.y == 0.0 else 0.95), 0.0, 1.0)))
			else:
				uvs.append(_uv(Pic.PINE, (pic.x + u) * 0.5, (pic.y + 0.99 - 0.98 * q.y) * 0.5))
				colours.append(tint * light * (0.50 if q.y == 0.0 else 1.08))
			corner.append(q)
			way.append_array([axis.x, axis.y, axis.z, t[2]])
		index.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = verts
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TEX_UV] = uvs
	a[Mesh.ARRAY_TEX_UV2] = corner
	a[Mesh.ARRAY_COLOR] = colours
	a[Mesh.ARRAY_CUSTOM0] = way
	a[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, mat)
	return mesh


## What throws a dwarf pine's shadow, on the ground and on the bush itself.
static func pine_shade(variant: int, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	m._pine_skin(PineShape.new(variant), 0.86, 8, Color.WHITE)
	return m.commit(mat)


static func tuft(pic: int, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	for k in 3:
		var a := k * PI / 3.0 + 0.2
		var out := Vector3(-sin(a), 0, cos(a))
		m.upright(out * 0.06 * (k - 1), Vector3(cos(a), 0, sin(a)) * 0.5, Vector3.UP + out * 0.12 * (k - 1), pic, Vector3.UP, Color(0.62, 0.62, 0.62), Color.WHITE)
	return m.commit(mat)
