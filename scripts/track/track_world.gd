class_name TrackWorld
extends Node3D
## A real-data track: road, streamed near terrain, coarse far terrain, sea, sky and gate markers.

const SWAP_RADIUS := 980.0

var track: TrackData
var streamer: TerrainStreamer
var sea: MeshInstance3D
var tunnels: Tunnels          # on tracks that list some
var life: AmbientLife          # gulls and boats, where there is a sea
var focus: Node3D
var sky: SkyEnv
var scatter: Scatter
var cover: GroundCover       # what grows and lies on the ground, on tracks that ship a map of it
var forest: Forest
var blocks: GroundBlocks      # the ground beside the road in detail, on tracks that ship it
var places: Places           # the real buildings, car parks and streams beside the road, on tracks that list them
var city: City               # the houses of a city, on tracks that have one
var close: CloseLook         # the stretch drawn with all its wear, on tracks that name one
var people: People           # on its pavements
var things: StreetThings     # lamps, signs, parked cars and the rest in its streets
var synchronous := false

var _far_data: Dictionary = {}
var _far_mutex := Mutex.new()
var _far_task := -1
var _far_group := -1         # a track with a cover map: its mountains are worked out in strips
var _far_strips: Array = []


func _exit_tree() -> void:
	Tex.finish()
	if _far_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_far_task)
		_far_task = -1
	if _far_group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_far_group)
		_far_group = -1
var _far_material: ShaderMaterial
var _near_material: ShaderMaterial
var _block_material: ShaderMaterial


static var _lap_at := 0
static var _timing := OS.get_cmdline_user_args().has("--timing")


## --timing: prints how long each step of starting up took.
static func lap(what: String) -> void:
	if _timing:
		var now := Time.get_ticks_msec()
		print("  timing %5d ms (+%4d)  %s" % [now, now - _lap_at, what])
		_lap_at = now


