class_name SkyEnv
extends Node3D
## Sun, sky, fog and post effects shared by every world, driven by a clock.
## `time_hours` is the local time of day; `time_speed` is game hours per real second.

const DECLINATION := 10.0     # degrees, late summer
const SOLAR_NOON := 13.0      # clock time of the highest sun
const CORNER_SHADE := 2.6     # strength of the ambient occlusion

# Keyed by the height of the sun in degrees.
const ZENITH := [[-12.0, Color(0.012, 0.02, 0.05)], [-5.0, Color(0.02, 0.035, 0.11)], [0.0, Color(0.09, 0.16, 0.38)],
	[8.0, Color(0.13, 0.27, 0.58)], [40.0, Color(0.12, 0.30, 0.70)]]
const HORIZON := [[-12.0, Color(0.03, 0.04, 0.075)], [-5.0, Color(0.20, 0.13, 0.17)], [0.0, Color(0.90, 0.52, 0.32)],
	[6.0, Color(0.90, 0.66, 0.44)], [18.0, Color(0.66, 0.72, 0.80)], [40.0, Color(0.50, 0.66, 0.86)]]
const SUN_COLOR := [[-2.0, Color(1.0, 0.30, 0.10)], [2.0, Color(1.0, 0.60, 0.36)], [8.0, Color(1.0, 0.74, 0.50)],
	[20.0, Color(1.0, 0.90, 0.78)], [45.0, Color(1.0, 0.96, 0.90)]]
const SUN_ENERGY := [[-1.5, 0.0], [1.0, 0.7], [6.0, 1.5], [20.0, 2.1], [45.0, 2.4]]
# At night the moon lights them: without it they were black holes in the stars.
const CLOUD_LIT := [[-10.0, Color(0.105, 0.125, 0.18)], [-3.0, Color(0.45, 0.22, 0.22)], [2.0, Color(1.0, 0.62, 0.40)],
	[10.0, Color(1.0, 0.88, 0.76)], [30.0, Color(1.0, 1.0, 1.0)]]
const CLOUD_DARK := [[-10.0, Color(0.03, 0.035, 0.052)], [-3.0, Color(0.10, 0.09, 0.14)], [2.0, Color(0.32, 0.26, 0.32)],
	[10.0, Color(0.46, 0.46, 0.52)], [30.0, Color(0.56, 0.60, 0.68)]]

const MOON := Vector3(0.3757, 0.6441, 0.6661)    # where the moon stands: 40 degrees up, ahead and to the right of north-east

var sun: DirectionalLight3D
var environment: Environment
var sky_material: ShaderMaterial
var noise_texture: NoiseTexture2D
var time_hours := 17.5
var time_speed := 0.0
var sun_elevation := 30.0     # degrees, read by headlights and the HUD
var base_fog := 0.0006
var overcast := 0.0           # 0 = fair weather, 1 = a closed grey sky
var murk := 0.0               # 0..1, how much rain thickens the air
var snowing := 0.0            # 0..1, how hard it snows: the air is full of white
var snow_lies := 0.0          # 0..1, how much lies on the land and throws light back up
var wind := Vector2(4.0, 1.5) # metres a second over the ground (x east, y south), set by the weather
var clouds: CloudMap
const LATITUDE := 36.3
var latitude := LATITUDE          # degrees north, which sets how high the sun climbs
var shade_light := 0.0        # light that pale rock all round throws into the shade by day; 0 = none, only the sky's
var ground_level := 0.0       # metres above the sea the clouds are measured from, for tracks in the mountains
var lamps_near := 0.0         # 0..1, how brightly street lamps light the place: there the moon hardly counts
var low_clear := 0.0          # how much of the fair-weather clouds right above the horizon is left out; 0 = none
var cloud_drift := Vector2.ZERO
var flash := 0.0              # lightning, 0..1
var flash_dir := Vector3(1, 0.2, 0)
var bolt := Vector4.ZERO      # a visible stroke of lightning: xy its bearing on the map, z how high it reaches (sine), w its shape
var bolt_power := 0.0

