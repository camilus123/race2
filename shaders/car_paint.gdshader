shader_type spatial;
render_mode cull_disabled;
// Car paint: a deep colour that does not shine by itself, under a clear, sharp lacquer.

#include "res://shaders/car.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.6, 0.02, 0.03);

void fragment() {
	ALBEDO = paint * COLOR.rgb;
	SPECULAR = 0.0;
	ROUGHNESS = 0.45;
	// Seen almost flat any lacquer turns into a mirror; held back a little, so that the paint keeps its colour there.
	float flat_on = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	CLEARCOAT = 0.9 * open_sky(NORMAL, VIEW, INV_VIEW_MATRIX) * (1.0 - 0.62 * pow(flat_on, 3.0));
	CLEARCOAT_ROUGHNESS = 0.03;
}