func setup(track_id: String, sync := false) -> bool:
	synchronous = sync
	lap("engine started")
	track = TrackData.load_track(track_id)
	lap("track data")
	if track == null:
		return false
	var driven: Variant = track.scenery("traffic", {})
	KnockableCar.wide_road = not (driven is Dictionary and float((driven as Dictionary).get("lane_share", 0.0)) > 0.0)
	CarVisual.european = String(track.info.get("plates", "")) == "european"
	close = CloseLook.open(track)
	var arms: Variant = track.info.get("plate_arms", {})
	CarVisual.plate_arms = arms if arms is Dictionary else {}
	places = Places.open(track)
	city = City.open(track)
	things = StreetThings.open(track)
	people = People.open(track)
	sky = SkyEnv.new(0.00026, 650.0)
	sky.ground_level = float(track.info.get("ground_level", 0.0))
	sky.latitude = float(track.info.get("latitude", sky.latitude))
	sky.shade_light = float(track.info.get("shade_light", 0.0))
	sky.low_clear = float(track.info.get("low_clear", 0.0))
	add_child(sky)
	var skyline := Skyline.open(track, sky)
	if skyline != null:
		add_child(skyline)
	lap("sky")
	cover = GroundCover.open(track)
	var grown := cover != null and (cover.info.get("trees", {}) as Dictionary).has("grown")
	if grown:
		TreeModels.begin()
	var plants: Variant = track.scenery("open_land", null)
	if cover == null and plants is Dictionary and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--grown-trees=off"):
		TreeModels.begin(String((plants as Dictionary)["trees"]))
	var green := CityGreen.used(track)
	if green:
		TreeModels.begin(String(track.info["green"]["set"]))
	var street := StreetGround.used(track)
	var spare: Array = GroundCover.TEXTURES if cover == null else GroundCover.NOT_NEEDED + (GroundCover.OLD_TREES if grown else [])
	if street:
		var needed := ["leafy_grass_diff", "rocks_ground_01_diff", "rocks_ground_01_nor", "sparse_grass_diff"] + (["sparse_grass_nor"] if close != null else [])
		spare = spare.filter(func(t: String) -> bool: return not needed.has(t)) + (StreetGround.NOT_NEEDED if cover == null else [])
		if green:                   # the bark and the ground under the trees are drawn with it
			spare = spare.filter(func(t: String) -> bool: return t != "noise_mix")
	else:
		spare = spare + StreetGround.TEXTURES
	if close != null and not street:
		spare = spare.filter(func(t: String) -> bool: return not t.begins_with("rocks_ground_01"))
	Tex.preload_all(spare + CloseLook.spare(street))
	scatter = Scatter.new()
	scatter.begin(track)
	var gap_job := -1
	if cover != null:
		gap_job = WorkerThreadPool.add_task(func() -> void:
			cover.measure_road()
			if places != null:
				places.mark(cover))
	var mask_bytes: Array = [PackedByteArray()]
	var mask_job := -1
	if DisplayServer.get_name() != "headless" and cover == null and not street:
		mask_job = WorkerThreadPool.add_task(func() -> void: mask_bytes[0] = _road_mask_bytes())
	blocks = StreetGround.open_streets(track) if street else GroundBlocks.open(track)
	if blocks != null:
		pass                # the track tool has fitted it already
	elif not _load_fitted():
		RoadBuilder.fit_terrain(track)
		_save_fitted()
	if blocks == null and cover == null:
		blocks = RoughGround.make(track, close)
	lap("fit terrain to road")
	if places != null:
		places.begin()
	if city != null:
		city.begin()
	if things != null:
		things.begin(track.folder)
	var walls_shaped: Array = [[]]
	var walls_kept: Array = []
	var walls_known: Array = [false]
	var wall_job := -1
	if track.scenery("walls", false):
		walls_kept = track.kept("walls", [track.info["terrain_near"]["file"], track.info.get("ground", {}).get("file", "track.json")], [Walls, Roadside, RoadBuilder])
		wall_job = WorkerThreadPool.add_task(func() -> void:
			walls_known[0] = Walls.recall(track, walls_kept, walls_shaped, cover)
			if not walls_known[0]:
				Walls.plan(track), true)
	var rails_shaped: Array = [[]]
	var rail_job := -1
	if track.scenery("rails", true):
		rail_job = WorkerThreadPool.add_task(func() -> void: rails_shaped[0] = Roadside.shape_rails(track))
	if gap_job >= 0:
		WorkerThreadPool.wait_for_task_completion(gap_job)
		lap("distances from the road")
		forest = Forest.open(track, cover)
		scatter.cover = cover
		scatter.forest = forest
		if forest != null:
			add_child(forest)
			forest.begin()
		lap("forest opened")
	elif green:
		forest = CityGreen.make(track)
		scatter.forest = forest
		if forest != null:
			add_child(forest)
			forest.begin()
		lap("green opened")
	else:
		scatter.land = OpenLand.make(track, scatter)
		if scatter.land != null:
			forest = scatter.land
			add_child(forest)
			forest.begin()
	if wall_job >= 0:
		WorkerThreadPool.wait_for_task_completion(wall_job)
		if cover != null and not walls_known[0]:
			Walls.mark(track, cover)
		if walls_known[0]:
			wall_job = -1
		else:
			wall_job = WorkerThreadPool.add_task(func() -> void:
				walls_shaped[0] = Walls.shape(track)
				TrackData.keep(walls_kept, [track.walled[0], track.walled[1], walls_shaped[0], cover.built if cover != null else {}]), true)
		lap("walls planned")
	# The ground and the plants around the start take longest of all, so they are kept as well.
	var first_kept: Array = []
	var first_known: Array = [null]
	var first_job := -1
	if forest != null and (blocks != null or cover == null) and DisplayServer.get_name() != "headless":
		forest.set_plants(int(Save.settings["gfx_plants"]))
		forest.twig_shadows = int(Save.settings["gfx_shadows"]) >= 2
		var files: Array = [track.info["terrain_near"]["file"]]
		if cover != null:
			files.append_array([track.info["ground"]["file"], track.info["cover"]["near"]["file"], track.info["cover"]["trees"]["file"], track.info["places"]])
		if blocks is RoughGround:
			files.append(String(close.info["rough_ground"]))
		if green:
			files.append(track.info.get("streets", {}).get("file", "track.json"))
		first_kept = track.kept("start%d%s%s" % [forest.plants, forest.grown_name, "rough" if blocks is RoughGround else ""], files, [TerrainStreamer, TerrainRaster, GroundBlocks, RoughGround, CloseLook, GroundCover, Forest, OpenLand, CityGreen, Scatter, Places, Walls, RoadBuilder, Roadside], forest.made_from())
		first_job = WorkerThreadPool.add_task(func() -> void: first_known[0] = TrackData.load_kept(first_kept), true)
	add_child(RoadBuilder.build(track, cover))
	tunnels = Tunnels.open(track)
	if tunnels != null:
		add_child(tunnels)
	lap("road mesh")
	if cover != null and not sync and walls_known[0]:        # nobody else needs the worker threads now, or they would be in each other's way
		_start_mountains()
	elif cover == null and not sync and not street:       # begun later it was only ready after the first seconds of driving
		_far_task = WorkerThreadPool.add_task(_build_far)
	if not walls_kept.is_empty():
		if wall_job >= 0:
			WorkerThreadPool.wait_for_task_completion(wall_job)
		var walls := Walls.build(walls_shaped[0])
		Mirror.tag(walls)
		add_child(walls)
	lap("walls")

	var shader: Shader = load("res://shaders/terrain_street.gdshader" if street else "res://shaders/terrain_alpine.gdshader" if cover != null else "res://shaders/terrain.gdshader")
	var near_mat := ShaderMaterial.new()
	near_mat.shader = shader
	near_mat.set_shader_parameter("swap_radius", SWAP_RADIUS)
	near_mat.set_shader_parameter("is_far", false)
	_far_material = ShaderMaterial.new()
	_far_material.shader = shader
	_far_material.set_shader_parameter("swap_radius", SWAP_RADIUS)
	_far_material.set_shader_parameter("is_far", true)
	_near_material = near_mat
	for m: ShaderMaterial in [near_mat, _far_material]:
		if street:
			StreetGround.bind(m, track)
			continue
		if cover != null:
			cover.bind(m)
			continue
		m.set_shader_parameter("sea_level", float(track.info.get("sea_level", 0.0)))
		Tex.bind(m, {"grass_d": "sparse_grass_diff", "grass_n": "sparse_grass_nor", "macro_d": "aerial_grass_rock_diff",
			"rock_d": "rock_face_03_diff", "rock_n": "rock_face_03_nor", "sand_d": "coast_sand_01_diff", "sand_n": "coast_sand_01_nor"})

	if mask_job >= 0:
		WorkerThreadPool.wait_for_task_completion(mask_job)
		near_mat.set_shader_parameter("road_tex", ImageTexture.create_from_image(Image.create_from_data(track.near.cols, track.near.rows, false, Image.FORMAT_R8, mask_bytes[0])))
		near_mat.set_shader_parameter("road_rect", Vector4(track.near.x, track.near.z, track.near.cols * track.near.res, track.near.rows * track.near.res))
		near_mat.set_shader_parameter("has_road", true)
	lap("terrain textures and road mask")
	scatter.setup(track)
	lap("scatter setup")
	if street and not sync:            # the worker threads have room for it from here on
		_start_mountains()
	if DisplayServer.get_name() != "headless" and cover == null:
		var groves: Texture2D = null if street else scatter.grove_texture()
		for m: ShaderMaterial in [near_mat, _far_material]:
			if street:
				continue
			m.set_shader_parameter("grove_tex", groves)
			m.set_shader_parameter("grove_rect", Vector4(track.near.x, track.near.z, track.near.cols * track.near.res, track.near.rows * track.near.res))
			m.set_shader_parameter("has_grove", true)
	lap("grove texture")
	if rail_job >= 0:
		WorkerThreadPool.wait_for_task_completion(rail_job)
		var rails := Roadside.build_rails(rails_shaped[0])
		Mirror.tag(rails)
		add_child(rails)
	lap("rails")
	Roadside.house_spots = []
	if track.scenery("houses", true):
		add_child(Roadside.build_houses(track, scatter))
	if places != null:
		places.build(scatter)
		add_child(places)
	lap("houses")
	if city != null:
		city.build()
		add_child(city)
		lap("city")
	RoadFurniture.breakable = []
	if not OS.get_cmdline_user_args().has("--no-furniture"):
		var furniture := RoadFurniture.build(track, scatter, Roadside.house_spots)
		Mirror.tag(furniture)
		add_child(furniture)
	lap("road furniture")
	if things != null:
		add_child(things)
		things.build(track.folder)
		RoadFurniture.breakable.append_array(things.items)
		lap("things in the streets")
	if people != null:
		people.sky = sky
		add_child(people)
		people.build()
		lap("people")
	streamer = TerrainStreamer.new()
	streamer.scatter = scatter
	streamer.blocks = blocks
	streamer.synchronous = sync
	add_child(streamer)
	streamer.setup(track.near, near_mat, SWAP_RADIUS + 60.0)
	if blocks is RoughGround and RoughGround.baking():
		(blocks as RoughGround).bake(track, close)
		get_tree().quit()
	if blocks != null:
		add_child(blocks)
		if street:
			_block_material = ShaderMaterial.new()
			_block_material.shader = load("res://shaders/street.gdshader")
			StreetGround.bind(_block_material, track)
			blocks.show_with(_block_material)
		elif cover != null:
			_block_material = near_mat.duplicate()
			_block_material.shader = load("res://shaders/terrain_alpine_blocks.gdshader")
			blocks.show_with(_block_material)
		else:
			_block_material = near_mat.duplicate()
			_block_material.shader = load("res://shaders/terrain_blocks.gdshader")
			CloseLook.bind(_block_material, {"stones_d": "rocks_ground_01_diff", "stones_n": "rocks_ground_01_nor", "heights_tex": "stone_heights"})
			blocks.show_with(_block_material)
		lap("ground beside the road")
	var first: Variant = null
	if first_job >= 0:
		WorkerThreadPool.wait_for_task_completion(first_job)
		first = first_known[0]
		if first is Array:
			streamer.first = first[0]
			forest.first = first[1]
		else:
			streamer.keep_first = blocks != null
			forest.keep_first = true
	streamer.prime(spawn_transform().origin)
	lap("first terrain")
	if forest != null:
		forest.setup(SWAP_RADIUS)
		forest.prime(spawn_transform().origin)
	if first_job >= 0 and not first is Array:
		TrackData.keep(first_kept, [streamer.first, forest.first])
		streamer.first = {}
		forest.first = {}
	lap("forest")

	if not sync:   # the far backdrop has no collision, so tests skip it
		if (cover != null or street) and _far_group < 0:
			_start_mountains()

	if has_sea():
		var plane := PlaneMesh.new()
		plane.size = Vector2(90000, 90000)
		var sea_mat := ShaderMaterial.new()
		sea_mat.shader = load("res://shaders/sea.gdshader")
		sea = MeshInstance3D.new()
		sea.mesh = plane
		sea.material_override = sea_mat
		sea_mat.set_shader_parameter("noise_tex", sky.noise_texture)
		sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sea.position.y = track.info.get("sea_level", 0.0)
		add_child(sea)

	if has_sea() and DisplayServer.get_name() != "headless" and not sync:    # gulls, boats and rocks off the shore
		life = AmbientLife.new()
		life.visible = not OS.get_cmdline_user_args().has("--no-life")
		add_child(life)
		life.setup(track, scatter)

	lap("sea and ambient life")
	_gate(track.start_dist, Color(0.1, 0.8, 0.2))
	_gate(track.finish_dist, Color(0.9, 0.1, 0.1))
	for d: float in track.checkpoints:
		_gate(d, Color(0.95, 0.75, 0.1))
	_end_wall()
	return true


