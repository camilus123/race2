class_name Puddles
extends Node3D
## Splashes: a wheel that runs through standing water throws it up.
## Where the water stands is worked out here exactly as the road's shader draws it
## (shaders/road.gdshader, "hollow" and "puddle"), from the place on the road and how full the
## weather has the puddles. Settings are under "splash" in data/weather/weather.json.

var weather: Weather
var car: Car
var rumble: Rumble
var track: TrackData

var thrown := 0               # particles thrown up so far, for the tests
var in_water := 0.0           # 0..1: how deep the player's wheels are in water just now, smoothed
var tug := 0.0                # metres a second squared the water is holding the player's car back by

var from_depth := 0.2         # a puddle shallower than this (0..1) throws nothing
var walking := 2.0            # metres a second: slower than this there is no splash
var full_at := 30.0           # metres a second at which a splash is as big as it gets
var drag := 0.5               # m/s2 the car loses with all four wheels in deep water at `full_at` and above
var reach := 130.0            # metres: other cars further than this from the player throw nothing
var loud := 1.0

var _sheets: GPUParticles3D
var _drops: GPUParticles3D
var _sheet_look: StandardMaterial3D
var _drop_look: StandardMaterial3D
var _sound: AudioStreamPlayer
var hits := 0                 # times the car has struck a puddle with a slap, for the tests
var _dry_for := 9.0           # seconds the wheels have been out of water
var _slap_wait := 0.0
var _rng := RandomNumberGenerator.new()
var _hint := -1
var _tick := 0
var _hints := {}              # other car -> where on the track it was last


func setup(weather_node: Weather, player: Car, track_data: TrackData, settings: Dictionary) -> void:
	weather = weather_node
	car = player
	track = track_data
	from_depth = float(settings.get("from_depth", from_depth))
	walking = float(settings.get("walking", walking))
	full_at = maxf(float(settings.get("full_at", full_at)), walking + 1.0)
	drag = clampf(float(settings.get("drag", drag)), 0.0, 2.0)
	reach = float(settings.get("reach", reach))
	loud = float(settings.get("loud", loud))
	_rng.seed = 77
	_sound = Sounds.looper(self, "splash_rush", "Effects")
	if DisplayServer.get_name() == "headless":
		return
	# A blob with no edge to it: thick in the middle, thinning away to nothing.
	var puff := Weather.soft_dot()
	puff.gradient.add_point(0.35, Color(1, 1, 1, 0.2))
	puff.gradient.add_point(0.7, Color(1, 1, 1, 0.04))
	_sheet_look = _look(puff, 0.4, true)
	_drop_look = _look(puff, 0.95, false)
	# Both are made, and run once, here, so that the first puddle of a run costs nothing extra.
	# Sheets are soft white puffs that run together into a fan of spray; drops are thin bright
	# streaks lying along the way they fly.
	_sheets = _emitter(1200, 0.5, _sheet_look, Vector2(1.2, 1.2), 0.7, 1.3, false)
	_drops = _emitter(2200, 0.6, _drop_look, Vector2(0.06, 0.36), 0.7, 1.4, true)


func _look(tex: Texture2D, alpha: float, puffs: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.86, 0.9, 0.94, alpha)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if puffs:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	# Lit by the day, the lamps and the headlights, like the water it is.
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX       # four sums a particle, not one a pixel
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.backlight_enabled = true
	m.backlight = Color(0.5, 0.5, 0.5)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if puffs:
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 0.4
	m.disable_receive_shadows = true
	# Its own share of the day's light is set every frame (see _process): a sheet of water facing
	# the camera gets next to nothing from a sun overhead.
	m.emission_enabled = true
	m.emission = Color(0.8, 0.84, 0.9)
	m.emission_energy_multiplier = 0.0
	return m


