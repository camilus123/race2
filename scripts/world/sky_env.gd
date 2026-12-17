class_name SkyEnv
extends Node3D
## Sun, sky and post effects shared by every world. Fixed golden hour for now;
## dynamic time of day arrives with the graphics milestone.

var sun: DirectionalLight3D
var environment: Environment


func _init(fog_density := 0.0006, shadow_distance := 300.0) -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-37, 105, 0)   # low sun over the ocean (west)
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = shadow_distance
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.8
	sun.shadow_blur = 1.6
	sun.shadow_normal_bias = 1.6
	sun.shadow_bias = 0.06
	add_child(sun)

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.20, 0.36, 0.62)
	sky_mat.sky_horizon_color = Color(0.86, 0.68, 0.52)
	sky_mat.ground_horizon_color = Color(0.86, 0.68, 0.52)
	sky_mat.ground_bottom_color = Color(0.12, 0.12, 0.13)
	sky_mat.sun_angle_max = 8.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.ssao_enabled = true
	environment.glow_enabled = true
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.86, 0.72, 0.6)
	environment.fog_density = fog_density
	environment.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = environment
	add_child(we)
