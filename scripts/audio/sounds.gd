extends Node
## Every sound the game plays is a .wav file in data/sounds/ (built by tools/soundbuilder, no
## recordings), loaded here when first asked for. A file of the same name in mods/sounds/ wins.
## Also sets up the mixer: Engine, Effects, Weather and Menu, each with its own volume setting.

const BUSES := {"Engine": "engine_volume", "Effects": "effects_volume", "Weather": "weather_volume", "Menu": "menu_volume"}
const VOICES := 10

var played := {}              # name -> how many times, for the tests
var missing: Array = []       # names asked for that are not there

var _cache := {}
var _voices: Array[AudioStreamPlayer] = []
var _last_tick := 0
var _early := {}             # name -> sound read ahead of need by another processor core
var _lock := Mutex.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus: String in BUSES:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	# The loudest moments together (thunder over a flat-out engine in a storm) must not crackle.
	if AudioServer.get_bus_effect_count(0) == 0:
		var limit := AudioEffectHardLimiter.new()
		limit.ceiling_db = -0.5
		limit.pre_gain_db = 0.0
		AudioServer.add_bus_effect(0, limit)
	for k in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
	apply_volumes()
	# Reading a long sound (thunder is two megabytes) the moment it is first played held a frame up
	# for 15 ms, so all of them are read now, off to the side.
	WorkerThreadPool.add_task(_read_ahead)


func _read_ahead() -> void:
	var names := {}
	for dir: String in [Data.data_dir().path_join("sounds"), Data.mods_dir().path_join("sounds")]:
		if DirAccess.dir_exists_absolute(dir):
			for file in DirAccess.get_files_at(dir):
				if file.get_extension() == "wav":
					names[file.get_basename()] = true
	for sound: String in names:
		_lock.lock()
		var known := _early.has(sound) or _cache.has(sound) or _cache.has(sound + "|loop")
		_lock.unlock()
		if known:
			continue
		var wav := AudioStreamWAV.load_from_file(Data.resolve("sounds/%s.wav" % sound))
		_lock.lock()
		if wav != null and not _early.has(sound):
			_early[sound] = wav
		_lock.unlock()


## The volume settings as the mixer has them.
func apply_volumes() -> void:
	AudioServer.set_bus_volume_db(0, _db(float(Save.settings.get("master_volume", 0.8))))
	for bus: String in BUSES:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus), _db(float(Save.settings.get(BUSES[bus], 1.0))))


static func _db(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001))


func has(sound: String) -> bool:
	return stream(sound) != null


## The sound of that name, or null. `loop`: it goes round for ever.
func stream(sound: String, loop := false) -> AudioStreamWAV:
	var key := sound + ("|loop" if loop else "")
	if _cache.has(key):
		return _cache[key]
	var path: String = Data.resolve("sounds/%s.wav" % sound)
	var wav: AudioStreamWAV = null
	_lock.lock()
	if _early.has(sound):
		wav = _early[sound]
		_early.erase(sound)
	_cache[key] = null      # tells the reader-ahead that this one is taken
	_lock.unlock()
	if wav == null and FileAccess.file_exists(path):
		wav = AudioStreamWAV.load_from_file(path)
	if wav == null:
		if not missing.has(sound):
			missing.append(sound)
			push_warning("Sounds: no data/sounds/%s.wav" % sound)
	elif loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = wav.data.size() / (2 * (2 if wav.stereo else 1))
		# The mixer reads a little past the end before it goes back, and finds whatever is in memory
		# there: a click on many a round. So the start is written there once more.
		var data := wav.data
		data.append_array(data.slice(0, 256))
		wav.data = data
	_cache[key] = wav
	return wav


## A player of a sound that goes round for ever, silent until its volume is raised. It starts at a
## random place, so that two of the same kind never run in step.
func looper(parent: Node, sound: String, bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream(sound, true)
	p.bus = bus
	p.volume_db = -80.0
	parent.add_child(p)
	return p


## Sets a looping player's loudness and pitch, starting and stopping it as it becomes audible:
## a silent loop costs nothing.
static func drive(p: AudioStreamPlayer, db: float, pitch := 1.0) -> void:
	if p == null or p.stream == null:
		return
	var on := db > -58.0
	if on:
		p.volume_db = db
		p.pitch_scale = clampf(pitch, 0.05, 4.0)
		if not p.playing:
			p.play(randf() * p.stream.get_length())
	elif p.playing:
		p.stop()


## Plays a sound once, not from any place in particular.
func play(sound: String, db := 0.0, pitch := 1.0, bus := "Effects") -> void:
	played[sound] = int(played.get(sound, 0)) + 1
	var s := stream(sound)
	if s == null:
		return
	var free: AudioStreamPlayer = null
	for p in _voices:
		if not p.playing:
			free = p
			break
	if free == null:
		free = _voices[0]           # all busy: the oldest gives way
		_voices.push_back(_voices.pop_front())
	free.stream = s
	free.volume_db = db
	free.pitch_scale = pitch
	free.bus = bus
	free.play()


## Menu and race sounds. Ticks (a slider dragged along) are kept from machine-gunning.
func ui(sound: String, db := 0.0) -> void:
	if sound == "ui_tick" or sound == "ui_move":
		var now := Time.get_ticks_msec()
		if now - _last_tick < 45:
			return
		_last_tick = now
	play(sound, db, 1.0, "Menu")
