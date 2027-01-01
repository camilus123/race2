class_name Weather
extends Node3D
## The weather: a closed sky, falling rain or snow, a wet or white road, spray behind the wheels and less grip.
## Every kind of weather is an entry in data/weather/weather.json.

## Emitted when the weather starts to turn, with a few words for the driver ("Rain starting").
signal turning(text: String)

const STEP := 0.25            # the changing weather is worked out in steps of this many seconds

var sky: SkyEnv
var car: Car
var kinds: Array = []
var kind := 0
var overcast := 0.0           # 0 fair .. 1 a closed grey sky
var rain := 0.0               # 0..1, how hard it falls
var has_snow := true          # whether it can snow on this track, from its track.json
var snowing := 0.0            # 0..1, how hard it snows
var snow_lies := 0.0          # 0..1, how much of it lies on the road and the land
var snow_depth := 0.0         # metres of loose snow on the road; 0 for a dusting, which has no depth
var grounds: Array = []       # the Snow on the ground setting: nothing first, then more and more
var ground := 0
var snow_drive := {}          # how loose snow feels to drive in, for the car
var wetness := 0.0            # of the road surface: 0 dry .. 1 soaked
var spray_day := 0.0          # how bright spray is by the day's light just now
var splash_settings := {}     # "splash" from the data file, for Puddles
var puddles := 0.0            # 0..1, how much water stands in the hollows
var traffic_pace := 1.0       # other drivers slow down in the wet
var wind := Wind.new()        # how hard it blows and the gusts in it
var push := 0.0               # sideways push of the wind on the player's car just now, m/s2
var lightning := Lightning.new()

# Weather that changes during a run (the kind with "changing": true).
var changing := false
var running := false          # its clock only runs while driving
var clock := 0.0              # seconds since the run began
var speed := 1.0              # --weather-speed=<x>
var pinned := -1.0            # --weather-at=<seconds>: held at this moment of the sequence
var seed_text := ""           # the track, so each track has its own weather
var seed_extra := 0           # --weather-seed=<n>
var plan: Array = []          # the stages so far, each {at, len, id, stage}

var _snow_grip := 1.0         # what the snow on the road leaves of the grip, however dry the sky
var _snow_slide := 1.0
var _snow_pace := 1.0
var _road := {}
var _sequence := {}
var _boards := {}
var windy := false            # this run counts as one in a stronger wind than the weather's own, see board()
var _rng := RandomNumberGenerator.new()
var _stage := 0
var _owed := 0.0
var _drops: GPUParticles3D
var _flakes: Snowflakes
var _drop_mat: ParticleProcessMaterial
var _drop_look: StandardMaterial3D
var _spray: Array[GPUParticles3D] = []
var _spray_look: StandardMaterial3D
var _spray_mesh: QuadMesh
var _leaves: GPUParticles3D       # leaves and dry grass on the wind
var _leaf_mat: ParticleProcessMaterial
var _leaf_look: ShaderMaterial
var _sheets: GPUParticles3D       # spray torn along the ground by a gale in the rain
var _sheet_mat: ParticleProcessMaterial
var _others := {}             # KnockableCar -> its spray emitter
var _bed: AudioStreamPlayer        # the rain as a whole
var _drum: AudioStreamPlayer       # heavy rain drumming on everything
var _taps: AudioStreamPlayer       # single drops close by, in light rain
var _patter: AudioStreamPlayer     # and many of them
var _gale: AudioStreamPlayer
var _howl: AudioStreamPlayer
var _heard := 0.0             # the wind as the ear has it: follows the gusts a little late
var sound_levels := {}        # what each weather sound is playing at, in dB, for the tests


