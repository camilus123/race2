class_name RoadBuilder
extends RefCounted
## Turns the centreline into road meshes with collision, in sections so they cull well.

const LAP := 0.05                # metres that the solid road of a section reaches into the next one
const SECTION_POINTS := 100
const FIT_CLEARANCE := 0.3    # the ground is kept at least this far below the road's edges
# Concrete barrier on bridges, as (metres out from the deck edge, metres up).
const BARRIER := [[0.0, 0.0], [0.05, 0.09], [0.19, 0.34], [0.25, 0.86], [0.45, 0.86], [0.50, -0.3]]


## Lowers the terrain where it would poke up through the shoulder or verge. The ground data only
## has a point every few metres, so without this it cuts the verge edge into a zigzag.
static func fit_terrain(track: TrackData) -> void:
	if track.stacked:
		_fit_by_leg(track)
		return
	var r := track.near
	var hw := track.road_width * 0.5
	var edge := hw + track.shoulder + track.verge
	var reach := edge + 26.0
	for i in track.count():
		if track.is_bridge(i):
			continue
		var p := track.points[i]
		var right := track.tangent(i).cross(Vector3.UP).normalized()
		var bank := tan(track.bank[i])
		var s := -reach
		while s <= reach:
			var a := absf(s)
			var drop := 0.0
			if a > edge:
				# Beyond the verge the ground may rise again, gently at first and then steeply, so a
				# hillside is cut back into a bank instead of a wall.
				var x := a - edge
				drop = track.shoulder_drop + track.verge_drop - x * 0.3 - x * x * 0.07
			elif a > hw + track.shoulder:
				drop = track.shoulder_drop + track.verge_drop * (a - hw - track.shoulder) / track.verge
			elif a > hw:
				drop = track.shoulder_drop * (a - hw) / track.shoulder
			var q := p + right * s
			var cap := p.y + clampf(s, -hw, hw) * bank - drop - FIT_CLEARANCE
			var c := int(floor((q.x - r.x) / r.res))
			var w := int(floor((q.z - r.z) / r.res))
			r.lower_to(w, c, cap)
			r.lower_to(w, c + 1, cap)
			r.lower_to(w + 1, c, cap)
			r.lower_to(w + 1, c + 1, cap)
			s += 1.0 if a < edge + 2.0 else 2.0


## The same where legs of the road lie above each other: every piece of ground goes with the leg it
## is beside, so the lower leg does not dig the bank away under the upper one. The numbers come from
## the track's "fit" block: how far below the road's edges the ground is kept, and how steeply it may
## rise beyond them.
static func _fit_by_leg(track: TrackData) -> void:
	var r := track.near
	var f: Dictionary = track.info.get("fit", {})
	var clearance := float(f.get("clearance", FIT_CLEARANCE))
	var rise := float(f.get("rise", 0.3))
	var curve := float(f.get("curve", 0.07))
	var beyond := float(f.get("reach", 26.0))
	var owner := PackedInt32Array()
	owner.resize(r.rows * r.cols)
	owner.fill(-1)
	var apart := PackedFloat32Array()
	apart.resize(r.rows * r.cols)
	apart.fill(INF)
	var touched := PackedInt32Array()
	for i in range(0, track.count(), 2):
		var p := track.points[i]
		var hw := track.width_at(i) * 0.5
		var reach := hw + track.shoulder + track.verge + beyond
		var c0 := maxi(int(ceil((p.x - reach - r.x) / r.res)), 0)
		var c1 := mini(int(floor((p.x + reach - r.x) / r.res)), r.cols - 1)
		for row in range(maxi(int(ceil((p.z - reach - r.z) / r.res)), 0), mini(int(floor((p.z + reach - r.z) / r.res)), r.rows - 1) + 1):
			var dz := r.z + row * r.res - p.z
			var k := row * r.cols + c0
			var x := r.x + c0 * r.res - p.x
			for col in range(c0, c1 + 1):
				var d := x * x + dz * dz
				if d < apart[k]:
					if owner[k] < 0:
						touched.append(k)
					apart[k] = d
					owner[k] = i
				k += 1
				x += r.res
	# A corner of the ground shapes everything up to its neighbours, so it is held down to the lowest
	# the road's own cross-section gets within that reach.
	var half := r.res * 0.75
	for k in touched:
		var i := owner[k]
		if track.is_bridge(i):
			continue
		var p := track.points[i]
		var right := track.tangent(i).cross(Vector3.UP).normalized()
		var row := k / r.cols
		var col := k % r.cols
		var s := (r.x + col * r.res - p.x) * right.x + (r.z + row * r.res - p.z) * right.z
		# Off the end of a leg's normal, as round the outside of a hairpin, the true distance counts.
		s = sqrt(apart[k]) * (1.0 if s >= 0.0 else -1.0)
		var hw := track.width_at(i) * 0.5
		var tilt := tan(track.bank[i])
		var cap := INF
		for at: float in [s - half, s, s + half]:
			var side := 1.0 if at >= 0.0 else -1.0
			var e := track.edges_at(i, side)
			var a := absf(at)
			var y := p.y + clampf(at, -hw, hw) * tilt
			if a > e.y:
				var x := a - e.y
				y += x * rise + x * x * curve - track.shoulder_drop - track.verge_drop
			elif a > e.x:
				y -= track.shoulder_drop + track.verge_drop * (a - e.x) / maxf(e.y - e.x, 0.01)
			elif a > hw:
				y -= track.shoulder_drop * (a - hw) / maxf(e.x - hw, 0.01)
			cap = minf(cap, y)
		r.lower_to(row, col, cap - clearance)


