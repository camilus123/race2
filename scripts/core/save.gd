extends Node
## Player settings, leaderboards and ghosts, stored as files in the user data folder
## (%APPDATA%\Godot\app_userdata\Race2 on Windows).

signal settings_changed

const MAX_SCORES := 10
## The "upscaler" setting.
const UPSCALER_OFF := 0
const UPSCALER_FSR2 := 1
const UPSCALER_FSR4 := 2
## Concept Engine's own scaling mode for AMD's library. Official Godot does not know it.
const SCALING_3D_MODE_FSR4 := 8
## The car there was before there was a choice. What was saved without saying for which car is this one's.
const FIRST_CAR := "saloon_t4"
const DEFAULTS := {
	"player_name": "PLAYER",
	"track": "cormorant_coast",  # the folder of the track chosen in the menu
	"car": FIRST_CAR,            # the folder of the car chosen there
	"paints": {},                # car -> the colour chosen for it; one that is not in here has the paint it comes in
	"paint": "#b01e24",          # the first car's colour once more, where a game from before there was a choice looks for it
	"fullscreen": true,
	"vsync": true,
	"max_fps": 0,
	"render_scale": 1.0,
	"upscaler": UPSCALER_FSR4,
	"units_mph": false,
	"ghost": true,
	"master_volume": 0.8,
	"engine_volume": 1.0,
	"effects_volume": 1.0,
	"weather_volume": 1.0,
	"menu_volume": 1.0,
	"manual_gears": false,
	"bindings": {},              # the player's own buttons and keys, laid over data/input/default_bindings.json
	"stick_deadzone": 0.12,
	"steer_sensitivity": 1.0,
	"rumble_strength": 1.0,
	"start_time": 17.5,
	"time_flow": 1,
	"weather": 0,
	"snow_ground": 0,            # how much snow lies, on tracks that have any: none, thin, medium, deep
	"wind": 1.0,                 # 0 = none, 1 = as the weather has it, 3 = a lot
	"quality": 2,
	"motion_blur": true,
	"traffic": true,
	"traffic_amount": 1,
	"cat": true,                 # a tabby bigger than an elephant stands beside the track. Was "giant_cat", off: under a new name it is on for everybody once
	"minimap": true,
	"rivals": 5,                 # in a race: how many computer drivers, how good they are (easy, normal, hard, very hard)
	"rival_skill": 1,
	"rivals_together": true,     # and whether they wait for the player a little, and catch up
	"flashes": true,
	"gfx_shadows": 3,
	"gfx_ao": 1,
	"gfx_msaa": 1,
	"gfx_plants": 2,
	"gfx_glow": true,
	"gfx_ssil": false,
	"gfx_car_lights": true,
	"gfx_reflect": true,
	"gfx_mirror": false,
	"gfx_clouds": 1,
}
## What each quality preset (low, medium, high, ultra) sets. "quality" 4 means custom.
const PRESETS := [
	{"gfx_shadows": 1, "gfx_ao": 0, "gfx_msaa": 0, "gfx_plants": 0, "gfx_glow": false, "gfx_ssil": false, "gfx_car_lights": false, "gfx_reflect": false, "gfx_mirror": false, "gfx_clouds": 0},
	{"gfx_shadows": 2, "gfx_ao": 0, "gfx_msaa": 1, "gfx_plants": 1, "gfx_glow": true, "gfx_ssil": false, "gfx_car_lights": true, "gfx_reflect": false, "gfx_mirror": false, "gfx_clouds": 0},
	{"gfx_shadows": 3, "gfx_ao": 1, "gfx_msaa": 1, "gfx_plants": 2, "gfx_glow": true, "gfx_ssil": false, "gfx_car_lights": true, "gfx_reflect": true, "gfx_mirror": false, "gfx_clouds": 1},
	{"gfx_shadows": 4, "gfx_ao": 2, "gfx_msaa": 2, "gfx_plants": 3, "gfx_glow": true, "gfx_ssil": true, "gfx_car_lights": true, "gfx_reflect": true, "gfx_mirror": true, "gfx_clouds": 1},
]

