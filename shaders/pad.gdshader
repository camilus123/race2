shader_type spatial;
// Car parks beside a mountain road: gravel or worn asphalt laid over the ground, frayed along its edge.
// COLOR.r: 0 gravel .. 1 asphalt, COLOR.g: metres in from the edge / 3, COLOR.b: metres from the road's
// asphalt, -2 to 4 as 0 to 1, 1 where there is no road.

uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
global uniform float wetness;
#include "res://shaders/snow.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	vec4 mid = texture(noise_tex, p / 31.0);
	vec4 fine = texture(noise_tex, p / 5.3);
	float edge = COLOR.g * 3.0;
	vec3 g = texture(gravel_d, p / 2.3).rgb;
	float grey_g = dot(g, vec3(0.3, 0.55, 0.15));
	// The gravel thins out towards its edge, down to single stones; asphalt ends in a cleaner line. Beside the
	// road it stops where the shoulder's own gravel begins.
	float thin = (grey_g - 0.36) * 1.6 + (texture(noise_tex, p / 1.7).y - 0.5) * 0.9;
	if (edge < mix(0.45, 0.25, COLOR.r) + (mid.y - 0.5) * 0.5 - thin * mix(0.42, 0.12, COLOR.r) || COLOR.b * 6.0 - 2.0 < 0.50 - thin * 0.10) {
		discard;
	}
	vec3 gravel = mix(vec3(0.17, 0.162, 0.148), vec3(0.245, 0.235, 0.215), mid.x) * clamp((grey_g - 0.36) * 4.2 + 0.95, 0.35, 1.7) * (0.82 + 0.36 * fine.z);
	vec3 a = texture(asphalt_d, p / 3.1).rgb;
	vec3 tar = vec3(dot(a, vec3(0.33))) * (0.62 + 0.4 * mid.z);
	// Asphalt breaks up into gravel towards its edge and in worn patches.
	float hard = COLOR.r * smoothstep(0.6, 1.8, edge + (fine.z - 0.5) * 1.6) * (1.0 - 0.5 * smoothstep(0.74, 0.84, mid.w + (fine.y - 0.5) * 0.3));
	vec3 c = mix(gravel, tar, hard);
	float wet = smoothstep(0.0, 0.7, wetness);
	float pool = wet * smoothstep(0.56, 0.62, mid.y + (fine.w - 0.5) * 0.12) * smoothstep(0.55, 1.0, wetness);
	float white = snow_on_ground(1.0, clamp(mid.x * 0.6 + fine.z * 0.4, 0.0, 1.0));
	ALBEDO = mix(c * mix(1.0, 0.55, wet) * mix(1.0, 0.45, pool), SNOW_COLOUR * 0.88, white);
	vec3 t = texture(gravel_n, p / 2.3).xyz * 2.0 - 1.0;
	vec3 n = normalize(vec3(t.x * (1.0 - 0.6 * hard), 1.3, -t.y * (1.0 - 0.6 * hard)));
	NORMAL = normalize((VIEW_MATRIX * vec4(mix(n, vec3(0.0, 1.0, 0.0), pool), 0.0)).xyz);
	ROUGHNESS = mix(mix(mix(0.95, 0.55, wet), 0.06, pool), 0.85, white);
	SPECULAR = 0.4;
}
