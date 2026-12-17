class_name TestPlane
extends Node3D
## Flat test area for milestone 1: grid ground, ramps, bumps, a slalom and a wall, with sun and sky.

const SIZE := 4000.0


func _ready() -> void:
	_build_environment()
	_build_ground()
	_build_props()


func spawn_transform() -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 0))


func _build_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-24, -128, 0)
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	add_child(sun)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.36, 0.62)
	sky_mat.sky_horizon_color = Color(0.86, 0.68, 0.52)
	sky_mat.ground_horizon_color = Color(0.86, 0.68, 0.52)
	sky_mat.ground_bottom_color = Color(0.12, 0.12, 0.13)
	sky_mat.sun_angle_max = 8.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.glow_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.86, 0.72, 0.6)
	env.fog_density = 0.0006
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _build_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE, 2.0, SIZE)
	shape.shape = box
	shape.position.y = -1.0
	body.add_child(shape)
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(SIZE, SIZE)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/test_grid.gdshader")
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)
	add_child(body)


func _build_props() -> void:
	var ramp_mat := _mat(Color(0.82, 0.45, 0.12))
	var wall_mat := _mat(Color(0.55, 0.57, 0.6))
	var cone_mat := _mat(Color(0.95, 0.35, 0.05))
	# Jump ramps ahead of the start, gentle then steep.
	_static_box(Vector3(8, 0.4, 14), Vector3(-14, 0.75, -140), Vector3(8, 0, 0), ramp_mat)
	_static_box(Vector3(8, 0.4, 12), Vector3(14, 1.3, -140), Vector3(15, 0, 0), ramp_mat)
	# Banked slab for weight transfer.
	_static_box(Vector3(30, 0.4, 60), Vector3(-60, 1.9, -260), Vector3(0, 0, -8), ramp_mat)
	# Speed bumps.
	for i in 6:
		_static_box(Vector3(10, 0.16, 0.9), Vector3(40, 0.03, -60.0 - i * 7.0), Vector3.ZERO, ramp_mat)
	# Wall to test collisions.
	_static_box(Vector3(60, 2, 1), Vector3(0, 1, -420), Vector3.ZERO, wall_mat)
	# Slalom of loose cones.
	for i in 12:
		var cone := RigidBody3D.new()
		cone.mass = 3.0
		var cs := CollisionShape3D.new()
		var cb := BoxShape3D.new()
		cb.size = Vector3(0.4, 0.7, 0.4)
		cs.shape = cb
		cone.add_child(cs)
		var cm := CylinderMesh.new()
		cm.top_radius = 0.04
		cm.bottom_radius = 0.2
		cm.height = 0.7
		var cmi := MeshInstance3D.new()
		cmi.mesh = cm
		cmi.material_override = cone_mat
		cone.add_child(cmi)
		cone.position = Vector3(-40, 0.36, -40.0 - i * 18.0)
		add_child(cone)


func _static_box(size: Vector3, pos: Vector3, rot_deg: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	body.add_child(cs)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	body.add_child(mi)
	body.position = pos
	body.rotation_degrees = rot_deg
	add_child(body)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.7
	return m
