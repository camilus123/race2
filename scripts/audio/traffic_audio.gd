class_name TrafficAudio
extends Node3D
## Other cars heard going by: tyres, air and engine from the place the car is, rising in pitch as
## it comes and falling as it goes. Only the few nearest are sounded.

const VOICES := 4
const REACH := 170.0          # metres
const HORNS := ["horn_tap", "horn", "horn_long"]
const SOUND := 343.0          # metres a second

var listener: Node3D          # the player's car: the ear travels with it
var sounding := 0             # cars heard just now, for the tests
var last_pitch := 1.0         # the tuning of the nearest one
var _voices: Array[AudioStreamPlayer3D] = []
var _owner: Array = []        # which car each voice is on
var _horns: Array[AudioStreamPlayer3D] = []
var _horn_sounds: Array[AudioStream] = []
var _tick := 0


func setup(player: Node3D) -> void:
	listener = player
	for k in VOICES:
		var p := AudioStreamPlayer3D.new()
		p.stream = Sounds.stream("traffic_car", true)
		p.unit_size = 9.0
		p.max_distance = REACH
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.bus = "Effects"
		p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(p)
		_voices.append(p)
		_owner.append(null)
	for called: String in HORNS:
		_horn_sounds.append(Sounds.stream(called))
	for k in 3:
		var h := AudioStreamPlayer3D.new()
		h.stream = _horn_sounds[1]
		h.unit_size = 22.0
		h.max_distance = 400.0
		h.bus = "Effects"
		h.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(h)
		_horns.append(h)


## The pitch a sound is heard at when its source moves at `v_source` and the ear at `v_ear`, with
## `to_ear` pointing from the source to the ear.
static func doppler(v_source: Vector3, v_ear: Vector3, to_ear: Vector3) -> float:
	var n := to_ear.normalized()
	return clampf((SOUND - v_ear.dot(n)) / maxf(SOUND - v_source.dot(n), 60.0), 0.5, 2.0)


## how: 0 a tap, 1 as usual, 2 long. Big ones sound deeper, and no two cars quite the same.
func honk(car: KnockableCar, how := 1) -> void:
	for h in _horns:
		if not h.playing and _horn_sounds[how] != null:
			h.stream = _horn_sounds[how]
			h.global_position = car.global_position + Vector3.UP
			var own := (0.7 if car.def.mass > 3000.0 else 0.88 if car.def.mass > 1900.0 else 1.0) * (0.94 + 0.12 * (car.get_index() * 0.618 - floorf(car.get_index() * 0.618)))
			h.pitch_scale = own * doppler(car.cruise, _ear_velocity(), listener.global_position - car.global_position)
			h.play()
			return


func _ear_velocity() -> Vector3:
	return (listener as RigidBody3D).linear_velocity if listener is RigidBody3D else Vector3.ZERO


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_each_frame(dt)
	Perf.end("traffic's sound", t0)


func _each_frame(_dt: float) -> void:
	if listener == null or _voices[0].stream == null:
		return
	_tick += 1
	var here := listener.global_position
	if _tick % 8 == 0:
		# The nearest moving cars keep or get a voice; one that has dropped away loses its own.
		var near: Array = []
		for other in KnockableCar.all:
			if not other.visible or other.crashed or other.cruise.length() < 2.0:
				continue
			var d := other.global_position.distance_squared_to(here)
			if d < REACH * REACH:
				near.append([d, other])
		near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		var wanted: Array = []
		for k in mini(near.size(), VOICES):
			wanted.append(near[k][1])
		for k in VOICES:
			if _owner[k] != null and not wanted.has(_owner[k]):
				_owner[k] = null
				_voices[k].stop()
		for car: KnockableCar in wanted:
			if _owner.has(car):
				continue
			var k := _owner.find(null)
			if k >= 0:
				_owner[k] = car
	sounding = 0
	var nearest := INF
	for k in VOICES:
		var car: KnockableCar = _owner[k] if is_instance_valid(_owner[k]) else null
		if car == null:
			_owner[k] = null
			continue
		var p := _voices[k]
		var v := car.linear_velocity if car.live else car.cruise
		var speed := v.length()
		p.global_position = car.global_position + Vector3.UP * 0.5
		p.volume_db = lerpf(-14.0, -1.0, clampf(speed / 30.0, 0.0, 1.0))
		p.pitch_scale = lerpf(0.7, 1.15, clampf(speed / 30.0, 0.0, 1.0)) * doppler(v, _ear_velocity(), here - car.global_position)
		if not p.playing:
			p.play(randf() * p.stream.get_length())
		sounding += 1
		var d := car.global_position.distance_to(here)
		if d < nearest:
			nearest = d
			last_pitch = p.pitch_scale
