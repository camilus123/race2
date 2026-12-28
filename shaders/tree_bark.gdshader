shader_type spatial;
// Trunk and branches of a tree near by. The thin ones go in the order of their rank, by getting thinner.
//KIND
#include "res://shaders/tree_detail.gdshaderinc"
#include "res://shaders/tree_sway.gdshaderinc"
global uniform float wetness;
uniform sampler2D bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patches : filter_linear_mipmap, repeat_enable;
uniform vec3 bark_tint = vec3(1.0);
uniform float bark_rough = 1.0;       // how much of the picture's pattern shows: a beech is nearly smooth
uniform float bark_patches = 0.3;     // grey and green growth on it
uniform float full_to = 1.2;
uniform float fewer_by = 1.0;
uniform float fixed_keep = 0.0;
uniform float picture_from = 4.6;
uniform float picture_band = 26.0;
varying flat float model_share;

void vertex() {
	float tall = length(MODEL_MATRIX[1].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	float away = tree_away(foot, tall);
	float keep = fixed_keep > 0.0 ? fixed_keep : keep_at(away, full_to, fewer_by);
	model_share = 1.0 - as_picture(away, tall, picture_from, picture_band);
	VERTEX = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * (CUSTOM0.w < 0.0 ? 1.0 : left_of(CUSTOM0.w, keep));
	VERTEX = tree_sway(VERTEX, MODEL_MATRIX, distance(foot.xz, view_origin.xz), TIME);
	NORMAL = normalize(NORMAL);
}

void fragment() {
#ifdef FADES
	if (dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
#endif
	vec3 c = texture(bark, UV).rgb;
	float grey = dot(c, vec3(0.35, 0.5, 0.15));
	c = mix(vec3(0.16), mix(vec3(grey), c, 0.7), bark_rough);
	float p = texture(patches, UV * vec2(0.5, 0.31)).r;
	float q = texture(patches, UV * vec2(1.7, 2.3) + 0.4).g;
	c *= bark_tint * (0.75 + 0.5 * q);
	c = mix(c, vec3(0.16, 0.18, 0.13), bark_patches * smoothstep(0.45, 0.75, p * 0.7 + q * 0.3));
	ALBEDO = c * COLOR.rgb * (1.6666 * (1.0 - 0.35 * wetness));
	NORMAL_MAP = texture(bark_relief, UV).rgb;
	NORMAL_MAP_DEPTH = 1.1 * bark_rough;
	AO = COLOR.a;
	AO_LIGHT_AFFECT = 0.8;         // among the boughs hardly any light gets to it
	ROUGHNESS = mix(0.92, 0.55, wetness);
	SPECULAR = 0.25;
}
