class_name CarAudio
extends Node
## What the player's car sounds like: the engine under load and on the overrun, the turbo and its
## sigh when the throttle shuts, gear changes, tyres rolling, sliding and locked, the road when wet
## and the ground when off it, air rushing past and the thump of a landing.
## The engine is a set of recordings-that-never-were (see tools/soundbuilder), one per engine speed,
## each in a pulling and a coasting version; the two nearest the present speed are played together,
## tuned to it, and mixed by how hard the engine is being asked to work. All the layers are the same
## engine, so they are kept in step, firing for firing: out of step they cancel parts of each other.

const RPMS: Array[float] = [900.0, 1300.0, 1800.0, 2500.0, 3400.0, 4500.0, 5800.0, 7000.0]
const LIMITER_RPM := 6600.0    # the engine speed engine_limiter.wav is made at

## A car's own sound is chosen by `sound` in its car.json: `voice`, the folder in
## data/sounds/engines its engine is in, `limiter_rpm`, `level_db` for its loudness, `turbo` (loudness and pitch of the whistle and of the
## sigh; none without it) and `pops`, how often the overrun crackles. Without `sound` it is the first car's.
var rpms: Array[float] = RPMS
var limiter_rpm := LIMITER_RPM
var level_db := 0.0
var turbo := {}               # empty: the engine has none
var pops := 0.45

var car: Car
var of_car := ""             # whose sound it is
var track: TrackData
var wet := 0.0                # of the road, from the weather
var snow := 0.0               # how much snow lies on it
var active := true            # false in the menu: the car stands silent

# Read by the tests.
var load := 0.0               # 0 coasting .. 1 pulling hard, as heard
var boost := 0.0              # 0..1, the turbo spun up
var engine_db := -80.0        # the loudest engine layer just now
var engine_pitch := 1.0       # and how it is tuned
var layers := 0               # engine layers sounding just now
var limiting := 0.0           # 0..1, how much the rev limiter is heard cutting in and out
var out_of_step := 0.0        # engine cycles the worst audible layer is away from its place
var squeal_db := -80.0
var roll_db := -80.0
var sett_db := -80.0
var cobbles := 0.0            # 0 on asphalt .. 1 with the wheels on cobbles
var off_road := 0.0           # 0 on the asphalt .. 1 on the ground beside it

var _on: Array[AudioStreamPlayer] = []
var _off: Array[AudioStreamPlayer] = []
var _limiter: AudioStreamPlayer
var _drift: Array[Vector2] = []  # per layer, how far it is from the first one in the engine cycle, as a
                              # direction (a turn is a cycle), evened out over half a second
var _turbo: AudioStreamPlayer
var _roll: AudioStreamPlayer
var _hiss: AudioStreamPlayer
var _sett: AudioStreamPlayer
var _squeal: AudioStreamPlayer
var _skid: AudioStreamPlayer
var _loose: AudioStreamPlayer
var _air: AudioStreamPlayer
var _loudest := -80.0
var _gear := 1
var _impact := 0.0
var _quiet := 0.0             # seconds until the next blow-off or thump may sound
var _loaded := 0.0            # `load` a frame ago
var _pops: Array = []         # seconds until each pending backfire
var _slide := 0.0
var _lock := 0.0
var _hint := -1
var _tick := 0
var _on_setts := false
var _fade := 0.0
var _rng := RandomNumberGenerator.new()


func setup(player: Car) -> void:
	car = player
	of_car = car.def.id
	_rng.seed = 5
	var own := car.def.sound
	var folder := String(own.get("voice", ""))
	if folder != "":
		folder = "engines/%s/" % folder
	if own.has("rpms"):
		rpms = []
		rpms.assign(own["rpms"])
	limiter_rpm = own.get("limiter_rpm", LIMITER_RPM)
	level_db = own.get("level_db", 0.0)
	pops = own.get("pops", 0.45)
	turbo = own.get("turbo", {}) if not own.is_empty() else {"db": 0.0}
	for rpm in rpms:
		_on.append(Sounds.looper(self, folder + "engine_on_%d" % int(rpm), "Engine"))
		_off.append(Sounds.looper(self, folder + "engine_off_%d" % int(rpm), "Engine"))
	if not car.def.electric:
		_limiter = Sounds.looper(self, folder + "engine_limiter", "Engine")
	if not turbo.is_empty():
		_turbo = Sounds.looper(self, "turbo", "Engine")
	_roll = Sounds.looper(self, "tyre_roll", "Effects")
	_hiss = Sounds.looper(self, "tyre_wet", "Effects")
	_sett = Sounds.looper(self, "tyre_sett", "Effects")
	_squeal = Sounds.looper(self, "tyre_squeal", "Effects")
	_skid = Sounds.looper(self, "tyre_skid", "Effects")
	_loose = Sounds.looper(self, "tyre_loose", "Effects")
	_air = Sounds.looper(self, "air_rush", "Effects")
	_gear = car.gear


