shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_back;
// Clear glass in front of a lamp, with upright flutes that catch the light. UV in metres; a lens without flutes has
// the same UV all over.

#include "res://shaders/car.gdshaderinc"

void fragment() {
	float plain = step(fwidth(UV.x) + fwidth(UV.y), 1e-7);
	float a = flutes(UV.x, 0.0125) * (1.0 - plain);
	float line = (1.0 - smoothstep(0.0, 0.0016 + fwidth(UV.y), abs(fract(UV.y / 0.034) - 0.5) * 0.034)) * (1.0 - plain) * clamp(1.5 - fwidth(UV.y) / 0.002, 0.0, 1.0);
	vec3 side = normalize(cross(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz));
	NORMAL = normalize(NORMAL + side * a * 0.22);
	float sky = open_sky(NORMAL, VIEW, INV_VIEW_MATRIX);
	ALBEDO = vec3(0.05) * (1.0 + line);
	ROUGHNESS = 0.05;
	SPECULAR = 0.5 * sky;
	ALPHA = 0.07 + 0.10 * a * a + 0.12 * line;
}
