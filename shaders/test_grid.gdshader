shader_type spatial;
// Test-plane asphalt with a 10 m grid and bold 100 m lines, in world space.

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_line(vec2 p, float size, float width) {
	vec2 d = abs(fract(p / size - 0.5) - 0.5) * size;
	vec2 aa = fwidth(p) * 1.5;
	vec2 s = 1.0 - smoothstep(vec2(width), vec2(width) + aa, d);
	return max(s.x, s.y);
}

void fragment() {
	vec2 p = wpos.xz;
	float fade = clamp(1.0 - length(fwidth(p)) * 0.6, 0.0, 1.0);
	vec3 c = vec3(0.10, 0.105, 0.11);
	c = mix(c, vec3(0.24), grid_line(p, 10.0, 0.06) * fade);
	c = mix(c, vec3(0.80, 0.62, 0.12), grid_line(p, 100.0, 0.18));
	ALBEDO = c;
	ROUGHNESS = 0.85;
}
