class_name Walls
extends RefCounted
## Stone walls that hold a mountain road up where the ground falls away right beside it, and the row of
## boundary stones round the inside of its hairpins. A track asks for them in its scenery block.

const FROM := 1.0               # metres the ground may lie below the verge before a wall stands there
const COPING := 0.34            # metres, width of the wall's top
const PROUD := 0.12             # metres the top stands above the verge
const BATTER := 0.10            # metres the face leans back for every metre of height
const TIGHT := 1.0 / 24.0       # radians a metre from which a bend counts as a hairpin
const STONE_EVERY := 1.65       # metres, less than a car is wide
const STONE := Vector3(0.36, 1.15, 0.32)    # a third of it is in the ground


static func _edge(track: TrackData, i: int, side: float, out: float, drop: float) -> Vector3:
	var right := track.tangent(i).cross(Vector3.UP).normalized() * side
	var hw := track.width_at(i) * 0.5
	return track.points[i] + right * out + Vector3.UP * (hw * tan(track.bank[i]) * side - drop)


## Lowest ground in the first metre and a half beyond the verge.
static func _ground(track: TrackData, i: int, side: float, out: float) -> float:
	var low := INF
	for x: float in [0.3, 0.9, 1.5]:
		var q := _edge(track, i, side, out + x, 0.0)
		low = minf(low, track.near.height_at(q.x, q.z))
	return low


## What plan(), mark() and shape() found on an earlier start with the same files: true if it is there. Then the walls'
## places are set and `shaped[0]` holds their shapes.
static func recall(track: TrackData, place: Array, shaped: Array, cover: GroundCover) -> bool:
	var known: Variant = TrackData.load_kept(place)
	if not (known is Array) or (known as Array).size() != 4:
		return false
	track.walled[0] = known[0]
	track.walled[1] = known[1]
	shaped[0] = known[2]
	if cover != null:
		cover.built = known[3]
	return true


## Decides where walls stand. Call after the ground is fitted and before the road is built.
static func plan(track: TrackData) -> void:
	var n := track.count()
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var need := PackedByteArray()
		need.resize(n)
		for i in n:
			if track.is_bridge(i) or track.joins(i, side):
				continue
			var e := track.edges_at(i, side)
			if _edge(track, i, side, e.y, track.shoulder_drop + track.verge_drop).y - _ground(track, i, side, e.y) > FROM:
				need[i] = 1
		# Close short gaps, then leave out what is too short to be a wall.
		_close(track, need, track.steps(9.0), side)
		var i := 0
		while i < n:
			var j := i
			while j < n and need[j] == need[i]:
				j += 1
			if need[i] == 1 and j - i < track.steps(5.0):
				for q in range(i, j):
					need[q] = 0
			i = j
		track.walled[k] = need


static func _close(track: TrackData, need: PackedByteArray, most: int, side: float) -> void:
	var last := -1
	for i in need.size():
		if need[i] == 1:
			if last >= 0 and i - last > 1 and i - last <= most:
				for q in range(last + 1, i):
					if not track.is_bridge(q) and not track.joins(q, side):
						need[q] = 1
			last = i


## Tells the plants where the walls are.
static func mark(track: TrackData, cover: GroundCover) -> void:
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var need: PackedByteArray = track.walled[k]
		for i in need.size():
			if need[i] == 1:
				var e := track.edges_at(i, side)
				for x: float in [-0.3, 0.4, 1.1]:
					var q := _edge(track, i, side, e.y + x, 0.0)
					cover.built[Vector2i(floori(q.x), floori(q.z))] = true


