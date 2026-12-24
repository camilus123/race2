class_name PlantModels
extends RefCounted
## The mountain plants, built in code from cards that carry the pictures in alpine_plants.png.
## Trees are one unit tall and scaled by their real height; the others are in metres.

enum Pic { SPRUCE, SPRUCE_OLD, LARCH, BEECH, PINE, GRASS, FLOWERS, TALL }

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var uvs := PackedVector2Array()
var colours := PackedColorArray()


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


static func larch(variant: int, fine: bool, mat: Material) -> ArrayMesh:
	return _conifer(mat, 60 + variant, fine, Pic.LARCH, 0.165 if variant == 0 else 0.14, 0.20 if variant == 0 else 0.12, 21, 6, 0.25, 0.16)


static func _conifer(mat: Material, seed_value: int, fine: bool, pic: int, wide: float, foot: float, levels: int, boughs: int, droop: float, core: float) -> ArrayMesh:
	var m := PlantModels.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	m.tube([[Vector3(0, -0.03, 0), 0.0150, BARK * 0.8], [Vector3(0, 0.025, 0), 0.0098, BARK], [Vector3(0, 0.30, 0), 0.0074, BARK], [Vector3(0, 0.94, 0), 0.002, BARK * 0.7]], 7 if fine else 4)
	var dark := Color(0.055, 0.070, 0.035)
	m.tube([[Vector3(0, foot + 0.02, 0), wide * core * 0.55, dark * 0.5], [Vector3(0, foot + 0.12, 0), wide * core, dark * 0.8],
			[Vector3(0, 0.62, 0), wide * core * 0.55, dark], [Vector3(0, 0.95, 0), 0.0, dark * 1.2]], 8 if fine else 6, 0.7)
	if not fine:
		levels = 10
		boughs = 4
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
			var side := Vector3(-sin(a), 0, cos(a)) * l * (0.52 if fine else 0.85)
			var light := rng.randf_range(0.80, 1.10) * lerpf(0.72, 1.08, t)
			var inner := Color(0.42, 0.42, 0.42) * light
			var tip := Color(1.12, 1.12, 1.08) * light
			var n0 := out * 0.35 + Vector3.UP
			var n1 := out + Vector3.UP * 0.65
			m.strip(line if fine else [line[0], line[2]], side + Vector3.UP * l * 0.10, pic, n0, n1, inner, tip)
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
	var foot: float = {"spruce": [0.07, 0.16], "larch": [0.20, 0.12]}[kind][variant]
	var wide := 0.15 if variant == 0 else 0.13
	var tiers := 9
	for k in tiers:
		var t := float(k) / tiers
		var y := lerpf(foot, 0.93, pow(t, 0.92))
		var r := wide * pow(1.0 - t, 0.72) * minf(1.0, 0.7 + t * 4.0)
		m.tube([[Vector3(0, y - r * 0.25, 0), r, c], [Vector3(0, y + 0.13 * (1.0 - t * 0.4), 0), 0.0, c]], 7)
	return m.commit(mat)


## Dwarf pine, a dense springy dome a metre across; many together make the thickets above the forest.
static func dwarf_pine(fine: bool, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var dark := Color(0.030, 0.042, 0.016)
	m.tube([[Vector3(0, -0.35, 0), 0.50, dark * 0.6], [Vector3(0, 0.25, 0), 0.45, dark], [Vector3(0, 0.5, 0), 0.0, dark * 1.3]], 7, 0.6)
	var many := 20 if fine else 7
	for k in many:
		var a := k * 2.399963
		var q := sqrt((k + 0.4) / many)
		var out := Vector3(cos(a), 0, sin(a))
		var foot := out * q * 0.62 + Vector3.UP * 0.02
		var up := (Vector3.UP + out * q * 0.55).normalized() * rng.randf_range(0.70, 0.95) * (1.0 - 0.3 * q)
		var turn := a + rng.randf_range(-0.9, 0.9) + PI * 0.5
		m.upright(foot, Vector3(cos(turn), 0, sin(turn)) * (0.42 if fine else 0.72), up, Pic.PINE, (out * q + Vector3.UP * 0.9).normalized(),
				Color(0.45, 0.45, 0.45), Color.WHITE * rng.randf_range(0.9, 1.1))
	return m.commit(mat)


static func dome(mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	m.tube([[Vector3(0, -0.2, 0), 0.6, Color.WHITE], [Vector3(0, 0.4, 0), 0.75, Color.WHITE], [Vector3(0, 0.75, 0), 0.0, Color.WHITE]], 7)
	return m.commit(mat)


static func tuft(pic: int, mat: Material) -> ArrayMesh:
	var m := PlantModels.new()
	for k in 3:
		var a := k * PI / 3.0 + 0.2
		var out := Vector3(-sin(a), 0, cos(a))
		m.upright(out * 0.06 * (k - 1), Vector3(cos(a), 0, sin(a)) * 0.5, Vector3.UP + out * 0.12 * (k - 1), pic, Vector3.UP, Color(0.62, 0.62, 0.62), Color.WHITE)
	return m.commit(mat)
