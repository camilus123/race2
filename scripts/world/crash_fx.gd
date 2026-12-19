class_name CrashFx
extends Node3D
## What a crash throws off: sparks, bits of trim, paint and glass that bounce and lie on the road for
## a while, a crunch (made in code, no sound files), dents pressed into both cars and cracked glass.

const DEBRIS := 180
const SPARKS := 140
const RATE := 22050

static var instance: CrashFx

var _debris: MultiMesh
var _sparks: MultiMesh
var _d_pos := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_axis := PackedVector3Array()
var _d_life := PackedFloat32Array()
var _d_size := PackedVector3Array()
var _d_floor := PackedFloat32Array()
var _d_angle := PackedFloat32Array()
var _d_next := 0
var _s_pos := PackedVector3Array()
var _s_vel := PackedVector3Array()
var _s_life := PackedFloat32Array()
var _s_next := 0
var _players: Array[AudioStreamPlayer3D] = []
var _crunch: AudioStreamWAV
var _glass: AudioStreamWAV
var _rng := RandomNumberGenerator.new()
var _busy := false
var hits := 0                 # how many crashes it has shown, for the tests


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_rng.seed = 4242
	var chunk := BoxMesh.new()
	chunk.size = Vector3.ONE
	var chunk_mat := StandardMaterial3D.new()
	chunk_mat.vertex_color_use_as_albedo = true
	chunk_mat.roughness = 0.5
	chunk.material = chunk_mat
	_debris = _multi(chunk, DEBRIS, true)
	var streak := BoxMesh.new()
	streak.size = Vector3(0.018, 0.018, 1.0)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = Color(0, 0, 0)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.62, 0.2)
	spark_mat.emission_energy_multiplier = 9.0
	streak.material = spark_mat
	_sparks = _multi(streak, SPARKS, false)
	for arr: PackedVector3Array in [_d_pos, _d_vel, _d_axis, _d_size]:
		arr.resize(DEBRIS)
	_d_life.resize(DEBRIS)
	_d_floor.resize(DEBRIS)
	_d_angle.resize(DEBRIS)
	_s_pos.resize(SPARKS)
	_s_vel.resize(SPARKS)
	_s_life.resize(SPARKS)
	_crunch = _make_crunch()
	_glass = _make_glass()
	for k in 4:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 14.0
		p.max_distance = 300.0
		add_child(p)
		_players.append(p)
	set_process(false)