static func concrete_material(snow_level := 0.40) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.74, 0.73, 0.70)
	m.albedo_texture = Tex.get_tex("concrete_wall_008_diff")
	m.normal_enabled = true
	m.normal_texture = Tex.get_tex("concrete_wall_008_nor")
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.3, 0.3, 0.3)
	m.roughness = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	SnowCaps.on(m, snow_level)
	return m


static var road_material: ShaderMaterial    # the last road built, for the mirror reflections


static func build(track: TrackData, cover: GroundCover = null) -> Node3D:
	var root := Node3D.new()
	root.name = "Road"
	var road_mat := ShaderMaterial.new()
	road_material = road_mat
	var street := StreetGround.used(track)
	road_mat.shader = load("res://shaders/road_street.gdshader" if street else ("res://shaders/road_alpine.gdshader" if cover != null else "res://shaders/road.gdshader"))
	road_mat.set_shader_parameter("road_width", track.road_width)
	var own_widths := not track.widths.is_empty()
	road_mat.set_shader_parameter("own_widths", own_widths)
	var paint: Dictionary = track.info.get("paint", {})
	var centre_line := 1.0 if paint.get("centre", true) else 0.0
	Tex.bind(road_mat, {"gravel_d": "gravel_floor_02_diff", "gravel_n": "gravel_floor_02_nor"})
	if not street:
		Tex.bind(road_mat, {"asphalt_d": "asphalt_02_diff", "asphalt_n": "asphalt_02_nor", "asphalt_r": "asphalt_02_rough"})
	if street:
		StreetGround.bind_road(road_mat, track)
	elif cover != null:
		cover.bind(road_mat)
	else:
		Tex.bind(road_mat, {"grass_d": "sparse_grass_diff", "macro_d": "aerial_grass_rock_diff"})
	if cover == null:
		CloseLook.bind_road(road_mat, street)
	var wall_mat := concrete_material(0.60 if street else 0.40)       # steeper in a city: none on the slanting foot of a parapet

	# The sections are worked out side by side on worker threads and put together here.
	var n := track.count()
	var starts: Array[int] = []
	var first := 0
	while first < n - 1:
		starts.append(first)
		first = mini(first + SECTION_POINTS, n - 1)
	var made: Array = []
	made.resize(starts.size())
	var lock := Mutex.new()
	var job := WorkerThreadPool.add_group_task(func(k: int) -> void:
		var section := _section(track, starts[k], mini(starts[k] + SECTION_POINTS, n - 1), own_widths, paint, centre_line, street)
		lock.lock()
		made[k] = section
		lock.unlock(), starts.size(), 6, true)
	WorkerThreadPool.wait_for_group_task_completion(job)
	for section: Array in made:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, section[0])
		mesh.surface_set_material(0, road_mat)
		if not (section[1] as Array).is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, section[1])
			mesh.surface_set_material(1, wall_mat)
		var body := StaticBody3D.new()
		body.collision_layer = 1 | Breakables.GROUND
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(section[2])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)
	for b: Array in track.bridges:
		if track.info.get("bridge_posts", false):
			_bridge_posts(track, root, wall_mat, track.index_at(float(b[0])), track.index_at(float(b[1])))
		_bridge_structure(track, root, float(b[0]), float(b[1]))
	return root


