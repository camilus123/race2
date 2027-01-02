extends Node3D
## Entry point and game flow: menu -> countdown -> race -> results, plus free driving for development.
## Command line (after "--"):
##   --track=<id>       track folder under data/tracks, or "test" for the flat test plane; without it
##                      the track last chosen in the menu
##   --car=<id>         car folder under data/cars; without it the car last chosen in the menu. It is not remembered
##   --free             skip the menu and drive freely
##   --at=<metres>      free drive starting this far along the track
##   --autotest         scripted physics checks on the test plane, then exit
##   --handling-test    measures the car against the real one and its behaviour at the limit, then exit
##   --fast-test        leads the car along the road at 412 km/h and into things, then exit
##   --sound-test       checks the sounds, the manual gearbox, rebinding and the on-screen keyboard, then exit
##   --sound-record=<folder>  records the limiter, top speed and the gears to .wav files, then exit
##   --ride-record=<folder>  records what the track sounds like (see tests/ride_record.gd), then exit
##   --drive-test       an automatic driver completes a full time trial, then exit
##   --through-cars     with --drive-test: the car is changed into every other one and back first
##   --leg-test         checks that a place on the road is told from the leg above and below it, and that
##                      dropping down a slope between two legs is not progress, then exit
##   --loading-test  flies along the road and looks whether all plants and ground come and go (see tests/loading_test.gd), then exit
##   --track-switch-test  changes the track in the menu and back again with a gamepad, then exit
##   --car-choice-test  chooses cars and colours in the menu, and checks times and ghosts stay apart, then exit
##   --camera-test      checks the cameras where the road has a roof over it, then exit
##   --rejoin-test      checks the car can drive back onto the road, then exit
##   --car-cost=<seconds>  with --drive-test: what each part of the car costs to draw (tests/car_cost.gd)
##   --bench=<seconds>  with --drive-test in a window: print frame rates, then exit
##   --windowed         not full screen: pictures get the size given with --resolution
##   --quality=<0-3>    force a quality preset, --time=<hours> force a fixed time of day
##   --clouds=<0-1>     flat or volumetric clouds
##   --upscaler=<off|fsr2|fsr4>, --scale=<0.5-1>  the upscaler and the resolution it starts from
##   --menu-tab=<0-4>   with --menu=settings: which tab is open
##   --upscaler-test    checks the upscaler setting and its fallback, then exit
##   --no-flash         lightning without the flashes (the setting under Settings)
##   --strike=<s>       a close stroke of lightning this many seconds in, held lit, for pictures
##   --weather=<0-7>    clear, overcast, rain, heavy rain, changing, light snowfall, snowstorm, heavy snowfall (or the id from weather.json)
##   --snow-test        ruts in the snow, and what deep snow does to the car (on a track with snow)
##   --snow=<0-3>       snow on the ground: none, thin, medium, deep (on tracks with snow)
##   --weather-speed=<x> changing weather runs x times as fast, --weather-at=<seconds> holds it at
##                      that moment of its sequence, --weather-seed=<n> gives another sequence
##   --car-test         checks the cars' models, lamps, wheels and dents, then exit
##   --car-shots=<folder>  pictures of the car from around it (see tests/car_shots.gd), then exit
##   --race-test        a race against computer drivers, with another one in the player's car, then exit:
##                      --rivals=<1-7>, --rival-skill=<0-3>, --race-to=<metres> to stop earlier,
##                      --one-core to work the others out without help from other cores
##   --race             with --free: starts a race at once, for pictures
##   --cat              the giant CAT is there, whatever the setting says; --cat-at=<metres>,<side>,<turn> puts it elsewhere,
##                      --cat-stays keeps it there, --cat-walks sets it off at once, --cat-sits has it sit
##   --cat-test         is it solid, does it stand on the ground, does the switch work (headless)
##   --cat-shots=<folder>  pictures of it (see tests/cat_shots.gd), then exit
##   --ghost-test       checks the ghost appears after "Try again", then exit
##   --screenshot=<png> save a frame after 3 s and exit (add --menu=<screen> to capture a menu,
##                      --shot-after=<seconds> to wait longer, --parked to stand still)

enum Mode { MENU, RACE, FREE }

const DEFAULT_TRACK := "cormorant_coast"
static var _next_track := ""      # chosen in the menu: this scene is loaded again and starts with it
static var _next_car := ""        # and with the car there was
const TIME_FLOWS := [0.0, 10.0, 30.0, 60.0]   # game seconds per real second
const FALLS := -50.0         # m/s downwards: a car this fast has fallen for more than 100 m

var world: Node3D
var level: Node3D          # TestPlane or TrackWorld
var track_world: TrackWorld
var car: Car
var car_id := Save.FIRST_CAR     # the car that is driven; in the menu another one may be on show
var garage: Garage
var dents_ahead: DentsAhead
var controls: CarInput
var camera: ChaseCamera
var menu_camera: Camera3D
var menu_light: SpotLight3D      # at night, while a car or its colour is chosen
var race: RaceSession
var opponents: Opponents         # the computer drivers
var opponent_audio: OpponentAudio
var racing := false              # against them, not against the clock alone
var _gathering := false
var _standings_in := 0.0
var ghost: GhostCar
var hud: Hud
var _args := {}
var menu: GameMenu
var blur: ColorRect
var mode := Mode.FREE