static func build(shaped: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Walls"
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = Tex.get_tex("broken_wall_diff")
	mat.albedo_color = Color(1.0, 1.02, 1.04)
	mat.normal_enabled = true
	mat.normal_texture = Tex.get_tex("broken_wall_nor")
	mat.normal_scale = 0.5            # at full strength a low sun lights the joints of a wall in the shade
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	SnowCaps.on(mat)
	for piece: Array in shaped:
		var body := _solid(piece[0], piece[1], mat)
		if piece[2]:
			body.add_to_group("hairpin_stones")
		root.add_child(body)
	return root


## The shapes of all walls and rows of stones, as [mesh arrays, what cars hit, whether they are stones]. Reads
## the track and the fitted ground only, so it can be done on a worker thread. Call after plan().
static func shape(track: TrackData) -> Array:
	var out := []
	for k in 2:
		var need: PackedByteArray = track.walled[k]
		var i := 0
		while i < need.size():
			if need[i] == 0:
				i += 1
				continue
			var j := i
			while j + 1 < need.size() and need[j + 1] == 1 and j - i < 120:
				j += 1
			out.append(_run(track, i, mini(j + 1, need.size() - 1), -1.0 if k == 0 else 1.0))
			i = j + 1
	if track.scenery("hairpin_stones", false):
		_stones(track, out)
	return out


static func _run(track: TrackData, i0: int, i1: int, side: float) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var drop := track.shoulder_drop + track.verge_drop
	var prev: Array = []
	for i in range(i0, i1 + 1):
		var e := track.edges_at(i, side)
		var inner := _edge(track, i, side, e.y - 0.06, drop)
		var out := (_edge(track, i, side, e.y + 1.0, drop) - _edge(track, i, side, e.y, drop)).normalized()
		var foot := minf(_ground(track, i, side, e.y), inner.y - 0.3) - 0.5
		# The top steps a little from stone to stone, and the ends run down into the bank.
		var top := inner + Vector3.UP * (PROUD + 0.03 * sin(i * 2.1) - (0.25 if i == i0 or i == i1 else 0.0))
		var lip := top + out * COPING
		var height := lip.y - foot
		var base := Vector3(lip.x, foot, lip.z) + out * height * BATTER
		var row := [inner - Vector3.UP * 0.4, top, lip, base]
		var u := i * track.spacing / 3.0
		var vs := [0.0, 0.17, 0.29, 0.29 + height / 3.0]
		if not prev.is_empty():
			for q in 3:
				var tint := Color(1.18, 1.18, 1.16) if q == 1 else Color.WHITE
				var a: Vector3 = prev[0][q]
				var b: Vector3 = row[q]
				var c: Vector3 = row[q + 1]
				var d: Vector3 = prev[0][q + 1]
				var pv: Array = prev[2]
				var n := (b - a).cross(d - a).normalized() * (-1.0 if side > 0.0 else 1.0)
				if n.dot(out if q == 2 else (Vector3.UP if q == 1 else -out)) < 0.0:
					n = -n
				for v: Array in [[a, prev[1], pv[q]], [b, u, vs[q]], [c, u, vs[q + 1]], [a, prev[1], pv[q]], [c, u, vs[q + 1]], [d, prev[1], pv[q + 1]]]:
					st.set_color(tint)
					st.set_normal(n)
					st.set_uv(Vector2(v[1], v[2]))
					st.add_vertex(v[0])
				faces.append_array([a, b, c, a, c, d])
		prev = [row, u, vs]
	st.generate_tangents()
	return [st.commit_to_arrays(), faces, false]


static func _solid(arrays: Array, faces: PackedVector3Array, mat: Material) -> StaticBody3D:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	var body := StaticBody3D.new()
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.collision_layer = 1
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


## Which side of a hairpin is its inside at a point: -1, 1, or 0 where there is none.
static func inside_of(track: TrackData, i: int) -> float:
	var turn := Roadside._turn(track, i)
	return signf(turn) if absf(turn) > TIGHT else 0.0


static func _stones(track: TrackData, out: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	for side: float in [-1.0, 1.0]:
		var need := PackedByteArray()
		need.resize(track.count())
		var grow := track.steps(10.0)
		for i in track.count():
			if inside_of(track, i) == side:
				for q in range(maxi(i - grow, 0), mini(i + grow + 1, track.count())):
					if not track.is_bridge(q) and not track.joins(q, side):
						need[q] = 1
		_close(track, need, track.steps(12.0), side)
		var i := 0
		while i < need.size():
			if need[i] == 0:
				i += 1
				continue
			var j := i
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var faces := PackedVector3Array()
			var last := Vector3(INF, 0, 0)
			while j < need.size() and need[j] == 1:
				var e := track.edges_at(j, side)
				var at := _edge(track, j, side, minf(e.x + 0.35, e.y - 0.1), track.shoulder_drop + 0.12)
				if last.x == INF:
					last = at
					_stone(st, faces, at, track.tangent(j), rng)
				while at.distance_to(last) >= STONE_EVERY:
					last = last.move_toward(at, STONE_EVERY)
					_stone(st, faces, last, track.tangent(j), rng)
				if (j + 1 == need.size() or need[j + 1] == 0) and at.distance_to(last) > 0.6:
					_stone(st, faces, at, track.tangent(j), rng)      # none missing beside a bridge
				j += 1
			st.generate_tangents()
			out.append([st.commit_to_arrays(), faces, true])
			i = j


## One roughly hewn stone, narrower at the top.
static func _stone(st: SurfaceTool, faces: PackedVector3Array, at: Vector3, along: Vector3, rng: RandomNumberGenerator) -> void:
	var yaw := atan2(along.x, along.z) + rng.randf_range(-0.15, 0.15)
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, rng.randf_range(-0.05, 0.05))
	var size := STONE * rng.randf_range(0.9, 1.12)
	var foot := at - Vector3.UP * size.y * 0.34
	var corners: Array[Vector3] = []
	for y: float in [0.0, 0.86, 1.0]:
		var w := [1.0, 0.86, 0.60][int(y > 0.5) + int(y > 0.9)] as float
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			corners.append(foot + b * Vector3(q.x * size.x * 0.5 * w, y * size.y, q.y * size.z * 0.5 * w))
	var tint := Color(1.25, 1.25, 1.22) * rng.randf_range(0.85, 1.1)
	var du := rng.randf()
	var quads: Array = [[8, 9, 10, 11]]
	for ring in 2:
		for s in 4:
			quads.append([ring * 4 + s, ring * 4 + (s + 1) % 4, ring * 4 + 4 + (s + 1) % 4, ring * 4 + 4 + s])
	for q: Array in quads:
		var n := (corners[q[1]] - corners[q[0]]).cross(corners[q[2]] - corners[q[0]]).normalized()
		var mid := (corners[q[0]] + corners[q[2]]) * 0.5
		if n.dot(mid - (foot + Vector3.UP * size.y * 0.5)) < 0.0:
			n = -n
		var uv := [Vector2(du, 0.10), Vector2(du + 0.1, 0.10), Vector2(du + 0.1, 0.0), Vector2(du, 0.0)]
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.set_color(tint)
			st.set_normal(n)
			st.set_uv(uv[k])
			st.add_vertex(corners[q[k]])
			faces.append(corners[q[k]])
