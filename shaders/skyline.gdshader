shader_type spatial;
// Mountains 15 to 75 km away. They have a haze of their own, for the fog of the near land would hide them all:
// by day in fair weather they stand blue and pale over the plain, in rain and falling snow they are gone.
render_mode fog_disabled, shadows_disabled, depth_prepass_alpha, diffuse_lambert, specular_disabled;
#include "res://shaders/snow.gdshaderinc"

uniform vec3 haze_colour = vec3(0.6, 0.7, 0.85);
uniform float thick = 0.000040;      // how much of the light is lost each metre
uniform float low_thick = 0.0;       // the same for what stands low: haze lies in the valleys and the summits rise out of it; 0: as above
uniform float clear = 1.0;           // 0: nothing is seen that far
uniform float old_snow = 0.0;        // metres above the sea from which last winter's snow lies on them; 0: only in the gullies of the summits
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

const float EARTH = 7.4e6;           // radius in metres, with the usual bending of light
const float FROM = 20000.0;          // from here on distances are drawn shorter, so that no camera cuts them off
const float SHORT = 0.25;

varying vec3 place;
varying vec3 facing;
varying float away;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	place = w;
	facing = NORMAL;
	vec3 v = w - CAMERA_POSITION_WORLD;
	away = length(v.xz);
	v.y -= away * away / (2.0 * EARTH);
	v *= away > FROM ? (FROM + (away - FROM) * SHORT) / away : 1.0;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD + v, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(facing);
	float a = texture(noise_tex, place.xz * 0.00021).r;
	float b = texture(noise_tex, place.xz * 0.0013 + 0.37).r;
	float rag = a * 0.6 + b * 0.4 - 0.5;
	float steep = 1.0 - n.y;
	// Woods up to about 1,650 m, dwarf pine and grass above, then bare limestone; walls are bare further down.
	vec3 c = mix(vec3(0.022, 0.040, 0.016), vec3(0.075, 0.105, 0.035), smoothstep(0.02, 0.18, rag) * smoothstep(0.35, 0.10, steep));
	float high = place.y + rag * 700.0;
	c = mix(c, vec3(0.085, 0.105, 0.045), smoothstep(1500.0, 1750.0, high));
	c = mix(c, vec3(0.38, 0.37, 0.34) * (0.8 + b * 0.4), max(smoothstep(1750.0, 2050.0, high + steep * 500.0), smoothstep(0.36, 0.50, steep + rag * 0.2) * smoothstep(900.0, 1300.0, high)));
	// Old snow in the gullies of the summits.
	c = mix(c, vec3(0.80, 0.84, 0.90), smoothstep(0.62, 0.72, b + (place.y - 2200.0) * 0.0002) * smoothstep(1950.0, 2250.0, place.y) * smoothstep(0.55, 0.3, steep) * 0.8);
	if (old_snow > 0.0) {
		// It lies in patches first and closes further up; walls stay bare, and it keeps longer on the north side.
		float reach = (place.y - old_snow) / 450.0 + (b - 0.5) * 1.6 + (a - 0.5) * 0.8 - n.z * 0.5;
		c = mix(c, vec3(0.80, 0.84, 0.90), smoothstep(0.0, 0.5, reach) * smoothstep(0.62, 0.38, steep));
	}
	float lies = snow_on_ground(mix(n.y, 1.0, 0.45), b) * mix(0.45, 1.0, smoothstep(1300.0, 1750.0, high));
	c = mix(in_winter(c), SNOW_COLOUR, lies);
	float through = exp(-away * thick);
	if (low_thick > 0.0) {
		through = mix(exp(-away * low_thick), through, smoothstep(450.0, 1500.0, place.y + (a - 0.5) * 300.0));
	}
	ALBEDO = c * through;
	EMISSION = haze_colour * (1.0 - through);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	AO = 1.0;
	ALPHA = clear;
}
