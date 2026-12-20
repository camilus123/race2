class_name Lightning
extends Node
## Lightning and thunder in heavy rain. When and where each strike falls is drawn from the
## weather's seed, so every run meets the same storm. A strike lights the clouds and the land for
## a moment in a double flicker, some show a bolt over the sea or behind the hills, and the
## thunder follows after the time sound takes to arrive: a crack and a long roll if it was close, a
## heavy roll further off, a rumble from far away.
## Everything is set under "lightning" in data/weather/weather.json.

const SOUND := 343.0             # metres a second
const NEAR := 1800.0             # metres: closer than this thunder is a crack and a long roll,
const MID := 4500.0              # closer than this a heavy roll, and beyond it a far-off rumble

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
var last_thunder := ""           # the sound of the latest thunder and how loud, for the tests
var last_thunder_db := -80.0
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
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.bus = "Weather"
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


## Which thunder a strike `away` metres off is heard as, and how loud: [sound, dB, pitch].
## The sounds are worked out for a stroke 0.9, 2.8 and 6.5 km off (tools/soundbuilder); in between,
## loudness falls with the distance.
func thunder_for(away: float, n: int) -> Array:
	var pick := 1 + posmod(n, 3)
	if away < NEAR:
		return ["thunder_near_%d" % pick, lerpf(0.0, -5.0, clampf((away - nearest) / (NEAR - nearest), 0.0, 1.0)), 1.0]
	if away < MID:
		return ["thunder_mid_%d" % pick, lerpf(-4.0, -8.0, (away - NEAR) / (MID - NEAR)), 1.0]
	return ["thunder_far_%d" % pick, lerpf(-7.0, -13.0, clampf((away - MID) / maxf(farthest - MID, 1.0), 0.0, 1.0)), lerpf(1.0, 0.9, clampf((away - MID) / maxf(farthest - MID, 1.0), 0.0, 1.0))]


func _thunder(away: float) -> void:
	thunders += 1
	var t := thunder_for(away, thunders)
	last_thunder = String(t[0])
	last_thunder_db = float(t[1])
	var s := Sounds.stream(last_thunder)
	if s == null or _players.is_empty():
		return
	var free := _players[0]
	for p in _players:
		if not p.playing:
			free = p
			break
	free.stream = s
	free.volume_db = last_thunder_db
	free.pitch_scale = float(t[2])
	free.play()


func _physics_process(dt: float) -> void:
	advance(dt)


func _process(_dt: float) -> void:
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