## How many columns the lanes are drawn with. In a tight bend the outer edge is far longer than the inner one, and in a
## piece of road made of just two triangles all that is painted on it would jump at the seam between them.
static func _columns(track: TrackData, start: int, end: int) -> int:
	var most := 0.0                  # how far apart that seam is torn along the road, in metres
	for i in range(start, end):
		most = maxf(most, track.tangent(i).angle_to(track.tangent(i + 1)) * track.width_at(i) * 0.25)
	return clampi(ceili(most / 0.02), 1, 16)


## One section of the road: arrays of its surface, of the walls of bridges in it, and what cars drive on.
static func _section(track: TrackData, start: int, end: int, own_widths: bool, paint: Dictionary, centre_line: float, street := false) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	if street:                   # sharp edges: rounded ones let snow run down the sides in teeth
		walls.set_smooth_group(-1)
	var wall_count := 0
	var faces := PackedVector3Array()
	var prev: Array = []
	var prev_right := Vector3.ZERO
	var lanes := _columns(track, start, end)
	var wide_row := 7 + lanes
	for i in range(start, end + 1):
		var p := track.points[i]
		var t := track.tangent(i)
		var right := t.cross(Vector3.UP).normalized()
		var hw := track.width_at(i) * 0.5
		var tilt := hw * tan(track.bank[i])
		var l := p - right * hw - Vector3.UP * tilt
		var r := p + right * hw + Vector3.UP * tilt
		var bridge := track.is_bridge(i)
		var sw := 0.6 if bridge else track.shoulder
		var drop := 0.0 if bridge else track.shoulder_drop
		var vw := 0.01 if bridge else track.verge
		var vd := 0.0 if bridge else track.verge_drop
		var kw := 0.01 if bridge else track.skirt
		var kd := 0.0 if bridge else track.skirt_drop
		var v := i * track.spacing
		var row: Array
		if own_widths:
			var el := track.edges_at(i, -1.0) if not bridge else Vector3(hw + sw, hw + sw + vw, hw + sw + vw + kw)
			var er := track.edges_at(i, 1.0) if not bridge else el
			var sl := l - right * (el.x - hw) - Vector3.UP * drop
			var sr := r + right * (er.x - hw) - Vector3.UP * drop
			var vl := l - right * (el.y - hw) - Vector3.UP * (drop + vd)
			var vr := r + right * (er.y - hw) - Vector3.UP * (drop + vd)
			row = [l - right * (el.z - hw) - Vector3.UP * (drop + vd + kd), vl, sl, l, r, sr, vr, r + right * (er.z - hw) - Vector3.UP * (drop + vd + kd)]
			# UV.x in metres here, UV2 the road's width and how far the verge has folded down.
			# Colour: red cobbles, green edge lines, blue centre line.
			var w := hw * 2.0
			var us := [-el.z, -el.y, -el.x, 0.0, w, er.x + hw, er.y + hw, er.z + hw]
			us[0] += hw
			us[1] += hw
			us[2] += hw
			var fold := [1.0, 0.75, 0.0, 0.0, 0.0, 0.0, 0.75, 1.0]
			var marks := Color(1.0 if track.surface_at(i) == "sett" else 0.0, 1.0 if _painted(paint, v) else 0.0, centre_line)
			for k in 8:
				st.set_color(marks)
				st.set_uv(Vector2(us[k], v))
				st.set_uv2(Vector2(w, fold[k]))
				st.add_vertex(row[k])
				if k == 3:
					for c in range(1, lanes):
						var over := float(c) / lanes
						st.set_color(marks)
						st.set_uv(Vector2(w * over, v))
						st.set_uv2(Vector2(w, 0.0))
						st.add_vertex(l.lerp(r, over))
		else:
			var sl := l - right * sw - Vector3.UP * drop
			var sr := r + right * sw - Vector3.UP * drop
			var vl := sl - right * vw - Vector3.UP * vd
			var vr := sr + right * vw - Vector3.UP * vd
			row = [vl - right * kw - Vector3.UP * kd, vl, sl, l, r, sr, vr, vr + right * kw - Vector3.UP * kd]
			var us := [-1.05, -0.9, -0.3, 0.0, 1.0, 1.3, 1.9, 2.05]
			for k in 8:
				st.set_uv(Vector2(us[k], v))
				st.add_vertex(row[k])
				if k == 3:
					for c in range(1, lanes):
						st.set_uv(Vector2(float(c) / lanes, v))
						st.add_vertex(l.lerp(r, float(c) / lanes))
		if i > start:
			var base := (i - start - 1) * wide_row
			for k in wide_row - 1:
				var a := base + k
				var b := base + k + wide_row
				st.add_index(a); st.add_index(b); st.add_index(b + 1)
				st.add_index(a); st.add_index(b + 1); st.add_index(a + 1)
			for k in 7:
				faces.append_array([prev[k], row[k], row[k + 1], prev[k], row[k + 1], prev[k + 1]])
				# Sections that only touch leave a gap just there that a wheel's ray can fall through.
				for lap: Array in ([[prev, row]] if street and i == start + 1 else []) + ([[row, prev]] if street and i == end else []):
					var a0: Vector3 = lap[0][k]
					var a1: Vector3 = lap[0][k + 1]
					var o0 := a0 + (a0 - (lap[1][k] as Vector3)).normalized() * LAP
					var o1 := a1 + (a1 - (lap[1][k + 1] as Vector3)).normalized() * LAP
					faces.append_array([a0, o0, o1, a0, o1, a1])
			if bridge:
				for side: int in [2, 5]:
					var a0: Vector3 = prev[side]
					var a1: Vector3 = row[side]
					var out0: Vector3 = prev_right * (-1.0 if side == 2 else 1.0)
					var out1: Vector3 = right * (-1.0 if side == 2 else 1.0)
					for k in BARRIER.size() - 1:
						var b0: Array = BARRIER[k]
						var b1: Array = BARRIER[k + 1]
						var q0: Vector3 = a0 + out0 * float(b0[0]) + Vector3.UP * float(b0[1])
						var q1: Vector3 = a1 + out1 * float(b0[0]) + Vector3.UP * float(b0[1])
						var q2: Vector3 = a1 + out1 * float(b1[0]) + Vector3.UP * float(b1[1])
						var q3: Vector3 = a0 + out0 * float(b1[0]) + Vector3.UP * float(b1[1])
						for q: Vector3 in [q0, q1, q2, q0, q2, q3]:
							walls.add_vertex(q)
					# Collision: two tall sheets, so a fast or tilted car cannot get through or over.
					for off: float in [0.04, 0.3]:
						var c0: Vector3 = a0 + out0 * off
						var c1: Vector3 = a1 + out1 * off
						var up := Vector3.UP * 1.7
						faces.append_array([c0, c1, c1 + up, c0, c1 + up, c0 + up])
					wall_count += 1
		prev = row
		prev_right = right
	st.generate_normals()
	st.generate_tangents()
	var bridge_walls := []
	if wall_count > 0:
		walls.generate_normals()
		bridge_walls = walls.commit_to_arrays()
	return [st.commit_to_arrays(), bridge_walls, faces]