var traffic: Traffic
var crash_fx: CrashFx
var tyre_fx: TyreFx
var weather: Weather
var snow_bed: SnowBed         # the snow on the road, on tracks that have any
var rumble: Rumble
var puddles: Puddles
var mirror: Mirror
var breakables: Breakables
var car_audio: CarAudio
var traffic_audio: TrafficAudio
var ambience: Ambience
var mountain_sounds: MountainSounds
var city_sounds: CitySounds
var echoes: Echoes           # only on tracks with tunnels or streets of houses
var _testing := false
var _orbit := 0.6
var _step_back := 0.0
var _on_show := ""         # the car the menu wants to see
var _result_rank := 0
var _result_saved := false
var _mouse_idle := 99.0
var _fixed_time := -1.0
var _booting := false
var _weather_set := false
var _snowed_car: CarVisual       # the car that has got its first snow of this drive


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := _args
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	if args.has("track-switch-test") or args.has("leg-test") or args.has("car-choice-test"):
		_testing = true
	var track_id := ""
	if args.has("autotest") or args.has("handling-test") or args.has("car-test") or args.has("weather-test") or args.has("sound-test") or args.has("sound-record") or args.has("upscaler-test"):
		track_id = "test"
	_testing = _testing or args.has("fast-test") or args.has("handling-test") or args.has("place-record") or args.has("ride-record") or args.has("upscaler-test") or args.has("sound-record") or args.has("sound-test") or args.has("weather-test") or args.has("snow-test") or args.has("menu-pad-test") or args.has("traffic-test") or args.has("autotest") or args.has("drive-test") or args.has("race-test") or args.has("rejoin-test") or args.has("crash-test") or args.has("knock-test") or args.has("terrain-test") or args.has("loading-test") or args.has("ghost-test") or args.has("camera-test") or args.has("car-test") or args.has("car-shots") or args.has("street-shots") or args.has("people-look") or args.has("people-test") or args.has("cat-shots") or args.has("cat-find") or args.has("cat-test") or args.has("city-test") or args.has("things-test") or args.has("things-check") or args.has("screenshot")
	var sync_world := (args.has("car-choice-test") or args.has("leg-test") or args.has("track-switch-test") or args.has("traffic-test") or args.has("drive-test") or args.has("race-test") or args.has("snow-test") or args.has("camera-test") or args.has("rejoin-test") or args.has("crash-test") or args.has("knock-test") or args.has("terrain-test") or args.has("ghost-test") or args.has("things-test") or args.has("things-check") or args.has("people-test") or args.has("cat-find") or args.has("cat-test")) and not args.has("bench") and not args.has("car-cost")
	var switched := _next_track != ""
	if switched:
		# Back in the menu on another track: what the command line asked for has been done.
		track_id = _next_track
		_next_track = ""
		for key: String in args.keys():
			if key in ["track", "free", "at", "shift", "menu", "screenshot", "bench"] or key.ends_with("-test"):
				args.erase(key)
	elif _testing:
		Save.use_test_dir()
	if track_id == "":
		track_id = args.get("track", Save.settings["track"])
		if not args.has("track") and not FileAccess.file_exists(Data.resolve("tracks/%s/track.json" % track_id)):
			track_id = DEFAULT_TRACK      # a mod's track that is gone
	if args.has("windowed"):
		Save.settings["fullscreen"] = false
	if args.has("sound-record") or args.has("place-record") or args.has("ride-record"):
		Save.settings["master_volume"] = 0.0      # recorded before this volume, so nothing is heard
		Sounds.apply_volumes()

	# Something to look at while the world is put together: one frame is drawn with it first.
	var splash: CanvasLayer = null
	var stage: Label = null          # the smaller line on it: what is being done now
	if DisplayServer.get_name() != "headless":
		splash = CanvasLayer.new()
		splash.layer = 50
		var back := ColorRect.new()
		back.color = Color(0.03, 0.04, 0.05)
		back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		splash.add_child(back)
		var text := Label.new()
		text.text = "Loading..."
		if FileAccess.file_exists(Data.resolve("tracks/%s/track.json" % track_id)):
			text.text = String(Data.load_json("tracks/%s/track.json" % track_id).get("loading_text", "Loading the coast road..." if track_id == DEFAULT_TRACK else "Loading..."))
		text.add_theme_font_size_override("font_size", 40)
		text.add_theme_color_override("font_color", Color(1.0, 0.72, 0.15))
		text.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		text.grow_horizontal = Control.GROW_DIRECTION_BOTH
		splash.add_child(text)
		stage = Label.new()
		stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		stage.add_theme_font_size_override("font_size", 24)
		stage.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
		stage.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		stage.grow_horizontal = Control.GROW_DIRECTION_BOTH
		stage.offset_top = 50
		splash.add_child(stage)
		add_child(splash)
		Save.apply_settings()      # the window is fullscreen (or not) before the wait, not after
		_booting = true
		set_process(false)
		set_process_input(false)
		set_process_unhandled_input(false)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		TrackWorld.lap("loading screen shown")
	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	if track_id != "test":
		track_world = TrackWorld.new()
		world.add_child(track_world)
		if track_world.setup(track_id, sync_world):
			level = track_world
		else:
			push_error("Track '%s' not found, using the test plane" % track_id)
			track_world.queue_free()
			track_world = null
			_say_no_track.call_deferred(track_id)
	if level == null:
		level = TestPlane.new()
		world.add_child(level)

	TrackWorld.lap("world done")
	controls = CarInput.new()
	world.add_child(controls)
	car = Car.new()
	world.add_child(car)
	for id: String in [_next_car, String(args.get("car", "")), String(Save.settings["car"])]:
		if not Data.car(id).is_empty():      # a mod's car can be gone or broken: then the first one, and the choice stays noted
			car_id = id
			break
	_next_car = ""
	car.setup(CarDefinition.load_car(car_id), controls)
	car.visual.set_paint(Save.paint_of(car_id, car.def.paint))
	garage = Garage.new()
	add_child(garage)
	garage.setup(Data.cars(), car)
	var spawn: Transform3D = level.spawn_transform()
	if track_world != null and args.has("at"):
		spawn = track_world.transform_at(float(args["at"]))
		if args.has("shift"):
			# --shift=<right>,<back>[,<turn degrees>]: put the car down off the road, on the ground there.
			var sh: PackedStringArray = str(args["shift"]).split(",")
			spawn.origin += spawn.basis.x * float(sh[0]) + spawn.basis.z * float(sh[1])
			spawn.origin.y = track_world.track.near.height_at(spawn.origin.x, spawn.origin.z) + 0.3
			spawn.basis = Basis(Vector3.UP, spawn.basis.get_euler().y + deg_to_rad(float(sh[2]) if sh.size() > 2 else 0.0))
		track_world.streamer.prime(spawn.origin)
	car.reset_to(spawn)

	car_audio = CarAudio.new()
	world.add_child(car_audio)
	car_audio.setup(car)
	if track_world != null:
		car_audio.track = track_world.track
	TrackWorld.lap("player car")
	rumble = Rumble.new()
	rumble.car = car
	world.add_child(rumble)

	camera = ChaseCamera.new()
	world.add_child(camera)
	camera.setup(car, Data.load_json("cameras/default.json"))
	if track_world != null and track_world.track.stacked:
		camera.land = track_world.track.near
	menu_camera = Camera3D.new()
	menu_camera.fov = 50.0
	menu_camera.far = 40000.0
	menu_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # moved every frame
	add_child(menu_camera)
	menu_light = SpotLight3D.new()
	menu_light.position = Vector3(-2.2, 2.6, 0.5)
	menu_light.rotation_degrees = Vector3(-22.0, -20.0, 0.0)
	menu_light.spot_range = 18.0
	menu_light.spot_angle = 42.0
	menu_light.spot_angle_attenuation = 0.6
	menu_light.light_color = Color(1.0, 0.96, 0.9)
	menu_light.light_energy = 0.0
	menu_light.visible = false
	menu_camera.add_child(menu_light)
	if track_world != null:
		track_world.focus = car

	race = RaceSession.new()
	world.add_child(race)
	race.countdown_tick.connect(_on_countdown)
	race.checkpoint_passed.connect(func(_i: int, _t: float, d: float) -> void:
		Sounds.ui("split_plain" if is_nan(d) else ("split_ahead" if d <= 0.0 else "split_behind")))
	race.finished.connect(_on_finished)
	ghost = GhostCar.new()
	world.add_child(ghost)
	ghost.setup(car.def)

	var blur_layer := CanvasLayer.new()
	blur_layer.layer = 0
	add_child(blur_layer)
	blur = ColorRect.new()
	blur.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blur.material = ShaderMaterial.new()
	(blur.material as ShaderMaterial).shader = load("res://shaders/speed_blur.gdshader")
	blur.visible = false
	blur_layer.add_child(blur)

	var hud_layer := CanvasLayer.new()
	add_child(hud_layer)
	hud = Hud.new()
	hud.car = car
	hud.ghost = ghost
	hud_layer.add_child(hud)

	TrackWorld.lap("camera, ghost, hud")
	weather = Weather.new()
	world.add_child(weather)
	weather.setup(track_world.sky if track_world != null else null, car)
	if track_world != null and track_world.people != null:
		track_world.people.weather = weather
	weather.seed_text = track_id
	weather.has_snow = track_world == null or track_world.track == null or bool(track_world.track.info.get("snow", false))
	if track_world != null and track_world.track != null:
		weather.wind.terrain = track_world.track.near
	if track_world != null and track_world.life != null:
		track_world.life.wind = weather.wind
	if track_world != null and track_world.track != null:
		puddles = Puddles.new()
		world.add_child(puddles)
		puddles.rumble = rumble
		puddles.setup(weather, car, track_world.track, weather.splash_settings)
		if weather.has_snow:
			snow_bed = SnowBed.new()
			world.add_child(snow_bed)
			snow_bed.setup(track_world.track, car, RoadBuilder.road_material)
			car.snow = snow_bed
			snow_bed.feel(weather.snow_drive)
	weather.speed = maxf(float(args.get("weather-speed", 1.0)), 0.0)
	weather.pinned = float(args.get("weather-at", -1.0))
	weather.seed_extra = int(args.get("weather-seed", 0))
	weather.turning.connect(func(text: String) -> void: hud.set_notice(text))
	if track_world != null:
		mirror = Mirror.new()
		world.add_child(mirror)
		mirror.setup(RoadBuilder.road_material, track_world.track, car, track_world.sky)
		Mirror.tag(car.visual)
	menu = GameMenu.new()
	for k in weather.choices():
		menu.weather_choices.append(k)
		menu.weather_names.append(weather.names()[k])
	if weather.has_snow:
		menu.ground_names = weather.ground_names()
	menu.tracks = Data.tracks()
	menu.cars = garage.cars
	menu.has_sea = track_world == null or track_world.has_sea()
	add_child(menu)
	menu.start_requested.connect(start_time_trial)
	menu.race_requested.connect(start_against)
	menu.resume_requested.connect(func() -> void: _set_paused(false))
	menu.restart_requested.connect(_restart)
	menu.menu_requested.connect(_to_menu)
	menu.quit_requested.connect(func() -> void: get_tree().quit())
	menu.paint_changed.connect(func(c: Color) -> void:
		Save.set_paint(car_id, c)
		if garage.is_ready(car_id):          # another may still be on show; one not built yet takes it from the save
			garage.look(car_id).set_paint(c))
	menu.score_submitted.connect(_submit_score)
	menu.track_picked.connect(change_track)
	menu.car_shown.connect(show_car)
	menu.car_picked.connect(change_car)
	menu.set_car(car.def)
	_name_board()
	if track_world != null and track_world.track.scenery("traffic", true) and (args.has("with-traffic") or not (args.has("autotest") or args.has("drive-test") or args.has("race-test") or args.has("snow-test") or args.has("camera-test") or args.has("rejoin-test") or args.has("crash-test") or args.has("knock-test") or args.has("terrain-test") or args.has("loading-test") or args.has("ghost-test"))):
		traffic = LaneTraffic.suited(track_world.track)
		world.add_child(traffic)
		traffic.setup(track_world.track, car, track_world.sky)
		traffic_audio = TrafficAudio.new()
		world.add_child(traffic_audio)
		traffic_audio.setup(car)
		traffic.honked.connect(traffic_audio.honk)
	var place: Dictionary = CitySounds.read(track_world.track) if track_world != null else {}
	if not place.is_empty():
		city_sounds = CitySounds.new()
		world.add_child(city_sounds)
		city_sounds.setup(track_world, weather, car, place)
	elif track_world != null and track_world.track.info.has("sounds"):
		mountain_sounds = MountainSounds.new()
		world.add_child(mountain_sounds)
		mountain_sounds.setup(track_world, weather, car)
	else:
		ambience = Ambience.new()
		world.add_child(ambience)
		ambience.setup(track_world.sky if track_world != null else null, weather, car,
				float(track_world.track.info.get("sea_level", 0.0)) if track_world != null else 0.0, track_world != null and track_world.has_sea())
	if track_world != null:
		echoes = Echoes.open(track_world.track, car, place)
		if echoes != null:
			world.add_child(echoes)
	if track_world != null and track_world.track != null:
		opponents = Opponents.new()
		world.add_child(opponents)
		opponents.setup(track_world.track, car)
		opponents.race = race
		opponents.weather = weather
		opponents.snow = snow_bed
		opponents.sky = track_world.sky
		opponents.traffic = traffic
		hud.opponents = opponents
		opponent_audio = OpponentAudio.new()
		world.add_child(opponent_audio)
		opponent_audio.setup(opponents, car)
	TrackWorld.lap("menu and traffic")
	KnockableCar.player = car
	crash_fx = CrashFx.new()
	world.add_child(crash_fx)
	crash_fx.wind = weather.wind if weather != null else null
	if track_world != null:
		breakables = Breakables.new()
		world.add_child(breakables)
		breakables.setup(RoadFurniture.breakable, car)
	tyre_fx = TyreFx.new()
	world.add_child(tyre_fx)
	tyre_fx.setup(car)
	if track_world != null:
		tyre_fx.sky = track_world.sky
	var first_use: Array[Material] = []
	if tyre_fx.smoke_material != null:
		first_use.append(tyre_fx.smoke_material)
	crash_fx.warm_up.call_deferred(car.visual, first_use, StreetThings.snow_look() if weather != null and weather.has_snow else null)
	Save.apply_settings()
	Save.settings_changed.connect(_apply_world_settings)
	_fixed_time = float(args.get("time", -1.0))
	if args.has("quality"):
		Save.apply_preset(int(args["quality"]))
	if args.has("scale"):
		Save.settings["render_scale"] = float(args["scale"])
	if args.has("upscaler"):
		Save.settings["upscaler"] = maxi(["off", "fsr2", "fsr4"].find(args["upscaler"]), 0)
	if args.has("scale") or args.has("upscaler"):
		Save.apply_settings()
	if args.has("traffic-amount"):
		Save.settings["traffic_amount"] = int(args["traffic-amount"])
	if args.has("rivals"):
		Save.settings["rivals"] = int(args["rivals"])
	if args.has("rival-skill"):
		Save.settings["rival_skill"] = int(args["rival-skill"])
	if args.has("no-reflect"):
		Save.settings["gfx_reflect"] = false
	if args.has("clouds"):
		Save.settings["gfx_clouds"] = int(args["clouds"])
	if args.has("no-flash"):
		Save.settings["flashes"] = false
	weather.lightning.forced = float(args.get("strike", -1.0))
	if args.has("no-mirror"):
		Save.settings["gfx_mirror"] = false
	if args.has("weather"):
		var w := String(args["weather"])
		Save.settings["weather"] = int(w)
		for k in weather.kinds.size():
			if String((weather.kinds[k] as Dictionary).get("id", "")) == w:
				Save.settings["weather"] = k
	if args.has("snow"):
		var lying := String(args["snow"])
		Save.settings["snow_ground"] = int(lying)
		for k in weather.grounds.size():
			if String((weather.grounds[k] as Dictionary).get("id", "")) == lying:
				Save.settings["snow_ground"] = k
	if args.has("wind"):
		Save.settings["wind"] = clampf(float(args["wind"]) / 100.0, 0.0, Wind.MOST)   # --wind=<percent>
	_apply_world_settings()
	TrackWorld.lap("effects and settings")
	if args.has("timing") and splash != null:
		get_tree().process_frame.connect(func() -> void: TrackWorld.lap("first frame"), CONNECT_ONE_SHOT)
		RenderingServer.frame_post_draw.connect(func() -> void: TrackWorld.lap("first frame drawn"), CONNECT_ONE_SHOT)
	if track_world != null:
		track_world.finish_mountains()
	_reset_clock()
	if splash != null:
		stage.text = "Compiling shaders...\nThis takes longest the first time a new version of the game is started."
		await _draw_ahead()
		car.reset_to(spawn)
		TrackWorld.lap("drawn ahead")
		splash.queue_free()
		_booting = false
		set_process(true)
		set_process_input(true)
		set_process_unhandled_input(true)
	if DisplayServer.get_name() != "headless":       # there a dent is pressed in at once
		dents_ahead = DentsAhead.new()
		dents_ahead.car = car
		add_child(dents_ahead)

	var free := track_world == null or args.has("sound-test") or args.has("snow-test") or args.has("camera-test") or args.has("place-record") or args.has("ride-record") or args.has("street-shots") or args.has("people-look") or args.has("people-test") or args.has("cat-shots") or args.has("cat-find") or args.has("cat-test") or args.has("city-test") or args.has("things-test") or args.has("things-check") or args.has("leg-test") or args.has("mirror-test") or args.has("traffic-test") or args.has("free") or args.has("at") or args.has("fast-test") or args.has("handling-test") or args.has("autotest") or args.has("rejoin-test") or args.has("crash-test") or args.has("knock-test") or args.has("terrain-test") or args.has("loading-test") or args.has("car-test") or args.has("car-shots") or args.has("dent-time-test")
	if args.has("drive-test"):
		_enter_free()
		if args.has("through-cars"):       # it must drive the same after having been every other car
			for info in garage.cars:
				_put_in(info["id"])
			_put_in(car_id)
			car.reset_to(spawn)
		_add_test("res://tests/track_autotest.gd")
	elif args.has("race-test"):
		_enter_free()
		_add_test("res://tests/opponent_test.gd")
	elif args.has("race"):
		start_against()
	elif args.has("ghost-test"):
		_enter_free()
		_add_test("res://tests/ghost_test.gd")
	elif free and not args.has("menu") and not switched:
		_enter_free()
		if args.has("leg-test"):
			_add_test("res://tests/leg_test.gd")
		if args.has("mirror-test"):
			_add_test("res://tests/mirror_test.gd")
		if args.has("autotest"):
			_add_test("res://tests/autotest.gd")
		elif args.has("fast-test"):
			_add_test("res://tests/fast_test.gd")
		elif args.has("handling-test"):
			_add_test("res://tests/handling_test.gd")
		elif args.has("weather-test"):
			_add_test("res://tests/weather_test.gd")
		elif args.has("upscaler-test"):
			_add_test("res://tests/upscaler_test.gd")
		elif args.has("sound-test"):
			_add_test("res://tests/sound_test.gd")
		elif args.has("sound-record"):
			var rec: Node = load("res://tests/sound_record.gd").new()
			rec.main = self
			rec.folder = args["sound-record"]
			add_child(rec)
		elif args.has("place-record") or args.has("ride-record"):
			_add_test("res://tests/ride_record.gd" if args.has("ride-record") else "res://tests/place_record.gd")
		elif args.has("camera-test"):
			_add_test("res://tests/camera_test.gd")
		elif args.has("rejoin-test"):
			_add_test("res://tests/rejoin_test.gd")
		elif args.has("crash-test"):
			_add_test("res://tests/crash_test.gd")
		elif args.has("knock-test"):
			_add_test("res://tests/knock_test.gd")
		elif args.has("loading-test"):
			_add_test("res://tests/loading_test.gd")
		elif args.has("terrain-test"):
			_add_test("res://tests/terrain_test.gd")
		elif args.has("snow-test"):
			_add_test("res://tests/snow_test.gd")
		elif args.has("car-test"):
			_add_test("res://tests/car_test.gd")
		elif args.has("city-test"):
			_add_test("res://tests/city_test.gd")
		elif args.has("things-test") or args.has("things-check"):
			_add_test("res://tests/things_test.gd")
		elif args.has("street-shots"):
			_add_test("res://tests/street_shots.gd")
		elif args.has("people-look"):
			_add_test("res://tests/people_look.gd")
		elif args.has("people-test"):
			_add_test("res://tests/people_test.gd")
		elif args.has("cat-find"):
			_add_test("res://tests/cat_find.gd")
		elif args.has("cat-test"):
			_add_test("res://tests/cat_test.gd")
		elif args.has("cat-shots"):
			_add_test("res://tests/cat_shots.gd")
		elif args.has("car-shots"):
			_add_test("res://tests/car_shots.gd")
		elif args.has("dent-time-test"):
			_add_test("res://tests/dent_time_test.gd")
		elif args.has("traffic-test"):
			_add_test("res://tests/traffic_test.gd")
	else:
		_to_menu()
		if args.has("menu"):
			_demo_menu(args["menu"])
			if args.has("menu-tab"):
				menu._refresh_gfx()
				menu._set_tab(int(args["menu-tab"]))
		if args.has("menu-pad-test"):
			_add_test("res://tests/menu_pad_test.gd")
		if args.has("car-choice-test"):
			get_tree().root.add_child.call_deferred(load("res://tests/car_choice_test.gd").new())
		if args.has("track-switch-test"):
			get_tree().root.add_child.call_deferred(load("res://tests/track_switch_test.gd").new())    # outlives this scene
	if args.has("car-cost"):
		var cost: Node = load("res://tests/car_cost.gd").new()
		cost.main = self
		cost.seconds = maxf(float(args["car-cost"]), 20.0)
		add_child(cost)
	if args.has("bench") or args.has("car-cost"):
		Save.settings["vsync"] = false
		Save.settings["max_fps"] = 0
		Save.apply_settings()
	if args.has("bench"):
		var bench: Node = load("res://tests/bench.gd").new()
		bench.seconds = maxf(float(args["bench"]), 5.0)
		add_child(bench)
	if args.has("screenshot"):
		_screenshot(args["screenshot"], mode == Mode.FREE)


