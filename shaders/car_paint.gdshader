shader_type spatial;
render_mode cull_disabled;
// Car paint: a deep colour that does not shine by itself, under a clear, sharp lacquer. Silver has metal flakes in
// the colour: it takes part of its brightness from what it mirrors, so it is brighter towards
// the sky. Only part: with more metal the bumpers and lower sides, which mirror the road, looked like another paint.

#include "res://shaders/car.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.6, 0.02, 0.03);
uniform float flakes : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = paint * COLOR.rgb;
	SPECULAR = 0.0;
	ROUGHNESS = 0.45;
	METALLIC = 0.6 * flakes;
	ALBEDO *= mix(1.0, mix(0.64, 1.14, open_sky(NORMAL, VIEW, INV_VIEW_MATRIX)), flakes);
	// Seen almost flat any lacquer turns into a mirror; held back a little, so that the paint keeps its colour there.
	float flat_on = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	CLEARCOAT = 0.9 * open_sky(NORMAL, VIEW, INV_VIEW_MATRIX) * (1.0 - 0.62 * pow(flat_on, 3.0));
	CLEARCOAT_ROUGHNESS = 0.03;
	EMISSION = ALBEDO * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 0.0);
}
