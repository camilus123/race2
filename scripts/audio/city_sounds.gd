class_name CitySounds
extends Node3D
## The place itself on a drive through a town (see Ambience for the coast and MountainSounds for a pass): the hum of
## the town all round, the wash of a motorway, woods with their birds, sparrows, pigeons and crows among the houses,
## rain on roofs, church bells and trains far off, and once in a while a horn or a siren. Nights are quieter, and so
## is everything when snow lies. All of it sinks under the car's own noise as it gathers speed.
## A track asks for it with "sounds": {"file": ...}; the file says what is where (see docs/TRACK_PIPELINE.md).

const BELLS_TO := 750.0         # metres
const TRAIN_NEAR := 230.0       # a train is only heard, so it keeps its distance
const TRAIN_TO := 650.0
const LISTEN := 0.25            # seconds between looks at the place

var levels := {}                # what each is playing at, in dB, for the tests
var calls := {}                 # kind of bird, bell, train and so on -> how many so far
var town := 0.0                 # 0 in the open .. 1 among tall houses
var woods := 0.0
var fast := 0.0                 # 1 on a motorway
var sky: SkyEnv
var weather: Weather
var car: Node3D
var _track: TrackData
var _place: Dictionary
var _rows := {}                 # town, woods, fast -> how much, every _step metres of the road
var _step := 25.0
var _now := Vector3.ZERO        # the three of them where the car is
var _hint := -1
var _look := 0.0
var _hum: AudioStreamPlayer
var _wash: AudioStreamPlayer
var _trees: AudioStreamPlayer
var _roofs: AudioStreamPlayer
var _crickets: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer3D] = []
var _bell: AudioStreamPlayer3D
var _train: AudioStreamPlayer3D
var _strokes := 0
var _next_stroke := 0.0
var _bells_rest := 12.0         # seconds until bells may ring again
var _rung := {}                 # church -> when, in seconds
var _clock := 0.0
var _hour := -1
var _rail: Array = []           # the points the train runs along, and how far along it is
var _rail_at := 0.0
var _rail_way := 1.0
var _next_train := 15.0
var _next_call := 2.0
var _next_far := 25.0
var _rng := RandomNumberGenerator.new()


## What a track's sounds file says, or nothing.
static func read(track: TrackData) -> Dictionary:
	var file := String((track.info.get("sounds", {}) as Dictionary).get("file", ""))
	if file == "":
		return {}
	var got: Variant = JSON.parse_string(FileAccess.get_file_as_string(Data.resolve(track.folder.path_join(file))))
	if not got is Dictionary:
		push_error("CitySounds: cannot read %s" % file)
		return {}
	return got


func setup(world: TrackWorld, weather_node: Weather, player: Node3D, place: Dictionary) -> void:
	sky = world.sky
	weather = weather_node
	car = player
	_track = world.track
	_place = place
	_step = float(place.get("step", 25.0))
	for what: String in ["town", "woods", "fast"]:
		_rows[what] = PackedFloat32Array(place.get(what, []))
	_rng.seed = 53
	_hum = Sounds.looper(self, "city_hum", "Weather")
	_wash = Sounds.looper(self, "city_wash", "Weather")
	_trees = Sounds.looper(self, "wind_trees", "Weather")
	_roofs = Sounds.looper(self, "rain_roofs", "Weather")
	_crickets = Sounds.looper(self, "crickets", "Weather")
	for k in 4:
		_voices.append(_voice(24.0, 700.0))
	_bell = _voice(90.0, 1100.0)
	_bell.stream = Sounds.stream("church_bell")
	_bell.max_polyphony = 5          # one stroke rings on into the next
	_bell.max_db = -14.0             # not louder right below the tower either
	_train = _voice(80.0, 900.0)


