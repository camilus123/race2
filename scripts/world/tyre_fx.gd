class_name TyreFx
extends Node3D
## Black marks left on the road and smoke from the tyres of the player's car while it slides, locks
## its wheels or spins them.

const MAX_QUADS := 1800
const STEP := 0.3               # metres between points of a mark

var car: Car
var sky: SkyEnv                 # so that the smoke is as bright as the daylight

var _verts := PackedVector3Array()
var _cols := PackedColorArray()
var _norms := PackedVector3Array()
var _next := 0
var _used := 0
var _mesh := ArrayMesh.new()
var _mi := MeshInstance3D.new()
var _last: Array = []           # per wheel: [has a previous point, left edge, right edge, strength]
var _smoke: Array[GPUParticles3D] = []
var _dirty := false
var smoke_material: StandardMaterial3D
var wind := Vector3.ZERO     # metres a second, set from the weather
var _drift: ParticleProcessMaterial
var wet := 0.0                  # on a wet road there is spray instead of smoke, and little rubber is left
var marks := 0                  # pieces of mark laid so far, for the tests


func setup(player: Car) -> void:
	car = player
	_verts.resize(MAX_QUADS * 6)
	_cols.resize(MAX_QUADS * 6)
	_norms.resize(MAX_QUADS * 6)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.02, 0.02, 0.02)
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 1
	_mi.mesh = _mesh
	_mi.material_override = mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_mi)
	for k in 4:
		_last.append([false, Vector3.ZERO, Vector3.ZERO, 0.0])
	if DisplayServer.get_name() == "headless":
		return
	var puff := GradientTexture2D.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.55))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	puff.gradient = grad
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.width = 64
	puff.height = 64
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.albedo_texture = puff
	smoke_mat.albedo_color = Color(0.86, 0.86, 0.86)
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke_mat.vertex_color_use_as_albedo = true
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_material = smoke_mat
	smoke_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	smoke_mat.proximity_fade_enabled = true
	smoke_mat.proximity_fade_distance = 0.4
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = smoke_mat
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 0.5))
	fade.set_color(2, Color(1, 1, 1, 0.0))
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.3))
	grow.add_point(Vector2(1.0, 1.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 35.0
	m.initial_velocity_min = 0.3
	m.initial_velocity_max = 1.1
	m.gravity = Vector3(0, 0.5, 0)
	_drift = m
	m.damping_min = 0.4
	m.damping_max = 0.8
	m.scale_min = 1.4
	m.scale_max = 2.6
	m.scale_curve = grow_tex
	m.color_ramp = ramp
	for k in 4:
		# GPU particles: the CPU kind drew a black patch at each emitter.
		var p := GPUParticles3D.new()
		p.process_material = m
		p.draw_pass_1 = quad
		p.amount = 36
		p.lifetime = 1.5
		p.emitting = false
		p.local_coords = false
		p.visibility_aabb = AABB(Vector3(-80, -15, -80), Vector3(160, 30, 160))     # a storm carries it far
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(p)
		_smoke.append(p)


## Cleans the road, for the start of a run.
func clear() -> void:
	_used = 0
	_next = 0
	_mesh.clear_surfaces()
	for l: Array in _last:
		l[0] = false
	for p in _smoke:
		p.emitting = false
		p.restart()
		p.emitting = false


func _physics_process(_dt: float) -> void:
	if car == null or car.def == null:
		return
	if _drift != null:
		_drift.gravity = Vector3(wind.x * 0.6, 0.5, wind.z * 0.6)    # smoke is carried off by the wind
	if smoke_material != null and sky != null:
		var day := clampf(0.1 + sky.sun_elevation / 22.0, 0.1, 0.8)
		smoke_material.albedo_color = Color(day, day, day * 1.03)
	var half := car.def.wheel_width * 0.5
	var speed := car.linear_velocity.length()
	for k in car.wheels.size():
		var w := car.wheels[k]
		var l: Array = _last[k]
		var strength := w.skid * (1.0 - 0.75 * wet) if w.grounded and speed > 2.0 else 0.0
		if k < _smoke.size():
			_smoke[k].emitting = strength > 0.55 and speed > 5.0 and wet < 0.3
			_smoke[k].global_position = w.contact + Vector3.UP * 0.12
		if strength < 0.3:
			l[0] = false
			continue
		var along := car.linear_velocity
		along.y = 0.0
		var side := along.normalized().cross(Vector3.UP) * half
		var centre := w.contact + Vector3.UP * 0.035
		var a := centre - side
		var b := centre + side
		if not l[0]:
			_last[k] = [true, a, b, strength]
			continue
		if a.distance_to(l[1]) < STEP:
			continue
		var c0 := Color(1, 1, 1, clampf(float(l[3]), 0.0, 1.0) * 0.7)
		var c1 := Color(1, 1, 1, clampf(strength, 0.0, 1.0) * 0.7)
		var o := _next * 6
		var quad: Array = [[l[1], c0], [l[2], c0], [b, c1], [l[1], c0], [b, c1], [a, c1]]
		for j in 6:
			_verts[o + j] = quad[j][0]
			_cols[o + j] = quad[j][1]
			_norms[o + j] = Vector3.UP
		_next = (_next + 1) % MAX_QUADS
		_used = mini(_used + 1, MAX_QUADS)
		marks += 1
		_dirty = true
		_last[k] = [true, a, b, strength]
	if _dirty and Engine.get_physics_frames() % 2 == 0:
		_dirty = false
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _verts.slice(0, _used * 6)
		arrays[Mesh.ARRAY_COLOR] = _cols.slice(0, _used * 6)
		arrays[Mesh.ARRAY_NORMAL] = _norms.slice(0, _used * 6)
		_mesh.clear_surfaces()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
