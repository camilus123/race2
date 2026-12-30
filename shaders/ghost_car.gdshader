shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;
// The best run's car: clear in the middle of its panels, denser where they turn away, so that its shape reads.

uniform vec3 tint : source_color = vec3(0.6, 0.85, 1.0);
uniform float strength = 1.0;

void fragment() {
	float away = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = tint * (0.75 + 0.45 * NORMAL.y);
	ALPHA = clamp((0.2 + 0.6 * away * away) * strength, 0.0, 1.0);
}
