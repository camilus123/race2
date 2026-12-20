class_name Lightning
extends Node
## Lightning and thunder in heavy rain. When and where each strike falls is drawn from the
## weather's seed, so every run meets the same storm. A strike lights the clouds and the land for
## a moment in a double flicker, some show a bolt over the sea or behind the hills, and the
## thunder follows after the time sound takes to arrive: a crack if it was close, a rumble if not.
## Everything is set under "lightning" in data/weather/weather.json.

const SOUND := 343.0             # metres a second
const RATE := 22050

var sky: SkyEnv
var rain := 0.0                  # set by the weather
var flashes := true              # the accessibility switch: off = no flashes and no bolts, thunder stays
var from_rain := 0.8             # the storm proper: strikes near and far from this much rain
var far_from_rain := 0.35        # lighter rain than the storm still has lightning, but only far off
var far_beyond := 4000.0         # metres: in lighter rain only strikes further than this are seen
var first_after := 4.0           # seconds after the storm proper begins until its first strike
var every := Vector2(9.0, 26.0)  # seconds between strikes, shortest and longest
var nearest := 700.0             # metres
var farthest := 9000.0
var bolt_share := 0.7           # how many strikes show a bolt
var brightness := 1.0

var clock := 0.0
var next_at := 0.0
var flash := 0.0                 # 0..1, how bright the sky is lit right now (before the switch)
var strikes: Array = []          # every strike of this run: [time, metres away, bearing in degrees, bolt shown, seconds until its thunder]
var thunders := 0                # how many have been heard so far
var forced := -1.0               # --strike=<s>: a close strike with a bolt at this moment, held lit for a picture

var _rng := RandomNumberGenerator.new()
var _since := 99.0
var _power := 0.0
var _dir := Vector3.FORWARD
var _bolt := Vector4.ZERO
var _waiting: Array = []         # thunder on its way: [seconds left, metres]
var _players: Array[AudioStreamPlayer] = []
var _cracks: Array[AudioStreamWAV] = []
var _rumbles: Array[AudioStreamWAV] = []
var _task := -1
var _held := false
var _storming := false           # it rained hard enough for the storm proper at the last step


func configure(d: Dictionary) -> void:
	from_rain = float(d.get("from_rain", from_rain))
	far_from_rain = float(d.get("far_from_rain", far_from_rain))
	far_beyond = float(d.get("far_beyond", far_beyond))
	first_after = float(d.get("first_after", first_after))
	var span: Array = d.get("every", [every.x, every.y])
	every = Vector2(maxf(float(span[0]), 0.5), maxf(float(span[-1]), float(span[0])))
	nearest = float(d.get("nearest", nearest))
	farthest = maxf(float(d.get("farthest", farthest)), nearest + 1.0)
	bolt_share = float(d.get("bolt_share", bolt_share))
	brightness = float(d.get("brightness", brightness))


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_task = WorkerThreadPool.add_task(_make_sounds)
	for i in 3:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


## Back to the start of the storm: the same seed gives the same strikes.
func restart(seed_value: int) -> void:
	_rng.seed = seed_value
	clock = 0.0
	next_at = _rng.randf_range(every.x, every.y) * 0.6
	strikes.clear()
	thunders = 0
	_waiting.clear()
	_since = 99.0
	flash = 0.0
	_storming = false


## Moves the storm on. Strikes are drawn in every weather, so that the storm is the same however
## the rain came and went before it; they only happen when it rains hard enough.
func advance(dt: float) -> void:
	clock += dt
	_since += dt
	# The storm announces itself: its first strike comes a few seconds after the rain turns heavy,
	# not whenever the next one happened to be due. The ones after it keep their own spacing.
	var storming := rain >= from_rain
	if storming and not _storming and next_at - clock > first_after:
		next_at = clock + first_after
	_storming = storming
	while clock >= next_at:
		var away := lerpf(nearest, farthest, pow(_rng.randf(), 1.6))
		var bearing := _rng.randf() * 360.0
		var bolt := _rng.randf() < bolt_share
		var look := _rng.randf()
		next_at += _rng.randf_range(every.x, every.y)
		if rain >= from_rain or (rain >= far_from_rain and away >= far_beyond):
			_strike(away, bearing, bolt, look)
	if forced >= 0.0 and clock >= forced:
		forced = -1.0
		_held = true
		_strike(1800.0, 250.0, true, 0.37)
	if _held:
		# For pictures: the stroke stays lit, straight ahead of the camera.
		_since = 0.015
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			var ahead := -cam.global_transform.basis.z
			_dir = Vector3(ahead.x, 0.0, ahead.z).normalized()
			_bolt.x = _dir.x
			_bolt.y = _dir.z
	for w: Array in _waiting:
		w[0] = float(w[0]) - dt
	while not _waiting.is_empty() and float(_waiting[0][0]) <= 0.0:
		_thunder(float(_waiting[0][1]))
		_waiting.pop_front()
	# A first flash, a dip and a second weaker one, gone in under half a second.
	var t := _since
	var f := exp(-t / 0.045)
	if t > 0.11:
		f += 0.65 * exp(-(t - 0.11) / 0.07)
	if t > 0.24:
		f += 0.25 * exp(-(t - 0.24) / 0.09)
	flash = clampf(f, 0.0, 1.0) * _power if t < 1.0 else 0.0