func _multi(mesh: Mesh, count: int, colours: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colours
	mm.mesh = mesh
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	return mm


## Draws the things a crash shows for the first time (cracked glass, the smoke puff) once, small
## and under the car, so that the graphics card prepares them now and not in the middle of a crash.
func warm_up(visual: CarVisual, extra: Array[Material] = []) -> void:
	if DisplayServer.get_name() == "headless" or visual == null:
		return
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = visual.global_position + Vector3(0, 0.3, 0)
	var mats: Array[Material] = [visual.cracked_glass()]
	mats.append_array(extra)
	for m in mats:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p: Vector3 in [Vector3(0, 0, 0), Vector3(0.01, 0, 0), Vector3(0, 0, 0.01)]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = m
		holder.add_child(mi)
	for k in 6:
		await get_tree().process_frame
	holder.queue_free()


## A hard knock between two cars at a point, or of one car against something solid (b is null).
## `knock` is the speed it took off or put on, in m/s.
func hit(at: Vector3, knock: float, a: RigidBody3D, b: RigidBody3D) -> void:
	hits += 1
	var colours: Array[Color] = [Color(0.03, 0.03, 0.035), Color(0.03, 0.03, 0.035), Color(0.55, 0.62, 0.62), Color(0.6, 0.6, 0.62)]
	var mean := Vector3.ZERO
	var bodies: Array[RigidBody3D] = [a]
	if b != null:
		bodies.append(b)
	for body: RigidBody3D in bodies:
		mean += body.linear_velocity * 0.5
		var visual := body.get("visual") as CarVisual
		if visual == null:
			continue
		colours.append(visual.paint_material.albedo_color)
		colours.append(visual.paint_material.albedo_color)
		var local := visual.global_transform.affine_inverse() * at
		var inward := Vector3(-local.x, 0.0, -local.z * 0.35)
		if inward.length() < 0.05:
			inward = Vector3(0, 0, 1)
		visual.dent(local, inward.normalized() + Vector3(0, -0.15, 0), clampf(knock * 0.05, 0.06, 0.38))
		if knock > 4.5:
			visual.set_cracked(true)
	# Where the road is under the crash, so that the bits land on it.
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 4.0)
	var skip: Array[RID] = []
	for body in bodies:
		skip.append(body.get_rid())
	q.exclude = skip
	var ground := get_world_3d().direct_space_state.intersect_ray(q)
	var floor_y: float = ground.position.y if not ground.is_empty() else at.y - 0.6
	var amount := clampi(int(knock * 5.0), 8, 46)
	for k in amount:
		var i := _d_next
		_d_next = (_d_next + 1) % DEBRIS
		var out := Vector3(_rng.randfn(), 0.0, _rng.randfn()).normalized()
		_d_pos[i] = at + out * 0.15 + Vector3.UP * _rng.randf_range(-0.2, 0.3)
		_d_vel[i] = mean * 0.6 + out * _rng.randf_range(1.0, 2.5 + knock * 0.6) + Vector3.UP * _rng.randf_range(1.5, 4.5)
		_d_axis[i] = Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		_d_angle[i] = _rng.randf() * TAU
		_d_life[i] = _rng.randf_range(9.0, 16.0)
		var glass := k % 3 == 0
		_d_size[i] = Vector3.ONE * _rng.randf_range(0.015, 0.035) if glass else Vector3(_rng.randf_range(0.03, 0.16), _rng.randf_range(0.01, 0.03), _rng.randf_range(0.03, 0.09))
		_d_floor[i] = floor_y + _d_size[i].y * 0.5
		_debris.set_instance_color(i, Color(0.5, 0.6, 0.6) if glass else colours[_rng.randi() % colours.size()])
	_burst(at, mean, clampi(int(knock * 6.0), 10, 60), 3.0 + knock)
	_play(_crunch, at, clampf(-14.0 + knock * 2.2, -12.0, 5.0), _rng.randf_range(0.85, 1.15))
	if knock > 3.0:
		_play(_glass, at, clampf(-16.0 + knock * 1.6, -14.0, 0.0), _rng.randf_range(0.9, 1.2))
	set_process(true)


## A sign or post snapping off: a short knock, no sparks and no damage.
func clatter(at: Vector3, speed: float) -> void:
	_play(_crunch, at, clampf(-20.0 + speed * 0.25, -20.0, -8.0), _rng.randf_range(1.5, 1.9))


## Metal dragging on metal: a few sparks, nothing else.
func scrape(at: Vector3, velocity: Vector3) -> void:
	_burst(at, velocity * 0.5, 3, 2.5)
	set_process(true)


func _burst(at: Vector3, carry: Vector3, count: int, speed: float) -> void:
	for k in count:
		var i := _s_next
		_s_next = (_s_next + 1) % SPARKS
		_s_pos[i] = at
		_s_vel[i] = carry + Vector3(_rng.randfn(), absf(_rng.randfn()) * 0.8 + 0.2, _rng.randfn()).normalized() * _rng.randf_range(0.4, 1.0) * speed
		_s_life[i] = _rng.randf_range(0.25, 0.7)


func _play(stream: AudioStream, at: Vector3, db: float, pitch: float) -> void:
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.global_position = at
			p.volume_db = db
			p.pitch_scale = pitch
			p.play()
			return