func setup(sky_env: SkyEnv, player: Car) -> void:
	sky = sky_env
	car = player
	var d := Data.load_json("weather/weather.json")
	kinds = d.get("kinds", [])
	var lying: Dictionary = d.get("ground", {})
	grounds = lying.get("kinds", [])
	snow_drive = lying.get("drive", {})
	if grounds.is_empty():
		grounds = [{"id": "none", "name": "None"}]
	_road = d.get("road", {})
	_sequence = d.get("changing", {})
	_boards = d.get("boards", {})
	splash_settings = d.get("splash", {})
	wind.configure(d.get("wind", {}))
	lightning.configure(d.get("lightning", {}))
	lightning.sky = sky
	add_child(lightning)
	if kinds.is_empty():
		kinds = [{"id": "clear", "name": "Clear"}]
	_bed = Sounds.looper(self, "rain_bed", "Weather")
	_drum = Sounds.looper(self, "rain_drum", "Weather")
	_taps = Sounds.looper(self, "rain_drops_light", "Weather")
	_patter = Sounds.looper(self, "rain_drops_heavy", "Weather")
	# Wind: the body of it, and the howl a gale adds.
	_gale = Sounds.looper(self, "wind_low", "Weather")
	_howl = Sounds.looper(self, "wind_howl", "Weather")
	if DisplayServer.get_name() == "headless":
		return

	# Rain: thin streaks in a box that travels with the camera.
	_drop_look = StandardMaterial3D.new()
	_drop_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drop_look.albedo_color = Color(0.8, 0.84, 0.9, 0.3)
	_drop_look.cull_mode = BaseMaterial3D.CULL_DISABLED
	# No billboard here: the particles turn themselves to face the camera with their length along their fall.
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
	_drops.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	_drops.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_drops.emitting = false
	add_child(_drops)
	_flakes = Snowflakes.new()
	add_child(_flakes)

	# Spray: mist thrown up behind every wheel of the player's car, and behind other cars.
	var puff := soft_dot()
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

	# What the wind carries: leaves and bits of dry grass low across the road, more of them and
	# faster in the gusts, and in hard rain sheets of spray torn along the ground.
	_leaf_look = ShaderMaterial.new()
	_leaf_look.shader = load("res://shaders/leaf_air.gdshader")
	var leaf := QuadMesh.new()
	leaf.size = Vector2(0.09, 0.045)
	leaf.material = _leaf_look
	var tints := Gradient.new()
	tints.set_color(0, Color(0.42, 0.36, 0.16))
	tints.add_point(0.5, Color(0.30, 0.34, 0.13))
	tints.set_color(2, Color(0.55, 0.47, 0.25))
	var tint_tex := GradientTexture1D.new()
	tint_tex.gradient = tints
	_leaf_mat = ParticleProcessMaterial.new()
	_leaf_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_leaf_mat.emission_box_extents = Vector3(22.0, 1.2, 22.0)
	_leaf_mat.spread = 14.0
	_leaf_mat.gravity = Vector3(0, -1.2, 0)
	_leaf_mat.angle_min = 0.0
	_leaf_mat.angle_max = 360.0
	_leaf_mat.angular_velocity_min = -500.0
	_leaf_mat.angular_velocity_max = 500.0
	_leaf_mat.scale_min = 0.6
	_leaf_mat.scale_max = 1.25
	_leaf_mat.color_initial_ramp = tint_tex
	_leaf_mat.turbulence_enabled = true
	_leaf_mat.turbulence_noise_strength = 1.5
	_leaf_mat.turbulence_noise_scale = 3.0
	_leaves = GPUParticles3D.new()
	_leaves.process_material = _leaf_mat
	_leaves.draw_pass_1 = leaf
	_leaves.amount = 260
	_leaves.lifetime = 2.6
	_leaves.local_coords = false
	_leaves.emitting = false
	_leaves.visibility_aabb = AABB(Vector3(-160, -30, -160), Vector3(320, 60, 320))
	_leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaves.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_leaves)
	_sheets = _make_spray(70, 1.5)
	_sheet_mat = _sheets.process_material as ParticleProcessMaterial
	_sheet_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_sheet_mat.emission_box_extents = Vector3(24.0, 0.2, 24.0)
	_sheet_mat.spread = 8.0
	_sheet_mat.scale_min = 8.0
	_sheet_mat.color = Color(1, 1, 1, 0.3)
	_sheet_mat.scale_max = 15.0
	_sheet_mat.damping_min = 0.0
	_sheet_mat.damping_max = 0.0
	_sheets.visibility_aabb = AABB(Vector3(-90, -20, -90), Vector3(180, 40, 180))
	_sheets.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_keep_out()



