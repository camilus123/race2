class_name AmbientLife
extends Node3D
## Things that move in the world without affecting the run: gulls wheeling over the coast, boats
## out at sea and tall rocks standing off the shore.

const FLOCKS := 3
const BIRDS_PER_FLOCK := 7

var track: TrackData
var sea_y := 0.0

var _birds: MultiMesh
var _flock_centre: Array[Vector3] = []
var _bird_params: Array = []      # [flock, radius, speed, phase, height, flap offset]
var _boats: Array = []            # [node, heading, speed, phase]
var _clock := 0.0


func setup(track_data: TrackData, scatter: Scatter) -> void:
	track = track_data
	sea_y = float(track.info.get("sea_level", 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	_build_stacks(scatter, rng)
	_build_boats(rng)
	_build_birds(rng)


# ---------------------------------------------------------------- finding open water
## A point `out` metres beyond the shoreline, straight out to sea from road point `i`.
## Returns Vector3.INF when there is no sea within reach on either side.
func _offshore(i: int, out: float) -> Vector3:
	var p := track.points[i]
	var t := track.tangent(i)
	var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
	var r := track.near
	for side: float in [1.0, -1.0]:
		var d := 20.0
		while d < 1400.0:
			var q: Vector3 = p + right * side * d
			if q.x < r.x + 8.0 or q.z < r.z + 8.0 or q.x > r.x + (r.cols - 2) * r.res or q.z > r.z + (r.rows - 2) * r.res:
				break
			if r.height_at(q.x, q.z) < sea_y - 0.8:
				var s: Vector3 = p + right * side * (d + out)
				# Still water there, and not a bay that closes again.
				if r.height_at(clampf(s.x, r.x, r.x + (r.cols - 1) * r.res), clampf(s.z, r.z, r.z + (r.rows - 1) * r.res)) < sea_y - 0.5:
					return Vector3(s.x, sea_y, s.z)
				break
			d += 12.0
	return Vector3.INF


# ---------------------------------------------------------------- sea stacks
func _build_stacks(scatter: Scatter, rng: RandomNumberGenerator) -> void:
	if not scatter.variants.has("rock"):
		return
	var rocks: Array = scatter.variants["rock"]
	var per_mesh: Dictionary = {}
	var step := int(430.0 / track.spacing)
	var i := step
	while i < track.points.size() - step:
		var at := _offshore(i + rng.randi_range(-40, 40), rng.randf_range(50.0, 260.0))
		i += step
		if at == Vector3.INF or rng.randf() < 0.25:
			continue
		# One tall rock with a couple of smaller ones around its foot.
		for k in rng.randi_range(1, 4):
			var s := rng.randf_range(7.0, 16.0) if k == 0 else rng.randf_range(2.0, 6.0)
			var offset := Vector3.ZERO if k == 0 else Vector3(rng.randf_range(-1.0, 1.0), 0, rng.randf_range(-1.0, 1.0)) * 22.0
			var tall := rng.randf_range(1.1, 2.1) if k == 0 else rng.randf_range(0.6, 1.1)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * tall, s))
			var xf := Transform3D(b, at + offset - Vector3.UP * (0.35 * s))
			var pick := rng.randi() % rocks.size()
			if not per_mesh.has(pick):
				per_mesh[pick] = []
			(per_mesh[pick] as Array).append(xf)
	for pick: int in per_mesh:
		var xfs: Array = per_mesh[pick]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = rocks[pick]["far"]
		mm.instance_count = xfs.size()
		for k in xfs.size():
			mm.set_instance_transform(k, xfs[k])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


# ---------------------------------------------------------------- boats
func _build_boats(rng: RandomNumberGenerator) -> void:
	var hull_white := _mat(Color(0.92, 0.92, 0.88), 0.5)
	var hull_blue := _mat(Color(0.10, 0.22, 0.40), 0.5)
	var hull_red := _mat(Color(0.55, 0.10, 0.08), 0.5)
	var sail := _mat(Color(0.96, 0.95, 0.90), 0.8)
	sail.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wood := _mat(Color(0.35, 0.24, 0.15), 0.8)
	var step := int(420.0 / track.spacing)
	var i := step / 2
	var count := 0
	while i < track.points.size() - 10:
		var at := _offshore(i, rng.randf_range(120.0, 620.0) if count % 3 != 2 else rng.randf_range(600.0, 1100.0))
		i += step
		if at == Vector3.INF:
			continue
		count += 1
		if count % 9 == 4:
			_ship(at, track.points[mini(i, track.points.size() - 1)], rng)
		var boat := Node3D.new()
		var sailing := rng.randf() < 0.55
		var hull_mat: StandardMaterial3D = [hull_white, hull_blue, hull_red][rng.randi() % 3]
		var length := rng.randf_range(9.0, 15.0) if sailing else rng.randf_range(11.0, 22.0)
		boat.add_child(_hull(length, length * 0.3, hull_mat))
		if sailing:
			boat.add_child(_box(Vector3(0.12, length * 1.15, 0.12), Vector3(0, length * 0.6, -length * 0.08), wood))
			boat.add_child(_sail(length, sail))
		else:
			boat.add_child(_box(Vector3(length * 0.2, 1.9, length * 0.28), Vector3(0, 1.9, -length * 0.12), hull_white))
			boat.add_child(_box(Vector3(length * 0.16, 0.5, length * 0.2), Vector3(0, 3.05, -length * 0.12), hull_mat))
			boat.add_child(_box(Vector3(0.08, 3.0, 0.08), Vector3(0, 3.6, length * 0.2), wood))
		boat.position = at
		var heading := track.tangent(mini(i, track.points.size() - 1))
		var yaw := atan2(-heading.x, -heading.z) + (PI if rng.randf() < 0.5 else 0.0) + rng.randf_range(-0.4, 0.4)
		boat.rotation.y = yaw
		add_child(boat)
		_boats.append([boat, yaw, rng.randf_range(0.8, 2.6), rng.randf() * TAU])


