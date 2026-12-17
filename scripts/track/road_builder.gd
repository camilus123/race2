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
	return root
