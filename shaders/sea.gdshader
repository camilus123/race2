shader_type spatial;
// Simple animated sea. Replaced by a proper water shader in the graphics milestone.

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float waves(vec2 p) {
	return noise(p * 0.05 + vec2(TIME * 0.05, TIME * 0.03)) * 0.6
		+ noise(p * 0.21 - vec2(TIME * 0.11, TIME * 0.07)) * 0.3
		+ noise(p * 0.9 + vec2(TIME * 0.3, 0.0)) * 0.1;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float e = 0.6;
	float h0 = waves(p);
	vec3 n = normalize(vec3((h0 - waves(p + vec2(e, 0.0))) * 0.9, 1.0, (h0 - waves(p + vec2(0.0, e))) * 0.9));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = mix(vec3(0.02, 0.16, 0.24), vec3(0.03, 0.30, 0.36), h0) * (1.0 - fres * 0.5);
	ROUGHNESS = 0.32;
	METALLIC = 0.0;
	SPECULAR = 0.45;
}