var settings: Dictionary = DEFAULTS.duplicate(true)
var scores: Dictionary = {}      # "track|car" -> Array of {name, time, splits, date}
var dir := "user://"


func _ready() -> void:
	load_all()
	InputSetup.set_overrides(settings["bindings"])


## Tests call this so they never touch the player's real files.
func use_test_dir() -> void:
	dir = "user://test/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for f in ["settings.json", "scores.json"]:
		if FileAccess.file_exists(dir + f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + f))
	settings = DEFAULTS.duplicate(true)
	settings["cat"] = false         # a test is the same with or without the CAT beside the road; --cat brings it
	InputSetup.set_overrides({})
	scores = {}
	var gd := DirAccess.open(dir + "ghosts")
	if gd != null:
		for f in gd.get_files():
			gd.remove(f)


func load_all() -> void:
	var s: Variant = _read_json(dir + "settings.json")
	if typeof(s) == TYPE_DICTIONARY:
		for k: String in DEFAULTS:
			if s.has(k) and typeof(s[k]) == typeof(DEFAULTS[k]):
				settings[k] = s[k]
			elif s.has(k) and typeof(DEFAULTS[k]) in [TYPE_FLOAT, TYPE_INT] and typeof(s[k]) in [TYPE_FLOAT, TYPE_INT]:
				settings[k] = s[k]
		_sort_paints(s)
		if not s.has("snow_ground") and int(settings["weather"]) in [5, 6]:
			settings["snow_ground"] = 2 if int(settings["weather"]) == 5 else 3        # a file from when snow lay only while it fell
		if s.has("gfx_shadows") and not s.has("gfx_car_lights"):
			settings["gfx_car_lights"] = int(settings["quality"]) != 0   # a file from before this option
		if s.has("gfx_shadows") and not s.has("gfx_reflect"):
			settings["gfx_reflect"] = int(settings["quality"]) >= 2   # a file from before this option
		if s.has("gfx_shadows") and not s.has("gfx_mirror"):
			settings["gfx_mirror"] = int(settings["quality"]) == 3   # a file from before this option
		if s.has("gfx_shadows") and not s.has("gfx_clouds"):
			settings["gfx_clouds"] = 1 if int(settings["quality"]) >= 2 else 0   # a file from before this option
		if not s.has("gfx_shadows"):
			apply_preset(int(settings["quality"]))   # a file from before the options were separate
	var sc: Variant = _read_json(dir + "scores.json")
	if typeof(sc) == TYPE_DICTIONARY and typeof(sc.get("boards")) == TYPE_DICTIONARY:
		scores = sc["boards"]


## The colours as they were saved: a file from before each car had its own has one, the first car's.
func _sort_paints(saved: Dictionary) -> void:
	var good := {}
	for car: Variant in (settings["paints"] as Dictionary):
		if settings["paints"][car] is String and Color.html_is_valid(settings["paints"][car]):
			good[String(car)] = settings["paints"][car]
	if not saved.get("paints") is Dictionary and saved.get("paint") is String and Color.html_is_valid(saved["paint"]):
		good[FIRST_CAR] = saved["paint"]
	settings["paints"] = good


## The colour chosen for a car, or `fallback`, the paint it comes in.
func paint_of(car_id: String, fallback: Color) -> Color:
	return Color(String(settings["paints"][car_id])) if (settings["paints"] as Dictionary).has(car_id) else fallback


func set_paint(car_id: String, color: Color) -> void:
	settings["paints"][car_id] = "#" + color.to_html(false)
	if car_id == FIRST_CAR:
		settings["paint"] = settings["paints"][car_id]
	save_settings()