## How much of each recorded engine speed is heard at `rpm`: the two either side of it, the nearer
## the more. Returns one weight per entry of the list; they add up to 1 (even loudness, as the layers
## are in step).
static func mix_for(rpm: float, at_rpms := RPMS) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(at_rpms.size())
	if rpm <= at_rpms[0]:
		out[0] = 1.0
		return out
	for i in at_rpms.size() - 1:
		if rpm <= at_rpms[i + 1]:
			var t := log(rpm / at_rpms[i]) / log(at_rpms[i + 1] / at_rpms[i])
			out[i] = 1.0 - t
			out[i + 1] = t
			return out
	out[at_rpms.size() - 1] = 1.0
	return out


## Where in its engine cycle (two turns, 0..1) a layer recorded at `at_rpm` is. The mixer tells it
## only in steps of 128 samples, a tenth of a cycle or so, hence the evening out below.
static func cycle_of(p: AudioStreamPlayer, at_rpm: float) -> float:
	return fposmod(p.get_playback_position() * at_rpm / 120.0, 1.0)


## Every engine layer goes round all the time, most of them silent: started together and tuned
## together they stay in step, which one started later could not be put in.
func _run_engine(on: bool) -> void:
	AudioServer.lock()      # or the sound card may take up some of them now and the rest a moment later
	for p: AudioStreamPlayer in _on + _off + [_limiter]:
		if p != null and p.stream != null and p.playing != on:
			if on:
				p.play()
			else:
				p.stop()
	AudioServer.unlock()
	_drift.clear()
	_drift.resize(rpms.size() * 2 + 1)
	_drift.fill(Vector2.RIGHT)


## Sets engine layer number `k`, tuned to `rpm`. What little it slips against the first layer is
## taken back by a touch of tuning, too little to hear.
func _layer(k: int, p: AudioStreamPlayer, at_rpm: float, gain: float, level: float, rpm: float, dt: float) -> void:
	if p == null or p.stream == null:
		return
	var db := level + linear_to_db(maxf(gain, 0.0001))
	var pitch := rpm / at_rpm
	if p.playing and _on[0].playing and k > 0 and not car.def.electric:      # (motors have no cycle, and their layers no tone in common)
		var off := TAU * (cycle_of(_on[0], rpms[0]) - cycle_of(p, at_rpm))
		_drift[k] = _drift[k].lerp(Vector2.from_angle(off), 1.0 - exp(-dt * 2.0))
		var behind := _drift[k].angle() / TAU
		pitch *= 1.0 + clampf(behind * 0.01, -0.005, 0.005)
		if db > engine_db - 20.0:
			out_of_step = maxf(out_of_step, absf(behind))
	p.volume_db = db if db > -58.0 else -80.0
	p.pitch_scale = maxf(pitch, 0.05)
	layers += int(db > -58.0)
	if db > _loudest:
		_loudest = db
		engine_pitch = rpm / at_rpm


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_each_frame(dt)
	Perf.end("the car's sound", t0)


