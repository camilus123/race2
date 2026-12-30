// The twigs of a tree near by: each a flat picture of a real twig (tools/plantbuilder/trees_twigs.py).
// UV: in the sheet of twigs. COLOR: tint, and in alpha how open the spot is to the sky (0 to 1; snow can use it
// too). NORMAL: which way the crown faces there. TANGENT: along the twig. CUSTOM0: where the twig hangs on, and its rank.
#include "res://shaders/tree_detail.gdshaderinc"
#include "res://shaders/tree_sway.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D twigs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D twigs_plain : source_color, filter_linear_mipmap, repeat_disable;     // the same without the dear filter
uniform sampler2D twigs_relief : filter_linear_mipmap, repeat_disable;      // facing east and up in the picture, thickness
uniform float full_to = 1.2;          // heights away up to which every twig is there
uniform float fewer_by = 1.0;         // how fast they get fewer from there. Not "pace": the engine would take it for the one inside trunk_sway()
uniform float grow = 0.5;             // how much the others grow for it: 0.5 keeps their area
uniform float fixed_keep = 0.0;       // the shapes that throw shadows always have this share
uniform float picture_from = 4.6;     // heights away where the picture takes over
uniform float picture_band = 26.0;    // metres

varying vec3 along_v;
varying vec3 crown_v;
varying vec3 lamps_here;                   // the light of the street lamps
varying flat vec3 own_tint;
varying flat float model_share;
varying flat float close;                 // 1 near by; at 0 the plain filter does for the twigs. In one step their outlines would jump by 4 %
varying flat float twigs_gone;            // the shadow of the twigs has ended: 0 to 1
uniform float shade_from = 1.4;       // where it does, in heights
uniform float shade_band = 12.0;      // and metres

void vertex() {
	float tall = length(MODEL_MATRIX[1].xyz);
	vec3 foot = MODEL_MATRIX[3].xyz;
	float away = tree_away(foot, tall);
	float keep = fixed_keep > 0.0 ? fixed_keep : keep_at(away, full_to, fewer_by);
	model_share = 1.0 - as_picture(away, tall, picture_from, picture_band);
	close = 1.0 - smoothstep(0.85, 1.15, away);
	twigs_gone = as_picture(away, tall, shade_from, shade_band);
	float whole = left_of(CUSTOM0.w, keep);
	if (by_leaves > 0.0 && model_share < 1.0) {
		whole *= twig_left(CUSTOM0.xyz, part_of(model_share));
		model_share = 1.0;
	}
	vec3 off = VERTEX - CUSTOM0.xyz;
	float lengthwise = dot(off, TANGENT);
	float longer = pow(keep, -grow * 0.75);
	float wider = pow(keep, -grow * 1.25);
	VERTEX = CUSTOM0.xyz + ((off - TANGENT * lengthwise) * wider + TANGENT * lengthwise * longer) * whole;
#ifdef IN_CROWN
	slender = tall / length(MODEL_MATRIX[0].xyz);
	in_crown = mat3(MODEL_MATRIX) * VERTEX * vec3(slender, 1.0, slender) / tall;
#endif
	VERTEX = tree_sway(VERTEX, MODEL_MATRIX, distance(foot.xz, view_origin.xz), TIME);
	vec3 crown_w = normalize(turned(NORMAL, MODEL_MATRIX));
	crown_v = (VIEW_MATRIX * vec4(crown_w, 0.0)).xyz;
	lamps_here = vec3(0.0);
	if (street_light_on > 0.0) {
		vec3 up = mat3(MODEL_MATRIX) * VERTEX;
		lamps_here = lamps_on_leaves(street_lamps(foot.xz + up.xz + crown_w.xz * 1.5), up.y);
	}
	along_v = (MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz;
	// Fewer twigs also shade each other less than all of them would: made up for here, or the tree got brighter.
	own_tint = tree_tint(foot.xz) * (1.0 - 0.07 * (1.0 - keep));
}

// The facing for the light, in view space: that of the crown for the most part, the twig's for the rest.
vec3 leaf_normal(vec3 relief, vec3 at) {
	vec3 face = normalize(cross(dFdy(at), dFdx(at)));
	face *= sign(dot(face, -at) + 1e-6);
	vec3 along = normalize(along_v - face * dot(along_v, face));
	vec3 side = cross(along, face);
	vec2 q = relief.xy * 2.0 - 1.0;
	vec3 twig = side * q.x + along * q.y + face * sqrt(max(1.0 - dot(q, q), 0.05));
	return normalize(normalize(crown_v) * 0.62 + twig * 0.50);
}
