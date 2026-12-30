class_name Echoes
extends Node
## What walls and ceilings do to what one hears: a tunnel rings and shuts the weather out, a bridge overhead and
## house fronts beside the road throw the car's own noise back. Only tracks with tunnels or known house fronts have
## it; on the others the mixer is as Sounds sets it up.
## Engine and Effects run through one more bus, Room, which has the echoes on it. Everything moves over a good
## part of a second, so nothing clicks, and what is not heard is switched off.

const NAME := "Room"
const RING_OUT := 6.0           # seconds the reverb goes on running after a tunnel, so that it starts empty the next time
const TUNNEL_WET := 0.36
const NEAR_DB := -7.0           # the first bounce off a ceiling and walls close by
const FRONT_DB := -10.5         # and off a house front ten metres from the middle of the road

static var _current: Echoes

var inside := 0.0               # 0 in the open .. 1 deep in a tunnel, as heard; also for the tests
var under := 0.0                # 0 .. 1 with a bridge overhead
var fronts := Vector2.ZERO      # how loud the house fronts answer, left and right
var _car: Node3D
var _track: TrackData
var _over: Array = []           # [from, to] in metres of the road: what lies above it
var _front_step := 5
var _front: Array = [PackedFloat32Array(), PackedFloat32Array()]
var _fan: AudioStreamPlayer
var _street: AudioEffectDelay
var _close: AudioEffectDelay
var _ring: AudioEffectReverb
var _shut: AudioEffectLowPassFilter
var _hush: AudioEffectAmplify
var _hint := -1
var _look := 0.0
var _left := 99.0               # seconds since the last tunnel
var _under_now := 0.0
var _fronts_now := Vector2.ZERO


## The echoes of a track, or null where it has nothing to echo from. `place`: what its sounds file says.
static func open(track: TrackData, car: Node3D, place: Dictionary) -> Echoes:
	if not track.info.has("tunnels") and not place.has("left"):
		return null
	var e := Echoes.new()
	e._track = track
	e._car = car
	for c: Array in track.info.get("covered", []):
		if String(c[2]) == "under":
			e._over.append([float(c[0]), float(c[1])])
	if place.has("left"):
		e._front_step = int(place["front_step"])
		e._front = [PackedFloat32Array(place["left"]), PackedFloat32Array(place["right"])]
	return e


func _ready() -> void:
	_take_down()
	_current = self
	AudioServer.lock()
	AudioServer.add_bus(1)                # a bus can only send to one on its left
	AudioServer.set_bus_name(1, NAME)
	AudioServer.set_bus_send(1, "Master")
	for bus: String in ["Engine", "Effects"]:
		AudioServer.set_bus_send(AudioServer.get_bus_index(bus), NAME)
	# House fronts: one late copy from each side. The times are fixed, as moving them would bend the pitch.
	_street = _taps(64.0, 79.0, 0.55)
	_close = _taps(31.0, 44.0, 0.35)
	_ring = AudioEffectReverb.new()
	_ring.room_size = 0.84
	_ring.damping = 0.42
	_ring.spread = 1.0
	_ring.hipass = 0.05
	_ring.predelay_msec = 38.0
	_ring.predelay_feedback = 0.25
	_ring.dry = 1.0
	_ring.wet = 0.0
	for effect: AudioEffect in [_street, _close, _ring]:
		AudioServer.add_bus_effect(1, effect)
		AudioServer.set_bus_effect_enabled(1, AudioServer.get_bus_effect_count(1) - 1, false)
	_shut = AudioEffectLowPassFilter.new()
	_shut.resonance = 0.3
	_shut.cutoff_hz = 20000.0
	_hush = AudioEffectAmplify.new()
	var weather := AudioServer.get_bus_index("Weather")
	for effect: AudioEffect in [_shut, _hush]:
		AudioServer.add_bus_effect(weather, effect)
		AudioServer.set_bus_effect_enabled(weather, AudioServer.get_bus_effect_count(weather) - 1, false)
	AudioServer.unlock()
	_fan = Sounds.looper(self, "tunnel_air", "Effects")


func _exit_tree() -> void:
	if _current == self:
		_take_down()
		_current = null


