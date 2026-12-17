class_name Roadside
extends RefCounted
## Things beside the road: guard rails wherever the ground falls away, and a few simple houses on
## flat spots. Both are generated from the track and terrain, the same on every run.

const RAIL_INSET := 0.5   # metres in from the outer edge of the verge, so the whole verge stays drivable


# ---------------------------------------------------------------- guard rails
static func build_rails(track: TrackData) -> Node3D:
	var root := Node3D.new()
	root.name = "Rails"
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.62, 0.64, 0.66)
	steel.metallic = 0.85
	steel.roughness = 0.42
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


static func _rail_run(track: TrackData, i0: int, i1: int, side: float, lat: float, mat: Material) -> Node3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var prev := Vector3.ZERO
	for i in range(i0, i1 + 1):
		var p := track.points[i]
		var t := track.tangent(i)
		var right := t.cross(Vector3.UP).normalized() * side
		var tilt := Vector3.UP * (track.road_width * 0.5 * tan(track.bank[i])) * side
		var base := p + right * lat + tilt - Vector3.UP * (RoadBuilder.SHOULDER_DROP + RoadBuilder.VERGE_DROP * (1.0 - RAIL_INSET / RoadBuilder.VERGE_WIDTH))
		if i > i0:
			# W-beam: three faces folded like the real section.
			var prof := [[0.44, 0.0], [0.52, -0.05], [0.66, -0.05], [0.74, 0.0]]
			for k in 3:
				var a0 := prev + Vector3.UP * float(prof[k][0])
				var a1 := prev + Vector3.UP * float(prof[k + 1][0])
				var b0 := base + Vector3.UP * float(prof[k][0])
				var b1 := base + Vector3.UP * float(prof[k + 1][0])
				var o0 := right * float(prof[k][1])
				var o1 := right * float(prof[k + 1][1])
				for v: Vector3 in [a0 + o0, b0 + o0, b1 + o1, a0 + o0, b1 + o1, a1 + o1]:
					st.add_vertex(v)
			var up := Vector3.UP * 0.95
			var low := Vector3.UP * 0.35
			faces.append_array([prev - low, base - low, base + up, prev - low, base + up, prev + up])
		if (i - i0) % 2 == 0:
			# Post: two crossed strips.
			var back := base + right * 0.06
			for axis: Vector3 in [t * 0.07, right * 0.07]:
				for v: Vector3 in [back - axis, back + axis, back + axis + Vector3.UP * 0.72,
						back - axis, back + axis + Vector3.UP * 0.72, back - axis + Vector3.UP * 0.72]:
					st.add_vertex(v)
		prev = base
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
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


# ---------------------------------------------------------------- houses
static func build_houses(track: TrackData, scatter: Scatter) -> Node3D:
	var root := Node3D.new()
	root.name = "Houses"
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var walls: Array[Color] = [Color(0.86, 0.84, 0.78), Color(0.55, 0.42, 0.30), Color(0.62, 0.68, 0.72), Color(0.78, 0.72, 0.60)]
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.20, 0.17, 0.16)
	roof_mat.roughness = 0.85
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
			root.add_child(_house(Transform3D(Basis.looking_at(right, Vector3.UP), Vector3(centre.x, hi, centre.z)), size, wall_mat, roof_mat))
			scatter.block(centre.x, centre.z, int(ceil(size.x * 0.8 / scatter.raster.res)))
			placed = true
		d += rng.randf_range(520.0, 900.0)
	return root


## A box with a pitched roof. The long side faces the road.
static func _house(xf: Transform3D, size: Vector3, wall_mat: Material, roof_mat: Material) -> Node3D:
	var body := StaticBody3D.new()
	body.transform = xf
	var sink := 2.0
	var box := BoxMesh.new()
	box.size = Vector3(size.x, size.y + sink, size.z)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = wall_mat
	mi.position.y = (size.y - sink) * 0.5
	body.add_child(mi)
	var prism := PrismMesh.new()
	prism.size = Vector3(size.z + 0.8, size.z * 0.32, size.x + 0.8)
	var roof := MeshInstance3D.new()
	roof.mesh = prism
	roof.material_override = roof_mat
	roof.rotation.y = PI * 0.5
	roof.position.y = size.y + prism.size.y * 0.5
	body.add_child(roof)
	# Door and two windows facing the road (-Z of the house looks away from the road).
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.05, 0.06, 0.08)
	dark.roughness = 0.15
	dark.metallic = 0.3
	for part: Array in [[Vector3(-size.x * 0.28, 1.6, 0), Vector2(1.6, 1.1)], [Vector3(size.x * 0.28, 1.6, 0), Vector2(1.6, 1.1)],
			[Vector3(0, 1.05, 0), Vector2(1.0, 2.1)]]:
		var quad := QuadMesh.new()
		quad.size = part[1]
		var w := MeshInstance3D.new()
		w.mesh = quad
		w.material_override = dark
		w.position = Vector3(part[0].x, part[0].y, size.z * 0.5 + 0.02)
		body.add_child(w)
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, size.y + sink + 2.0, size.z)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = (size.y - sink + 2.0) * 0.5
	body.add_child(cs)
	return body
