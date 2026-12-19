class_name Weather
extends Node3D
## The weather: a closed sky, falling rain, a wet road, spray behind the wheels and less grip.
## Every kind of weather is an entry in data/weather/weather.json.

var sky: SkyEnv
var car: Car
var kinds: Array = []
var kind := 0
var rain := 0.0               # 0..1, how hard it falls
var wetness := 0.0            # 0 dry .. 1 standing water
var traffic_pace := 1.0       # other drivers slow down in the wet

var _drops: GPUParticles3D
var _drop_mat: ParticleProcessMaterial
var _drop_look: StandardMaterial3D
var _spray: Array[GPUParticles3D] = []
var _spray_look: StandardMaterial3D
var _spray_mesh: QuadMesh
var _others := {}             # KnockableCar -> its spray emitter
var _sound: AudioStreamPlayer
var _hiss: AudioStreamPlayer


func setup(sky_env: SkyEnv, player: Car) -> void:
	sky = sky_env
	car = player
	var d := Data.load_json("weather/weather.json")
	kinds = d.get("kinds", [])
	if kinds.is_empty():
		kinds = [{"id": "clear", "name": "Clear"}]
	if DisplayServer.get_name() == "headless":
		return

	# Rain: thin streaks in a box that travels with the camera.
	_drop_look = StandardMaterial3D.new()
	_drop_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drop_look.albedo_color = Color(0.8, 0.84, 0.9, 0.3)
	_drop_look.cull_mode = BaseMaterial3D.CULL_DISABLED
	_drop_look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_drop_look.billboard_keep_scale = true
	_drop_look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA    # none right in front of the lens
	_drop_look.distance_fade_min_distance = 2.0
	_drop_look.distance_fade_max_distance = 6.0
	var streak := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.add_point(0.5, Color(1, 1, 1, 1.0))
	g.set_color(2, Color(1, 1, 1, 0.0))
	streak.gradient = g
	streak.fill_from = Vector2(0.5, 0.0)
	streak.fill_to = Vector2(0.5, 1.0)
	streak.width = 4
	streak.height = 32
	_drop_look.albedo_texture = streak
	var quad := QuadMesh.new()
	quad.size = Vector2(0.016, 0.6)
	quad.material = _drop_look
	_drop_mat = ParticleProcessMaterial.new()
	_drop_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_drop_mat.emission_box_extents = Vector3(16.0, 0.5, 16.0)
	_drop_mat.direction = Vector3.DOWN
	_drop_mat.spread = 2.0
	_drop_mat.initial_velocity_min = 15.0
	_drop_mat.initial_velocity_max = 19.0
	_drop_mat.gravity = Vector3.ZERO
	_drop_mat.particle_flag_align_y = true
	_drops = GPUParticles3D.new()
	_drops.process_material = _drop_mat
	_drops.draw_pass_1 = quad
	_drops.amount = 9000
	_drops.lifetime = 0.9
	_drops.preprocess = 0.9
	_drops.local_coords = true
	_drops.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	_drops.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_drops.emitting = false
	add_child(_drops)

	# Spray: mist thrown up behind every wheel of the player's car, and behind other cars.
	var puff := GradientTexture2D.new()
	var pg := Gradient.new()
	pg.set_color(0, Color(1, 1, 1, 0.5))
	pg.set_color(1, Color(1, 1, 1, 0.0))
	puff.gradient = pg
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.width = 64
	puff.height = 64
	_spray_look = StandardMaterial3D.new()
	_spray_look.albedo_texture = puff
	_spray_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spray_look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_spray_look.vertex_color_use_as_albedo = true
	_spray_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_spray_look.cull_mode = BaseMaterial3D.CULL_DISABLED
	_spray_look.proximity_fade_enabled = true
	_spray_look.proximity_fade_distance = 0.5
	_spray_mesh = QuadMesh.new()
	_spray_mesh.size = Vector2.ONE
	_spray_mesh.material = _spray_look
	for k in 4:
		_spray.append(_make_spray(26, 0.8))

	_sound = AudioStreamPlayer.new()
	_sound.stream = _noise_loop(0.07, 0.55)
	_sound.volume_db = -60.0
	add_child(_sound)
	_hiss = AudioStreamPlayer.new()
	_hiss.stream = _noise_loop(0.35, 0.9)
	_hiss.volume_db = -60.0
	add_child(_hiss)


func names() -> Array:
	var out: Array = []
	for k: Dictionary in kinds:
		out.append(String(k.get("name", k.get("id", "?"))))
	return out


## Which leaderboard and ghost a run in this weather belongs to ("dry", "wet", ...).
func board() -> String:
	return String((kinds[kind] as Dictionary).get("board", "dry"))


func apply(index: int) -> void:
	kind = clampi(index, 0, kinds.size() - 1)
	var k: Dictionary = kinds[kind]
	rain = clampf(float(k.get("rain", 0.0)), 0.0, 1.0)
	wetness = clampf(float(k.get("wetness", 0.0)), 0.0, 1.0)
	traffic_pace = float(k.get("traffic_pace", 1.0))
	if sky != null:
		sky.overcast = clampf(float(k.get("overcast", 0.0)), 0.0, 1.0)
		sky.murk = rain
	if car != null:
		car.surface_grip = float(k.get("grip", 1.0))
		car.surface_slide = float(k.get("slide_grip", 1.0))
	RenderingServer.global_shader_parameter_set("wetness", wetness)
	RenderingServer.global_shader_parameter_set("rain", rain)
	if _drops != null:
		_drops.emitting = rain > 0.01
		_drops.amount_ratio = lerpf(0.25, 1.0, rain)
		_drops.visible = rain > 0.01
	for sound: AudioStreamPlayer in [_sound, _hiss]:
		if sound != null:
			if rain > 0.01 and not sound.playing:
				sound.play()
			elif rain <= 0.01 and sound.playing:
				sound.stop()
	if _sound != null:
		_sound.volume_db = lerpf(-22.0, -9.0, rain)