var _cloud_offset := Vector2.ZERO


const SHADOW_BLUR := 0.8         # as fine as the shadow map is: more, and the boughs of a tree ran together to a blot
# Where one part of the shadow map hands over to the next, as shares of its reach. The nearest is short, so that the
# shadows beside the road show boughs: a dot of it is 2 cm at the highest setting.
const SHADOW_SPLITS := [0.05, 0.14, 0.40]


func _init(fog_density := 0.0006, shadow_distance := 300.0) -> void:
	base_fog = fog_density
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = shadow_distance
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.8
	sun.shadow_blur = SHADOW_BLUR
	sun.shadow_normal_bias = 1.6
	sun.shadow_bias = 0.06
	add_child(sun)

	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://shaders/sky.gdshader")
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 5
	noise.frequency = 0.008
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.generate_mipmaps = true
	tex.noise = noise
	sky_material.set_shader_parameter("noise_tex", tex)
	noise_texture = tex
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 1.0
	tone(environment)
	environment.ssao_enabled = true
	# Ambient occlusion: wide enough to ground trees, rocks, rails and houses, and allowed to
	# darken sunlit surfaces a little, or it would only show in the shade.
	environment.ssao_radius = 2.2
	environment.ssao_intensity = CORNER_SHADE
	environment.ssao_power = 1.6
	environment.ssao_detail = 0.6
	environment.ssao_light_affect = 0.4
	environment.ssao_ao_channel_affect = 0.3
	environment.glow_enabled = true
	environment.glow_intensity = 0.5
	environment.glow_bloom = 0.04
	environment.fog_enabled = true
	environment.fog_density = fog_density
	environment.fog_sky_affect = 0.0
	environment.fog_aerial_perspective = 0.75
	var we := WorldEnvironment.new()
	we.environment = environment
	add_child(we)
	clouds = CloudMap.new()
	add_child(clouds)
	clouds.setup(sky_material, tex)
	set_time(time_hours)


## The curve from light to what the screen shows. The tools that compare trees use it too.
static func tone(env: Environment) -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0


func set_time(hours: float) -> void:
	time_hours = fposmod(hours, 24.0)
	_apply()


func clock_text() -> String:
	return "%02d:%02d" % [int(time_hours), int(fposmod(time_hours, 1.0) * 60.0)]


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_each_frame(dt)
	Perf.end("sky", t0)


func _each_frame(dt: float) -> void:
	# Clouds travel with the wind, faster than the air at the ground.
	cloud_drift += wind * 1.6 * dt
	_cloud_offset = -cloud_drift * 0.0003
	if time_speed != 0.0:
		time_hours = fposmod(time_hours + time_speed * dt, 24.0)
	_apply()


## Where the sun stands at an hour of the clock, seen from a degree of latitude: +X east, -Z north.
static func sun_at(hours: float, degrees_north: float) -> Vector3:
	var lat := deg_to_rad(degrees_north)
	var dec := deg_to_rad(DECLINATION)
	var h := deg_to_rad((hours - SOLAR_NOON) * 15.0)
	var up := sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(h)
	var east := -cos(dec) * sin(h)
	var north := cos(lat) * sin(dec) - sin(lat) * cos(dec) * cos(h)
	return Vector3(east, up, -north).normalized()