# ---------------------------------------------------------------- flow
## Draws what the race starts with and then the menu, behind the loading screen, so that the graphics
## card has prepared all of it before the player sees any. A first start has the most to prepare: the
## driver keeps the results, but for each copy of the game apart.
##
## What comes into view later is prepared in the background, and drawn from when it is ready
## (draw_new_surfaces_when_compiled in the project settings). A viewport asked for one picture at a
## time waits for everything in it instead, and that is what is wanted here.
func _draw_ahead() -> void:
	var view := get_viewport().get_viewport_rid()
	var usual := RenderingServer.viewport_get_update_mode(view)
	# One picture without the world, or the line on the loading screen would only show once the wait is over.
	get_viewport().disable_3d = true
	await RenderingServer.frame_post_draw
	get_viewport().disable_3d = false
	hud.visible = true
	camera.make_current()
	camera.snap()
	for k in 10:                     # the puddle mirror needs its first few, and a crash too (CrashFx.warm_up)
		if k == 8:
			hud.visible = false
			menu_camera.make_current()
			_circle_car(0.0)
		RenderingServer.viewport_set_update_mode(view, RenderingServer.VIEWPORT_UPDATE_ONCE)
		await RenderingServer.frame_post_draw
	RenderingServer.viewport_set_update_mode(view, usual)