## What falls or blows about is gone as soon as it gets under a roof, see Tunnels.roofs.
func _keep_out() -> void:
	if Tunnels.roofs.is_empty():
		return
	for m: ParticleProcessMaterial in [_drop_mat, _leaf_mat, _sheet_mat]:
		m.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	for r: Dictionary in Tunnels.roofs:
		var box := GPUParticlesCollisionBox3D.new()
		box.size = Vector3(float(r["wide"]) * 2.0, float(r["high"]) * 2.0 + 1.0, float(r["long"]) * 2.0)
		box.transform = Transform3D(Basis.looking_at(r["way"], Vector3.UP), (r["at"] as Vector3) + Vector3.UP * float(r["high"]))
		add_child(box)


func names() -> Array:
	var out: Array = []
	for k: Dictionary in kinds:
		out.append(String(k.get("name", k.get("id", "?"))))
	return out


## Which leaderboard and ghost a run in this weather belongs to ("dry", "wet", ...).
## A run in which the Wind setting pushes the cars harder than the weather itself does has one of its own.
func board() -> String:
	return _plain_board() + ("_windy" if windy else "")


func _plain_board() -> String:
	if ground > 0:
		return String((grounds[ground] as Dictionary).get("board", "snow"))
	return String((kinds[kind] as Dictionary).get("board", "dry"))


## Whether the Wind setting, as it is now, makes this weather harder on the cars at any time.
func blows_harder() -> bool:
	var most := float((kinds[kind] as Dictionary).get("wind", 3.0))
	if changing:
		most = 0.0
		for st: Dictionary in (_sequence.get("stages", {}) as Dictionary).values():
			most = maxf(most, float(st.get("wind", 3.0)))
	return wind.harder_on_cars(most)


## The name of that board as the menus show it ("Wet road").
func board_name() -> String:
	return String(_boards.get(_plain_board(), _plain_board().capitalize())) + (", strong wind" if windy else "")


func ground_names() -> Array:
	return grounds.map(func(g: Dictionary) -> String: return String(g.get("name", g.get("id", "?"))))


## Whether the settings ask for other weather than there is.
func differs(settings: Dictionary) -> bool:
	return kind != fitting(int(settings.get("weather", 0))) or ground != fitting_ground(int(settings.get("snow_ground", 0)))


func take(settings: Dictionary) -> void:
	apply(fitting(int(settings.get("weather", 0))), fitting_ground(int(settings.get("snow_ground", 0))))


func fitting_ground(index: int) -> int:
	return clampi(index, 0, grounds.size() - 1) if has_snow else 0


## The kinds that can be chosen on this track, by their places in the list, in the order of the menu.
func choices() -> Array[int]:
	var out: Array[int] = []
	for k in kinds.size():
		if fitting(k) == k:
			out.append(k)
	var place := func(k: int) -> float: return float((kinds[k] as Dictionary).get("place", k))
	out.sort_custom(func(a: int, b: int) -> bool: return place.call(a) < place.call(b) or (place.call(a) == place.call(b) and a < b))
	return out


## The weather a setting stands for here: snow on a track without snow is a clear sky. The setting itself is left
## alone, so it snows again back on the track where it was chosen.
func fitting(index: int) -> int:
	var k := clampi(index, 0, kinds.size() - 1)
	var kind_of: Dictionary = kinds[k]
	if has_snow or not _snowy(kind_of):
		return k
	for j in kinds.size():
		if not _snowy(kinds[j]):
			return j
	return k


func _snowy(kind_of: Dictionary) -> bool:
	return float(kind_of.get("snow", 0.0)) > 0.0


