class_name MountainSounds
extends Node3D
## The place itself on a mountain road (see Ambience for the coast): wind that grows with height and with how
## bare the ground is, its sough in the trees, streams where they run, woodland birds by day and choughs up
## among the rocks, cowbells where there are meadows. Nights are quiet. All of it sinks under the car's own
## noise as it gathers speed. A track asks for it with a "sounds" block.

const LISTEN := 0.25            # seconds between looks at the ground around the car
const STREAM_TO := 130.0
const BELLS_TO := 420.0

var levels := {}                # what each is playing at, in dB, for the tests
var calls := {}                 # kind of bird or bell -> how many so far
var bare := 0.0                 # 0 in the forest .. 1 on open ground, around the car
var sky: SkyEnv
var weather: Weather
var car: Node3D
var _cover: GroundCover
var _low := 800.0
var _high := 1600.0
var _water := PackedVector3Array()
var _herds: Array = []          # [middle, [[bell, place, seconds until it rings], ...]]
var _wind: AudioStreamPlayer
var _trees: AudioStreamPlayer
var _stream: AudioStreamPlayer3D
var _voices: Array[AudioStreamPlayer3D] = []
var _next_call := 2.0
var _look := 0.0
var _bare_now := 0.0
var _rng := RandomNumberGenerator.new()


func setup(world: TrackWorld, weather_node: Weather, player: Node3D) -> void:
	sky = world.sky
	weather = weather_node
	car = player
	_cover = world.cover
	var own: Dictionary = world.track.info["sounds"]
	_low = own.get("low_m", _low)
	_high = own.get("high_m", _high)
	_rng.seed = 47
	_wind = Sounds.looper(self, "wind_height", "Weather")
	_trees = Sounds.looper(self, "wind_trees", "Weather")
	_stream = _voice(12.0, STREAM_TO)
	_stream.stream = Sounds.stream("stream", true)
	for k in 5:
		_voices.append(_voice(24.0, 500.0))
	if world.places != null:
		for line in world.places.stream_points:
			_water.append_array(line)
		for m: Array in world.places.info.get("meadows", []):
			var mid := Vector3(m[1], world.track.near.height_at(m[1], m[2]), m[2])
			var herd: Array = []
			for k in _rng.randi_range(3, 5):
				var at := mid + Vector3(_rng.randf_range(-28.0, 28.0), 1.0, _rng.randf_range(-28.0, 28.0))
				herd.append([_rng.randi_range(1, 4), at, _rng.randf_range(0.0, 6.0)])
			_herds.append([mid, herd])


