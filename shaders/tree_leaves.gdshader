shader_type spatial;
render_mode cull_disabled;
//KIND
#include "res://shaders/tree_leaves.gdshaderinc"
#include "res://shaders/tree_light.gdshaderinc"

void fragment() {
	// All that compares a dot with its neighbours comes before the first discard: below it they may be gone.
	vec4 a = texture(twigs, UV);
	vec3 r = texture(twigs_relief, UV).xyz;
	vec3 facing = leaf_normal(r, VERTEX);
	if (a.a < 0.5) {
		discard;
	}
#ifdef FADES
	if (dots(FRAGCOORD.xy) >= model_share) {
		discard;
	}
#endif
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