## A square post at each end of a bridge's walls, so that one does not look into them from their ends.
static func _bridge_posts(track: TrackData, root: Node3D, mat: Material, i0: int, i1: int) -> void:
	while i0 < i1 and not track.is_bridge(i0):
		i0 += 1
	while i1 > i0 and not track.is_bridge(i1):
		i1 -= 1
	for i: int in [maxi(i0 - 1, 0), i1]:
		var t := track.tangent(i)
		var right := t.cross(Vector3.UP).normalized()
		for side: float in [-1.0, 1.0]:
			var hw := track.width_at(i) * 0.5
			var foot := track.points[i] + right * side * (hw + 0.6 + 0.27) + Vector3.UP * side * hw * tan(track.bank[i])
			for part: Array in [[Vector3(0.66, 2.3, 0.80), -0.17], [Vector3(0.78, 0.10, 0.92), 1.03]]:
				var box := BoxMesh.new()
				box.size = part[0]
				var mi := MeshInstance3D.new()
				mi.mesh = box
				mi.material_override = mat
				mi.visibility_range_end = 500.0
				mi.transform = Transform3D(Basis.looking_at(Vector3(t.x, 0.0, t.z), Vector3.UP), foot + Vector3.UP * float(part[1]))
				root.add_child(mi)


## Whether there are lines along the road's edges at a distance along it.
static func _painted(paint: Dictionary, d: float) -> bool:
	var where: Variant = paint.get("edges", true)
	if where is Array:
		for part: Array in where:
			if d >= float(part[0]) and d <= float(part[1]):
				return true
		return false
	return bool(where)