## `lying`: which of the amounts of snow on the ground.
func apply(index: int, lying := 0) -> void:
	kind = clampi(index, 0, kinds.size() - 1)
	var k: Dictionary = kinds[kind]
	changing = bool(k.get("changing", false)) and not (_sequence.get("stages", {}) as Dictionary).is_empty()
	snowing = 0.0 if changing else clampf(float(k.get("snow", 0.0)), 0.0, 1.0)
	ground = clampi(lying, 0, grounds.size() - 1)
	var g: Dictionary = grounds[ground]
	snow_lies = clampf(float(g.get("lies", 0.0)), 0.0, 1.0)
	snow_depth = clampf(float(g.get("depth", 0.0)), 0.0, 0.15)
	_snow_grip = float(g.get("grip", 1.0))
	_snow_slide = float(g.get("slide_grip", 1.0))
	_snow_pace = float(g.get("traffic_pace", 1.0))
	restart()
	if changing:
		return
	wind.speed = maxf(float(k.get("wind", 3.0)), 0.0)
	overcast = clampf(float(k.get("overcast", 0.0)), 0.0, 1.0)
	rain = clampf(float(k.get("rain", 0.0)), 0.0, 1.0)
	wetness = clampf(float(k.get("wetness", 0.0)), 0.0, 1.0)
	puddles = smoothstep(0.45, 1.0, wetness) if ground == 0 else 0.0
	if ground > 0 and rain == 0.0:
		wetness = 0.0           # what falls stays white here
	traffic_pace = minf(float(k.get("traffic_pace", 1.0)), _snow_pace)
	if car != null:
		car.surface_grip = minf(float(k.get("grip", 1.0)), _snow_grip)
		car.surface_slide = minf(float(k.get("slide_grip", 1.0)), _snow_slide)
	_show()


# ---------------------------------------------------------------- changing weather
## Puts changing weather back to the start of its sequence. The same seed always gives the same
## weather, so every run on a track meets the same sky at the same time.
func restart() -> void:
	_rng.seed = hash("%s|%d|%d" % [seed_text, int(_sequence.get("seed", 1)), seed_extra])
	# The gusts start from the same place in their pattern on every run, so no run is luckier.
	wind.restart(float(_rng.seed % 4000))
	lightning.restart(_rng.seed + 17)
	push = 0.0
	if not changing:
		return
	plan.clear()
	clock = 0.0
	_stage = 0
	_owed = 0.0
	var first := _pick(_sequence.get("start", {}))
	_add_stage(first)
	var now := _sky_at(0.0)
	overcast = now.x
	rain = now.y
	wind.speed = now.z
	wetness = _wet_for(rain)
	puddles = smoothstep(0.45, 1.0, wetness) if ground == 0 else 0.0
	if pinned > 0.0:
		while clock < pinned:
			_step(minf(STEP, pinned - clock), false)
	_road_effects()
	_show()


## A name drawn from {name: weight}.
func _pick(weights: Dictionary) -> String:
	var stages: Dictionary = _sequence.get("stages", {})
	var names: Array = []
	var total := 0.0
	for id: String in weights:
		if stages.has(id) and float(weights[id]) > 0.0:
			names.append(id)
			total += float(weights[id])
	if names.is_empty():
		return String(stages.keys()[0])
	var at := _rng.randf() * total
	for id: String in names:
		at -= float(weights[id])
		if at <= 0.0:
			return id
	return String(names[-1])


func _add_stage(id: String) -> void:
	var st: Dictionary = (_sequence["stages"] as Dictionary)[id]
	var span: Array = st.get("seconds", [60, 60])
	var turn := maxf(float(st.get("turn", 20.0)), 1.0)
	var length := maxf(_rng.randf_range(float(span[0]), float(span[-1])), turn)
	var at := 0.0
	if not plan.is_empty():
		at = float(plan[-1]["at"]) + float(plan[-1]["len"])
	plan.append({"at": at, "len": length, "id": id, "stage": st, "turn": turn})