## Sweeps the road clean, for the start of a run.
func clear() -> void:
	for i in DEBRIS:
		_d_life[i] = 0.0
		_debris.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	for i in SPARKS:
		_s_life[i] = 0.0
		_sparks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))


func _process(dt: float) -> void:
	var active := false
	for i in DEBRIS:
		if _d_life[i] <= 0.0:
			continue
		active = true
		_d_life[i] -= dt
		var p := _d_pos[i]
		var v := _d_vel[i]
		var moving := v.length_squared() > 0.01 or p.y > _d_floor[i] + 0.01
		if moving:
			v.y -= 9.81 * dt
			p += v * dt
			if p.y < _d_floor[i]:
				p.y = _d_floor[i]
				v = Vector3(v.x * 0.55, -v.y * 0.28 if v.y < -1.0 else 0.0, v.z * 0.55)
				if v.length_squared() < 0.09:
					v = Vector3.ZERO
			_d_angle[i] += v.length() * 3.0 * dt
			_d_pos[i] = p
			_d_vel[i] = v
		elif _d_life[i] > 1.0:
			continue    # lying still: nothing to update
		var size := _d_size[i] * clampf(_d_life[i], 0.0, 1.0)
		var basis := Basis(_d_axis[i], _d_angle[i]) if moving else Basis(Vector3.UP, _d_angle[i])
		_debris.set_instance_transform(i, Transform3D(basis.scaled_local(size), p))
	for i in SPARKS:
		if _s_life[i] <= 0.0:
			continue
		active = true
		_s_life[i] -= dt
		var v := _s_vel[i]
		v.y -= 9.81 * dt
		_s_vel[i] = v
		_s_pos[i] += v * dt
		if _s_life[i] <= 0.0 or v.length_squared() < 0.01:
			_sparks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var dir := v.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		var basis := Basis.looking_at(dir, up).scaled_local(Vector3(1, 1, clampf(v.length() * 0.035, 0.05, 0.4)))
		_sparks.set_instance_transform(i, Transform3D(basis, _s_pos[i]))
	if not active:
		set_process(false)


# ---------------------------------------------------------------- sounds made in code
static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav


## A dull thump, a burst of crumpling noise and a couple of metallic rings.
func _make_crunch() -> AudioStreamWAV:
	var n := int(RATE * 0.7)
	var out := PackedFloat32Array()
	out.resize(n)
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := _rng.randf_range(-1.0, 1.0)
		low += (noise - low) * 0.12
		band += (noise - band) * 0.5
		var crumple := (band - low) * exp(-t * 7.0) * (0.6 + 0.4 * sin(t * 90.0) * sin(t * 37.0))
		var thump := sin(TAU * (95.0 - 60.0 * t) * t) * exp(-t * 16.0)
		var ring := (sin(TAU * 410.0 * t) * 0.5 + sin(TAU * 1130.0 * t) * 0.3 + sin(TAU * 2270.0 * t) * 0.2) * exp(-t * 11.0)
		out[i] = (low * 2.2 * exp(-t * 10.0) + crumple * 1.1 + thump * 0.9 + ring * 0.22) * minf(t * 400.0, 1.0) * 0.8
	return _wav(out)


## Glass breaking: many short high rings starting one after another.
func _make_glass() -> AudioStreamWAV:
	var n := int(RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in 26:
		var start := int(_rng.randf() * _rng.randf() * RATE * 0.5)
		var freq := _rng.randf_range(2400.0, 7200.0)
		var decay := _rng.randf_range(22.0, 60.0)
		var gain := _rng.randf_range(0.05, 0.16)
		for i in range(start, mini(start + int(RATE * 0.25), n)):
			var t := float(i - start) / RATE
			out[i] += sin(TAU * freq * t) * exp(-t * decay) * gain
	for i in n:
		var t := float(i) / RATE
		out[i] += _rng.randf_range(-1.0, 1.0) * 0.12 * exp(-t * 9.0)
	return _wav(out)
