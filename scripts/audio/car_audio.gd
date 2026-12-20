class_name CarAudio
extends Node
## What the player's car sounds like: the engine under load and on the overrun, the turbo and its
## sigh when the throttle shuts, gear changes, tyres rolling, sliding and locked, the road when wet
## and the ground when off it, air rushing past and the thump of a landing.
## The engine is a set of recordings-that-never-were (see tools/soundbuilder), one per engine speed,
## each in a pulling and a coasting version; the two nearest the present speed are played together,
## tuned to it, and mixed by how hard the engine is being asked to work.

const RPMS: Array[float] = [900.0, 1300.0, 1800.0, 2500.0, 3400.0, 4500.0, 5800.0, 7000.0]

var car: Car
var track: TrackData
var wet := 0.0                # of the road, from the weather
var active := true            # false in the menu: the car stands silent

# Read by the tests.
var load := 0.0               # 0 coasting .. 1 pulling hard, as heard
var boost := 0.0              # 0..1, the turbo spun up
var engine_db := -80.0        # the loudest engine layer just now
var engine_pitch := 1.0       # and how it is tuned
var layers := 0               # engine layers sounding just now
var squeal_db := -80.0
var roll_db := -80.0
var off_road := 0.0           # 0 on the asphalt .. 1 on the ground beside it

var _on: Array[AudioStreamPlayer] = []
var _off: Array[AudioStreamPlayer] = []
var _turbo: AudioStreamPlayer
var _roll: AudioStreamPlayer
var _hiss: AudioStreamPlayer
var _squeal: AudioStreamPlayer
var _skid: AudioStreamPlayer
var _loose: AudioStreamPlayer
var _air: AudioStreamPlayer
var _gear := 1
var _impact := 0.0
var _quiet := 0.0             # seconds until the next blow-off or thump may sound
var _pops: Array = []         # seconds until each pending backfire
var _slide := 0.0
var _lock := 0.0
var _hint := -1
var _tick := 0
var _fade := 0.0
var _rng := RandomNumberGenerator.new()


func setup(player: Car) -> void:
	car = player
	_rng.seed = 5
	for rpm in RPMS:
		_on.append(Sounds.looper(self, "engine_on_%d" % int(rpm), "Engine"))
		_off.append(Sounds.looper(self, "engine_off_%d" % int(rpm), "Engine"))
	_turbo = Sounds.looper(self, "turbo", "Engine")
	_roll = Sounds.looper(self, "tyre_roll", "Effects")
	_hiss = Sounds.looper(self, "tyre_wet", "Effects")
	_squeal = Sounds.looper(self, "tyre_squeal", "Effects")
	_skid = Sounds.looper(self, "tyre_skid", "Effects")
	_loose = Sounds.looper(self, "tyre_loose", "Effects")
	_air = Sounds.looper(self, "air_rush", "Effects")
	_gear = car.gear


