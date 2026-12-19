class_name RoadBuilder
extends RefCounted
## Turns the centreline into road meshes with collision, in sections so they cull well.

const SECTION_POINTS := 100
const SHOULDER_WIDTH := 3.0   # gravel beside the lanes, almost level
const SHOULDER_DROP := 0.10
const VERGE_WIDTH := 4.0      # gentle ramp down into the terrain so there is never a lip
const VERGE_DROP := 1.1
const SKIRT_WIDTH := 1.2      # hidden strip below the verge edge so no gap can open under it
const SKIRT_DROP := 1.0
const FIT_CLEARANCE := 0.3    # the ground is kept at least this far below the road's edges
# Concrete barrier on bridges, as (metres out from the deck edge, metres up).
const BARRIER := [[0.0, 0.0], [0.05, 0.09], [0.19, 0.34], [0.25, 0.86], [0.45, 0.86], [0.50, -0.3]]


## Lowers the terrain where it would poke up through the shoulder or verge. The ground data only
## has a point every few metres, so without this it cuts the verge edge into a zigzag.
static func fit_terrain(track: TrackData) -> void:
	var r := track.near
	var hw := track.road_width * 0.5
	var edge := hw + SHOULDER_WIDTH + VERGE_WIDTH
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
				drop = SHOULDER_DROP + VERGE_DROP - x * 0.3 - x * x * 0.07
			elif a > hw + SHOULDER_WIDTH:
				drop = SHOULDER_DROP + VERGE_DROP * (a - hw - SHOULDER_WIDTH) / VERGE_WIDTH
			elif a > hw:
				drop = SHOULDER_DROP * (a - hw) / SHOULDER_WIDTH
			var q := p + right * s
			var cap := p.y + clampf(s, -hw, hw) * bank - drop - FIT_CLEARANCE
			var c := int(floor((q.x - r.x) / r.res))
			var w := int(floor((q.z - r.z) / r.res))
			r.lower_to(w, c, cap)
			r.lower_to(w, c + 1, cap)
			r.lower_to(w + 1, c, cap)
			r.lower_to(w + 1, c + 1, cap)
			s += 1.0 if a < edge + 2.0 else 2.0


static func concrete_material() -> StandardMaterial3D:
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
	return m


static var road_material: ShaderMaterial    # the last road built, for the mirror reflections


static func build(track: TrackData) -> Node3D:
	var root := Node3D.new()
	root.name = "Road"
	var road_mat := ShaderMaterial.new()
	road_material = road_mat
	road_mat.shader = load("res://shaders/road.gdshader")
	road_mat.set_shader_parameter("road_width", track.road_width)
	Tex.bind(road_mat, {"asphalt_d": "asphalt_02_diff", "asphalt_n": "asphalt_02_nor", "asphalt_r": "asphalt_02_rough",
		"gravel_d": "gravel_floor_02_diff", "gravel_n": "gravel_floor_02_nor", "grass_d": "sparse_grass_diff", "macro_d": "aerial_grass_rock_diff"})
	var wall_mat := concrete_material()

	var n := track.count()
	var hw := track.road_width * 0.5
	var start := 0
	while start < n - 1:
		var end := mini(start + SECTION_POINTS, n - 1)
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var walls := SurfaceTool.new()
		walls.begin(Mesh.PRIMITIVE_TRIANGLES)
		var wall_count := 0
		var faces := PackedVector3Array()
		var prev: Array = []
		var prev_right := Vector3.ZERO
		for i in range(start, end + 1):
			var p := track.points[i]
			var t := track.tangent(i)
			var right := t.cross(Vector3.UP).normalized()
			var tilt := hw * tan(track.bank[i])
			var l := p - right * hw - Vector3.UP * tilt
			var r := p + right * hw + Vector3.UP * tilt
			var bridge := track.is_bridge(i)
			var sw := 0.6 if bridge else SHOULDER_WIDTH
			var drop := 0.0 if bridge else SHOULDER_DROP
			var sl := l - right * sw - Vector3.UP * drop
			var sr := r + right * sw - Vector3.UP * drop
			var vw := 0.01 if bridge else VERGE_WIDTH
			var vd := 0.0 if bridge else VERGE_DROP
			var vl := sl - right * vw - Vector3.UP * vd
			var vr := sr + right * vw - Vector3.UP * vd
			var v := i * track.spacing
			var kw := 0.01 if bridge else SKIRT_WIDTH
			var kd := 0.0 if bridge else SKIRT_DROP
			var row := [vl - right * kw - Vector3.UP * kd, vl, sl, l, r, sr, vr, vr + right * kw - Vector3.UP * kd]
			var us := [-1.05, -0.9, -0.3, 0.0, 1.0, 1.3, 1.9, 2.05]
			for k in 8:
				st.set_uv(Vector2(us[k], v))
				st.add_vertex(row[k])
			if i > start:
				var base := (i - start - 1) * 8
				for k in 7:
					var a := base + k
					var b := base + k + 8
					st.add_index(a); st.add_index(b); st.add_index(b + 1)
					st.add_index(a); st.add_index(b + 1); st.add_index(a + 1)
					faces.append_array([prev[k], row[k], row[k + 1], prev[k], row[k + 1], prev[k + 1]])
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
		var mesh := st.commit()
		mesh.surface_set_material(0, road_mat)
		if wall_count > 0:
			walls.generate_normals()
			walls.commit(mesh)
			mesh.surface_set_material(1, wall_mat)
		var body := StaticBody3D.new()
		body.collision_layer = 1 | Breakables.GROUND
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		body.add_child(mi)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)
		start = end
	for b: Array in track.bridges:
		_bridge_structure(track, root, float(b[0]), float(b[1]))
	return root


## Deck slab and piers so a bridge is not a floating ribbon. Simple concrete for now.
static func _bridge_structure(track: TrackData, root: Node3D, d0: float, d1: float) -> void:
	const DECK := 1.3
	const PIER_EVERY := 34.0
	var mat := concrete_material()
	var i0 := track.index_at(d0)
	var i1 := track.index_at(d1)
	var half := track.road_width * 0.5 + 0.6
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev: Array = []
	for i in range(i0, i1 + 1):
		var p := track.points[i]
		var right := track.tangent(i).cross(Vector3.UP).normalized()
		var tilt := Vector3.UP * (track.road_width * 0.5 * tan(track.bank[i]))
		var tl := p - right * half - tilt
		var tr := p + right * half + tilt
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