func _make_spray(amount: int, life: float) -> GPUParticles3D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.add_point(0.15, Color(1, 1, 1, 0.2))
	fade.set_color(2, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.25))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 28.0
	m.initial_velocity_min = 1.2
	m.initial_velocity_max = 3.2
	m.gravity = Vector3(0, -2.5, 0)
	m.damping_min = 0.5
	m.damping_max = 1.2
	m.scale_min = 1.2
	m.scale_max = 2.6
	m.scale_curve = grow_tex
	m.color_ramp = ramp
	var p := GPUParticles3D.new()
	p.process_material = m
	p.draw_pass_1 = _spray_mesh
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-30, -10, -30), Vector3(60, 20, 60))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _process(_dt: float) -> void:
	if _drops == null:
		return
	var cam := get_viewport().get_camera_3d()
	var day := 0.6
	if sky != null:
		day = clampf(0.2 + sky.sun_elevation / 30.0, 0.2, 0.6)
	if rain > 0.01 and cam != null:
		# The streaks lean back with the speed of the car, and the box sits ahead of the camera.
		var vel := car.linear_velocity if car != null else Vector3.ZERO
		var fall := Vector3(-3.0, -17.0, 1.0) - vel * 0.55
		_drop_mat.direction = fall.normalized()
		var speed := fall.length()
		_drop_mat.initial_velocity_min = speed * 0.9
		_drop_mat.initial_velocity_max = speed * 1.1
		var ahead := -cam.global_transform.basis.z
		ahead.y = 0.0
		_drops.global_position = cam.global_position + ahead.normalized() * 9.0 - fall.normalized() * (speed * _drops.lifetime * 0.5)
		_drop_look.albedo_color = Color(day * 1.3, day * 1.36, day * 1.45, 0.16 + 0.10 * rain)
	_spray_look.albedo_color = Color(day * 1.25, day * 1.28, day * 1.33)


func _physics_process(_dt: float) -> void:
	if _drops == null:
		return
	# Spray behind the player's wheels.
	var wet := wetness > 0.3
	if car != null:
		var speed_now := car.linear_velocity.length()
		for k in mini(car.wheels.size(), _spray.size()):
			var w := car.wheels[k]
			var p := _spray[k]
			p.emitting = wet and w.grounded and speed_now > 11.0
			p.global_position = w.contact + Vector3.UP * 0.15
			var m := p.process_material as ParticleProcessMaterial
			m.direction = (Vector3.UP * 0.6 - car.linear_velocity.normalized() * 0.4).normalized() if speed_now > 1.0 else Vector3.UP
			m.initial_velocity_max = 1.2 + speed_now * 0.12
			m.scale_max = clampf(0.8 + speed_now * 0.06, 1.0, 3.2)
			m.scale_min = m.scale_max * 0.5
		if _hiss != null and _hiss.playing:
			# Tyres on a wet road: a hiss that rises with speed.
			var on_road := 1.0 if car.grounded_wheels > 0 else 0.0
			_hiss.volume_db = lerpf(-50.0, -14.0, clampf(speed_now / 45.0, 0.0, 1.0) * on_road)
			_hiss.pitch_scale = lerpf(0.7, 1.25, clampf(speed_now / 55.0, 0.0, 1.0))

	# Other moving cars trail one cloud each.
	for other in KnockableCar.all:
		var going := wet and other.visible and other.cruise.length() > 11.0 and not other.crashed
		var e: GPUParticles3D = _others.get(other)
		if e == null:
			if not going:
				continue
			e = _make_spray(30, 1.0)
			(e.process_material as ParticleProcessMaterial).scale_min = 2.2
			(e.process_material as ParticleProcessMaterial).scale_max = 4.0
			_others[other] = e
		e.emitting = going
		if going:
			e.global_position = other.global_position - other.cruise.normalized() * 1.6 + Vector3.UP * 0.3
	for key: Variant in _others.keys():
		if not is_instance_valid(key):
			(_others[key] as Node).queue_free()
			_others.erase(key)


## A seamless loop of filtered noise: low `bright` is a dull patter, high is a hiss.
static func _noise_loop(bright: float, level: float) -> AudioStreamWAV:
	var rate := 22050
	var n := rate * 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242 + int(bright * 100.0)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var low := 0.0
	for i in n:
		low = lerpf(low, rng.randf_range(-1.0, 1.0), bright)
		raw[i] = low
	# Cross-fade the end into the start so the loop has no click.
	var fade := rate / 4
	var data := PackedByteArray()
	data.resize((n - fade) * 2)
	for i in n - fade:
		var s := raw[i]
		if i < fade:
			var t := float(i) / fade
			s = s * t + raw[n - fade + i] * (1.0 - t)
		data.encode_s16(i * 2, clampi(int(s * level * 9000.0 / maxf(sqrt(bright), 0.2)), -32767, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_end = n - fade
	wav.data = data
	return wav