## Sky (x: overcast, y: rain, z: wind) at a moment of the sequence. Each stage first turns smoothly
## from what the stage before it had reached, then holds.
func _sky_at(t: float) -> Vector3:
	while float(plan[-1]["at"]) + float(plan[-1]["len"]) <= t:
		_add_stage(_pick((plan[-1]["stage"] as Dictionary).get("next", {})))
	var i := plan.size() - 1
	while i > 0 and float(plan[i]["at"]) > t:
		i -= 1
	var st: Dictionary = plan[i]["stage"]
	var to := Vector3(float(st.get("overcast", 0.0)), float(st.get("rain", 0.0)), float(st.get("wind", 3.0)))
	if i == 0:
		return to
	var before: Dictionary = plan[i - 1]["stage"]
	var from := Vector3(float(before.get("overcast", 0.0)), float(before.get("rain", 0.0)), float(before.get("wind", 3.0)))
	return from.lerp(to, smoothstep(0.0, 1.0, (t - float(plan[i]["at"])) / float(plan[i]["turn"])))


## Index of the stage a moment falls in.
func stage_at(t: float) -> int:
	_sky_at(t)
	var i := plan.size() - 1
	while i > 0 and float(plan[i]["at"]) > t:
		i -= 1
	return i


## How wet steady rain of this strength leaves the road in the end.
func _wet_for(rain_now: float) -> float:
	return float(SkyEnv._ramp(_road.get("wet_by_rain", [[0.0, 0.0], [0.1, 0.5], [0.45, 0.7], [1.0, 1.0]]), rain_now))


## Moves the sequence on. The road gets wet quickly and dries slowly, the puddles slowest of all.
func _step(dt: float, tell := true) -> void:
	clock += dt
	var now := _sky_at(clock)
	overcast = now.x
	rain = now.y
	wind.speed = now.z
	var i := stage_at(clock)
	if i != _stage:
		_stage = i
		var say := String((plan[i]["stage"] as Dictionary).get("say", ""))
		if tell and say != "":
			turning.emit(say)
	var want := _wet_for(rain)
	if want > wetness:
		wetness = minf(want, wetness + dt * (0.5 + rain) / maxf(float(_road.get("wet_seconds", 35.0)), 1.0))
	else:
		wetness = maxf(want, wetness - dt / maxf(float(_road.get("dry_seconds", 240.0)), 1.0))
	var want_puddles := smoothstep(0.45, 1.0, want) if ground == 0 else 0.0        # snow drinks them up
	if want_puddles > puddles:
		puddles = minf(want_puddles, puddles + dt * (0.5 + rain) / maxf(float(_road.get("puddle_seconds", 50.0)), 1.0))
	else:
		puddles = maxf(want_puddles, puddles - dt / maxf(float(_road.get("puddle_dry_seconds", 420.0)), 1.0))


## Grip and the pace of the other drivers follow how wet the road is, not whether rain is falling.
func _road_effects() -> void:
	traffic_pace = minf(float(SkyEnv._ramp(_road.get("traffic_pace", [[0.0, 1.0], [1.0, 0.8]]), wetness)), _snow_pace)
	if car != null:
		car.surface_grip = minf(float(SkyEnv._ramp(_road.get("grip", [[0.0, 1.0], [1.0, 0.74]]), wetness)), _snow_grip)
		car.surface_slide = minf(float(SkyEnv._ramp(_road.get("slide_grip", [[0.0, 1.0], [1.0, 0.86]]), wetness)), _snow_slide)


## Time until the next stage begins and its name, for the tests and the benchmark.
func stage_name() -> String:
	return String(plan[_stage]["id"]) if changing and not plan.is_empty() else String((kinds[kind] as Dictionary).get("id", ""))