func _strike(away: float, bearing: float, bolt: bool, look: float) -> void:
	var a := deg_to_rad(bearing)
	_dir = Vector3(sin(a), 0.0, -cos(a))
	if bolt:
		# A bolt nobody sees is wasted: it comes down somewhere in the half of the sky the driver
		# is looking at. (Which strikes there are, how far off and when stays the same on every run.)
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			var ahead := -cam.global_transform.basis.z
			_dir = Vector3(ahead.x, 0.0, ahead.z).normalized().rotated(Vector3.UP, deg_to_rad((bearing / 360.0 - 0.5) * 100.0))
	_since = 0.0
	_power = lerpf(1.0, 0.55, clampf((away - nearest) / (farthest - nearest), 0.0, 1.0))
	# The bolt comes down from the cloud base: how high that looks depends on how far away it is.
	var base := sky.clouds.base_h if sky != null and sky.clouds != null else 800.0
	_bolt = Vector4(_dir.x, _dir.z, sin(atan2(base, away)), 0.1 + look * 0.8) if bolt else Vector4.ZERO
	var wait := away / SOUND
	strikes.append([clock, away, bearing, bolt, wait])
	_waiting.append([wait, away])
	_waiting.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))


func _thunder(away: float) -> void:
	thunders += 1
	if _players.is_empty() or _cracks.is_empty():
		return
	var close := away < 2200.0
	var set_: Array[AudioStreamWAV] = _cracks if close else _rumbles
	for p in _players:
		if not p.playing:
			p.stream = set_[thunders % set_.size()]
			p.volume_db = lerpf(4.0, -7.0, clampf((away - nearest) / (farthest - nearest), 0.0, 1.0))
			p.pitch_scale = lerpf(1.05, 0.85, clampf(away / farthest, 0.0, 1.0))
			p.play()
			return


func _physics_process(dt: float) -> void:
	advance(dt)


func _process(_dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if sky == null:
		return
	var lit := shown()
	sky.flash = lit
	sky.flash_dir = (_dir + Vector3.UP * 0.25).normalized()
	sky.bolt = _bolt
	sky.bolt_power = lit if _bolt.z > 0.0 else 0.0


## How brightly the sky is lit right now, as it is drawn: nothing with the flashes switched off.
## Gentle: a moment of pale light, less at night when the eyes are used to the dark.
func shown() -> float:
	if not flashes:
		return 0.0
	return flash * brightness * (lerpf(0.6, 1.0, sky.daylight()) if sky != null else 1.0)


## Thunder made from noise: a crack is a sharp burst with a few echoes and a rolling tail, a
## rumble is the tail alone, duller and longer. Made once on another processor core.
func _make_sounds() -> void:
	var cracks: Array[AudioStreamWAV] = []
	var rumbles: Array[AudioStreamWAV] = []
	for k in 2:
		cracks.append(_make_one(700 + k, true))
		rumbles.append(_make_one(800 + k, false))
	_rumbles = rumbles
	_cracks = cracks


static func _make_one(seed_value: int, crack: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var seconds := 4.0 if crack else 5.5
	var n := int(RATE * seconds)
	var data := PackedByteArray()
	data.resize(n * 2)
	# Moments at which the sound swells again: the same thunder arriving from further along the bolt.
	var swells: Array = []
	for i in (5 if crack else 7):
		swells.append([rng.randf_range(0.05, seconds * 0.6), rng.randf_range(0.3, 1.0), rng.randf_range(0.25, 0.9)])
	var snaps: Array = [0.0]
	if crack:
		for i in 3:
			snaps.append(rng.randf_range(0.04, 0.35))
	var low := 0.0
	var lower := 0.0
	var dull := 0.03 if crack else 0.012
	for i in n:
		var t := float(i) / RATE
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, dull)
		lower = lerpf(lower, low, 0.02)
		var roll := 0.0
		for s: Array in swells:
			var dt: float = t - float(s[0])
			if dt > 0.0:
				roll += float(s[1]) * minf(dt / 0.08, 1.0) * exp(-dt / float(s[2]))
		var v := (low * 5.0 + lower * 22.0) * roll * (0.8 if crack else 1.0)
		if crack:
			for at: float in snaps:
				var dt2 := t - at
				if dt2 > 0.0 and dt2 < 0.5:
					v += white * exp(-dt2 / 0.035) * (1.0 if at == 0.0 else 0.5)
		v *= minf((seconds - t) / 0.8, 1.0)      # fade at the very end
		data.encode_s16(i * 2, clampi(int(v * 15000.0), -32767, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