## The menu's camera goes slowly round the car.
func _circle_car(dt: float) -> void:
	_orbit += dt * 0.12
	var centre := car.global_position + Vector3.UP * 0.7
	# While a car is chosen the whole of it must fit beside the panel, also from the side.
	_step_back = lerpf(_step_back, 1.0 if menu.current == "cars" else 0.0, 1.0 - exp(-dt * 6.0))
	# On a screen that is less wide it has to stand further off to fit.
	var size := get_viewport().get_visible_rect().size
	var away := 6.2 + _step_back + 7.0 * maxf(1.7 / maxf(size.x / size.y, 1.0) - 1.0, 0.0)
	var offset := Vector3(cos(_orbit) * away, 1.3, sin(_orbit) * away)
	# Aim a little to the left of the car so it sits right of the menu panel.
	centre -= menu_camera.global_transform.basis.x * (1.6 + 0.4 * _step_back)
	menu_camera.global_position = centre + offset
	menu_camera.look_at(centre, Vector3.UP)


## Puts the world clock back to the chosen start time; it runs only while driving.
func _reset_clock() -> void:
	if track_world == null:
		return
	var sky := track_world.sky
	sky.set_time(_fixed_time if _fixed_time >= 0.0 else float(Save.settings["start_time"]))
	var flow: float = TIME_FLOWS[clampi(int(Save.settings["time_flow"]), 0, TIME_FLOWS.size() - 1)]
	sky.time_speed = 0.0 if mode == Mode.MENU or _fixed_time >= 0.0 else flow / 3600.0


