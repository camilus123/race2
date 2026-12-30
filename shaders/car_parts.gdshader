shader_type spatial;
// Everything on a car that is neither paint, glass nor a coloured lamp: colours from the corners, how rough and
// how metallic from a small table. Also the bowls of the headlights, which glow when lit.

#include "res://shaders/car.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D table : filter_nearest, hint_default_white;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 glow : source_color = vec3(0.0);
uniform float energy = 0.0;

void fragment() {
	vec4 t = texture(table, UV);
	float sky = open_sky(NORMAL, VIEW, INV_VIEW_MATRIX);
	vec3 c = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThanEqual(COLOR.rgb, vec3(0.04045)));
	ALBEDO = c * tint * mix(1.0, sky, t.b);
	METALLIC = t.b;
	ROUGHNESS = t.g;
	// Rubber and grained plastic hardly shine: with a full gloss the sun turned black trim beige.
	SPECULAR = 0.5 * sky * (1.0 - 0.75 * smoothstep(0.42, 0.6, t.g));
	EMISSION = glow * energy * COLOR.r + ALBEDO * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 0.0);
}