func has_sea() -> bool:
	return track.scenery("sea", true)


## A map of how close each terrain cell is to the road: 1 within 15 m of the centreline, falling
## to 0 at 30 m. The terrain keeps grass there, so cut banks and beaches never meet the verge
## along a ruler-straight line.
## The ground with the road already cut into it is kept from one start to the next, because
## working it out takes about a second. The key changes when the track files or the road-fitting
## code change.
func _fit_key() -> String:
	var parts: Array = [track.near.bytes.size(), track.points.size(), track.road_width, str(track.info.get("fit", {})) + str(track.info.get("edges", {})), (RoadBuilder as Script).source_code.hash()]
	for file: String in ["track.json", String(track.info.get("centerline", "centerline.json")), String(track.info["terrain_near"]["file"])]:
		parts.append(FileAccess.get_modified_time(Data.resolve(track.folder.path_join(file))))
	return str(parts).md5_text()


func _load_fitted() -> bool:
	var base := "user://cache/%s_fitted" % track.id
	if OS.get_cmdline_user_args().has("--no-cache") or not FileAccess.file_exists(base + ".key"):
		return false
	if FileAccess.get_file_as_string(base + ".key") != _fit_key():
		return false
	var bytes := FileAccess.get_file_as_bytes(base + ".r16")
	if bytes.size() != track.near.bytes.size():
		return false
	track.near.bytes = bytes
	return true