## Puts the mixer back as Sounds has it.
static func _take_down() -> void:
	var room := AudioServer.get_bus_index(NAME)
	if room < 0:
		return
	AudioServer.lock()
	for bus: String in ["Engine", "Effects"]:
		AudioServer.set_bus_send(AudioServer.get_bus_index(bus), "Master")
	var weather := AudioServer.get_bus_index("Weather")
	while AudioServer.get_bus_effect_count(weather) > 0:
		AudioServer.remove_bus_effect(weather, 0)
	AudioServer.remove_bus(room)
	AudioServer.unlock()


static func _taps(left_ms: float, right_ms: float, apart: float) -> AudioEffectDelay:
	var d := AudioEffectDelay.new()
	d.dry = 1.0
	d.feedback_active = false
	d.tap1_active = true
	d.tap1_delay_ms = left_ms
	d.tap1_pan = -apart
	d.tap1_level_db = -60.0
	d.tap2_active = true
	d.tap2_delay_ms = right_ms
	d.tap2_pan = apart
	d.tap2_level_db = -60.0
	return d


## How loud a front so many metres from the middle of the road answers, 0..1; 0 metres: there is none.
static func answer(metres: float) -> float:
	return 0.0 if metres <= 0.0 else clampf(10.0 / maxf(metres, 8.0), 0.0, 1.25) * (1.0 - smoothstep(24.0, 32.0, metres))


## Looks at what stands around the car.
func _look_around() -> void:
	var here := _car.global_position
	_hint = _track.nearest_index(here, _hint)
	if _track.points[_hint].distance_to(here) > 60.0:      # put down somewhere else
		_hint = _track.nearest_index(here)
	var off := Vector2(here.x - _track.points[_hint].x, here.z - _track.points[_hint].z).length()
	var on_road := 1.0 - smoothstep(0.5, 1.0, off / (_track.width_at(_hint) + 4.0))
	var m := _hint * _track.spacing
	_under_now = 0.0
	for c: Array in _over:
		_under_now = maxf(_under_now, smoothstep(float(c[0]) - 5.0, float(c[0]) + 2.0, m) * (1.0 - smoothstep(float(c[1]) - 2.0, float(c[1]) + 5.0, m)) * on_road)
	var k := int(m / _front_step)
	_fronts_now = Vector2.ZERO
	if k < (_front[0] as PackedFloat32Array).size():
		_fronts_now = Vector2(answer(_front[0][k]), answer(_front[1][k])) * on_road


func _process(dt: float) -> void:
	_look -= dt
	if _look <= 0.0 and _car != null:
		_look = 0.03
		_look_around()
	inside = move_toward(inside, Tunnels.here, dt * 3.0)
	under = move_toward(under, _under_now * (1.0 - inside), dt * 9.0)
	var open_air := 1.0 - inside
	fronts = fronts.lerp(_fronts_now * open_air, 1.0 - exp(-dt * 9.0))
	_left = 0.0 if inside > 0.0 else _left + dt

	# The first bounce grows faster than the ringing: near the mouth much of that is lost to the outside.
	var first := maxf(sqrt(inside) * 0.8, under)
	_set_taps(0, _street, FRONT_DB, fronts)
	_set_taps(1, _close, NEAR_DB, Vector2(first, first * 0.85))
	_ring.wet = TUNNEL_WET * inside
	_enable(1, 2, _left < RING_OUT)
	# The weather stays outside: first its high notes go, then the rest. Under a bridge the rain draws back a little.
	var roof := maxf(inside, under * 0.3)
	var weather := AudioServer.get_bus_index("Weather")
	_shut.cutoff_hz = 20000.0 * pow(0.03, roof)
	_hush.volume_db = maxf(linear_to_db(maxf(pow(1.0 - roof, 1.5), 0.0001)), -60.0)
	_enable(weather, 0, roof > 0.0)
	_enable(weather, 1, roof > 0.0)
	Sounds.drive(_fan, -24.0 + linear_to_db(maxf(inside, 0.0001)))


func _set_taps(slot: int, d: AudioEffectDelay, db: float, much: Vector2) -> void:
	d.tap1_level_db = maxf(db + linear_to_db(maxf(much.x, 0.0001)), -60.0)
	d.tap2_level_db = maxf(db + linear_to_db(maxf(much.y, 0.0001)), -60.0)
	_enable(1, slot, maxf(much.x, much.y) > 0.004)


static func _enable(bus: int, slot: int, on: bool) -> void:
	if AudioServer.is_bus_effect_enabled(bus, slot) != on:
		AudioServer.set_bus_effect_enabled(bus, slot, on)