## Dry, wet and changing-weather runs are ranked apart, each with its own ghost. Dry runs keep
## the plain name they always had, so old times and ghosts stay where they are.
func _board_id() -> String:
	var b := weather.board() if weather != null else "dry"
	return car_id if b == "dry" else "%s_%s" % [car_id, b]


func _apply_world_settings() -> void:
	if weather != null:
		weather.wind.strength = clampf(float(Save.settings.get("wind", 1.0)), 0.0, Wind.MOST)   # live, also in a race
	if weather != null and (weather.differs(Save.settings) or not _weather_set):
		# The weather is fixed for a run: it changes in the menu or in free driving, not mid-race.
		if mode != Mode.RACE or not _weather_set:
			_weather_set = true
			weather.take(Save.settings)
			if snow_bed != null:
				snow_bed.lay(weather.snow_lies, weather.snow_depth)
			weather.windy = weather.blows_harder()
			_name_board()
	_follow_wind_setting()
	_follow_weather()
	if track_world != null:
		track_world.sky_closed = weather != null and not weather.changing and weather.overcast > 0.9
		track_world.apply_graphics(Save.settings)
	if mirror != null:
		mirror.wanted = bool(Save.settings.get("gfx_mirror", false))
	if traffic != null and traffic.enabled != bool(Save.settings.get("traffic", true)):
		traffic.enabled = bool(Save.settings.get("traffic", true))
	if traffic != null:
		traffic.beams = bool(Save.settings.get("gfx_car_lights", true))
	if traffic != null and traffic.amount != int(Save.settings.get("traffic_amount", 1)):
		traffic.amount = int(Save.settings.get("traffic_amount", 1))
	Cat.follow(self)
	if mode == Mode.MENU or menu.current == "":
		_reset_clock()


## The wind may be turned up in a run. Once the run goes on in it, it counts among those in a strong wind, to its end,
## against their best time and ghost; turning it down again does not change that. What the slider passes on its way
## while the game is paused does not count, nor before the start. A run that is over stays what it was.
func _follow_wind_setting() -> void:
	if weather == null or (mode == Mode.RACE and racing):
		return
	var harder := weather.blows_harder()
	if mode == Mode.RACE:
		if get_tree().paused or race.state == RaceSession.State.FINISHED or harder == weather.windy:
			return
		if race.state == RaceSession.State.RACING:
			if not harder:
				return
			hud.set_notice("Strong wind: this run has its own best times")
		weather.windy = harder
		_name_board()
		_load_rival()
	elif harder != weather.windy:
		weather.windy = harder
		_name_board()


## The best time and the ghost that this run is up against.
func _load_rival() -> void:
	if racing:                 # there are others to chase
		race.reference_splits = []
		race.reference_time = 0.0
		ghost.frames = PackedFloat32Array()
		return
	var t := track_world.track
	var best := Save.board(t.id, _board_id())
	race.reference_splits = best[0].get("splits", []) if not best.is_empty() else []
	race.reference_time = best[0].get("time", 0.0) if not best.is_empty() else 0.0
	ghost.frames = Save.load_ghost(t.id, _board_id()) if Save.settings["ghost"] else PackedFloat32Array()
	ghost.set_paint(Save.ghost_paint(t.id, _board_id(), Color.TRANSPARENT))
	ghost.index(t)