func _voice(near: float, reach: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.unit_size = near
	p.max_distance = reach
	p.bus = "Weather"
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(p)
	return p


## How much of the town is up and about at an hour of the clock, 0..1.
static func awake(hour: float) -> float:
	return smoothstep(4.5, 7.0, hour) * (1.0 - smoothstep(19.5, 24.0, hour))


## How loud the hum of the town is, in dB.
static func hum_db(houses: float, up: float, snow: float, speed: float) -> float:
	return lerpf(-34.0, -21.5, houses) + lerpf(-8.0, 0.0, up) - 7.0 * snow - 7.0 * clampf(speed / 40.0, 0.0, 1.0)


func _process(dt: float) -> void:
	if car == null:
		return
	_clock += dt
	var here := car.global_position
	var speed := (car as RigidBody3D).linear_velocity.length() if car is RigidBody3D else 0.0
	var rain := weather.rain if weather != null else 0.0
	var snow := weather.snow_lies if weather != null else 0.0
	var wet := weather.wetness if weather != null else 0.0
	var blowing := weather.wind.speed if weather != null else 3.0
	var sun := sky.sun_elevation if sky != null else 30.0
	var hour := sky.time_hours if sky != null else 12.0
	var up := awake(hour)
	var pace := clampf(speed / 40.0, 0.0, 1.0)
	_look -= dt
	if _look <= 0.0:
		_look = LISTEN
		_look_around(here)
	var near := 1.0 - exp(-dt * 1.2)
	town = lerpf(town, _now.x, near)
	woods = lerpf(woods, _now.y, near)
	fast = lerpf(fast, _now.z, near)

	levels["hum"] = hum_db(town, up, snow, speed)
	Sounds.drive(_hum, levels["hum"])
	# Tyres hiss louder on a wet motorway; snow swallows them.
	levels["wash"] = -24.0 + lerpf(-7.0, 0.0, up) + 2.5 * wet - 8.0 * snow - 8.0 * pace + linear_to_db(maxf(fast, 0.0001))
	Sounds.drive(_wash, levels["wash"], lerpf(1.0, 1.06, wet))
	levels["trees"] = -33.0 - 6.0 * smoothstep(0.0, -7.0, sun) + lerpf(-5.0, 10.0, clampf(blowing / 16.0, 0.0, 1.0)) + 4.0 * smoothstep(21.0, 45.0, blowing) - 8.0 * pace + linear_to_db(clampf(woods * 1.8, 0.0001, 1.0))
	Sounds.drive(_trees, levels["trees"], lerpf(0.92, 1.1, clampf(blowing / 16.0, 0.0, 1.0)))
	levels["roofs"] = lerpf(-34.0, -17.0, pow(rain, 0.6)) + linear_to_db(maxf(smoothstep(0.0, 0.12, rain) * town, 0.0001)) - 6.0 * pace
	Sounds.drive(_roofs, levels["roofs"])
	# Crickets want a dry, still, warm night and something green.
	var night := smoothstep(-1.0, -7.0, sun) * (1.0 - smoothstep(0.0, 0.08, maxf(rain, snow))) * (1.0 - smoothstep(9.0, 16.0, blowing)) * (1.0 - smoothstep(0.2, 0.6, wet))
	levels["crickets"] = lerpf(-50.0, -27.0, night) - 14.0 * smoothstep(0.1, 0.7, town) - 9.0 * pace if night > 0.02 else -80.0
	Sounds.drive(_crickets, levels["crickets"])

	_birds(dt, here, speed, smoothstep(1.0, 7.0, sun) * (1.0 - smoothstep(0.0, 0.15, maxf(rain, snow))) * (1.0 - smoothstep(12.0, 19.0, blowing)))
	_far_off(dt, here, up, snow)
	_ring_bells(dt, here, hour, snow)
	_run_train(dt, here, snow)


func _look_around(here: Vector3) -> void:
	_hint = _track.nearest_index(here, _hint)
	if _track.points[_hint].distance_to(here) > 60.0:      # put down somewhere else
		_hint = _track.nearest_index(here)
	var k := _hint * _track.spacing / _step
	_now = Vector3(_row("town", k), _row("woods", k), _row("fast", k))


func _row(what: String, k: float) -> float:
	var row: PackedFloat32Array = _rows[what]
	if row.is_empty():
		return 0.0
	var i := clampi(int(k), 0, row.size() - 1)
	return lerpf(row[i], row[mini(i + 1, row.size() - 1)], clampf(k - i, 0.0, 1.0))


func _birds(dt: float, here: Vector3, speed: float, fair: float) -> void:
	levels["birds"] = fair
	_next_call -= dt
	if _next_call > 0.0:
		return
	_next_call = _rng.randf_range(2.0, 7.0) * lerpf(3.2, 1.0, clampf(woods * 2.0, 0.0, 1.0)) / maxf(fair, 0.2)
	if fair <= 0.1 or speed > 30.0:
		return
	var dice := _rng.randf()
	var kind := "wood"
	if town > 0.35 and dice > woods * 2.0:
		dice = _rng.randf()
		kind = "sparrow" if dice < 0.6 else ("pigeon" if dice < 0.82 else "crow")
	elif woods < 0.1:
		kind = "crow" if dice < 0.35 else "wood"
	var a := _rng.randf() * TAU
	var far := _rng.randf_range(22.0, 70.0) * (1.6 if kind == "crow" else 1.0)
	var at := here + Vector3(cos(a) * far, _rng.randf_range(3.0, 14.0), sin(a) * far)
	if _ring("%s_%d" % [kind, _rng.randi_range(1, {"wood": 5, "sparrow": 3}.get(kind, 2))], at, _rng.randf_range(-18.0, -9.0) + linear_to_db(maxf(fair, 0.05)), 24.0):
		calls[kind] = int(calls.get(kind, 0)) + 1


## Now and then somebody blows a horn or an ambulance goes by, streets away.
func _far_off(dt: float, here: Vector3, up: float, snow: float) -> void:
	_next_far -= dt * lerpf(0.4, 1.0, up)
	if _next_far > 0.0:
		return
	_next_far = _rng.randf_range(35.0, 95.0)
	if town < 0.4:
		return
	var siren := _rng.randf() < 0.3
	var a := _rng.randf() * TAU
	var far := _rng.randf_range(280.0, 400.0) if siren else _rng.randf_range(130.0, 260.0)
	if _ring("siren_far" if siren else "horn_far_%d" % _rng.randi_range(1, 2), here + Vector3(cos(a) * far, 12.0, sin(a) * far), (-9.0 if siren else -14.0) - 6.0 * snow, 60.0):
		var kind := "siren" if siren else "horn"
		calls[kind] = int(calls.get(kind, 0)) + 1


## A church one comes near strikes the quarters, and at the full hour the nearest one strikes the hour. They
## keep still at night.
func _ring_bells(dt: float, here: Vector3, hour: float, snow: float) -> void:
	_bells_rest -= dt
	var struck := int(hour)
	var full := _hour >= 0 and struck == (_hour + 1) % 24
	_hour = struck
	if _strokes > 0:
		_next_stroke -= dt
		if _next_stroke <= 0.0:
			_next_stroke = 2.7 / _bell.pitch_scale
			_strokes -= 1
			_bell.play()
			calls["bell"] = int(calls.get("bell", 0)) + 1
		return
	if hour < 6.0 or hour >= 22.0 or (_bells_rest > 0.0 and not full):
		return
	var best := INF
	var church: Array = []
	for b: Array in _place.get("bells", []):
		var d := Vector2(float(b[0]) - here.x, float(b[2]) - here.z).length()
		if d < best and d < BELLS_TO and (full or _clock - float(_rung.get(b[4], -999.0)) > 300.0):
			best = d
			church = b
	if church.is_empty():
		return
	_rung[church[4]] = _clock
	_bells_rest = _rng.randf_range(40.0, 70.0)
	_strokes = (struck + 11) % 12 + 1 if full else maxi(int(fposmod(hour, 1.0) * 4.0), 2)
	_next_stroke = 0.0
	_bell.global_position = Vector3(church[0], church[1], church[2])
	_bell.pitch_scale = float(church[3])
	_bell.volume_db = -10.0 - 5.0 * snow


func _run_train(dt: float, here: Vector3, snow: float) -> void:
	if _train.playing:
		_rail_at += dt * 0.2 * _rail_way          # points are 50 m apart: ten metres a second
		var i := clampi(int(_rail_at), 0, _rail.size() - 2)
		var a := Vector3(_rail[i][0], _rail[i][1], _rail[i][2])
		_train.global_position = a.lerp(Vector3(_rail[i + 1][0], _rail[i + 1][1], _rail[i + 1][2]), clampf(_rail_at - i, 0.0, 1.0))
		return
	_next_train -= dt
	if _next_train > 0.0:
		return
	_next_train = 3.0
	var spots: Array = []
	for rail: Array in _place.get("rails", []):
		for i in range(5, rail.size() - 5, 2):
			var d := Vector2(float(rail[i][0]) - here.x, float(rail[i][2]) - here.z).length()
			if d > TRAIN_NEAR and d < TRAIN_TO:
				spots.append([rail, i])
	if spots.is_empty():
		return
	var spot: Array = spots[_rng.randi_range(0, spots.size() - 1)]
	_rail = spot[0]
	_rail_at = float(spot[1])
	# Away from the car, or it would come past in full view and not be there.
	var p: Array = _rail[int(spot[1]) + 3]
	var q: Array = _rail[int(spot[1]) - 3]
	_rail_way = 1.0 if Vector2(float(p[0]) - here.x, float(p[2]) - here.z).length() > Vector2(float(q[0]) - here.x, float(q[2]) - here.z).length() else -1.0
	var horn := _rng.randf() < 0.3
	_train.stream = Sounds.stream("train_horn" if horn else "train_%d" % _rng.randi_range(1, 2))
	_train.volume_db = -9.0 - 6.0 * snow
	_train.global_position = Vector3(_rail[int(spot[1])][0], _rail[int(spot[1])][1], _rail[int(spot[1])][2])
	_train.play()
	_next_train = 6.0 if horn else _rng.randf_range(35.0, 80.0)
	calls["train"] = int(calls.get("train", 0)) + 1


func _ring(sound: String, at: Vector3, db: float, near: float) -> bool:
	var s := Sounds.stream(sound)
	if s == null:
		return false
	for p in _voices:
		if not p.playing:
			p.global_position = at
			p.stream = s
			p.volume_db = db
			p.unit_size = near
			p.pitch_scale = _rng.randf_range(0.95, 1.06)
			p.play()
			return true
	return false