func _voice(near: float, reach: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.unit_size = near
	p.max_distance = reach
	p.bus = "Weather"
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(p)
	return p


## How loud the wind is from its place alone, in dB: `up` is 0 in the valley and 1 at the pass, `open` 0 in
## the forest and 1 on bare ground.
static func wind_db(up: float, open: float, blowing: float, speed: float) -> float:
	return lerpf(-44.0, -19.5, clampf(up * (0.45 + 0.55 * open), 0.0, 1.0)) + lerpf(-3.0, 9.0, clampf(blowing / 20.0, 0.0, 1.0)) + 3.0 * smoothstep(21.0, 45.0, blowing) - 6.0 * clampf(speed / 40.0, 0.0, 1.0)


func _process(dt: float) -> void:
	if car == null:
		return
	var here := car.global_position
	var speed := (car as RigidBody3D).linear_velocity.length() if car is RigidBody3D else 0.0
	var rain := maxf(weather.rain, weather.snow_lies) if weather != null else 0.0      # birds and cows are not about in snow either
	var wet := weather.wetness if weather != null else 0.0
	var blowing := weather.wind.speed if weather != null else 3.0
	var sun := sky.sun_elevation if sky != null else 30.0
	_look -= dt
	if _look <= 0.0:
		_look = LISTEN
		_look_around(here, wet)
	bare = lerpf(bare, _bare_now, 1.0 - exp(-dt * 0.8))
	var up := clampf((here.y - _low) / (_high - _low), 0.0, 1.0)
	levels["wind"] = wind_db(up, bare, blowing, speed)
	Sounds.drive(_wind, levels["wind"], lerpf(0.88, 1.12, clampf(blowing / 20.0, 0.0, 1.0)))
	levels["trees"] = lerpf(-62.0, -31.0, 1.0 - bare) - 6.0 * smoothstep(0.0, -7.0, sun) + lerpf(-5.0, 10.0, clampf(blowing / 16.0, 0.0, 1.0)) + 4.0 * smoothstep(21.0, 45.0, blowing) - 8.0 * clampf(speed / 40.0, 0.0, 1.0)
	Sounds.drive(_trees, levels["trees"], lerpf(0.92, 1.1, clampf(blowing / 16.0, 0.0, 1.0)))

	# Birds and bells keep to fair weather, birds to daylight, and cows are not about in the dark either.
	var fair := smoothstep(1.0, 7.0, sun) * (1.0 - smoothstep(0.0, 0.15, rain)) * (1.0 - smoothstep(12.0, 19.0, blowing))
	levels["birds"] = fair
	_next_call -= dt
	if _next_call <= 0.0:
		_next_call = _rng.randf_range(1.5, 6.5) / maxf(fair, 0.2) * (1.0 + bare)
		if fair > 0.1 and speed < 35.0:
			var kind := "wood"
			if bare > 0.6 and up > 0.55:
				kind = "chough"
			elif bare < 0.4 and _rng.randf() < 0.12:
				kind = "drum"
			_call(kind, "drum" if kind == "drum" else "%s_%d" % [kind, _rng.randi_range(1, 5 if kind == "wood" else 2)], here, fair)
	levels["bells"] = -80.0
	# In a storm the setting asks for they stand still with their backs to it.
	var grazing := smoothstep(-2.0, 4.0, sun) * (1.0 - smoothstep(0.3, 0.8, rain)) * (1.0 - smoothstep(6.0, 24.0, weather.wind.extra() if weather != null else 0.0))
	if grazing > 0.05:
		for herd: Array in _herds:
			var far := here.distance_to(herd[0])
			if far > BELLS_TO:
				continue
			for cow: Array in herd[1]:
				cow[2] -= dt
				if cow[2] <= 0.0:
					# A cow that pulls at the grass rings a few times, then stands and chews.
					cow[2] = _rng.randf_range(0.6, 2.0) if _rng.randf() < 0.6 else _rng.randf_range(4.0, 14.0)
					_ring("cowbell_%d" % cow[0], cow[1], linear_to_db(grazing) + _rng.randf_range(-13.0, -5.0))
			levels["bells"] = maxf(levels["bells"], -9.0 + linear_to_db(24.0 / maxf(far, 24.0)))


func _look_around(here: Vector3, wet: float) -> void:
	if _cover != null:
		var trees := 0.0
		for k in 8:
			var at := Vector2(here.x, here.z) + Vector2.from_angle(k * TAU / 8.0) * (18.0 if k % 2 == 0 else 45.0)
			trees += _cover.at(at.x, at.y).r
		_bare_now = clampf(1.0 - trees / 8.0 * 1.5, 0.0, 1.0)
	var near := STREAM_TO
	var spot := Vector3.ZERO
	for p in _water:
		var d := p.distance_to(here)
		if d < near:
			near = d
			spot = p
	levels["stream"] = -80.0
	if near < STREAM_TO and _stream.stream != null:
		# The nearest water moves along with the car, so the sound glides instead of jumping between bends.
		_stream.global_position = spot if not _stream.playing else _stream.global_position.lerp(spot, 0.45)
		_stream.volume_db = lerpf(-15.0, -7.0, smoothstep(0.3, 1.0, wet)) + linear_to_db(clampf((STREAM_TO - near) / 40.0, 0.0001, 1.0))
		levels["stream"] = _stream.volume_db + linear_to_db(12.0 / maxf(near, 12.0))
		if not _stream.playing:
			_stream.play(randf() * _stream.stream.get_length())
	elif _stream.playing:
		_stream.stop()


func _call(kind: String, sound: String, here: Vector3, fair: float) -> void:
	var a := _rng.randf() * TAU
	var far := _rng.randf_range(25.0, 90.0) * (1.7 if kind == "chough" else 1.0)
	var at := here + Vector3(cos(a) * far, _rng.randf_range(4.0, 14.0) if kind != "chough" else _rng.randf_range(25.0, 60.0), sin(a) * far)
	if _ring(sound, at, _rng.randf_range(-9.0, -1.0) + linear_to_db(maxf(fair, 0.05))):
		calls[kind] = int(calls.get(kind, 0)) + 1


func _ring(sound: String, at: Vector3, db: float) -> bool:
	var s := Sounds.stream(sound)
	if s == null:
		return false
	for p in _voices:
		if not p.playing:
			p.global_position = at
			p.stream = s
			p.volume_db = db
			p.pitch_scale = _rng.randf_range(0.96, 1.05)
			p.play()
			if sound.begins_with("cowbell"):
				calls["bell"] = int(calls.get("bell", 0)) + 1
			return true
	return false