## Passes the weather of this moment on to whatever depends on it. Changing weather moves all the time.
func _follow_weather() -> void:
	if weather == null:
		return
	CarVisual.snow_falls = weather.snowing
	CarVisual.snow_lies = weather.snow_lies
	weather.running = mode == Mode.FREE or (mode == Mode.RACE and race.state == RaceSession.State.RACING)
	if car_audio != null:
		car_audio.wet = weather.wetness
		car_audio.snow = weather.snow_lies
		car_audio.active = mode != Mode.MENU
	car.manual = bool(Save.settings.get("manual_gears", false))
	if tyre_fx != null:
		tyre_fx.wet = maxf(weather.wetness, 1.3 if snow_bed != null and weather.snow_lies > 0.0 else 0.0)      # no smoke on snow, and the ruts are the marks
		tyre_fx.wind = weather.wind.dir3() * weather.wind.speed
	weather.lightning.flashes = bool(Save.settings.get("flashes", true))
	hud.wind_push = weather.push
	if rumble != null:
		rumble.wind_push = weather.push
	if traffic != null:
		traffic.pace = weather.traffic_pace
		traffic.wind = weather.wind
	if track_world != null:
		track_world.wet = weather.wetness
	if mirror != null:
		mirror.puddles = weather.puddles


func _enter_free() -> void:
	mode = Mode.FREE
	weather.restart()
	controls.locked = false
	hud.visible = true
	hud.show_help = true
	hud.race = null
	hud.track = null if track_world == null else track_world.track
	_reset_clock()
	camera.make_current()
	menu.show_screen("")


func _to_menu() -> void:
	_autosave_result()
	_set_paused(false)
	mode = Mode.MENU
	race.stop()
	racing = false
	if opponents != null:
		opponents.send_home()
	_follow_wind_setting()
	weather.restart()
	ghost.visible = false
	controls.locked = true
	car.reset_to(level.spawn_transform())
	hud.visible = false
	menu_camera.make_current()
	menu.show_screen("main")
	_reset_clock()


## Against the clock, and the best time so far.
func start_time_trial() -> void:
	racing = false
	start_race()


## Against computer drivers. Their cars are put together first, which takes a moment the first time.
func start_against() -> void:
	if opponents == null or _gathering:
		return
	_gathering = true
	menu.show_screen("gathering")
	if car.def.id != car_id:
		_put_in(car_id)
	await opponents.prepare(garage.cars, car.def, Save.paint_of(car_id, car.def.paint), clampi(int(Save.settings["rivals"]), 1, Opponents.MOST))
	if not is_inside_tree():
		return
	opponent_audio.read_ahead()
	_gathering = false
	racing = true
	start_race()


func start_race() -> void:
	if track_world == null:
		return
	_autosave_result()
	if car.def.id != car_id:
		_put_in(car_id)
	garage.let_go(car_id)
	_fit_out()
	_set_paused(false)
	mode = Mode.RACE
	var t := track_world.track
	if weather.differs(Save.settings):
		_weather_set = false
		_apply_world_settings()
	weather.windy = weather.blows_harder()
	_name_board()
	weather.restart()     # changing weather starts over, the same for every run
	track_world.streamer.prime(level.spawn_transform().origin)
	car.reset_to(level.spawn_transform())
	if opponents != null:
		opponents.send_home()
	if racing:
		opponents.skill = clampi(int(Save.settings["rival_skill"]), 0, Opponents.SKILLS.size() - 1)
		opponents.together = bool(Save.settings["rivals_together"])
		car.reset_to(opponents.grid(opponents.drivers.size()))
		opponents.line_up()
	controls.locked = true
	camera.make_current()
	camera.snap()
	race.begin(t, car, {})
	KnockableCar.reset_all()
	car.visual.repair()
	crash_fx.clear()
	if breakables != null:
		breakables.restore()
	tyre_fx.clear()
	if snow_bed != null:
		snow_bed.renew()
	if traffic != null:
		traffic.reset()
	_load_rival()
	hud.standings = opponents.standings(String(Save.settings["player_name"])) if racing else []
	ghost.playing = false
	ghost.visible = false
	hud.visible = true
	hud.show_help = false
	hud.race = race
	hud.track = t
	menu.show_screen("")
	_result_rank = 0
	_result_saved = true
	_reset_clock()


## Another car for the menu to look at, as soon as its model has been read; until then the one before it stays.
func show_car(id: String) -> void:
	if mode != Mode.MENU or not garage.has(id):
		return
	_on_show = id
	garage.want(id)
	if garage.is_ready(id) and car.def.id != id:
		_put_in(id)


## Another car, picked in the menu: remembered, and driven from now on.
func change_car(id: String) -> void:
	if mode != Mode.MENU or not garage.has(id):
		return
	Save.settings["car"] = id
	Save.save_settings()
	car_id = id
	show_car(id)
	menu.set_car(garage.definition(id))
	_name_board()
	menu.show_screen("main")