func _apply() -> void:
	var to_sun := sun_at(time_hours, latitude)
	sun_elevation = rad_to_deg(asin(clampf(to_sun.y, -1.0, 1.0)))
	var e := sun_elevation

	var sun_e: float = _ramp(SUN_ENERGY, e)
	var night := smoothstep(-3.0, -8.0, e)
	if sun_e > 0.001:
		sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
		sun.light_color = (_ramp(SUN_COLOR, e) as Color).lerp(Color(0.8, 0.85, 0.92), overcast * 0.8)
		sun.light_energy = sun_e * lerpf(1.0, 0.16, overcast)
	else:
		# Moonlight from a fixed high angle once the sun is gone.
		sun.basis = Basis.looking_at(-MOON, Vector3.UP)
		sun.light_color = Color(0.55, 0.66, 1.0).lerp(Color(0.72, 0.78, 0.95), snow_lies)      # snow shows how blue it is
		# An eye used to street lamps sees next to nothing of it. On dry ground it does no harm, but on snow its shadows
		# stood there as yellow stains, and on wet streets as blue ones.
		sun.light_energy = 0.5 * night * lerpf(1.0, 0.6, overcast) * (1.0 - 0.85 * lamps_near * maxf(minf(snow_lies * 2.0, 1.0), smoothstep(0.1, 0.6, murk)))
	sun.shadow_opacity = 1.0 - 0.55 * minf(snowing * 2.5, 1.0) * overcast      # through snow clouds light comes from everywhere
	RenderingServer.global_shader_parameter_set("light_from", sun.basis.z)
	RenderingServer.global_shader_parameter_set("low_light", smoothstep(14.0, 1.0, e))
	var zenith: Color = _ramp(ZENITH, e)
	var horizon: Color = _ramp(HORIZON, e)
	var cloud_dark: Color = _ramp(CLOUD_DARK, e)
	# Snow clouds are pale, and snow on the ground lights them from below: the sky is hardly darker than the land.
	var pale := 1.0 + 0.12 * minf(snowing * 2.5, 1.0) * overcast
	if overcast > 0.0:
		# Under cloud the whole sky takes the grey of the cloud base.
		var grey := cloud_dark.lerp(Color(cloud_dark.v, cloud_dark.v, cloud_dark.v * 1.06), 0.7)
		zenith = zenith.lerp(grey * 0.9, overcast)
		# The haze at the horizon is what distant land fades into. Under a dry grey sky it is a little
		# lighter than the cloud; in rain it is the same murk as the cloud base, never lighter, or far
		# hills stand out pale against a dark sky like snow.
		horizon = horizon.lerp(grey * lerpf(1.12, 0.62, murk), overcast)
		if snowing > 0.0:
			# In snow sky, air and land run into one pale grey.
			zenith = zenith.lerp(grey * pale, minf(snowing * 2.5, 1.0) * overcast)
			horizon = horizon.lerp(grey * pale * 1.1, minf(snowing * 2.5, 1.0) * overcast)
		cloud_dark = cloud_dark.lerp(grey, overcast)
	sky_material.set_shader_parameter("pale", pale)
	sky_material.set_shader_parameter("snow_haze", lerpf(0.0, 0.95, 1.0 - pow(1.0 - snowing, 2.0)))
	sky_material.set_shader_parameter("zenith_color", zenith)
	sky_material.set_shader_parameter("horizon_color", horizon)
	sky_material.set_shader_parameter("sun_dir", to_sun)
	sky_material.set_shader_parameter("sun_color", _ramp(SUN_COLOR, e))
	sky_material.set_shader_parameter("sun_power", clampf(sun_e + smoothstep(-6.0, 0.0, e) * 0.5, 0.0, 2.0) * 0.5 * (1.0 - overcast * 0.9))
	sky_material.set_shader_parameter("cloud_lit", _ramp(CLOUD_LIT, e))
	sky_material.set_shader_parameter("cloud_dark", cloud_dark)
	sky_material.set_shader_parameter("overcast", overcast)
	sky_material.set_shader_parameter("cloud_cover", lerpf(0.36, 0.8, overcast))
	sky_material.set_shader_parameter("cloud_offset", _cloud_offset)
	sky_material.set_shader_parameter("stars", night)
	sky_material.set_shader_parameter("moon_dir", MOON)
	sky_material.set_shader_parameter("moon_power", night * (1.0 - overcast * 0.9) if sun_e <= 0.001 else 0.0)
	sky_material.set_shader_parameter("cirrus", 0.55 * (1.0 - smoothstep(0.0, 0.5, overcast)))
	sky_material.set_shader_parameter("low_clear", low_clear * (1.0 - smoothstep(0.1, 0.5, overcast)))
	sky_material.set_shader_parameter("gloom", murk)
	sky_material.set_shader_parameter("flash", flash)
	sky_material.set_shader_parameter("flash_dir", flash_dir)
	sky_material.set_shader_parameter("bolt", bolt)
	sky_material.set_shader_parameter("bolt_power", bolt_power)
	if clouds != null:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		clouds.origin = cam.global_position if cam != null else Vector3.ZERO
		clouds.drift = cloud_drift
		clouds.churn = cloud_drift.length()
		clouds.light_dir = to_sun if sun_e > 0.001 else MOON
		# From heaps of fair-weather cloud, through a broken layer, to a low thick rain sky.
		clouds.cover = lerpf(0.40, 1.0, pow(overcast, 0.8))
		clouds.heaps = 1.0 - smoothstep(0.3, 0.6, overcast)
		clouds.cover = lerpf(clouds.cover, 0.37, clouds.heaps * (1.0 - overcast))
		clouds.base_h = ground_level + lerpf(lerpf(1500.0, 750.0, overcast), 1300.0, clouds.heaps) - 250.0 * murk
		clouds.thick = lerpf(950.0, 1900.0, overcast)
		clouds.dense = lerpf(1.0, 1.5, overcast)
		clouds.sheet = smoothstep(0.5, 1.0, overcast)
		clouds.plain = minf(snowing * 2.5, 1.0)
	environment.fog_light_color = horizon.lerp(zenith, 0.15)
	environment.fog_density = base_fog * lerpf(1.0, 1.6, smoothstep(12.0, 0.0, e)) * (1.0 + overcast * 0.6 + murk * 5.0 + snowing * 3.0 + snowing * snowing * 14.0)
	# Lightning: the lit clouds light the land through the sky's own light; a little more is added here.
	environment.ambient_light_energy = lerpf(1.0, 5.0, night) * lerpf(1.0, lerpf(1.5, 2.2, night), overcast) * (1.0 + flash * 1.8) * (1.0 - lerpf(0.18, 0.5, night) * snow_lies) / pale
	if shade_light > 0.0:
		# The sky's own light takes no factor, so what the rock throws back comes as a plain light beside it.
		var share := 0.3 * smoothstep(-4.0, 6.0, e)
		environment.ambient_light_sky_contribution = 1.0 - share
		environment.ambient_light_color = Color(0.93, 0.96, 1.0)
		if share > 0.0:
			environment.ambient_light_energy = shade_light * smoothstep(-4.0, 25.0, e) * lerpf(1.0, 0.45, overcast) / 0.3
	environment.fog_density *= 1.0 - Tunnels.here
	environment.fog_light_energy = 1.0 + flash * 1.6
	environment.background_energy_multiplier = 1.0
	# White land in the sun is far brighter than any summer's day: the eye, or the camera, closes down.
	environment.tonemap_exposure = 1.0 - 0.45 * snow_lies * (1.0 - overcast) * smoothstep(0.0, 14.0, e)


## Piecewise-linear lookup in a list of [key, value] pairs sorted by key.
static func _ramp(keys: Array, x: float) -> Variant:
	if x <= float(keys[0][0]):
		return keys[0][1]
	for i in range(1, keys.size()):
		if x <= float(keys[i][0]):
			var t := (x - float(keys[i - 1][0])) / (float(keys[i][0]) - float(keys[i - 1][0]))
			return lerp(keys[i - 1][1], keys[i][1], t)
	return keys[-1][1]



## Whether cars should have their lamps on: at dusk and night, and in rain and snow.
func lamps_needed() -> bool:
	return sun_elevation < 5.0 or murk > 0.05 or snowing > 0.05


## 0 at night .. 1 in full daylight.
func daylight() -> float:
	return smoothstep(6.0, 14.0, sun_elevation)
