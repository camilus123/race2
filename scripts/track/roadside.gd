class_name Roadside
extends RefCounted
## Things beside the road: guard rails wherever the ground falls away, and a few simple houses on
## flat spots. Both are generated from the track and terrain, the same on every run.

static var house_spots: Array = []   # [transform, size] of every house, for things placed around them

const RAIL_INSET := 0.5   # metres in from the outer edge of the verge, so the whole verge stays drivable


# ---------------------------------------------------------------- guard rails
static func build_rails(shaped: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Rails"
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.66, 0.67, 0.67)   # weathered galvanised steel
	steel.metallic = 0.35
	steel.roughness = 0.5
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	SnowCaps.on(steel, 0.05)
	for run: Array in shaped:
		root.add_child(_rail_run(run, steel))
	return root


## Where the rails go and their shapes, as [beam, posts, what cars hit] for every run. Reads the track and the
## fitted ground only, so it can be done on a worker thread while other things are built.
static func shape_rails(track: TrackData) -> Array:
	return rail_runs(track).map(func(run: Array) -> Array: return _shape_rail(track, run[0], run[1], run[2]))


## Every guard rail as [first point of the road, last one, side: -1 left, 1 right].
static func rail_runs(track: TrackData) -> Array:
	var out := []
	var n := track.count()
	for side: float in [-1.0, 1.0]:
		var need := PackedByteArray()
		need.resize(n)
		var room := PackedByteArray()
		room.resize(n)
		for i in n:
			room[i] = 1 if _has_room(track, i, side) and not track.joins(i, side) else 0
		for i in n:
			if track.is_bridge(i):
				continue
			var p := track.points[i]
			var right := track.tangent(i).cross(Vector3.UP).normalized() * side
			var edge := track.width_at(i) * 0.5 + track.shoulder + track.verge
			if room[i] == 0:
				continue
			var a := p + right * (edge + 5.0)
			var b := p + right * (edge + 14.0)
			if p.y - track.near.plain_at(a.x, a.z) > 3.0 or p.y - track.near.plain_at(b.x, b.z) > 7.0:
				need[i] = 1
		# Close small gaps, then drop runs too short to be worth a rail.
		var wide := need.duplicate()
		var done := 0          # everything before this point has been looked at
		var reach := track.steps(12.0)
		for i in n:
			if need[i] == 1:
				for k in range(maxi(i - reach, done), mini(i + reach + 1, n)):
					if room[k] == 1 and not track.is_bridge(k):
						wide[k] = 1
				done = i + reach + 1
		var i := 0
		while i < n:
			if wide[i] == 0:
				i += 1
				continue
			var j := i
			while j + 1 < n and wide[j + 1] == 1:
				j += 1
			if j - i >= track.steps(24.0):
				out.append([i, j, side])
			i = j + 1
	return out


# W-beam cross-section as (metres up, metres bulging towards the road).
const BEAM := [[0.44, 0.0], [0.455, 0.035], [0.49, 0.075], [0.535, 0.075], [0.575, 0.03], [0.595, 0.015],
	[0.615, 0.03], [0.655, 0.075], [0.70, 0.075], [0.735, 0.035], [0.75, 0.0]]
const FLARE := [0.9, 0.4, 0.1]   # the ends swing away from the road, one value every 2 m


static func _shape_rail(track: TrackData, i0: int, i1: int, side: float) -> Array:
	var beam := SurfaceTool.new()
	beam.begin(Mesh.PRIMITIVE_TRIANGLES)
	var posts := SurfaceTool.new()
	posts.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var prev := Vector3.ZERO
	var prev_right := Vector3.ZERO
	for i in range(i0, i1 + 1):
		var p := track.points[i]
		var t := track.tangent(i)
		var right := t.cross(Vector3.UP).normalized() * side
		var hw := track.width_at(i) * 0.5
		var lat := hw + track.shoulder + track.verge - RAIL_INSET
		var tilt := Vector3.UP * (hw * tan(track.bank[i])) * side
		var from_end := mini(i - i0, i1 - i) / float(track.steps(2.0))
		var flare := 0.0
		if from_end < FLARE.size() and _turn(track, i) * side < 0.03:       # not on the inside of a hairpin
			var k := int(from_end)
			flare = lerpf(FLARE[k], FLARE[k + 1] if k + 1 < FLARE.size() else 0.0, from_end - k)
		var base := p + right * (lat + flare) + tilt - Vector3.UP * (track.shoulder_drop + track.verge_drop * (1.0 - RAIL_INSET / track.verge))
		if i > i0:
			for k in BEAM.size() - 1:
				var a0 := prev + Vector3.UP * float(BEAM[k][0]) - prev_right * float(BEAM[k][1])
				var a1 := prev + Vector3.UP * float(BEAM[k + 1][0]) - prev_right * float(BEAM[k + 1][1])
				var b0 := base + Vector3.UP * float(BEAM[k][0]) - right * float(BEAM[k][1])
				var b1 := base + Vector3.UP * float(BEAM[k + 1][0]) - right * float(BEAM[k + 1][1])
				for v: Vector3 in [a0, b0, b1, a0, b1, a1]:
					beam.add_vertex(v)
			var up := Vector3.UP * 1.1
			var low := Vector3.UP * 0.5
			faces.append_array([prev - low, base - low, base + up, prev - low, base + up, prev + up])
		if (i - i0) % track.steps(4.0) == 0 or i == i1:
			# Steel post set in the ground behind the beam, with a spacer block between them.
			_box(posts, base + right * 0.13 + Vector3.UP * 0.01, t, right, Vector3(0.09, 1.42, 0.14))
			_box(posts, base + right * 0.035 + Vector3.UP * 0.595, t, right, Vector3(0.12, 0.30, 0.07))
		prev = base
		prev_right = right
	beam.index()
	beam.generate_normals()
	posts.generate_normals()
	return [beam.commit_to_arrays(), posts.commit_to_arrays(), faces]