## A freighter further out, heading along the coast: dark hull, white bridge aft, rows of boxes.
func _ship(inshore: Vector3, road_point: Vector3, rng: RandomNumberGenerator) -> void:
	var out := Vector3(inshore.x - road_point.x, 0, inshore.z - road_point.z).normalized()
	var ship := Node3D.new()
	var length := rng.randf_range(110.0, 170.0)
	var hull: StandardMaterial3D = [_mat(Color(0.07, 0.09, 0.13), 0.6), _mat(Color(0.35, 0.07, 0.05), 0.6), _mat(Color(0.05, 0.16, 0.2), 0.6)][rng.randi() % 3]
	var h := _hull(length, length * 0.15, hull)
	h.scale.y = 9.0
	ship.add_child(h)
	ship.add_child(_box(Vector3(length * 0.11, 14.0, length * 0.09), Vector3(0, 15.0, length * 0.38), _mat(Color(0.9, 0.9, 0.87), 0.6)))
	ship.add_child(_box(Vector3(3.0, 7.0, 4.0), Vector3(0, 24.0, length * 0.40), hull))
	var boxes := [_mat(Color(0.5, 0.2, 0.12), 0.8), _mat(Color(0.15, 0.3, 0.45), 0.8), _mat(Color(0.55, 0.5, 0.4), 0.8), _mat(Color(0.2, 0.35, 0.25), 0.8)]
	for k in 7:
		var tall := rng.randf_range(3.0, 8.5)
		ship.add_child(_box(Vector3(length * 0.12, tall, length * 0.085), Vector3(0, 8.2 + tall * 0.5, -length * 0.36 + k * length * 0.098), boxes[rng.randi() % boxes.size()]))
	for child in ship.get_children():
		(child as GeometryInstance3D).visibility_range_end = 12000.0
	ship.position = inshore + out * rng.randf_range(1500.0, 3200.0)
	var yaw := atan2(-out.z, out.x) + (PI if rng.randf() < 0.5 else 0.0)
	ship.rotation.y = yaw
	add_child(ship)
	_boats.append([ship, yaw, rng.randf_range(5.0, 8.0), -1000.0])