## The car itself becomes another one, on the same spot.
func _put_in(id: String) -> void:
	var look := garage.look(id)
	if look.damaged:
		look.repair()
	car.setup(garage.definition(id), controls, look)
	var ground: Transform3D = level.spawn_transform()
	var ray := PhysicsRayQueryParameters3D.create(ground.origin + Vector3.UP * 0.5, ground.origin + Vector3.DOWN * 3.0)
	ray.exclude = [car.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		car.reset_to(ground)
	else:
		ground.origin = hit["position"]
		car.settle_at(ground)


## Gives the car that was picked its sound, and the ghost its body.
func _fit_out() -> void:
	if ghost.of_car != car.def.id:
		ghost.setup(car.def)
	if car_audio.of_car != car.def.id:
		var before := car_audio
		car_audio = CarAudio.new()
		world.add_child(car_audio)
		car_audio.setup(car)
		car_audio.track = before.track
		before.queue_free()


func _name_board() -> void:
	hud.board_name = "" if weather.board() == "dry" else weather.board_name()
	if track_world != null:
		menu.set_context(track_world.track.id, _board_id(), track_world.track.display_name, garage.definition(car_id).display_name, weather.board_name())


## Another track, picked in the menu: remembered, and everything is built again from the start. Settings,
## times and sounds live outside this scene and stay.
func change_track(id: String) -> void:
	if track_world != null and track_world.track.id == id:
		menu.show_screen("main")
		return
	_autosave_result()
	Save.settings["track"] = id
	Save.save_settings()
	_next_track = id
	_next_car = car_id
	get_tree().paused = false
	get_tree().reload_current_scene.call_deferred()


func _restart() -> void:
	if mode == Mode.FREE:
		_set_paused(false)
		car.reset_to(level.spawn_transform())
		camera.snap()
	else:
		start_race()


func _on_countdown(n: int) -> void:
	hud.set_banner(str(n) if n > 0 else "GO!")
	Sounds.ui("count_beep" if n > 0 else "count_go")
	if n == 0:
		controls.locked = false
		if racing:
			opponents.release()


func _on_finished(time: float) -> void:
	var t := track_world.track
	controls.locked = true
	if racing:
		_race_over()
		return
	hud.set_banner("FINISH")
	_result_rank = Save.rank_for(t.id, _board_id(), time)
	_result_saved = _result_rank == 0
	Sounds.ui("record" if _result_rank == 1 else "finish")
	if _testing:
		return
	await get_tree().create_timer(1.8, false).timeout
	if mode == Mode.RACE and race.state == RaceSession.State.FINISHED:
		menu.show_results(time, _result_rank, race.splits, race.reference_splits, race.reference_time)


## Over the line in a race: which place it is, and then the order of all of them, with those still driving coming in.
func _race_over() -> void:
	var name_ := String(Save.settings["player_name"])
	for s in opponents.standings(name_):
		if s.driver == null:
			opponents.player_place = s.place
	hud.set_banner(Hud.ordinal(opponents.player_place))
	Sounds.ui("record" if opponents.player_place == 1 else "finish")
	if _testing:
		return
	await get_tree().create_timer(2.2, false).timeout
	if mode == Mode.RACE and racing and race.state == RaceSession.State.FINISHED:
		menu.show_standings(opponents.standings(name_), opponents.player_place)


func _submit_score(player: String) -> void:
	if _result_saved or race.state != RaceSession.State.FINISHED:
		return
	var t := track_world.track
	Save.settings["player_name"] = player
	Save.save_settings()
	var rank := Save.add_score(t.id, _board_id(), player, race.time, race.splits)
	if rank == 1:
		Save.save_ghost(t.id, _board_id(), race.ghost_frames, Save.paint_of(car_id, car.def.paint))
	_result_saved = true
	menu.score_saved(rank)


## A top-ten time is never lost: leaving the results screen without saving stores it under the typed name.
func _autosave_result() -> void:
	if not _result_saved and race != null and race.state == RaceSession.State.FINISHED:
		_submit_score(menu.pending_name())


func _set_paused(p: bool) -> void:
	if p == get_tree().paused:
		return
	get_tree().paused = p
	if p:
		menu.show_screen("pause")
	elif menu.current in ["pause", "settings"]:
		menu.show_screen("")


func _can_pause() -> bool:
	return mode == Mode.FREE or (mode == Mode.RACE and race.state != RaceSession.State.FINISHED)


# ---------------------------------------------------------------- engine callbacks
func _notification(what: int) -> void:
	if _booting:
		return
	# Pause when the window loses focus (alt-tab, screenshot tool, etc.). Tests keep running.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and menu != null and not _testing and _can_pause():
		_set_paused(true)


func _input(event: InputEvent) -> void:
	# The pointer shows only while the mouse is being used in a menu.
	if (event is InputEventMouseMotion and event.relative.length() > 1.0) or event is InputEventMouseButton:
		_mouse_idle = 0.0
	elif event is InputEventKey or event is InputEventJoypadButton \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.5):
		_mouse_idle = 99.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F12:
		_save_screenshot()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11:
		Save.set_setting("fullscreen", not Save.settings["fullscreen"])
	elif mode == Mode.MENU:
		return
	elif event.is_action_pressed("pause"):
		if get_tree().paused:
			if menu.current == "pause":
				_set_paused(false)
		elif _can_pause():
			_set_paused(true)
	elif get_tree().paused:
		return
	elif event.is_action_pressed("restart") and _can_pause():
		_restart()
	elif event.is_action_pressed("camera_next"):
		camera.next_mode()
	elif event.is_action_pressed("reset_to_road") and track_world != null and not controls.locked:
		_back_on_the_road()


func _back_on_the_road() -> void:
	var back := track_world.road_transform_near(car.global_position)
	if mode == Mode.RACE and race.state == RaceSession.State.RACING:
		back = track_world.transform_at(opponents.clear_of_racers(race.dist) if racing else race.dist)          # the last spot reached on the road
	if traffic != null:
		traffic.make_room(back, car.def.collision_size)
	car.reset_to(back)
	car.visual.repair()
	camera.snap()


## In the menu the car stands clean. It sets off with what the snow on the ground left on it, and gathers more as it drives.
func _snow_on_car(dt: float) -> void:
	if mode == Mode.MENU:
		_snowed_car = null
		car.visual.set_snow(0.0)
	elif _snowed_car != car.visual:
		_snowed_car = car.visual
		KnockableCar.snow_anew()
		car.visual.set_snow(minf(CarVisual.most_snow(), 0.45 * CarVisual.snow_lies))
	elif not get_tree().paused:
		car.visual.gather_snow(dt, Tunnels.depth_at(car.global_position))


func _process(dt: float) -> void:
	if mode == Mode.RACE:
		_follow_wind_setting()
	if racing:
		opponents.beams = bool(Save.settings.get("gfx_car_lights", true))
		_standings_in -= dt
		if _standings_in <= 0.0:
			_standings_in = 0.2
			hud.standings = opponents.standings(String(Save.settings["player_name"]))
			if menu.current == "standings":
				menu.fill_standings(hud.standings)
	if mode != Mode.MENU and track_world != null and car.linear_velocity.y < FALLS:
		_back_on_the_road()          # over the edge of the world, or down a very long drop
	_follow_weather()
	camera.look_back = (Input.is_action_pressed("look_back") or _args.has("look-back")) and mode != Mode.MENU and menu.current == ""
	hud.camera_name = camera.mode_name()
	var glare := minf(weather.snow_lies * 1.35, 1.0) * lerpf(0.55, 1.0, track_world.sky.daylight()) if weather != null and track_world != null else 0.0      # white land, by day and in the headlights
	CarVisual.beam_share = 1.0 - 0.9 * glare
	_snow_on_car(dt)
	hud.glare = glare
	if track_world != null:
		car.visual.set_lights(track_world.sky.lamps_needed() or Tunnels.depth_at(car.global_position) > 0.0)
		ghost.set_lights(track_world.sky.lamps_needed() or Tunnels.depth_at(ghost.global_position) > 0.0)
	car.visual.set_braking(controls.brake > 0.1 and not controls.locked and mode != Mode.MENU)
	# Speed blur: off below about 90 km/h, full at about 230 km/h.
	var blur_amount := 0.0
	if Save.settings["motion_blur"] and mode != Mode.MENU and menu.current == "":
		blur_amount = clampf((absf(car.forward_speed) - 25.0) / 40.0, 0.0, 1.0) * 0.055
	blur.visible = blur_amount > 0.001
	if blur.visible:
		(blur.material as ShaderMaterial).set_shader_parameter("strength", blur_amount)
	_mouse_idle += dt
	var want_mouse := Input.MOUSE_MODE_VISIBLE if (menu.current != "" and _mouse_idle < 2.5) or _testing else Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode != want_mouse:
		Input.mouse_mode = want_mouse
	if mode == Mode.MENU:
		if _on_show != "" and car.def.id != _on_show and garage.is_ready(_on_show):
			_put_in(_on_show)
		_circle_car(dt)
	var lit := mode == Mode.MENU and menu.current in ["cars", "colour"] and track_world != null and track_world.sky.lamps_needed()
	menu_light.light_energy = move_toward(menu_light.light_energy, 9.0 if lit else 0.0, dt * 20.0) if mode == Mode.MENU else 0.0
	menu_light.visible = menu_light.light_energy > 0.0
	if mode == Mode.RACE and race.state == RaceSession.State.RACING and ghost.frame_count() > 0:
		ghost.show_at(race.time)
		# Fade out when on top of the player's car so it never covers it, but stay visible alongside.
		var gap := ghost.global_position.distance_to(car.global_position)
		ghost.set_fade((gap - 2.0) / 4.0)
		if gap < 2.0:
			ghost.visible = false
	elif (ghost.visible or ghost.playing) and race.state != RaceSession.State.RACING:
		ghost.visible = false
		ghost.playing = false