static func _rail_run(shaped: Array, mat: Material) -> Node3D:
	var mesh := ArrayMesh.new()
	for k in 2:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shaped[k])
		mesh.surface_set_material(k, mat)
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(shaped[2])
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body


## An upright box: `size` is (along, up, across), centred on `centre`.
static func _box(st: SurfaceTool, centre: Vector3, along: Vector3, across: Vector3, size: Vector3) -> void:
	var a := along.normalized() * size.x * 0.5
	var u := Vector3.UP * size.y * 0.5
	var c := across.normalized() * size.z * 0.5
	var q: Array[Vector3] = [centre - a - u - c, centre + a - u - c, centre + a + u - c, centre - a + u - c,
		centre - a - u + c, centre + a - u + c, centre + a + u + c, centre - a + u + c]
	for f: Array in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[f[k]])


# ---------------------------------------------------------------- houses
static func build_houses(track: TrackData, scatter: Scatter) -> Node3D:
	var root := Node3D.new()
	root.name = "Houses"
	house_spots = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var walls: Array[Color] = [Color(0.80, 0.78, 0.72), Color(0.62, 0.50, 0.38), Color(0.60, 0.66, 0.70), Color(0.74, 0.68, 0.55), Color(0.70, 0.74, 0.66), Color(0.76, 0.62, 0.52)]
	var roofs: Array[StandardMaterial3D] = []
	for c: Color in [Color(0.20, 0.17, 0.16), Color(0.42, 0.18, 0.12), Color(0.30, 0.31, 0.33), Color(0.24, 0.28, 0.22)]:
		var rm := StandardMaterial3D.new()
		rm.albedo_color = c * 1.5
		rm.roughness = 0.85
		_pattern(rm, "shingles", Vector3.ONE * 0.6, true)
		roofs.append(rm)
	var sea := float(track.info.get("sea_level", 0.0))
	var d := 500.0
	while d < track.count() * track.spacing - 300.0:
		var placed := false
		for attempt in 10:
			if placed:
				break
			var i := track.index_at(d + rng.randf_range(-150.0, 150.0))
			if track.is_bridge(i):
				continue
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var size := Vector3(rng.randf_range(8.0, 14.0), rng.randf_range(3.0, 3.8), rng.randf_range(6.0, 8.0))
			var p := track.points[i]
			var t := track.tangent(i)
			var flat := Vector3(t.x, 0, t.z).normalized()
			var right := flat.cross(Vector3.UP).normalized() * side
			var centre := p + right * rng.randf_range(24.0, 44.0)
			var lo := INF
			var hi := -INF
			for cx: float in [-0.5, 0.0, 0.5]:
				for cz: float in [-0.5, 0.0, 0.5]:
					var q := centre + flat * (cx * size.x * 1.4) + right * (cz * size.z * 1.4)
					var g := track.near.plain_at(q.x, q.z)
					lo = minf(lo, g)
					hi = maxf(hi, g)
			if hi - lo > 1.8 or absf(hi - p.y) > 5.0 or lo - sea < 8.0:
				continue
			# Keep clear of any other part of the road.
			var near := track.nearest_index(centre)
			if Vector2(track.points[near].x - centre.x, track.points[near].z - centre.z).length() < 18.0:
				continue
			var wall_mat := StandardMaterial3D.new()
			wall_mat.albedo_color = walls[rng.randi() % walls.size()]
			wall_mat.roughness = 0.9
			wall_mat.vertex_color_use_as_albedo = true   # shading under the eaves and at the ground
			if house_spots.size() % 5 < 3:
				_pattern(wall_mat, "siding", Vector3.ONE * 0.8, true)
			else:
				_pattern(wall_mat, "stucco", Vector3.ONE * 0.45, true)
			var house_xf := Transform3D(Basis.looking_at(right, Vector3.UP), Vector3(centre.x, hi, centre.z))
			root.add_child(_house(house_xf, size, wall_mat, roofs[rng.randi() % roofs.size()], rng))
			house_spots.append([house_xf, size])
			scatter.block(centre.x, centre.z, int(ceil(size.x * 0.8 / scatter.raster.res)))
			RoughGround.settle(Vector2(centre.x, centre.z), size.x * 0.5 + 7.0)
			placed = true
			if OS.get_cmdline_user_args().has("--list-houses"):
				print("HOUSE at %d m, side %d" % [i * track.spacing, side])
		d += rng.randf_range(520.0, 900.0)
	return root