func _emitter(amount: int, life: float, look: StandardMaterial3D, shape: Vector2, small: float, big: float, streaks: bool) -> GPUParticles3D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.35))
	grow.add_point(Vector2(1.0, 1.0))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	var m := ParticleProcessMaterial.new()
	m.gravity = Vector3(0, -9.8, 0)
	m.damping_min = 1.5
	m.damping_max = 3.0
	m.scale_min = small
	m.scale_max = big
	m.scale_curve = grow_tex
	m.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = shape
	quad.material = look
	var p := GPUParticles3D.new()
	p.process_material = m
	p.draw_pass_1 = quad
	p.amount = amount
	p.lifetime = life
	p.emitting = false       # nothing of its own accord: every particle is thrown by a wheel
	p.local_coords = false
	if streaks:
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	p.fixed_fps = 0
	p.visibility_aabb = AABB(Vector3(-200, -30, -200), Vector3(400, 60, 400))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(p)
	return p


# ---------------------------------------------------------------- where the water stands
# The same sums as in shaders/ground.gdshaderinc, in whole numbers of 32 bits.
static func _hash(x: float, y: float) -> float:
	var qx := (int(floorf(x)) * 1597334673) & 0xFFFFFFFF
	var qy := (int(floorf(y)) * 3812015801) & 0xFFFFFFFF
	var n := ((qx ^ qy) * 1597334673) & 0xFFFFFFFF
	n = ((n ^ (n >> 15)) * 2246822519) & 0xFFFFFFFF
	return float(n >> 8) / 16777216.0


static func _noise(x: float, y: float) -> float:
	var ix := floorf(x)
	var iy := floorf(y)
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	return lerpf(lerpf(_hash(ix, iy), _hash(ix + 1.0, iy), fx), lerpf(_hash(ix, iy + 1.0), _hash(ix + 1.0, iy + 1.0), fx), fy)


static func _fbm(x: float, y: float) -> float:
	return _noise(x, y) * 0.5 + _noise(x * 2.03, y * 2.03) * 0.25 + _noise(x * 4.01, y * 4.01) * 0.125 + _noise(x * 8.07, y * 8.07) * 0.125


## How much water stands at a place on the road, 0 (none) .. 1 (a full puddle): `across` metres
## from the road's left edge, `along` metres down it, with the puddles `pool` full (0..1).
static func water(across: float, along: float, road_width: float, pool: float) -> float:
	if pool <= 0.0 or across < 0.0 or across > road_width:
		return 0.0
	var lane := absf(absf(across - road_width * 0.5) - road_width * 0.25)
	var tracks := 1.0 - smoothstep(0.25, 0.75, absf(lane - 0.75))
	var hollow := _fbm(across * 0.30 + 11.3, along * 0.07 + 11.3) + tracks * 0.10 \
			- 0.25 * (1.0 - smoothstep(0.0, 0.5, minf(across, road_width - across)))
	return smoothstep(0.80 - 0.24 * pool, 0.88 - 0.24 * pool, hollow) * pool


## The same for a place in the world. Returns [water, track index] (pass the index back as `hint`).
func water_at(pos: Vector3, hint := -1) -> Array:
	if track == null or weather == null or weather.puddles <= 0.0 or Tunnels.shelter(pos) > 0.0:
		return [0.0, hint]
	var i := _near(pos, hint)
	var t := track.tangent(i)
	var right := t.cross(Vector3.UP).normalized()
	var off := pos - track.points[i]
	if absf(off.y) > 2.5:
		return [0.0, i]
	var wide := track.width_at(i)
	return [water(off.dot(right) + wide * 0.5, i * track.spacing + off.dot(t), wide, weather.puddles), i]


