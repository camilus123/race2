shader_type spatial;
render_mode cull_disabled;
#define IN_CROWN
#include "res://shaders/tree_light.gdshaderinc"
#include "res://shaders/tree_leaves.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
uniform float snow_catches = 0.0;     // how much more of the sky a crown counts as seeing when it snows

uniform vec3 leaf_colour = vec3(1.0);        // the colour of this kind of tree's leaves, times that of the twigs' pictures
uniform float sky_deep = 1.0;         // how much darker the sky's light gets inside the crown: 0 not at all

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
	ALBEDO = a.rgb * COLOR.rgb * own_tint * leaf_colour * (1.6666 * (1.0 - 0.18 * wetness));
	NORMAL = facing;
	own_shade = twigs_gone * (2.0 - twigs_gone);        // sooner than the twigs' shadow ends, and the look past the card later: or it is light in between
	openness = open;
	LIGHT_VERTEX = VERTEX + (VIEW_MATRIX * vec4(light_from * (before_card() * twigs_gone * twigs_gone * length(MODEL_MATRIX[1].xyz)), 0.0)).xyz;
	through = (1.0 - 0.75 * r.z) * mix(0.55, 1.0, open);
	AO = sky_share(open, sky_deep);
	AO_LIGHT_AFFECT = 0.4;
	if (snow > 0.0) {
		float white = snow_on_plant((INV_VIEW_MATRIX * vec4(normalize(crown_v), 0.0)).y, open + snow_catches);
		ALBEDO = mix(in_winter(ALBEDO), SNOW_COLOUR, white);
		through *= (1.0 - white) * (1.0 - 0.6 * snow);
	}
	EMISSION = ALBEDO * lamps_here * mix(0.25, 1.0, open);
	ROUGHNESS = mix(0.9, 0.6, wetness);
	SPECULAR = 0.15;
}