## A single-storey house: concrete base, plastered walls, pitched roof with eaves, framed windows,
## a door with a step, a chimney and sometimes a side wing. The long side faces the road.
static func _house(xf: Transform3D, size: Vector3, wall_mat: Material, roof_mat: Material, rng: RandomNumberGenerator = null) -> Node3D:
	var body := StaticBody3D.new()
	body.transform = xf
	var base := RoadBuilder.concrete_material()
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.9, 0.89, 0.85)
	trim.roughness = 0.7
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(1, 1, 1)
	glass.roughness = 0.1
	glass.metallic = 0.25
	_pattern(glass, "window", Vector3(1.0 / 1.3, 1.0 / 1.1, 1.0), false)
	glass.uv1_offset = Vector3(0.5, 0.5, 0.5)
	var door := StandardMaterial3D.new()
	var doors: Array[Color] = [Color(0.35, 0.12, 0.10), Color(0.12, 0.22, 0.32), Color(0.16, 0.28, 0.18), Color(0.30, 0.22, 0.14)]
	door.albedo_color = doors[(rng.randi() if rng != null else 0) % doors.size()]
	door.roughness = 0.5
	_pattern(door, "door", Vector3(1.0 / 0.95, 1.0 / 2.05, 1.0), false)
	door.uv1_offset = Vector3(0.5, 0.5, 0.5)
	var garage := StandardMaterial3D.new()
	garage.albedo_color = Color(0.86, 0.85, 0.82)
	garage.roughness = 0.6
	_pattern(garage, "garage", Vector3.ONE * 1.6, true)
	var floor_y := 0.35
	_volume(body, Vector3.ZERO, size, floor_y, wall_mat, roof_mat, base)
	if rng != null and rng.randf() < 0.55:
		# Side wing or garage, lower and set back.
		var wing := Vector3(size.x * rng.randf_range(0.4, 0.55), size.y * 0.85, size.z * 0.7)
		var sx := -1.0 if rng.randf() < 0.5 else 1.0
		_volume(body, Vector3(sx * (size.x + wing.x) * 0.5, 0, -size.z * 0.15), wing, floor_y, wall_mat, roof_mat, base)
		_part(body, Vector3(wing.x * 0.7, wing.y * 0.72, 0.08), Vector3(sx * (size.x + wing.x) * 0.5, floor_y + wing.y * 0.36, -size.z * 0.15 + wing.z * 0.5 + 0.03), garage)
	# Front: door in the middle, windows either side. Back and ends: windows.
	var front := size.z * 0.5
	_part(body, Vector3(1.15, 2.2, 0.1), Vector3(0, floor_y + 1.1, front + 0.02), trim)
	_part(body, Vector3(0.95, 2.05, 0.08), Vector3(0, floor_y + 1.04, front + 0.06), door)
	_part(body, Vector3(2.0, floor_y, 1.2), Vector3(0, floor_y * 0.5, front + 0.6), base)
	var count := 2 if size.x > 11.0 else 1
	for k in count:
		for sx: float in [-1.0, 1.0]:
			var wx := sx * (size.x * (0.2 + 0.2 * k) + 0.3)
			_window(body, Vector3(wx, floor_y + 1.55, front), 0.0, trim, glass)
			_window(body, Vector3(wx, floor_y + 1.55, -front), PI, trim, glass)
	for sx: float in [-1.0, 1.0]:
		_window(body, Vector3(sx * size.x * 0.5, floor_y + 1.55, 0), sx * PI * 0.5, trim, glass)
	_part(body, Vector3(0.7, 1.6, 0.7), Vector3(size.x * 0.28, floor_y + size.y + size.z * 0.2, -size.z * 0.12), base)
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, size.y + 5.0, size.z)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = size.y * 0.5 - 0.5
	body.add_child(cs)
	return body


