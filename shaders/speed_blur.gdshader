shader_type canvas_item;
// Speed blur: the picture streaks outwards from the point the car is heading for, more at the edges.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength = 0.0;
uniform vec2 centre = vec2(0.5, 0.46);

void fragment() {
	vec2 dir = SCREEN_UV - centre;
	float amount = strength * smoothstep(0.10, 0.70, length(dir * vec2(1.0, 1.35)));
	vec3 c = vec3(0.0);
	for (int i = 0; i < 10; i++) {
		c += texture(screen_tex, SCREEN_UV - dir * amount * (float(i) / 9.0)).rgb;
	}
	COLOR = vec4(c / 10.0, 1.0);
}