func _save_fitted() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://cache"))
	var base := "user://cache/%s_fitted" % track.id
	var f := FileAccess.open(base + ".r16", FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer(track.near.bytes)
	f.close()
	var k := FileAccess.open(base + ".key", FileAccess.WRITE)
	if k != null:
		k.store_string(_fit_key())


func _road_mask_bytes() -> PackedByteArray:
	var r := track.near
	var data := PackedByteArray()
	data.resize(r.rows * r.cols)
	var reach := int(ceil(30.0 / r.res))
	for i in range(0, track.count(), track.steps(4.0) if track.stacked else 1):     # its points are closer together than this map needs
		var p := track.points[i]
		var c0 := int(round((p.x - r.x) / r.res))
		var r0 := int(round((p.z - r.z) / r.res))
		for row in range(maxi(r0 - reach, 0), mini(r0 + reach + 1, r.rows)):
			for col in range(maxi(c0 - reach, 0), mini(c0 + reach + 1, r.cols)):
				var d := Vector2(r.x + col * r.res - p.x, r.z + row * r.res - p.z).length()
				var v := int(255.0 * (1.0 - smoothstep(15.0, 30.0, d)))
				var k := row * r.cols + col
				if v > data[k]:
					data[k] = v
	return data


## Applies the graphics options (see Save.PRESETS). Vegetation density applies to newly loaded terrain.
const REFLECT_FROM := 0.03   # road wetness from which the screen reflections run
var wet := 0.0: set = set_wet     # how wet the weather has made the road
var _reflect := false


func set_wet(value: float) -> void:
	wet = value
	if sky != null and sky.environment.ssr_enabled != (_reflect and wet > REFLECT_FROM):
		sky.environment.ssr_enabled = _reflect and wet > REFLECT_FROM


func apply_graphics(s: Dictionary) -> void:
	var env := sky.environment
	var ao := clampi(int(s["gfx_ao"]), 0, 2)
	env.ssao_enabled = ao > 0
	env.ssao_intensity = SkyEnv.CORNER_SHADE * float(track.info.get("corner_shade", 1.0))
	if ao > 0:
		RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM if ao == 1 else RenderingServer.ENV_SSAO_QUALITY_HIGH, ao == 1 or close != null, 0.5, 2, 50.0, 300.0)
	env.ssao_detail = 1.0 if close != null else 0.6          # sharper where small things meet the ground
	env.ssil_enabled = bool(s["gfx_ssil"])
	env.ssil_intensity = float(track.info.get("bounced_light", 1.0))
	# Reflections in the puddles and on the wet road. Only worth their cost when it is wet.
	_reflect = bool(s.get("gfx_reflect", false))
	env.ssr_enabled = _reflect and wet > REFLECT_FROM
	var best := bool(s.get("gfx_mirror", false))
	# Half size always: full size cost a tenth of the frame rate for no gain that could be seen on a
	# rippled road. With the mirror on, it shows the cars and roadside things sharply, and these only
	# have hills and plants left to do, so fewer steps are enough.
	RenderingServer.environment_set_ssr_half_size(true)
	env.ssr_max_steps = 48 if best else 96
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 3.0
	env.ssr_depth_tolerance = 0.5
	env.glow_enabled = bool(s["gfx_glow"])
	sky.clouds.enabled = int(s.get("gfx_clouds", 0)) > 0
	var sh := clampi(int(s["gfx_shadows"]), 0, 4)
	sky.sun.shadow_enabled = sh > 0
	var q := maxi(sh - 1, 0)
	_shadow_step = q
	_set_shadow_reach()
	_shadow_size = [2048, 4096, 8192, 8192][q]
	_shadow_soft = [RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][q]
	update_shadow_softness()
	Save.apply_msaa()
	scatter.density = [0.35, 0.65, 1.0, 1.4][clampi(int(s["gfx_plants"]), 0, 3)]
	scatter.shadows = sh >= 3
	if forest != null:
		forest.set_plants(clampi(int(s["gfx_plants"]), 0, 3))
		forest.set_twig_shadows(sh >= 2)
		for m: ShaderMaterial in [_near_material, _far_material, _block_material, RoadBuilder.road_material]:
			if m != null:
				m.set_shader_parameter("tree_range", forest.tree_range())

