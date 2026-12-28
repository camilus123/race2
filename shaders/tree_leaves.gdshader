shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/tree_leaves.gdshaderinc"
#include "res://shaders/tree_light.gdshaderinc"

void fragment() {
	// All that compares a dot with its neighbours comes before the first discard: below it they may be gone.
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec3 r = textureGrad(twigs_relief, UV, dx, dy).xyz;
	vec4 a = vec4(0.0);
	if (close < 1.0) {
		a = textureGrad(twigs_plain, UV, dx, dy);
	}
	if (close > 0.0) {
		a = mix(a, textureGrad(twigs, UV, dx, dy), close);
	}
	vec3 facing = leaf_normal(r, VERTEX);
	if (a.a < 0.5) {
		discard;
	}
	if (model_share < 1.0 && dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
	float open = COLOR.a;
	ALBEDO = a.rgb * COLOR.rgb * own_tint * (1.6666 * (1.0 - 0.18 * wetness));
	NORMAL = facing;
	own_shade = twigs_gone;
	openness = open;
	through = (1.0 - 0.75 * r.z) * mix(0.55, 1.0, open);
	AO = sky_share(open);
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = mix(0.9, 0.6, wetness);
	SPECULAR = 0.15;
}