## Sets every graphics option to what a preset stands for.
func apply_preset(q: int) -> void:
	q = clampi(q, 0, PRESETS.size() - 1)
	settings["quality"] = q
	for key: String in PRESETS[q]:
		settings[key] = PRESETS[q][key]


## The preset the graphics options currently add up to, or 4 for custom.
func matching_preset() -> int:
	for q in PRESETS.size():
		var same := true
		for key: String in PRESETS[q]:
			if settings[key] != PRESETS[q][key]:
				same = false
		if same:
			return q
	return PRESETS.size()


func save_settings() -> void:
	_write_json(dir + "settings.json", settings)


func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	apply_settings()
	save_settings()


func apply_settings() -> void:
	var win := get_window()
	if DisplayServer.get_name() != "headless":
		var want := Window.MODE_FULLSCREEN if settings["fullscreen"] else Window.MODE_WINDOWED
		if win.mode != want and win.mode != Window.MODE_MINIMIZED:
			win.mode = want
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings["vsync"] else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(settings["max_fps"])
	var scale := clampf(float(settings["render_scale"]), 0.5, 1.0)
	var vp := get_viewport()
	vp.scaling_3d_scale = scale
	if fsr4_active():
		apply_msaa()   # MSAA goes off before FSR 4 comes on, and back on after it is gone
	vp.scaling_3d_mode = scaling_mode(int(settings["upscaler"]), scale, fsr4_available()) as Viewport.Scaling3DMode
	apply_msaa()
	var mixer := get_node_or_null("/root/Sounds")
	if mixer != null:
		mixer.apply_volumes()
	InputSetup.settings["stick_deadzone"] = settings["stick_deadzone"]
	InputSetup.settings["steer_sensitivity"] = settings["steer_sensitivity"]
	InputSetup.settings["rumble_strength"] = settings["rumble_strength"]
	settings_changed.emit()


# ---------------------------------------------------------------- upscaling
## The viewport's scaling mode for a choice of upscaler. FSR 4 also runs at 100 %, where it only
## smooths edges. Where it is not available, FSR 2.2 takes its place below 100 %.
static func scaling_mode(upscaler: int, scale: float, available: bool) -> int:
	if upscaler == UPSCALER_FSR4 and available:
		return SCALING_3D_MODE_FSR4
	if upscaler != UPSCALER_OFF and scale < 0.99:
		return Viewport.SCALING_3D_MODE_FSR2
	return Viewport.SCALING_3D_MODE_BILINEAR


## The version AMD's library runs on this graphics card, "4.1.2" for one, or "" if it cannot run:
## official Godot, no Vulkan, the two AMD files missing next to the program, or no window.
func amd_version() -> String:
	if not Engine.has_singleton("FidelityFXManager") or RenderingServer.get_current_rendering_method() != "forward_plus":
		return ""
	var amd := Engine.get_singleton("FidelityFXManager")
	if not amd.call("is_fsr3_supported"):
		return ""
	return String(amd.call("get_sdk_version")).trim_prefix("FSR ")


## AMD's library falls back to FSR 3.1 by itself on cards that cannot run FSR 4. That is not offered as FSR 4.
func fsr4_available() -> bool:
	return amd_version().begins_with("4.")


func fsr4_active() -> bool:
	return int(settings["upscaler"]) == UPSCALER_FSR4 and fsr4_available()


## FSR 4 smooths edges itself and cannot be combined with MSAA. The player's MSAA choice is kept
## for when FSR 4 is off.
func apply_msaa() -> void:
	var level := 0 if fsr4_active() else clampi(int(settings["gfx_msaa"]), 0, 2)
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	# The engine prepares each new material for the graphics card ahead of time, but for the MSAA level of
	# this project setting, not of the viewport. Where they differ, all of it is prepared for nothing and the
	# game stops to do it again when the thing is first drawn. Read every frame, never saved.
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/msaa_3d", get_viewport().msaa_3d)