func _each_frame(dt: float) -> void:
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
	var level := lerpf(-15.0, -5.0, pow(rev, 0.8)) + master + level_db
	if car.def.electric:
		level = lerpf(-44.0, -5.0, pow(rev, 0.3)) + master + level_db      # silent at a standstill
	# Against the limiter the ignition is cut in bursts: a sound of its own, as the cuts are quicker
	# than volumes can be changed evenly from here. Not in top gear, where the limiter is what sets
	# the car's top speed and would be heard for as long as the road is straight: there it holds the
	# engine smoothly instead.
	var cutting := rpm > top - 40.0 and load > 0.5 and car.gear != car.def.gear_ratios.size()
	limiting = move_toward(limiting, 1.0 if cutting else 0.0, dt * 16.0)
	var weights := mix_for(rpm, rpms)
	_loudest = -80.0
	layers = 0
	out_of_step = 0.0
	if _on[0].playing != (_fade > 0.0):
		_run_engine(_fade > 0.0)
	for i in rpms.size():
		_layer(i * 2, _on[i], rpms[i], weights[i] * load * (1.0 - limiting), level, rpm, dt)
		_layer(i * 2 + 1, _off[i], rpms[i], weights[i] * (1.0 - load), level - 5.0, rpm, dt)
	_layer(rpms.size() * 2, _limiter, limiter_rpm, load * limiting, level, rpm, dt)
	engine_db = _loudest

	# --- turbo: spins up a moment after the throttle opens, and only where the engine has the breath for it
	var want := load * smoothstep(2000.0, 4200.0, rpm) if not turbo.is_empty() else 0.0
	var before := boost
	boost = move_toward(boost, want, dt * (1.6 if want > boost else 5.0))
	if car.def.boost_share > 0.0:
		boost = minf(boost, car.boost) if want >= boost else boost       # no sooner than it is felt
	if _turbo != null:
		Sounds.drive(_turbo, lerpf(-52.0, -21.0, pow(boost, 0.7)) + master + float(turbo.get("db", 0.0)), lerpf(0.5, 1.08, boost * (0.55 + 0.45 * rev)) * float(turbo.get("pitch", 1.0)))
	_quiet -= dt
	if before > 0.5 and asked < 0.15 and load < before and _quiet <= 0.0 and active:
		# The throttle shuts with the turbo still spinning: the air it has packed in is let go.
		_quiet = 0.7
		Sounds.play("blowoff", lerpf(-17.0, -9.0, before) + float(turbo.get("sigh_db", 0.0)), _rng.randf_range(0.94, 1.06) * float(turbo.get("sigh_pitch", 1.0)), "Engine")
		if rpm > 4300.0 and _rng.randf() < pops:
			_pops.append(_rng.randf_range(0.12, 0.3))
			if _rng.randf() < 0.4:
				_pops.append(_rng.randf_range(0.3, 0.55))
	if turbo.is_empty() and pops > 0.0 and _loaded > 0.5 and asked < 0.15 and _quiet <= 0.0 and active and rev > 0.6:
		_quiet = 0.7
		if _rng.randf() < pops:
			_pops.append(_rng.randf_range(0.1, 0.35))
	_loaded = load
	for i in range(_pops.size() - 1, -1, -1):
		_pops[i] = float(_pops[i]) - dt
		if float(_pops[i]) <= 0.0:
			_pops.remove_at(i)
			Sounds.play("backfire_%d" % _rng.randi_range(1, 3), _rng.randf_range(-15.0, -10.0), _rng.randf_range(0.9, 1.15), "Engine")
	if car.gear != _gear:
		_gear = car.gear
		if active and car.def.gear_ratios.size() > 1:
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
		var edge := track.width_at(_hint) * 0.5
		off_road = smoothstep(edge + 0.6, edge + 2.2, side)
		_on_setts = track.surface_at(_hint) == "sett"
	var dry := 1.0 - wet
	var pace := clampf(speed / 55.0, 0.0, 1.0)
	roll_db = lerpf(-46.0, -15.0, pow(pace, 0.55)) + linear_to_db(maxf(down * (1.0 - 0.6 * off_road) * (1.0 - 0.45 * wet) * (1.0 - 0.7 * snow), 0.0001)) + master
	Sounds.drive(_roll, roll_db if speed > 1.0 else -80.0, lerpf(0.6, 1.35, pace))
	# Cobbles drum under the tyres, a knock for every row of stones, so the pitch follows the speed.
	cobbles = move_toward(cobbles, 1.0 if _on_setts else 0.0, dt * 7.0)
	sett_db = lerpf(-34.0, -9.0, pow(clampf(speed / 24.0, 0.0, 1.0), 0.6)) + linear_to_db(maxf(down * cobbles * (1.0 - off_road), 0.0001)) + master
	Sounds.drive(_sett, sett_db if speed > 1.0 else -80.0, clampf(speed / 10.0, 0.4, 2.2))
	Sounds.drive(_hiss, lerpf(-50.0, -13.0, pow(clampf(speed / 45.0, 0.0, 1.0), 0.7)) + linear_to_db(maxf(down * smoothstep(0.02, 0.6, wet) * (1.0 - off_road), 0.0001)) + master,
			lerpf(0.7, 1.25, pace))
	Sounds.drive(_loose, lerpf(-44.0, -11.0, pow(clampf(speed / 30.0, 0.0, 1.0), 0.6)) + linear_to_db(maxf(down * maxf(off_road, 0.45 * snow), 0.0001)) + master, lerpf(0.75, 1.3, pace))
	# A tyre sliding on dry asphalt sings; on a wet road it mostly hisses, and on grass it is silent.
	# On snow it is silent too, and the road crunches softly like loose ground.
	var grip_noise := (1.0 - 0.8 * wet) * (1.0 - off_road) * (1.0 - 0.95 * minf(snow * 1.3, 1.0))
	squeal_db = lerpf(-46.0, -11.0, smoothstep(0.06, 0.7, _slide)) + linear_to_db(maxf(grip_noise, 0.0001)) + master
	Sounds.drive(_squeal, squeal_db if _slide > 0.04 else -80.0, lerpf(0.86, 1.12, _slide) * lerpf(0.94, 1.08, pace))
	Sounds.drive(_skid, (lerpf(-44.0, -12.0, smoothstep(0.3, 1.0, _lock)) + linear_to_db(maxf(grip_noise, 0.0001)) + master) if _lock > 0.25 else -80.0,
			lerpf(0.72, 1.1, clampf(speed / 35.0, 0.0, 1.0)))

	# --- air, and the body coming down on its springs
	Sounds.drive(_air, lerpf(-52.0, -12.0, pow(clampf(speed / 70.0, 0.0, 1.0), 1.1)) + master, lerpf(0.7, 1.3, clampf(speed / 70.0, 0.0, 1.0)))
	if car.impact > _impact + 0.25 and _quiet < 0.55 and active:
		Sounds.play("thump", lerpf(-20.0, -5.0, clampf(car.impact / 2.0, 0.0, 1.0)), _rng.randf_range(0.9, 1.1))
	_impact = car.impact