var _shadow_step := 2       # 0 for Low to 3 for Ultra
var _gloom := false
var _shadow_soft := RenderingServer.SHADOW_QUALITY_SOFT_LOW
var _shadow_soft_now := -1
var _shadow_size := 8192
const CLOSED_SKY_SIZE := 4096       # of the shadow map under a closed sky, at most
var sky_closed := false     # set with the weather, before a run: a closed grey sky for the whole of it


## Nothing is spent on far shadows that a closed sky hides: on Low, and on a track whose lamps outshine the moon
## ("night_shadows_to" in its file, metres) at night.
func _set_shadow_reach() -> void:
	_gloom = _in_gloom()
	var q := _shadow_step
	var near := sky_closed and (q == 0 or _gloom)
	sky.sun.directional_shadow_max_distance = (float(track.info["night_shadows_to"]) if _gloom else 220.0) if near else [400.0, 400.0, 650.0, 800.0][q]
	sky.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if near else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	# The nearest part ends after 22 m on Low, where the shadow map is small.
	var splits: Array = [0.1, 0.2, 0.5] if near else SkyEnv.SHADOW_SPLITS if q > 0 else [0.055, 0.18, 0.45]
	sky.sun.directional_shadow_split_1 = splits[0]
	sky.sun.directional_shadow_split_2 = splits[1]
	sky.sun.directional_shadow_split_3 = splits[2]