## One line for the settings screen: what really runs now.
func upscaler_text() -> String:
	var percent := roundi(clampf(float(settings["render_scale"]), 0.5, 1.0) * 100.0)
	match scaling_mode(int(settings["upscaler"]), percent / 100.0, fsr4_available()):
		SCALING_3D_MODE_FSR4:
			return "Running FSR %s from %d%% resolution. It also does the anti-aliasing." % [amd_version(), percent]
		Viewport.SCALING_3D_MODE_FSR2:
			return ("FSR 4 is not available here. " if int(settings["upscaler"]) == UPSCALER_FSR4 else "") + "Running FSR 2.2 from %d%% resolution." % percent
	if int(settings["upscaler"]) == UPSCALER_FSR4:
		return "FSR 4 is not available here. Nothing is upscaled at 100%."
	return "Nothing is upscaled at 100%." if percent == 100 else "Plain stretching from %d%% resolution." % percent


# ---------------------------------------------------------------- leaderboards
func board_key(track_id: String, car_id: String) -> String:
	return "%s|%s" % [track_id, car_id]


func board(track_id: String, car_id: String) -> Array:
	return scores.get(board_key(track_id, car_id), [])


## 1-based rank a time would take, or 0 if it does not make the top ten.
func rank_for(track_id: String, car_id: String, time: float) -> int:
	var b := board(track_id, car_id)
	for i in b.size():
		if time < float(b[i]["time"]):
			return i + 1
	return b.size() + 1 if b.size() < MAX_SCORES else 0


func add_score(track_id: String, car_id: String, player: String, time: float, splits: Array) -> int:
	var rank := rank_for(track_id, car_id, time)
	if rank == 0:
		return 0
	var key := board_key(track_id, car_id)
	var b: Array = scores.get(key, [])
	b.insert(rank - 1, {
		"name": player, "time": snappedf(time, 0.001), "splits": splits,
		"date": Time.get_datetime_string_from_system(false, true),
	})
	if b.size() > MAX_SCORES:
		b.resize(MAX_SCORES)
	scores[key] = b
	_write_json(dir + "scores.json", {"version": 1, "boards": scores})
	return rank


# ---------------------------------------------------------------- ghosts
func _ghost_path(track_id: String, car_id: String) -> String:
	return dir + "ghosts/%s_%s.ghost" % [track_id, car_id]


## The colour the car had goes in behind the run itself: a game from before that reads the run and leaves it.
func save_ghost(track_id: String, car_id: String, frames: PackedFloat32Array, paint := Color.TRANSPARENT) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir + "ghosts"))
	var f := FileAccess.open(_ghost_path(track_id, car_id), FileAccess.WRITE)
	if f != null:
		f.store_var(frames)
		f.store_var(paint)


func load_ghost(track_id: String, car_id: String) -> PackedFloat32Array:
	var path := _ghost_path(track_id, car_id)
	if not FileAccess.file_exists(path):
		return PackedFloat32Array()
	var f := FileAccess.open(path, FileAccess.READ)
	var v: Variant = f.get_var()
	return v if typeof(v) == TYPE_PACKED_FLOAT32_ARRAY else PackedFloat32Array()


## The colour of the car in that run, or `fallback` for a run saved without one.
func ghost_paint(track_id: String, car_id: String, fallback: Color) -> Color:
	var f := FileAccess.open(_ghost_path(track_id, car_id), FileAccess.READ)
	if f == null:
		return fallback
	f.get_var()
	var v: Variant = f.get_var() if f.get_position() < f.get_length() else null
	return v if v is Color and (v as Color).a > 0.0 else fallback


# ---------------------------------------------------------------- helpers
static func format_time(t: float) -> String:
	if t <= 0.0:
		return "-:--.---"
	var ms := roundi(t * 1000.0)
	return "%d:%02d.%03d" % [ms / 60000, (ms / 1000) % 60, ms % 1000]


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("Save: cannot write %s" % path)
		return
	f.store_string(JSON.stringify(data, "  "))
