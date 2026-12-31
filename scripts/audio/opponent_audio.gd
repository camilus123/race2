class_name OpponentAudio
extends Node3D
## The engines of the other racers, heard from where their cars are: the nearest few of them, each with the voice its
## car has, tuned to its engine speed and to how fast it comes or goes. One recording at a time, the one made nearest
## to that engine speed, and a short change-over to the next.

const VOICES := 3
const REACH := 220.0            # metres
const OVER := 0.12              # seconds to go from one recording to the next


class Voice:
	var driver: RaceDriver
	var folder := ""
	var rpms: Array[float] = []
	var level := 0.0
	var on: Array[AudioStreamPlayer3D] = []      # the one that is heard, and the one that is going
	var at := -1
	var share := 1.0            # how far the first has come in
	var load := 0.0


var opponents: Opponents
var listener: Car
var sounding := 0               # for the tests
var last_pitch := 1.0
var _voices: Array[Voice] = []
var _tick := 0


func setup(field: Opponents, player: Car) -> void:
	opponents = field
	listener = player
	for k in VOICES:
		var v := Voice.new()
		for n in 2:
			var p := AudioStreamPlayer3D.new()
			p.unit_size = 7.0
			p.max_distance = REACH
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			p.bus = "Engine"
			p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			add_child(p)
			v.on.append(p)
		_voices.append(v)


static func _folder(def: CarDefinition) -> String:
	var voice := String(def.sound.get("voice", ""))
	return "engines/%s/" % voice if voice != "" else ""


static func _speeds(def: CarDefinition) -> Array[float]:
	var out: Array[float] = CarAudio.RPMS.duplicate()
	if def.sound.has("rpms"):
		out = []
		out.assign(def.sound["rpms"])
	return out


## Reads what this field sounds like, so that it need not be done on the way.
func read_ahead() -> void:
	var seen := {}
	for dr in opponents.drivers:
		var def := dr.car.def
		if seen.has(_folder(def)):
			continue
		seen[_folder(def)] = true
		for rpm in _speeds(def):
			Sounds.stream(_folder(def) + "engine_on_%d" % int(rpm), true)


func _process(dt: float) -> void:
	if opponents == null or not opponents.racing:
		if sounding > 0:
			for v in _voices:
				_silence(v)
			sounding = 0
		return
	_tick += 1
	var here := listener.global_position
	if _tick % 8 == 1:
		_share_out(here)
	sounding = 0
	var nearest := INF
	for v in _voices:
		if v.driver == null:
			continue
		var car := v.driver.car
		var def := car.def
		var away := car.global_position.distance_to(here)
		v.load = move_toward(v.load, car.throttle_now if not car.shifting else 0.0, dt * 7.0)
		var pick := 0
		for i in v.rpms.size():
			if absf(log(car.rpm / v.rpms[i])) < absf(log(car.rpm / v.rpms[pick])):
				pick = i
		if v.at < 0 or (pick != v.at and v.share >= 1.0 and absf(log(car.rpm / v.rpms[pick])) < absf(log(car.rpm / v.rpms[v.at])) - 0.04):
			var first := v.at < 0
			v.at = pick
			v.on.reverse()
			v.share = 1.0 if first else 0.0
			var p := v.on[0]
			p.stream = Sounds.stream(v.folder + "engine_on_%d" % int(v.rpms[pick]), true)
			p.set_meta("rpm", v.rpms[pick])
			if p.stream != null:
				p.play(randf() * p.stream.get_length())
		v.share = minf(v.share + dt / OVER, 1.0)
		var rev := clampf((car.rpm - def.idle_rpm) / (def.redline_rpm - def.idle_rpm), 0.0, 1.0)
		var db := (lerpf(-44.0, 0.0, pow(rev, 0.3)) if def.electric else lerpf(-12.0, 0.0, pow(rev, 0.8))) + lerpf(-7.0, 0.0, v.load) + v.level
		var pitch := TrafficAudio.doppler(car.linear_velocity, listener.linear_velocity, here - car.global_position)
		for n in 2:
			var p := v.on[n]
			var part := v.share if n == 0 else 1.0 - v.share
			p.global_position = car.global_position + Vector3.UP * 0.5
			if part <= 0.0:
				if p.playing:
					p.stop()
				continue
			p.volume_db = db + linear_to_db(maxf(sqrt(part), 0.001))
			p.pitch_scale = clampf(car.rpm / float(p.get_meta("rpm", 1000.0)) * pitch, 0.05, 4.0)
		sounding += 1
		if away < nearest:
			nearest = away
			last_pitch = pitch


## The nearest keep or get a voice.
func _share_out(here: Vector3) -> void:
	var near: Array = []
	for dr in opponents.drivers:
		var d := dr.car.global_position.distance_to(here)
		if d < REACH:
			near.append([d - (15.0 if _voices.any(func(v: Voice) -> bool: return v.driver == dr) else 0.0), dr])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	near.resize(mini(near.size(), VOICES))
	var wanted := near.map(func(q: Array) -> RaceDriver: return q[1])
	for v in _voices:
		if v.driver != null and not wanted.has(v.driver):
			_silence(v)
	for dr: RaceDriver in wanted:
		if _voices.any(func(v: Voice) -> bool: return v.driver == dr):
			continue
		for v in _voices:
			if v.driver == null:
				v.driver = dr
				v.folder = _folder(dr.car.def)
				v.rpms = _speeds(dr.car.def)
				v.level = float(dr.car.def.sound.get("level_db", 0.0))
				v.at = -1
				v.load = 0.0
				break


func _silence(v: Voice) -> void:
	v.driver = null
	v.at = -1
	for p in v.on:
		p.stop()
