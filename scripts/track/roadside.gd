class_name Roadside
extends RefCounted
## Things beside the road: guard rails wherever the ground falls away, and a few simple houses on
## flat spots. Both are generated from the track and terrain, the same on every run.

static var house_spots: Array = []   # [transform, size] of every house, for things placed around them

const RAIL_INSET := 0.5   # metres in from the outer edge of the verge, so the whole verge stays drivable


# ---------------------------------------------------------------- guard rails
static func build_rails(track: TrackData) -> Node3D:
	var root := Node3D.new()
	root.name = "Rails"
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.66, 0.67, 0.67)   # weathered galvanised steel
	steel.metallic = 0.35
	steel.roughness = 0.5
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var n := track.count()
	var hw := track.road_width * 0.5
	var lat := hw + RoadBuilder.SHOULDER_WIDTH + RoadBuilder.VERGE_WIDTH - RAIL_INSET
	var edge := hw + RoadBuilder.SHOULDER_WIDTH + RoadBuilder.VERGE_WIDTH
	for side: float in [-1.0, 1.0]:
		var need := PackedByteArray()
		need.resize(n)
		for i in n:
			if track.is_bridge(i):
				continue
			var p := track.points[i]
			var right := track.tangent(i).cross(Vector3.UP).normalized() * side
			var a := p + right * (edge + 5.0)
			var b := p + right * (edge + 14.0)
			if p.y - track.near.height_at(a.x, a.z) > 3.0 or p.y - track.near.height_at(b.x, b.z) > 7.0:
				need[i] = 1
		# Close small gaps, then drop runs too short to be worth a rail.
		var wide := need.duplicate()
		for i in n:
			if need[i] == 1:
				for k in range(maxi(i - 6, 0), mini(i + 7, n)):
					if not track.is_bridge(k):
						wide[k] = 1
		var i := 0
		while i < n:
			if wide[i] == 0:
				i += 1
				continue
			var j := i
			while j + 1 < n and wide[j + 1] == 1:
				j += 1
			if j - i >= 12:
				root.add_child(_rail_run(track, i, j, side, lat, steel))
			i = j + 1
	return root


# W-beam cross-section as (metres up, metres bulging towards the road).
const BEAM := [[0.44, 0.0], [0.455, 0.035], [0.49, 0.075], [0.535, 0.075], [0.575, 0.03], [0.595, 0.015],
	[0.615, 0.03], [0.655, 0.075], [0.70, 0.075], [0.735, 0.035], [0.75, 0.0]]
const FLARE := [0.9, 0.4, 0.1]   # the ends swing away from the road


static func _rail_run(track: TrackData, i0: int, i1: int, side: float, lat: float, mat: Material) -> Node3D:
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
		var tilt := Vector3.UP * (track.road_width * 0.5 * tan(track.bank[i])) * side
		var from_end := mini(i - i0, i1 - i)
		var flare: float = FLARE[from_end] if from_end < FLARE.size() else 0.0
		var base := p + right * (lat + flare) + tilt - Vector3.UP * (RoadBuilder.SHOULDER_DROP + RoadBuilder.VERGE_DROP * (1.0 - RAIL_INSET / RoadBuilder.VERGE_WIDTH))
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
		if (i - i0) % 2 == 0 or i == i1:
			# Steel post set in the ground behind the beam, with a spacer block between them.
			_box(posts, base + right * 0.13 + Vector3.UP * 0.01, t, right, Vector3(0.09, 1.42, 0.14))
			_box(posts, base + right * 0.035 + Vector3.UP * 0.595, t, right, Vector3(0.12, 0.30, 0.07))
		prev = base
		prev_right = right
	beam.index()
	beam.generate_normals()
	var mesh := beam.commit()
	mesh.surface_set_material(0, mat)
	posts.generate_normals()
	posts.commit(mesh)
	mesh.surface_set_material(1, mat)
	var body := StaticBody3D.new()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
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
		rm.albedo_color = c
		rm.roughness = 0.8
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
					var g := track.near.height_at(q.x, q.z)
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
			var house_xf := Transform3D(Basis.looking_at(right, Vector3.UP), Vector3(centre.x, hi, centre.z))
			root.add_child(_house(house_xf, size, wall_mat, roofs[rng.randi() % roofs.size()], rng))
			house_spots.append([house_xf, size])
			scatter.block(centre.x, centre.z, int(ceil(size.x * 0.8 / scatter.raster.res)))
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
	glass.albedo_color = Color(0.05, 0.07, 0.09)
	glass.roughness = 0.08
	glass.metallic = 0.4
	var door := StandardMaterial3D.new()
	var doors: Array[Color] = [Color(0.35, 0.12, 0.10), Color(0.12, 0.22, 0.32), Color(0.16, 0.28, 0.18), Color(0.30, 0.22, 0.14)]
	door.albedo_color = doors[(rng.randi() if rng != null else 0) % doors.size()]
	door.roughness = 0.5
	var floor_y := 0.35
	_volume(body, Vector3.ZERO, size, floor_y, wall_mat, roof_mat, base)
	if rng != null and rng.randf() < 0.55:
		# Side wing or garage, lower and set back.
		var wing := Vector3(size.x * rng.randf_range(0.4, 0.55), size.y * 0.85, size.z * 0.7)
		var sx := -1.0 if rng.randf() < 0.5 else 1.0
		_volume(body, Vector3(sx * (size.x + wing.x) * 0.5, 0, -size.z * 0.15), wing, floor_y, wall_mat, roof_mat, base)
		_part(body, Vector3(wing.x * 0.7, wing.y * 0.72, 0.08), Vector3(sx * (size.x + wing.x) * 0.5, floor_y + wing.y * 0.36, -size.z * 0.15 + wing.z * 0.5 + 0.03), trim)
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
	_part(body, size, at + Vector3(0, floor_y + size.y * 0.5, 0), wall_mat)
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