## One rectangular block of a house with its base and roof.
static func _volume(body: Node3D, at: Vector3, size: Vector3, floor_y: float, wall_mat: Material, roof_mat: Material, base: Material) -> void:
	_part(body, Vector3(size.x + 0.2, 3.0 + floor_y, size.z + 0.2), at + Vector3(0, floor_y - (3.0 + floor_y) * 0.5, 0), base)
	_walls(body, size, at + Vector3(0, floor_y, 0), wall_mat)
	var rise := size.z * 0.3
	var gable := PrismMesh.new()
	gable.size = Vector3(size.z, rise, size.x)
	var g := MeshInstance3D.new()
	g.mesh = gable
	g.material_override = wall_mat
	g.rotation.y = PI * 0.5
	g.position = at + Vector3(0, floor_y + size.y + rise * 0.5, 0)
	body.add_child(g)
	# Two roof slabs that overhang the walls all round.
	var pitch := atan2(rise, size.z * 0.5)
	var slope := Vector2(size.z * 0.5, rise).length() + 0.55
	for s: float in [-1.0, 1.0]:
		var slab := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(size.x + 0.9, 0.14, slope)
		slab.mesh = box
		slab.material_override = roof_mat
		slab.rotation.x = s * pitch
		var mid := Vector3(0, floor_y + size.y + rise * 0.5 + 0.02, s * size.z * 0.25) + Vector3(0, -sin(pitch), s * cos(pitch)) * 0.27
		slab.position = at + mid
		body.add_child(slab)


static func _window(body: Node3D, at: Vector3, yaw: float, trim: Material, glass: Material) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = yaw
	body.add_child(holder)
	_part(holder, Vector3(1.5, 1.3, 0.1), Vector3(0, 0, 0.02), trim)
	_part(holder, Vector3(1.3, 1.1, 0.08), Vector3(0, 0, 0.06), glass)
	_part(holder, Vector3(0.06, 1.1, 0.1), Vector3(0, 0, 0.07), trim)
	_part(holder, Vector3(1.7, 0.07, 0.2), Vector3(0, -0.68, 0.08), trim)


static func _part(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)