## Hands the present weather to everything that draws or sounds it.
func _show() -> void:
	if sky != null:
		sky.overcast = overcast
		sky.murk = rain
		sky.snowing = snowing
		sky.snow_lies = snow_lies
		sky.wind = wind.dir() * wind.speed
	lightning.rain = rain
	RenderingServer.global_shader_parameter_set("wetness", wetness)
	RenderingServer.global_shader_parameter_set("puddles", puddles)
	RenderingServer.global_shader_parameter_set("rain", rain)
	RenderingServer.global_shader_parameter_set("snow", snow_lies)
	SnowCaps.show(snow_lies > 0.0)
	RenderingServer.global_shader_parameter_set("cloudy", overcast)
	RenderingServer.global_shader_parameter_set("wind_extra", wind.extra())
	var blows := wind.dir()
	# The gusts move on with the physics, 120 times a second; frames fall between those steps, so
	# what is drawn is carried on by the part of a step that has passed, and moves evenly.
	var between := Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second
	WindClock.show_wind(Vector4(blows.x, blows.y, wind.speed, wind.travel + wind.speed * 0.8 * between))
	RenderingServer.global_shader_parameter_set("wind_gust", wind.gustiness)
	var falling := rain > 0.004
	var fall := smoothstep(0.0, 0.15, rain)    # the first drops are few and quiet
	if _drops != null:
		_drops.emitting = falling
		_drops.visible = falling
		_drops.amount_ratio = lerpf(0.25, 1.0, rain) * fall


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

## What the weather sounds like just now. Rain is four layers: single drops landing close by (all
## there is in a drizzle), the hiss of the rain as a whole, and in heavy rain the many drops close
## by and the drumming on everything. Wind is its body and, from a strong wind up, its howl.
func _sounds(dt: float, here: Vector3) -> void:
	var fall := smoothstep(0.0, 0.15, rain)    # the first drops are few and quiet
	var fall_db := linear_to_db(maxf(fall, 0.0001))
	sound_levels = {
		"taps": lerpf(-13.0, -22.0, smoothstep(0.3, 1.0, rain)) + fall_db if rain > 0.004 else -80.0,
		"bed": lerpf(-30.0, -11.0, pow(rain, 0.6)) + fall_db if rain > 0.004 else -80.0,
		"patter": lerpf(-46.0, -10.0, smoothstep(0.25, 1.0, rain)) if rain > 0.25 else -80.0,
		"drum": lerpf(-48.0, -12.0, smoothstep(0.4, 1.0, rain)) if rain > 0.4 else -80.0,
	}
	Sounds.drive(_taps, sound_levels["taps"])
	Sounds.drive(_bed, sound_levels["bed"], lerpf(0.92, 1.04, rain))
	Sounds.drive(_patter, sound_levels["patter"])
	Sounds.drive(_drum, sound_levels["drum"])
	var blowing := wind.speed_at(here)
	_heard = lerpf(_heard, blowing * lerpf(0.6, 1.0, wind.exposure(here)), 1.0 - exp(-dt * 2.5))
	var loud := clampf(_heard / 27.0, 0.0, 1.0)
	# Beyond an ordinary gale (the Wind setting above 100 %) it grows louder and higher still.
	var wild := smoothstep(27.0, 60.0, _heard)
	sound_levels["wind"] = lerpf(-40.0, -5.0, pow(loud, 0.7)) + 5.0 * wild if _heard > 1.5 else -80.0
	sound_levels["howl"] = lerpf(-60.0, -11.0, smoothstep(0.3, 1.0, loud)) + 6.0 * wild if _heard > 1.5 else -80.0
	Sounds.drive(_gale, sound_levels["wind"], lerpf(0.8, 1.2, loud) + 0.2 * wild)
	Sounds.drive(_howl, sound_levels["howl"], lerpf(0.8, 1.25, loud) + 0.25 * wild)


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_work(dt)
	Perf.end("weather", t0)


