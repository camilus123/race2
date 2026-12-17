class_name RoadBuilder
extends RefCounted
## Turns the centreline into road meshes with collision, in sections so they cull well.

const SECTION_POINTS := 100
const SHOULDER_WIDTH := 3.0   # gravel beside the lanes, almost level
const SHOULDER_DROP := 0.10
const VERGE_WIDTH := 4.0      # gentle ramp down into the terrain so there is never a lip
const VERGE_DROP := 1.1
const WALL_HEIGHT := 1.0


static func build(track: TrackData) -> Node3D:
	var root := Node3D.new()
	root.name = "Road"
	var road_mat := ShaderMaterial.new()
	road_mat.shader = load("res://shaders/road.gdshader")
	road_mat.set_shader_parameter("road_width", track.road_width)
	Tex.bind(road_mat, {"asphalt_d": "asphalt_02_diff", "asphalt_n": "asphalt_02_nor", "asphalt_r": "asphalt_02_rough",
		"gravel_d": "gravel_floor_02_diff", "gravel_n": "gravel_floor_02_nor", "grass_d": "sparse_grass_diff", "macro_d": "aerial_grass_rock_diff"})
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color(0.62, 0.6, 0.56)
	wall_mat.roughness = 0.9
	wall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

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
			var row := [vl, sl, l, r, sr, vr]
			var us := [-0.9, -0.3, 0.0, 1.0, 1.3, 1.9]
			for k in 6:
				st.set_uv(Vector2(us[k], v))
				st.add_vertex(row[k])
			if i > start:
				var base := (i - start - 1) * 6
				for k in 5:
					var a := base + k
					var b := base + k + 6
					st.add_index(a); st.add_index(b); st.add_index(b + 1)
					st.add_index(a); st.add_index(b + 1); st.add_index(a + 1)
					faces.append_array([prev[k], row[k], row[k + 1], prev[k], row[k + 1], prev[k + 1]])
				if bridge:
					for side: int in [1, 4]:
						var a0: Vector3 = prev[side]
						var a1: Vector3 = row[side]
						var up := Vector3.UP * WALL_HEIGHT
						var quad := [a0, a1, a1 + up, a0, a1 + up, a0 + up]
						for q: Vector3 in quad:
							walls.add_vertex(q)
						faces.append_array(quad)
						wall_count += 1
			prev = row
		st.generate_normals()
		st.generate_tangents()
		var mesh := st.commit()
		mesh.surface_set_material(0, road_mat)
		if wall_count > 0:
			walls.generate_normals()
			walls.commit(mesh)
			mesh.surface_set_material(1, wall_mat)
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
		root.add_child(body)
		start = end
	for b: Array in track.bridges:
		_bridge_structure(track, root, float(b[0]), float(b[1]))
	return root


## Deck slab and piers so a bridge is not a floating ribbon. Simple concrete for now.
static func _bridge_structure(track: TrackData, root: Node3D, d0: float, d1: float) -> void:
	const DECK := 1.3
	const PIER_EVERY := 34.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.55, 0.52)
	mat.roughness = 0.95
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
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