## The sun is down and the moon behind a closed sky. As the one goes and the other comes neither gives any light.
func _in_gloom() -> bool:
	return sky_closed and sky.sun_elevation < -4.0 and track.info.has("night_shadows_to")


## Under a closed sky the sun gives a sixth of its light and shadows are barely there, so their
## edges are smoothed the cheap way: nothing changes to the eye, and every pixel costs less. The
## shadow map is half as wide too, which is still as fine beside the road as it was before its
## nearest part got shorter.
## Changing this takes the graphics card about 65 ms, so it is only done when the weather is
## chosen, never while driving: changing weather keeps the full smoothing all the way.
func update_shadow_softness() -> void:
	RenderingServer.directional_shadow_atlas_set_size(mini(_shadow_size, CLOSED_SKY_SIZE) if sky_closed else _shadow_size, true)
	var want := RenderingServer.SHADOW_QUALITY_SOFT_LOW if sky_closed else _shadow_soft
	if want != _shadow_soft_now:
		_shadow_soft_now = want
		RenderingServer.directional_soft_shadow_filter_set_quality(want)


func spawn_transform() -> Transform3D:
	return track.frame_at(maxf(track.start_dist - 8.0, 0.0), 0.35)


func transform_at(dist: float) -> Transform3D:
	return track.frame_at(dist, 0.35)


## Nearest spot on the road, facing the direction of travel (reset to road).
func road_transform_near(pos: Vector3) -> Transform3D:
	return track.frame_at(track.nearest_index(pos) * track.spacing, 0.35)


func _process(_dt: float) -> void:
	if _gloom != _in_gloom():
		_set_shadow_reach()
	if places != null:
		places.set_night(1.0 - smoothstep(0.15, 0.55, sky.daylight()))
	if city != null:
		city.set_night(1.0 - smoothstep(0.15, 0.55, sky.daylight()))
	if things != null:
		things.set_night(1.0 - smoothstep(0.15, 0.55, sky.daylight()), false, sky.snow_lies)
		sky.lamps_near = things.lit_here
	if tunnels != null:
		tunnels.set_night(1.0 - smoothstep(0.15, 0.55, sky.daylight()))
	if focus == null:
		return
	var p := focus.global_position
	streamer.set_focus(p)
	if forest != null:
		forest.follow(p)
		forest.set_sun(sky.sun.directional_shadow_max_distance if sky.sun.shadow_enabled else 0.0, 1.0 if sky.snowing > 0.0 else sky.overcast)
	var cam := get_viewport().get_camera_3d()
	RenderingServer.global_shader_parameter_set("view_origin", cam.global_position if cam != null else p)
	if tunnels != null:
		Tunnels.here = Tunnels.depth_at(cam.global_position if cam != null else p)
	if sea != null:
		sea.position.x = snappedf(p.x, 64.0)
		sea.position.z = snappedf(p.z, 64.0)
	if not _far_data.is_empty():
		_far_mutex.lock()
		var d := _far_data
		_far_data = {}
		_far_mutex.unlock()
		_finish_far(d)