func _work(dt: float) -> void:
	_show()
	var cam := get_viewport().get_camera_3d()
	# What the wind is doing where the camera is: it slants the rain and is what the driver hears.
	var here := cam.global_position if cam != null else (car.global_position if car != null else Vector3.ZERO)
	_sounds(dt, here)
	if _drops == null:
		return
	# In a tunnel nothing falls and nothing blows about. From just inside one still sees it falling out there.
	var outside := Tunnels.here < 1.0
	_drops.visible = outside
	_flakes.covered = not outside
	_leaves.visible = outside
	_sheets.visible = outside
	var blowing := wind.speed_at(here)
	var air := wind.dir3() * blowing
	for p in _spray:
		(p.process_material as ParticleProcessMaterial).gravity = Vector3(air.x * 0.7, -2.5, air.z * 0.7)
	for e: GPUParticles3D in _others.values():
		(e.process_material as ParticleProcessMaterial).gravity = Vector3(air.x * 0.7, -2.5, air.z * 0.7)
	if cam != null:
		# Leaves cross the road from upwind, low down: a few in a breeze, a stream in a gale.
		var open := wind.exposure(here)
		var carried := smoothstep(2.0, 24.0, blowing) * lerpf(0.5, 1.0, open) * (1.0 - snow_lies)      # under snow there are none to carry
		var look := -cam.global_transform.basis.z
		look.y = 0.0
		var drift := Vector3(air.x, 0.0, air.z) * 0.8
		_leaves.emitting = carried > 0.03
		_leaves.amount_ratio = clampf(carried, 0.05, 1.0)
		_leaf_mat.direction = (drift + Vector3.UP * 0.6).normalized() if drift.length() > 0.1 else Vector3.UP
		_leaf_mat.initial_velocity_min = drift.length() * 0.6
		_leaf_mat.initial_velocity_max = drift.length() * 1.1
		_leaf_mat.gravity = Vector3(air.x * 0.25, -1.2, air.z * 0.25)
		var ground := here.y - (cam.global_position.y - car.global_position.y if car != null else 2.0)
		_leaves.global_position = Vector3(here.x, ground + 1.0, here.z) + look.normalized() * 16.0 - drift * (_leaves.lifetime * 0.45)
		# In a snowstorm it is loose snow that sweeps across the road.
		var torn := maxf(smoothstep(0.3, 0.8, rain) * smoothstep(15.0, 26.0, blowing), smoothstep(0.4, 1.0, snowing) * smoothstep(9.0, 20.0, blowing)) * open
		_sheets.emitting = torn > 0.03
		_sheets.amount_ratio = clampf(torn, 0.05, 1.0)
		_sheet_mat.direction = (drift + Vector3.UP * 0.5).normalized() if drift.length() > 0.1 else Vector3.UP
		_sheet_mat.initial_velocity_min = drift.length() * 0.7
		_sheet_mat.initial_velocity_max = drift.length() * 1.0
		_sheet_mat.gravity = Vector3(0, -0.6, 0)
		_sheets.global_position = Vector3(here.x, ground + 0.3, here.z) + look.normalized() * 18.0 - drift * (_sheets.lifetime * 0.45)
	var day := 0.6
	if sky != null:
		day = clampf(0.2 + sky.sun_elevation / 30.0, 0.2, 0.6)
	if rain > 0.01 and cam != null:
		# The streaks lean back with the speed of the car, and the box sits ahead of the camera.
		var vel := car.linear_velocity if car != null else Vector3.ZERO
		var fall := Vector3(air.x * 0.75, -17.0, air.z * 0.75) - vel * 0.55
		_drop_mat.direction = fall.normalized()
		var speed := fall.length()
		_drop_mat.initial_velocity_min = speed * 0.9
		_drop_mat.initial_velocity_max = speed * 1.1
		var ahead := -cam.global_transform.basis.z
		ahead.y = 0.0
		_drops.global_position = cam.global_position + ahead.normalized() * 9.0 - fall.normalized() * (speed * _drops.lifetime * 0.5)
		_drop_look.albedo_color = Color(day * 1.3, day * 1.36, day * 1.45, (0.16 + 0.10 * rain) * smoothstep(0.0, 0.08, rain))
	if cam != null:
		var bright := day * lerpf(1.5, 1.25, smoothstep(0.2, 0.6, day))
		_flakes.follow(dt, snowing, air, cam, car.linear_velocity if car != null else Vector3.ZERO, Color(bright, bright * 1.02, bright * 1.06))
	# Spray is seen at night too: by the tail lamps, the moon and what the wet road throws back.
	spray_day = maxf(day, 0.36)
	_spray_look.albedo_color = Color(spray_day * 1.25, spray_day * 1.28, spray_day * 1.33)
	# Leaves take the light of the day: dull under rain cloud, dark at night.
	# Not so dark that street lamps and headlights could not show them.
	var leaf_light := maxf(day / 0.6 * lerpf(1.0, 0.5, overcast), 0.45)
	_leaf_look.set_shader_parameter("bright", leaf_light)