static func _mat(color: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


static func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 4000.0
	return mi


## A hull that tapers to a point at the bow (-Z) and narrows towards the keel.
static func _hull(length: float, beam: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hl := length * 0.5
	var hb := beam * 0.5
	var deck := 0.9
	var keel := -0.5
	# Deck outline and a narrower outline at the keel, bow first.
	var top := [Vector3(0, deck + 0.3, -hl), Vector3(hb, deck, -hl * 0.35), Vector3(hb, deck, hl), Vector3(-hb, deck, hl), Vector3(-hb, deck, -hl * 0.35)]
	var low: Array = []
	for v: Vector3 in top:
		low.append(Vector3(v.x * 0.55, keel, v.z * 0.9))
	for k in top.size():
		var k1 := (k + 1) % top.size()
		for v: Vector3 in [top[k], top[k1], low[k1], top[k], low[k1], low[k]]:
			st.add_vertex(v)
	for k in range(1, top.size() - 1):
		for v: Vector3 in [top[0], top[k + 1], top[k]]:
			st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	(mat as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 4000.0
	return mi


static func _sail(length: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mast_z := -length * 0.08
	var top := length * 1.15
	# Mainsail behind the mast and a jib in front of it, both slightly off the centre line.
	for tri: Array in [[Vector3(0, 1.6, mast_z), Vector3(0, top, mast_z), Vector3(0.5, 1.7, length * 0.42)],
			[Vector3(0, 1.3, -length * 0.46), Vector3(0, top * 0.86, mast_z - 0.1), Vector3(0.35, 1.4, mast_z - 0.2)]]:
		for v: Vector3 in tri:
			st.add_vertex(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 4000.0
	return mi


# ---------------------------------------------------------------- birds
func _build_birds(rng: RandomNumberGenerator) -> void:
	# A gull seen from far off: a short body and two wings, each a pair of triangles. The wing
	# tips are flapped by the shader.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.95, 0.95, 0.93)
	var grey := Color(0.55, 0.57, 0.6)
	var dark := Color(0.12, 0.12, 0.13)
	for side: float in [-1.0, 1.0]:
		var root_f := Vector3(side * 0.05, 0, -0.14)
		var root_b := Vector3(side * 0.05, 0, 0.12)
		var mid_f := Vector3(side * 0.42, 0, -0.16)
		var mid_b := Vector3(side * 0.42, 0, 0.05)
		var tip := Vector3(side * 0.82, 0, 0.02)
		for pair: Array in [[root_f, 0.0, grey], [mid_f, 0.5, grey], [mid_b, 0.5, grey], [root_f, 0.0, grey], [mid_b, 0.5, grey], [root_b, 0.0, grey],
				[mid_f, 0.5, grey], [tip, 1.0, dark], [mid_b, 0.5, grey]]:
			st.set_color(pair[2])
			st.set_uv(Vector2(pair[1], 0.0))
			st.set_normal(Vector3.UP)
			st.add_vertex(pair[0])
	for v: Vector3 in [Vector3(0, 0.03, -0.28), Vector3(0.07, 0, 0.0), Vector3(-0.07, 0, 0.0), Vector3(0.07, 0, 0.0), Vector3(0, 0.02, 0.3), Vector3(-0.07, 0, 0.0)]:
		st.set_color(white)
		st.set_uv(Vector2.ZERO)
		st.set_normal(Vector3.UP)
		st.add_vertex(v)
	var mesh := st.commit()
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode cull_disabled;
void vertex() {
	// UV.x is how far out along the wing the vertex is; INSTANCE_CUSTOM.x is the flap phase.
	float beat = sin(TIME * 7.0 + INSTANCE_CUSTOM.x) * step(0.0, sin(TIME * 0.6 + INSTANCE_CUSTOM.x * 0.37));
	VERTEX.y += UV.x * UV.x * (0.12 + 0.34 * beat);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mesh.surface_set_material(0, mat)
	_birds = MultiMesh.new()
	_birds.transform_format = MultiMesh.TRANSFORM_3D
	_birds.use_custom_data = true
	_birds.mesh = mesh
	_birds.instance_count = FLOCKS * BIRDS_PER_FLOCK
	for f in FLOCKS:
		_flock_centre.append(Vector3.INF)
		for k in BIRDS_PER_FLOCK:
			_bird_params.append([f, rng.randf_range(9.0, 34.0), rng.randf_range(0.18, 0.42) * (1.0 if rng.randf() < 0.5 else -1.0), rng.randf() * TAU, rng.randf_range(-6.0, 6.0)])
			_birds.set_instance_custom_data(f * BIRDS_PER_FLOCK + k, Color(rng.randf() * TAU, 0, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _birds
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 2e3, 2e5))
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)


func _process(dt: float) -> void:
	_clock += dt
	for b: Array in _boats:
		var boat: Node3D = b[0]
		var forward := -Basis(Vector3.UP, b[1]).z
		boat.position += forward * (float(b[2]) * dt)
		if float(b[3]) < -100.0:
			boat.position.y = sea_y    # a ship is too heavy to bob
			continue
		boat.position.y = sea_y + sin(_clock * 0.9 + float(b[3])) * 0.18
		boat.rotation = Vector3(sin(_clock * 0.7 + float(b[3])) * 0.035, b[1], sin(_clock * 0.9 + float(b[3]) * 1.7) * 0.06)
	var cam := get_viewport().get_camera_3d()
	if cam == null or _birds == null:
		return
	var eye := cam.global_position
	var ahead := -cam.global_transform.basis.z
	ahead = Vector3(ahead.x, 0, ahead.z).normalized()
	for f in FLOCKS:
		# A flock that has been left behind settles again somewhere ahead of the viewer.
		if _flock_centre[f] == Vector3.INF or _flock_centre[f].distance_to(eye) > 520.0:
			var side := ahead.cross(Vector3.UP) * (float(f) - 1.0) * 110.0
			var first := _flock_centre[f] == Vector3.INF
			_flock_centre[f] = eye + ahead * ((120.0 + 110.0 * f) if first else (330.0 + 60.0 * f)) + side + Vector3.UP * (22.0 + 14.0 * f)
	for k in _bird_params.size():
		var p: Array = _bird_params[k]
		var c: Vector3 = _flock_centre[p[0]]
		var ang: float = float(p[3]) + _clock * float(p[2])
		var radius: float = p[1]
		var pos := c + Vector3(cos(ang) * radius, float(p[4]) + sin(ang * 0.7) * 2.5, sin(ang) * radius * 0.8)
		var dir := Vector3(-sin(ang), 0, cos(ang) * 0.8) * signf(float(p[2]))
		var basis := Basis.looking_at(dir, Vector3.UP).rotated(dir.normalized(), -0.35 * signf(float(p[2]))).scaled(Vector3.ONE * 1.5)
		_birds.set_instance_transform(k, Transform3D(basis, pos))
