shader_type spatial;
// Trunk and branches of a tree near by. The thin ones go in the order of their rank, by getting thinner.
#define WOOD
#include "res://shaders/tree_light.gdshaderinc"
#include "res://shaders/tree_detail.gdshaderinc"
#include "res://shaders/tree_sway.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
uniform sampler2D bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D patches : filter_linear_mipmap, repeat_enable;
uniform vec3 bark_tint = vec3(1.0);
uniform float bark_rough = 1.0;       // how much of the picture's pattern shows: a beech is nearly smooth
uniform float bark_patches = 0.3;     // grey and green growth on it
uniform float bark_streaks = 0.0;     // light and dark ones along the trunk
uniform float bark_peel = 0.0;        // strips of old brown bark that hang on, most of all at the foot
uniform float bark_moss = 0.0;        // at its foot
uniform float bark_foot = 0.0;        // how much wider its foot is drawn; what a car meets stays as thick as the trunk
uniform float bark_open = 0.0;        // at least so much of the sky's light reaches it: a pale trunk stays pale in its crown's shade
uniform float full_to = 1.2;
uniform float fewer_by = 1.0;
uniform float fixed_keep = 0.0;
uniform float picture_from = 4.6;
uniform float picture_band = 26.0;
varying flat float model_share;
varying vec3 lamps_here;              // the light of the street lamps
varying flat float twigs_gone;
uniform float shade_from = 1.4;
uniform float shade_band = 12.0;

void vertex() {
	float tall = length(MODEL_MATRIX[1].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	float away = tree_away(foot, tall);
	float keep = fixed_keep > 0.0 ? fixed_keep : keep_at(away, full_to, fewer_by);
	model_share = 1.0 - as_picture(away, tall, picture_from, picture_band);
	twigs_gone = as_picture(away, tall, shade_from, shade_band);
	float behind = 0.0;
	float whole = CUSTOM0.w < 0.0 ? 1.0 : left_of(CUSTOM0.w, keep);
	if (by_leaves > 0.0 && model_share < 1.0) {
		// The trunk stays whole until its picture is there as a whole, but steps behind it: the card stands in the
		// middle of the trunk, and half of that would show in front of the leaves on it.
		whole *= CUSTOM0.w < 0.0 ? step(0.001, model_share) : smoothstep(0.05, 0.4, model_share);
		behind = smoothstep(1.0, 0.85, model_share) * 0.03 * tall;
		model_share = 1.0;
	}
	VERTEX = CUSTOM0.xyz + (VERTEX - CUSTOM0.xyz) * whole;
	VERTEX.xz *= 1.0 + bark_foot * exp(-max(VERTEX.y, 0.0) * 38.0);
	slender = tall / length(MODEL_MATRIX[0].xyz);
	in_crown = mat3(MODEL_MATRIX) * VERTEX * vec3(slender, 1.0, slender) / tall;
	VERTEX = tree_sway(VERTEX, MODEL_MATRIX, distance(foot.xz, view_origin.xz), TIME);
	if (behind > 0.0) {
		vec2 off = normalize(foot.xz - view_origin.xz) * behind;
		VERTEX += vec3(dot(MODEL_MATRIX[0].xz, off), 0.0, dot(MODEL_MATRIX[2].xz, off)) / vec3(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 1.0, dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz));
	}
	NORMAL = normalize(NORMAL);
	lamps_here = vec3(0.0);
	if (street_light_on > 0.0) {
		vec3 up = mat3(MODEL_MATRIX) * VERTEX;
		lamps_here = lamps_on_leaves(street_lamps(foot.xz + up.xz + normalize(turned(NORMAL, MODEL_MATRIX)).xz * 1.5), up.y);
	}
}

void fragment() {
	vec3 c = texture(bark, UV).rgb;
	float grey = dot(c, vec3(0.35, 0.5, 0.15));
	c = mix(vec3(0.16), mix(vec3(grey), c, 0.7), bark_rough);
	float p = texture(patches, UV * vec2(0.5, 0.31)).r;
	float q = texture(patches, UV * vec2(1.7, 2.3) + 0.4).g;
	c *= bark_tint * (0.75 + 0.5 * q);
	c = mix(c, vec3(0.16, 0.18, 0.13), bark_patches * smoothstep(0.45, 0.75, p * 0.7 + q * 0.3));
	if (bark_streaks > 0.0) {
		float wide_ones = mix(0.72, 1.45, smoothstep(0.35, 0.65, texture(patches, UV * vec2(0.35, 0.10) + 0.2).r));
		c *= mix(1.0, wide_ones * mix(0.8, 1.2, texture(patches, vec2(UV.x * 5.0, UV.y * 0.3)).g), bark_streaks);
	}
	if (bark_peel > 0.0) {
		float strip = texture(patches, vec2(UV.x * 0.9, UV.y * 0.06) + 0.1).r * 0.6 + texture(patches, vec2(UV.x * 2.3, UV.y * 0.16)).g * 0.4;
		c = mix(c, vec3(0.155, 0.105, 0.070) * (0.7 + 0.6 * q), smoothstep(0.50, 0.56, strip) * bark_peel);
		c *= mix(1.0 - 0.5 * bark_peel, 1.0, smoothstep(0.0, 0.22, in_crown.y + 0.10 * (strip - 0.5)));
	}
	c = mix(c, vec3(0.05, 0.075, 0.025), bark_moss * smoothstep(0.07, 0.0, in_crown.y) * smoothstep(0.3, 0.6, q));
	ALBEDO = c * COLOR.rgb * (1.6666 * (1.0 - 0.35 * wetness));
	if (snow > 0.0) {
		ALBEDO = mix(ALBEDO, SNOW_COLOUR, snow_on_plant((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, COLOR.a));
	}
	EMISSION = ALBEDO * lamps_here * mix(0.25, 1.0, COLOR.a);
	NORMAL_MAP = texture(bark_relief, UV).rgb;
	NORMAL_MAP_DEPTH = 1.1 * bark_rough;
	AO = max(COLOR.a, bark_open);
	AO_LIGHT_AFFECT = 0.3;
	own_shade = twigs_gone * (2.0 - twigs_gone);        // sooner than the twigs' shadow ends, and the look past the card later: or it is light in between
	LIGHT_VERTEX = VERTEX + (VIEW_MATRIX * vec4(light_from * (before_card() * twigs_gone * twigs_gone * length(MODEL_MATRIX[1].xyz)), 0.0)).xyz;
	ROUGHNESS = mix(0.92, 0.55, wetness);
	SPECULAR = 0.25;
	// Last, as the pictures above need the neighbours of a dot.
	if (model_share < 1.0 && dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
}