func _physics_process(dt: float) -> void:
	wind.advance(dt)
	if car != null and car.def != null:
		# A gale shoves the car sideways; ordinary wind does not.
		var right := car.global_transform.basis.x
		push = wind.side_push(car.global_position, right, side_area(car.def), car.mass, car.linear_velocity.length()) * (1.0 - Tunnels.depth_at(car.global_position))
		if push != 0.0:
			# It catches the body ahead of the middle, so the nose is turned downwind as well.
			car.apply_force(right * push * car.mass, -car.global_transform.basis.z * wind.push_ahead)
	if changing and running and pinned < 0.0:
		_owed += dt * speed
		while _owed >= STEP:
			_owed -= STEP
			_step(STEP)
		_road_effects()
	if _drops == null:
		return
	# Spray behind the player's wheels: none on a dry road, more as it gets wetter.
	# On snow it is powder.
	var spray := maxf(smoothstep(0.25, 0.65, wetness), snow_lies * 0.8)
	var wet := spray > 0.05
	if car != null:
		var speed_now := car.linear_velocity.length()
		var dry_place := Tunnels.shelter(car.global_position)
		for k in mini(car.wheels.size(), _spray.size()):
			var w := car.wheels[k]
			var p := _spray[k]
			p.emitting = wet and w.grounded and speed_now > 11.0 and dry_place <= 0.0
			p.amount_ratio = spray
			p.global_position = w.contact + Vector3.UP * 0.15
			var m := p.process_material as ParticleProcessMaterial
			m.direction = (Vector3.UP * 0.6 - car.linear_velocity.normalized() * 0.4).normalized() if speed_now > 1.0 else Vector3.UP
			m.initial_velocity_max = 1.2 + speed_now * 0.12
			m.scale_max = clampf(0.8 + speed_now * 0.06, 1.0, 3.2)
			m.scale_min = m.scale_max * 0.5

	# Other moving cars trail one cloud each.
	# Those further off are looked at every fourth step, turn and turn about.
	var turn := Engine.get_physics_frames()
	for other: RigidBody3D in KnockableCar.everyone():
		turn += 1
		if turn % 4 != 0 and (car == null or other.global_position.distance_squared_to(car.global_position) > 80.0 * 80.0):
			continue
		var going: bool = wet and other.visible and other.cruise.length() > 11.0 and not other.crashed and Tunnels.shelter(other.global_position) <= 0.0
		var e: GPUParticles3D = _others.get(other)
		if e == null:
			if not going:
				continue
			e = _make_spray(30, 1.0)
			(e.process_material as ParticleProcessMaterial).scale_min = 2.2
			(e.process_material as ParticleProcessMaterial).scale_max = 4.0
			_others[other] = e
		e.emitting = going
		e.amount_ratio = spray
		if going:
			e.global_position = other.global_position - other.cruise.normalized() * 1.6 + Vector3.UP * 0.3
	for key: Variant in _others.keys():
		if not is_instance_valid(key):
			(_others[key] as Node).queue_free()
			_others.erase(key)


## A soft round blob, for spray and splashes.
static func soft_dot() -> GradientTexture2D:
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
	return puff


## The side of a car as the wind sees it, in square metres.
static func side_area(def: CarDefinition) -> float:
	return def.collision_size.z * (def.collision_size.y + 0.35)