## The four walls of a block, darker just under the eaves and along the ground line.
static func _walls(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var corners := [Vector3(-hx, 0, hz), Vector3(hx, 0, hz), Vector3(hx, 0, -hz), Vector3(-hx, 0, -hz)]
	var rows := [[0.0, 0.62], [0.3, 0.95], [size.y - 0.9, 1.0], [size.y - 0.25, 0.8], [size.y, 0.5]]
	for k in 4:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[(k + 1) % 4]
		var n := (b - a).cross(Vector3.UP).normalized()
		for r in rows.size() - 1:
			var y0: float = rows[r][0]
			var y1: float = rows[r + 1][0]
			var c0 := Color(rows[r][1], rows[r][1], rows[r][1])
			var c1 := Color(rows[r + 1][1], rows[r + 1][1], rows[r + 1][1])
			for v: Array in [[a, y0, c0], [a, y1, c1], [b, y1, c1], [a, y0, c0], [b, y1, c1], [b, y0, c0]]:
				st.set_normal(n)
				st.set_color(v[2])
				st.add_vertex(v[0] + Vector3.UP * v[1])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.position = at
	parent.add_child(mi)


static var _patterns: Dictionary = {}


## Lays a generated pattern over a material. `relief` also gives it a matching bump.
static func _pattern(m: StandardMaterial3D, kind: String, scale: Vector3, relief: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not _patterns.has(kind):
		_patterns[kind] = _draw_pattern(kind)
	var pair: Array = _patterns[kind]
	m.albedo_texture = pair[0]
	m.uv1_triplanar = true
	m.uv1_scale = scale
	if relief:
		m.normal_enabled = true
		m.normal_texture = pair[1]
		m.normal_scale = 1.0


## Returns [colour texture, bump texture] for one kind of surface, drawn in code.
static func _draw_pattern(kind: String) -> Array:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var height := Image.create(n, n, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.09
	var tone := PackedFloat32Array()
	for k in 1024:
		tone.append(rng.randf())
	for y in n:
		for x in n:
			var c := Color.WHITE
			var h := 0.5
			var grain := noise.get_noise_2d(x, y) * 0.5 + 0.5
			match kind:
				"siding":     # horizontal boards that overlap, each a slightly different shade
					var board := y / 32
					var in_board := (y % 32) / 32.0
					var shade := 0.86 + 0.14 * tone[board]
					shade *= 0.9 + 0.1 * (noise.get_noise_2d(x * 0.15, y * 3.0) * 0.5 + 0.5)
					if in_board < 0.1:
						shade *= 0.45     # the shadow under the board above
					if (x + board * 97) % 256 < 2:
						shade *= 0.7      # butt joint
					c = Color(shade, shade, shade)
					h = 1.0 - in_board * 0.8 if in_board >= 0.1 else 0.0
				"stucco":
					var s := 0.84 + 0.16 * grain
					s *= 0.95 + 0.05 * tone[(x * 7 + y * 13) % 1024]
					c = Color(s, s, s)
					h = grain * 0.6 + 0.4 * tone[(x * 7 + y * 13) % 1024]
				"shingles":   # staggered rows, each shingle its own shade
					var row := y / 32
					var col := (x + (row % 2) * 16) / 32
					var in_row := (y % 32) / 32.0
					var in_col := ((x + (row % 2) * 16) % 32) / 32.0
					var s2 := 0.55 + 0.4 * tone[(row * 31 + col * 7) % 1024]
					s2 *= 0.88 + 0.12 * grain
					if in_row < 0.12 or in_col < 0.06:
						s2 *= 0.4
					c = Color(s2, s2, s2)
					h = (0.25 + in_row * 0.75) if (in_row >= 0.12 and in_col >= 0.06) else 0.0
				"garage":     # sectional door: wide panels with a groove between them
					var in_panel := (y % 64) / 64.0
					var s3 := 0.96 if in_panel > 0.08 else 0.45
					if in_panel > 0.2 and in_panel < 0.85 and (x % 128) > 10 and (x % 128) < 118:
						s3 *= 0.93    # the pressed centre of each panel
					c = Color(s3, s3, s3)
					h = 1.0 if in_panel > 0.08 else 0.0
				"door":       # six recessed panels and a handle
					var u := x / float(n)
					var v := y / float(n)
					var s4 := 1.0
					for px: float in [0.3, 0.7]:
						for py: float in [0.2, 0.5, 0.8]:
							var dx := absf(u - px)
							var dy := absf(v - py)
							if dx < 0.14 and dy < 0.115:
								s4 = 0.72 if (dx > 0.115 or dy > 0.09) else 0.88
					c = Color(s4, s4, s4)
					if Vector2(u - 0.9, (v - 0.52) * 2.0).length() < 0.035:
						c = Color(2.2, 1.9, 1.2)
				"window":     # dark room behind, curtains at the sides, a blind at the top, sky on the glass
					var u2 := x / float(n)
					var v2 := y / float(n)
					var room := Color(0.05, 0.06, 0.075).lerp(Color(0.16, 0.22, 0.3), clampf(1.0 - v2 * 1.6 + (u2 - 0.5) * 0.5, 0.0, 1.0))
					c = room
					var fold := 0.75 + 0.25 * sin(u2 * 110.0)
					var drape := 0.17 + 0.05 * sin(v2 * 9.0)
					if u2 < drape or u2 > 1.0 - drape:
						c = Color(0.62, 0.6, 0.55) * fold * 0.8
					if v2 < 0.16 or v2 > 0.84:
						c = c.lerp(Color(0.6, 0.6, 0.56) * (0.8 + 0.2 * sin(v2 * 160.0)), 0.75 if v2 < 0.16 else 0.0)
			img.set_pixel(x, y, Color(minf(c.r, 1.0), minf(c.g, 1.0), minf(c.b, 1.0)))
			height.set_pixel(x, y, Color(h, h, h))
	img.generate_mipmaps()
	height.bump_map_to_normal_map(6.0)
	height.generate_mipmaps()
	return [ImageTexture.create_from_image(img), ImageTexture.create_from_image(height)]


## No rail where another leg is close by, nor on the inside of a hairpin, where it would bunch up into a knot.
static func _has_room(track: TrackData, i: int, side: float) -> bool:
	var edge := track.width_at(i) * 0.5 + track.shoulder + track.verge
	return track.edges_at(i, side).y >= edge - 0.05 and _turn(track, i) * side * edge < 0.4


## How sharply the road turns at a point, in radians per metre: + to the right, - to the left.
static func _turn(track: TrackData, i: int) -> float:
	var k := track.steps(4.0)
	var a := track.tangent(maxi(i - k, 0))
	var b := track.tangent(mini(i + k, track.count() - 1))
	return a.cross(Vector3.UP).normalized().dot(b) / (2.0 * k * track.spacing)