func _gate(dist: float, color: Color) -> void:
	var xf := track.frame_at(dist)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.4
	var half := track.width_at(track.index_at(dist)) * 0.5 + 1.2
	var parts := [
		[Vector3(0.35, 6.0, 0.35), Vector3(-half, 3.0, 0)],
		[Vector3(0.35, 6.0, 0.35), Vector3(half, 3.0, 0)],
		[Vector3(half * 2.0 + 0.35, 0.6, 0.35), Vector3(0, 6.0, 0)],
	]
	for part: Array in parts:
		var mesh := BoxMesh.new()
		mesh.size = part[0]
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.transform = xf * Transform3D(Basis.IDENTITY, part[1])
		add_child(mi)


## A solid barrier across the very end of the road so nobody drives off the end of the world.
func _end_wall() -> void:
	var xf := track.frame_at((track.count() - 2) * track.spacing)
	var size := Vector3(track.road_width + 16.0, 3.0, 1.0)
	var body := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = size
	var cs := CollisionShape3D.new()
	cs.shape = box
	body.add_child(cs)
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.2, 0.1)
	mi.material_override = mat
	body.add_child(mi)
	body.transform = xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0))
	add_child(body)


func _build_far() -> void:
	var r := track.far
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	verts.resize(r.rows * r.cols)
	normals.resize(r.rows * r.cols)
	indices.resize((r.rows - 1) * (r.cols - 1) * 6)
	var k := 0
	for row in r.rows:
		for col in r.cols:
			verts[k] = Vector3(col * r.res, r.h(row, col), row * r.res)
			normals[k] = Vector3(r.h(row, col - 1) - r.h(row, col + 1), 2.0 * r.res, r.h(row - 1, col) - r.h(row + 1, col)).normalized()
			k += 1
	k = 0
	for row in r.rows - 1:
		for col in r.cols - 1:
			var a := row * r.cols + col
			indices[k] = a; indices[k + 1] = a + 1; indices[k + 2] = a + r.cols + 1
			indices[k + 3] = a; indices[k + 4] = a + r.cols + 1; indices[k + 5] = a + r.cols
			k += 6
	var shore := _shore_distance(r, float(track.info.get("sea_level", 0.0))) if has_sea() else PackedFloat32Array()
	_far_mutex.lock()
	_far_data = {"verts": verts, "normals": normals, "indices": indices, "shore": shore}
	_far_mutex.unlock()


## Distance in metres from every sea cell of the coarse terrain to the nearest land (0 on land,
## capped at 400). The sea shader uses it to run surf towards the shore.
static func _shore_distance(r: TerrainRaster, sea_y: float) -> PackedFloat32Array:
	const FAR := 400.0
	var w := r.cols
	var n := r.rows * w
	var dist := PackedFloat32Array()
	dist.resize(n)
	var hs := PackedFloat32Array()
	hs.resize(n)
	for row in r.rows:
		for col in w:
			hs[row * w + col] = r.h(row, col)
	for i in n:
		if hs[i] > sea_y:
			continue
		# A sea cell beside land starts with the distance to where the ground crosses sea level.
		var best := FAR
		for o: int in [-1, 1, -w, w]:
			var j := i + o
			if j >= 0 and j < n and hs[j] > sea_y and (absi(o) != 1 or j / w == i / w):
				best = minf(best, r.res * clampf((sea_y - hs[i]) / (hs[j] - hs[i]), 0.05, 1.0))
		dist[i] = best
	var step := r.res
	var diag := r.res * 1.4142
	for row in r.rows:
		for col in w:
			var i := row * w + col
			var d := dist[i]
			if d == 0.0:
				continue
			if col > 0:
				d = minf(d, dist[i - 1] + step)
			if row > 0:
				d = minf(d, dist[i - w] + step)
				if col > 0:
					d = minf(d, dist[i - w - 1] + diag)
				if col < w - 1:
					d = minf(d, dist[i - w + 1] + diag)
			dist[i] = d
	for row in range(r.rows - 1, -1, -1):
		for col in range(w - 1, -1, -1):
			var i := row * w + col
			var d := dist[i]
			if d == 0.0:
				continue
			if col < w - 1:
				d = minf(d, dist[i + 1] + step)
			if row < r.rows - 1:
				d = minf(d, dist[i + w] + step)
				if col < w - 1:
					d = minf(d, dist[i + w + 1] + diag)
				if col > 0:
					d = minf(d, dist[i + w - 1] + diag)
			dist[i] = d
	return dist