## How much of each recorded engine speed is heard at `rpm`: the two either side of it, the nearer
## the more. Returns one weight per entry of RPMS; their squares add up to 1 (even loudness).
static func mix_for(rpm: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(RPMS.size())
	if rpm <= RPMS[0]:
		out[0] = 1.0
		return out
	for i in RPMS.size() - 1:
		if rpm <= RPMS[i + 1]:
			var t := log(rpm / RPMS[i]) / log(RPMS[i + 1] / RPMS[i])
			out[i] = cos(t * PI * 0.5)
			out[i + 1] = sin(t * PI * 0.5)
			return out
	out[RPMS.size() - 1] = 1.0
	return out


func _process(dt: float) -> void:
	if car == null or car.def == null:
		return
	_fade = move_toward(_fade, 1.0 if active else 0.0, dt * 3.0)
	var master := linear_to_db(maxf(_fade, 0.0001))
	var rpm := car.rpm
	var top := car.def.redline_rpm
	var asked := car.throttle_now if active and not car.shifting else 0.0
	load = move_toward(load, asked, dt * (9.0 if asked > load else 6.0))

	# --- engine
	var rev := clampf((rpm - car.def.idle_rpm) / (top - car.def.idle_rpm), 0.0, 1.0)
	var level := lerpf(-15.0, -5.0, pow(rev, 0.8)) + master
	# Against the limiter the ignition is cut in bursts.
	if rpm > top - 40.0 and load > 0.5 and fmod(Time.get_ticks_msec() / 1000.0 * 13.0, 1.0) < 0.42:
		level -= 9.0
	var weights := mix_for(rpm)
	var pull := sin(load * PI * 0.5)
	var coast := cos(load * PI * 0.5)
	engine_db = -80.0
	layers = 0
	for i in RPMS.size():
		var w := weights[i]
		var pitch := rpm / RPMS[i]
		var on_db := level + linear_to_db(maxf(w * pull, 0.0001))
		var off_db := level - 5.0 + linear_to_db(maxf(w * coast, 0.0001))
		Sounds.drive(_on[i], on_db, pitch)
		Sounds.drive(_off[i], off_db, pitch)
		layers += int(on_db > -58.0) + int(off_db > -58.0)
		if maxf(on_db, off_db) > engine_db:
			engine_db = maxf(on_db, off_db)
			engine_pitch = pitch

	# --- turbo: spins up a moment after the throttle opens, and only where the engine has the breath for it
	var want := load * smoothstep(2000.0, 4200.0, rpm)
	var before := boost
	boost = move_toward(boost, want, dt * (1.6 if want > boost else 5.0))
	Sounds.drive(_turbo, lerpf(-52.0, -21.0, pow(boost, 0.7)) + master, lerpf(0.5, 1.08, boost * (0.55 + 0.45 * rev)))
	_quiet -= dt
	if before > 0.5 and asked < 0.15 and load < before and _quiet <= 0.0 and active:
		# The throttle shuts with the turbo still spinning: the air it has packed in is let go.
		_quiet = 0.7
		Sounds.play("blowoff", lerpf(-17.0, -9.0, before), _rng.randf_range(0.94, 1.06), "Engine")
		if rpm > 4300.0 and _rng.randf() < 0.45:
			_pops.append(_rng.randf_range(0.12, 0.3))
			if _rng.randf() < 0.4:
				_pops.append(_rng.randf_range(0.3, 0.55))
	for i in range(_pops.size() - 1, -1, -1):
		_pops[i] = float(_pops[i]) - dt
		if float(_pops[i]) <= 0.0:
			_pops.remove_at(i)
			Sounds.play("backfire_%d" % _rng.randi_range(1, 3), _rng.randf_range(-15.0, -10.0), _rng.randf_range(0.9, 1.15), "Engine")
	if car.gear != _gear:
		_gear = car.gear
		if active:
			Sounds.play("shift", -13.0, _rng.randf_range(0.95, 1.05), "Engine")

	# --- tyres
	var speed := car.linear_velocity.length()
	var down := car.grounded_wheels / 4.0
	var slide := 0.0
	var lock := 0.0
	for w in car.wheels:
		if w.grounded:
			slide += w.slip * 0.25
			lock = maxf(lock, w.skid)
	if speed < 2.0:
		slide = 0.0
		lock = 0.0
	_slide = lerpf(_slide, slide, 1.0 - exp(-dt * 12.0))
	_lock = lerpf(_lock, lock, 1.0 - exp(-dt * 14.0))
	_tick += 1
	if track != null and _tick % 6 == 0:
		_hint = track.nearest_index(car.global_position, _hint)
		var t := track.tangent(_hint)
		var side := absf((car.global_position - track.points[_hint]).dot(t.cross(Vector3.UP).normalized()))
		off_road = smoothstep(track.road_width * 0.5 + 0.6, track.road_width * 0.5 + 2.2, side)
	var dry := 1.0 - wet
	var pace := clampf(speed / 55.0, 0.0, 1.0)
	roll_db = lerpf(-46.0, -15.0, pow(pace, 0.55)) + linear_to_db(maxf(down * (1.0 - 0.6 * off_road) * (1.0 - 0.45 * wet), 0.0001)) + master
	Sounds.drive(_roll, roll_db if speed > 1.0 else -80.0, lerpf(0.6, 1.35, pace))
	Sounds.drive(_hiss, lerpf(-50.0, -13.0, pow(clampf(speed / 45.0, 0.0, 1.0), 0.7)) + linear_to_db(maxf(down * smoothstep(0.02, 0.6, wet) * (1.0 - off_road), 0.0001)) + master,
			lerpf(0.7, 1.25, pace))
	Sounds.drive(_loose, lerpf(-44.0, -11.0, pow(clampf(speed / 30.0, 0.0, 1.0), 0.6)) + linear_to_db(maxf(down * off_road, 0.0001)) + master, lerpf(0.75, 1.3, pace))
	# A tyre sliding on dry asphalt sings; on a wet road it mostly hisses, and on grass it is silent.
	var grip_noise := (1.0 - 0.8 * wet) * (1.0 - off_road)
	squeal_db = lerpf(-46.0, -11.0, smoothstep(0.06, 0.7, _slide)) + linear_to_db(maxf(grip_noise, 0.0001)) + master
	Sounds.drive(_squeal, squeal_db if _slide > 0.04 else -80.0, lerpf(0.86, 1.12, _slide) * lerpf(0.94, 1.08, pace))
	Sounds.drive(_skid, (lerpf(-44.0, -12.0, smoothstep(0.3, 1.0, _lock)) + linear_to_db(maxf(grip_noise, 0.0001)) + master) if _lock > 0.25 else -80.0,
			lerpf(0.72, 1.1, clampf(speed / 35.0, 0.0, 1.0)))

	# --- air, and the body coming down on its springs
	Sounds.drive(_air, lerpf(-52.0, -12.0, pow(clampf(speed / 70.0, 0.0, 1.0), 1.1)) + master, lerpf(0.7, 1.3, clampf(speed / 70.0, 0.0, 1.0)))
	if car.impact > _impact + 0.25 and _quiet < 0.55 and active:
		Sounds.play("thump", lerpf(-20.0, -5.0, clampf(car.impact / 2.0, 0.0, 1.0)), _rng.randf_range(0.9, 1.1))
	_impact = car.impact
