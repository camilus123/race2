class_name Ambience
extends Node3D
## The place itself: the sea below the road, gulls over it and small birds in the scrub by day,
## crickets after dark. All of it gives way to rain and wind, and sinks under the car's own noise
## as it gathers speed.

var sky: SkyEnv
var weather: Weather
var car: Node3D
var sea_level := 0.0
var has_sea := false

var levels := {}              # what each is playing at, in dB, for the tests
var calls := 0                # bird calls so far
var _surf: AudioStreamPlayer
var _crickets: AudioStreamPlayer
var _birds: Array[AudioStreamPlayer3D] = []
var _next_call := 3.0
var _rng := RandomNumberGenerator.new()


func setup(sky_env: SkyEnv, weather_node: Weather, player: Node3D, sea: float, with_sea: bool) -> void:
	sky = sky_env
	weather = weather_node
	car = player
	sea_level = sea
	has_sea = with_sea
	_rng.seed = 31
	_surf = Sounds.looper(self, "surf", "Weather")
	_crickets = Sounds.looper(self, "crickets", "Weather")
	for k in 2:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 30.0
		p.max_distance = 400.0
		p.bus = "Weather"
		p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(p)
		_birds.append(p)


## How loud the sea is, in dB, from `height` metres above it with the wind at `blowing` m/s and
## the car doing `speed` m/s.
static func surf_db(height: float, blowing: float, speed: float) -> float:
	return lerpf(-13.0, -46.0, smoothstep(8.0, 220.0, height)) + lerpf(0.0, 5.0, clampf(blowing / 25.0, 0.0, 1.0)) + 3.0 * smoothstep(25.0, 45.0, blowing) - 7.0 * clampf(speed / 45.0, 0.0, 1.0)


func _process(dt: float) -> void:
	if car == null:
		return
	var here := car.global_position
	var speed := (car as RigidBody3D).linear_velocity.length() if car is RigidBody3D else 0.0
	var rain := maxf(weather.rain, weather.snow_lies) if weather != null else 0.0      # crickets and birds keep quiet in snow as well
	var blowing := weather.wind.speed if weather != null else 3.0
	var sun := sky.sun_elevation if sky != null else 30.0
	var height := here.y - sea_level
	levels["surf"] = surf_db(height, blowing, speed) if has_sea else -80.0
	Sounds.drive(_surf, levels["surf"], lerpf(0.95, 1.08, clampf(blowing / 25.0, 0.0, 1.0)))
	# Crickets want a dry, still, warm night.
	var night := smoothstep(-1.0, -7.0, sun) * (1.0 - smoothstep(0.0, 0.08, rain)) * (1.0 - smoothstep(9.0, 16.0, blowing))
	if weather != null:
		night *= 1.0 - smoothstep(0.2, 0.6, weather.wetness)
	levels["crickets"] = (lerpf(-50.0, -23.0, night) - 9.0 * clampf(speed / 40.0, 0.0, 1.0)) if night > 0.02 else -80.0
	Sounds.drive(_crickets, levels["crickets"])
	# Birds call now and then by day, in fair weather: gulls where the sea is close, others inland.
	var fair := smoothstep(2.0, 8.0, sun) * (1.0 - smoothstep(0.0, 0.15, rain)) * (1.0 - smoothstep(12.0, 19.0, blowing))
	levels["birds"] = fair
	_next_call -= dt
	if _next_call <= 0.0:
		_next_call = _rng.randf_range(3.0, 11.0) / maxf(fair, 0.2)
		if fair > 0.1 and speed < 50.0:
			var gull := has_sea and height < 140.0 and _rng.randf() < 0.6
			var name := ("gull_%d" % _rng.randi_range(1, 3)) if gull else ("bird_%d" % _rng.randi_range(1, 4))
			var s := Sounds.stream(name)
			for p in _birds:
				if s != null and not p.playing:
					var a := _rng.randf() * TAU
					var far := _rng.randf_range(35.0, 110.0)
					p.global_position = here + Vector3(cos(a) * far, _rng.randf_range(4.0, 30.0) if gull else _rng.randf_range(0.5, 5.0), sin(a) * far)
					p.stream = s
					p.volume_db = _rng.randf_range(-9.0, -2.0) + linear_to_db(maxf(fair, 0.05))
					p.pitch_scale = _rng.randf_range(0.92, 1.1)
					p.play()
					calls += 1
					break