func _finish_far(d: Dictionary) -> void:
	var r := track.far
	if sea != null:
		var img := Image.create_from_data(r.cols, r.rows, false, Image.FORMAT_RF, (d["shore"] as PackedFloat32Array).to_byte_array())
		var sea_mat := sea.material_override as ShaderMaterial
		sea_mat.set_shader_parameter("shore_tex", ImageTexture.create_from_image(img))
		sea_mat.set_shader_parameter("shore_rect", Vector4(r.x, r.z, r.cols * r.res, r.rows * r.res))
		sea_mat.set_shader_parameter("has_shore", true)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["verts"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_INDEX] = d["indices"]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_add_far_mesh(mesh)


func _add_far_mesh(mesh: ArrayMesh) -> void:
	mesh.surface_set_material(0, _far_material)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(track.far.x, 0.0, track.far.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


const FAR_CELLS := 88


## One strip of the far terrain, in squares so that only what is in view is drawn, and its part of the
## texture that near ground and trees take its shape from.
func _build_far_strip(strip: int) -> void:
	var r := track.far
	var r0 := strip * FAR_CELLS
	var rows := mini(FAR_CELLS, r.rows - 1 - r0) + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(rows * r.cols)
	normals.resize(rows * r.cols)
	var k := 0
	for row in range(r0, r0 + rows):
		for col in r.cols:
			verts[k] = Vector3(col * r.res, r.h(row, col), row * r.res)
			normals[k] = Vector3(r.h(row, col - 1) - r.h(row, col + 1), 2.0 * r.res, r.h(row - 1, col) - r.h(row + 1, col)).normalized()
			k += 1
	var pieces := []
	for c0 in range(0, r.cols - 1, FAR_CELLS):
		var cols := mini(FAR_CELLS, r.cols - 1 - c0) + 1
		var v := PackedVector3Array()
		var n := PackedVector3Array()
		var ix := PackedInt32Array()
		for row in rows:
			var a := row * r.cols + c0
			v.append_array(verts.slice(a, a + cols))
			n.append_array(normals.slice(a, a + cols))
		ix.resize((rows - 1) * (cols - 1) * 6)
		k = 0
		for row in rows - 1:
			for col in cols - 1:
				var a := row * cols + col
				ix[k] = a; ix[k + 1] = a + 1; ix[k + 2] = a + cols + 1
				ix[k + 3] = a; ix[k + 4] = a + cols + 1; ix[k + 5] = a + cols
				k += 6
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_INDEX] = ix
		pieces.append(arrays)
	# The last row of a strip is the first of the next.
	var own := rows if r0 + rows == r.rows else rows - 1
	var ground := GroundCover.far_ground(verts.slice(0, own * r.cols), normals.slice(0, own * r.cols))
	_far_mutex.lock()
	_far_strips[strip] = [ground, pieces]
	_far_mutex.unlock()


func _start_mountains() -> void:
	_far_strips.resize(ceili((track.far.rows - 1) / float(FAR_CELLS)))
	_far_group = WorkerThreadPool.add_group_task(_build_far_strip, _far_strips.size(), 6)


## Waits for the mountains of a track with a cover map and puts them up. Called while the loading screen
## still shows: its trees stand out to the mountains and would hang in the sky without them.
func finish_mountains() -> void:
	if _far_group < 0:
		return
	WorkerThreadPool.wait_for_group_task_completion(_far_group)
	_far_group = -1
	var r := track.far
	var bytes := PackedByteArray()
	for strip: Array in _far_strips:
		bytes.append_array(strip[0])
		for arrays: Array in strip[1]:
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			_add_far_mesh(mesh)
	_far_strips.clear()
	var grid := Vector4(r.x, r.z, r.res, 0.0)
	var ground := ImageTexture.create_from_image(Image.create_from_data(r.cols, r.rows, false, Image.FORMAT_RGF, bytes))
	for m: ShaderMaterial in [_near_material, _block_material]:
		if m != null:
			m.set_shader_parameter("far_height", ground)
			m.set_shader_parameter("far_grid", grid)
			m.set_shader_parameter("has_far", true)
	if forest != null:
		forest.set_far(ground, grid)
	lap("mountains")