## The point of the road nearest a place, walking there from where it was last time (`hint`):
## a step or two a tick, where a fresh search looks at hundreds of points.
func _near(pos: Vector3, hint: int) -> int:
	var n := track.points.size()
	if hint < 0 or hint >= n:
		return track.nearest_index(pos)
	var i := hint
	var best := Vector2(track.points[i].x - pos.x, track.points[i].z - pos.z).length_squared()
	for way: int in [1, -1]:
		var moved := false
		while i + way >= 0 and i + way < n:
			var d := Vector2(track.points[i + way].x - pos.x, track.points[i + way].z - pos.z).length_squared()
			if d >= best:
				break
			best = d
			i += way
			moved = true
		if moved:
			break
	# Where the road doubles back, walking along it can end at a bend beside the wrong leg, as after the car
	# was put back on the road somewhere else. Then the whole road is looked at, now and then.
	if track.stacked and best > 81.0 and _tick % 12 == 0:
		return track.nearest_index(pos)
	return i


## How big a splash a wheel makes: 0 = none .. 1 = a wall of water. Nothing in shallow water or at
## a crawl; bigger with depth and with speed.
func splash(depth: float, speed: float) -> float:
	if depth < from_depth or speed < walking:
		return 0.0
	return smoothstep(from_depth, 0.9, depth) * (0.12 + 0.88 * smoothstep(walking, full_at, speed))


# ---------------------------------------------------------------- every step
func _physics_process(dt: float) -> void:
	var t0 := Perf.begin()
	_step(dt)
	Perf.end("puddles", t0)


func _step(dt: float) -> void:
	_tick += 1
	var deepest := 0.0
	var held := 0.0
	if car != null and weather != null and weather.puddles > 0.0 and track != null:
		var v := car.linear_velocity
		var speed := v.length()
		var right := car.global_transform.basis.x
		var mid := car.global_position
		for w in car.wheels:
			if not w.grounded:
				continue
			var got := water_at(w.contact, _hint)
			_hint = got[1]
			var depth: float = got[0]
			var size := splash(depth, speed)
			if size <= 0.0:
				continue
			deepest = maxf(deepest, size)
			# The back wheels follow in the water the front ones have just parted: half as much.
			var leading := (w.contact - mid).dot(v) > 0.0
			_throw(w.contact, v, right * signf((w.contact - mid).dot(right)), size, 1.0 if leading else 0.5)
			if drag > 0.0 and speed > 1.0:
				# Water in the way of a tyre holds it back, a little, and more at speed: with the
				# wheels of one side in it the car is tugged gently towards that side.
				var hold := drag * 0.25 * smoothstep(from_depth, 0.9, depth) * minf(speed / full_at, 1.0) ** 2
				held += hold
				car.apply_force(-v / speed * hold * car.mass, w.contact - mid)
	tug = held
	# Striking a puddle after dry road is a slap and a sheet of water; staying in one is a rush.
	_slap_wait -= dt
	if deepest > 0.12:
		if _dry_for > 0.25 and _slap_wait <= 0.0 and car != null:
			_slap_wait = 0.45
			hits += 1
			Sounds.play("splash_hit_%d" % (1 + hits % 3), lerpf(-20.0, -5.0, deepest) + linear_to_db(maxf(loud, 0.01)), _rng.randf_range(0.9, 1.12))
		_dry_for = 0.0
	else:
		_dry_for += dt
	in_water = lerpf(in_water, deepest, 1.0 - exp(-dt * (30.0 if deepest > in_water else 4.0)))
	if rumble != null:
		rumble.splash = in_water
	# Other cars: one look under each front wheel, every fourth step, turn and turn about.
	if weather != null and weather.puddles > 0.0 and track != null and car != null:
		var n := 0
		for other: RigidBody3D in KnockableCar.everyone():
			n += 1
			if (n + _tick) % 4 != 0 or not other.visible or other.crashed:
				continue
			var ov: Vector3 = other.cruise if not other.live else other.linear_velocity
			var ospeed := ov.length()
			var away := other.global_position.distance_to(car.global_position)
			if ospeed < walking or away > reach:
				continue
			var oright := other.global_transform.basis.x
			var ahead := -other.global_transform.basis.z
			var hint: int = _hints.get(other, -1)
			for side: float in [-1.0, 1.0]:
				var at: Vector3 = other.global_position + oright * side * other.def.half_track + ahead * 1.2
				var got := water_at(at, hint)
				hint = got[1]
				var size := splash(got[0], ospeed)
				if size > 0.0:
					at.y = track.points[hint].y + 0.02
					# Fewer the further off: at the edge of `reach` a quarter of them.
					_throw(at, ov, oright * side, size, 4.0 * lerpf(1.0, 0.25, away / reach))
			_hints[other] = hint
		if _tick % 600 == 0:
			for key: Variant in _hints.keys():
				if not is_instance_valid(key):
					_hints.erase(key)