## Deck slab and piers so a bridge is not a floating ribbon. Simple concrete for now.
static func _bridge_structure(track: TrackData, root: Node3D, d0: float, d1: float) -> void:
	const DECK := 1.3
	const PIER_EVERY := 34.0
	var mat := concrete_material()
	var i0 := track.index_at(d0)
	var i1 := track.index_at(d1)
	var half := track.width_at((i0 + i1) / 2) * 0.5 + 0.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev: Array = []
	for i in range(i0, i1 + 1):
		var p := track.points[i]
		var right := track.tangent(i).cross(Vector3.UP).normalized()
		var out := track.width_at(i) * 0.5 + 0.6
		var tilt := Vector3.UP * (track.width_at(i) * 0.5 * tan(track.bank[i]))
		var tl := p - right * out - tilt
		var tr := p + right * out + tilt
		var row := [tl, tl - Vector3.UP * DECK, tr - Vector3.UP * DECK, tr]
		if not prev.is_empty():
			for k in 3:
				for q: Vector3 in [prev[k], row[k], row[k + 1], prev[k], row[k + 1], prev[k + 1]]:
					st.add_vertex(q)
		prev = row
	st.generate_normals()
	var deck := MeshInstance3D.new()
	deck.mesh = st.commit()
	deck.material_override = mat
	root.add_child(deck)

	var span := (i1 - i0) * track.spacing
	if span < float(track.info.get("pier_from_m", 0.0)):
		return
	var piers := maxi(int(span / PIER_EVERY), 1)
	for k in range(1, piers + 1):
		var i := i0 + int((i1 - i0) * float(k) / float(piers + 1))
		var p := track.points[i]
		var t := track.tangent(i)
		var flat := Vector3(t.x, 0.0, t.z).normalized()
		var right := flat.cross(Vector3.UP).normalized()
		var ground := INF
		for off: float in [-half, 0.0, half]:
			var g := p + right * off
			ground = minf(ground, track.near.height_at(g.x, g.z))
		ground = maxf(ground, float(track.info.get("sea_level", 0.0)) - 3.0)
		var top := p.y - DECK
		var height := top - ground + 1.5   # sunk into the ground
		if height < 3.0:
			continue
		var box := BoxMesh.new()
		box.size = Vector3(half * 1.1, height, 1.6)
		var body := StaticBody3D.new()
		body.transform = Transform3D(Basis.looking_at(flat, Vector3.UP), Vector3(p.x, top - height * 0.5, p.z))
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = mat
		body.add_child(mi)
		var shape := BoxShape3D.new()
		shape.size = box.size
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)