func _save_screenshot() -> void:
	var dir := ProjectSettings.globalize_path("res://screenshots") if OS.has_feature("editor") \
			else OS.get_executable_path().get_base_dir().path_join("screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("race2_%s.png" % Time.get_datetime_string_from_system().replace(":", "-"))
	get_viewport().get_texture().get_image().save_png(path)
	print("Screenshot saved: ", path)


# ---------------------------------------------------------------- development helpers
## The player is told, not just the log, that a track's files are broken.
func _say_no_track(id: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 90
	var note := Label.new()
	note.name = "NoTrack"
	note.text = "The track \"%s\" could not be loaded: its files are missing or damaged.\nThis is the test ground. Pick another track in the menu." % id
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	note.offset_top = 90
	note.add_theme_font_size_override("font_size", 28)
	note.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	note.add_theme_constant_override("outline_size", 8)
	layer.add_child(note)
	add_child(layer)
	print(note.text)
	await get_tree().create_timer(20.0).timeout
	layer.queue_free()


func _add_test(path: String) -> void:
	var t: Node = load(path).new()
	t.main = self
	add_child(t)


func _demo_menu(screen: String) -> void:
	if screen == "results":
		Save.add_score(track_world.track.id, car_id, "MARKO", 512.345, [])
		Save.add_score(track_world.track.id, car_id, "ANA", 498.21, [])
		menu.show_results(503.456, 2, [61.2, 118.9, 170.3], [60.9, 119.4, 171.0], 498.21)
	elif screen == "race":
		start_race()
	elif screen == "standings":
		await start_against()
		opponents.player_place = 3
		menu.show_standings(opponents.standings("MARKO"), 3)
	else:
		menu.show_screen(screen)


func _screenshot(path: String, drive: bool) -> void:
	if _args.has("parked"):
		controls.scripted = true
		controls.handbrake = true
	elif drive:
		controls.scripted = true
		controls.throttle = 0.6
	if _args.has("camera"):
		# --camera=<n>: which of the driving cameras takes the picture (0 chase close, 1 chase far, 2 bumper); --look-back looks behind.
		camera.mode_index = clampi(int(_args["camera"]), 0, camera.modes.size() - 1)
		camera.snap()
	if _args.has("speed"):
		# --speed=<km/h>: the car is held at that speed, straight ahead, for the picture.
		controls.scripted = true
		controls.throttle = 0.0
		controls.handbrake = false
		var held := float(_args["speed"]) / 3.6
		get_tree().physics_frame.connect(func() -> void:
			var way := -car.global_transform.basis.z
			if track_world != null:
				# Along the road, keeping to the line it was put on.
				way = track_world.track.tangent(track_world.track.nearest_index(car.global_position))
				var aim := car.global_transform.affine_inverse() * (car.global_position + way * 10.0)
				controls.steer = clampf(atan2(aim.x, -aim.z) * 2.0, -1.0, 1.0)
			car.linear_velocity = Vector3(way.x, 0.0, way.z).normalized() * held + Vector3.UP * car.linear_velocity.y)
	await get_tree().create_timer(float(_args.get("shot-after", 3.0))).timeout
	if _args.has("view"):
		# --view=<right>,<up>,<back>,<yaw degrees>[,<pitch degrees>]: a fixed camera placed relative to the car.
		var v: PackedStringArray = str(_args["view"]).split(",")
		var cam := Camera3D.new()
		cam.far = 30000.0
		cam.fov = 60.0
		add_child(cam)
		var xf := car.global_transform
		cam.global_position = xf.origin + xf.basis.x * float(v[0]) + Vector3.UP * float(v[1]) + xf.basis.z * float(v[2])
		cam.global_rotation = Vector3(deg_to_rad(float(v[4]) if v.size() > 4 else -12.0), xf.basis.get_euler().y + deg_to_rad(float(v[3])), 0)
		cam.make_current()
		hud.visible = false
		if _args.has("ride"):
			# --ride: the camera of --view travels with the car instead of standing where it was put.
			cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			var offset := car.global_transform.affine_inverse() * cam.global_transform
			get_tree().process_frame.connect(func() -> void:
				cam.global_transform = car.get_global_transform_interpolated() * offset)
		await get_tree().create_timer(2.5).timeout
	if puddles != null:
		print("SPLASH wheels in water %.2f, thrown so far %d" % [puddles.in_water, puddles.thrown])
	if _args.has("burst"):
		# --burst=<n>: n frames one straight after the other, saved as <name>_0.png ..., to see how
		# things move from frame to frame. Each line printed is one frame: seconds since the first, and
		# what the wind's clock read.
		var frames: Array = []
		var notes: Array = []
		var t0 := Time.get_ticks_usec()
		for i in clampi(int(_args["burst"]), 2, 24):
			await RenderingServer.frame_post_draw
			frames.append(get_viewport().get_texture().get_image())
			notes.append("BURST %d  %.4f s  wind travel %.4f m  speed %.2f" % [i, (Time.get_ticks_usec() - t0) / 1e6, weather.wind.travel, weather.wind.speed])
		for i in frames.size():
			(frames[i] as Image).save_png("%s_%d.png" % [path.get_basename(), i])
			print(notes[i])
		get_tree().quit()
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()