## Water thrown from under a wheel at `at`, by a car moving at `v`: sheets to the side the wheel is
## on (`out`) and a few inwards, with drops flying further. `share` scales how many.
func _throw(at: Vector3, v: Vector3, out: Vector3, size: float, share: float) -> void:
	var speed := v.length()
	var ahead := v / maxf(speed, 0.01)
	var sheets := size * 1.7 * share
	var drops := size * 2.4 * share
	var n_sheets := int(sheets) + (1 if _rng.randf() < sheets - int(sheets) else 0)
	var n_drops := int(drops) + (1 if _rng.randf() < drops - int(drops) else 0)
	thrown += n_sheets + n_drops
	if _sheets == null:
		return
	var throw := 1.5 + speed * 0.2 * size
	for k in n_sheets + n_drops:
		var drop := k >= n_sheets
		var side := out * (1.0 if _rng.randf() < 0.75 else -0.6)
		var dir := side * _rng.randf_range(0.5, 1.0) + Vector3.UP * _rng.randf_range(0.3, 0.75 if drop else 0.5) + ahead * _rng.randf_range(-0.15, 0.3)
		# Water struck by a tyre is thrown on ahead as well as aside: it keeps most of the car's
		# speed, so the splash stays by the car and is gone before a camera following can reach it.
		var vel := dir * throw * (_rng.randf_range(0.8, 1.3) if drop else _rng.randf_range(0.6, 1.0)) + v * _rng.randf_range(0.45, 0.7)
		var grown := (0.45 + 0.55 * size) * _rng.randf_range(0.7, 1.2)
		var xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * (1.0 if drop else grown)), at + Vector3.UP * 0.05 + side * 0.12)
		var flags := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_ROTATION_SCALE
		(_drops if drop else _sheets).emit_particle(xf, vel, Color.WHITE, Color.WHITE, flags)


func _process(_dt: float) -> void:
	# The rush of water under the car: there while the wheels are in it, gone a moment after, so a
	# long puddle is one sound and not a string of them.
	var pace := car.linear_velocity.length() if car != null else 0.0
	Sounds.drive(_sound, (lerpf(-40.0, -9.0, pow(in_water, 0.6) * clampf(pace / full_at, 0.15, 1.0)) + linear_to_db(maxf(loud, 0.01))) if in_water > 0.02 else -80.0,
			lerpf(0.7, 1.1, clampf(pace / 50.0, 0.0, 1.0)))
	if _sheets == null or weather == null:
		return
	# The two clouds of particles stay around the player, so that they are never out of sight of
	# the camera's reckoning; the water itself stays where it was thrown.
	if car != null:
		_sheets.global_position = car.global_position
		_drops.global_position = car.global_position
	# Carried by the wind.
	var cam := get_viewport().get_camera_3d()
	var air := weather.wind.dir3() * weather.wind.speed_at(cam.global_position if cam != null else Vector3.ZERO)
	_sheet_look.emission_energy_multiplier = weather.spray_day * 0.6
	_drop_look.emission_energy_multiplier = weather.spray_day * 0.7
	(_sheets.process_material as ParticleProcessMaterial).gravity = Vector3(air.x * 0.5, -7.0, air.z * 0.5)
	(_drops.process_material as ParticleProcessMaterial).gravity = Vector3(air.x * 0.25, -9.8, air.z * 0.25)
