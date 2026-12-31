shader_type spatial;
// The CAT's eye: the iris lies behind the clear front of the ball and is looked at through it. In a lamp that shines from
// where one stands, as one's own headlights do, the back of the eye throws the light straight back: green.
#include "res://shaders/street_light.gdshaderinc"
uniform float pupil : hint_range(0.0, 1.0) = 0.3;       // 0 a slit, 1 wide open
uniform float lid = 0.35;                               // where the upper lid is: it shades what lies under it
varying vec3 at;
varying vec3 eye_at;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	at = VERTEX;
	eye_at = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
}

float hole(vec2 q) {
	float w = mix(0.055, 0.60, pupil), h = mix(0.62, 0.66, pupil);
	float x = abs(q.x) / w, y = abs(q.y) / h;
	return pow(pow(x, mix(1.25, 2.0, pupil)) + pow(y, 2.0), 0.5);
}

void fragment() {
	vec3 n = normalize(at);
	vec3 look = refract(normalize(at - eye_at), n, 1.0 / 1.34);
	// Down to the plane of the iris.
	float t = (-0.60 - n.z) / min(look.z, -0.0);
	t = look.z > 1e-4 ? (-0.62 - n.z) / look.z : 0.0;
	vec2 q = (n + look * clamp(t, 0.0, 1.0)).xy / 0.80;
	float r = length(q), a = atan(q.y, q.x);
	float h = hole(q);
	float rays = noise(vec2(a * 14.0, r * 3.0)) * 0.6 + noise(vec2(a * 37.0, r * 5.0)) * 0.4;
	vec3 green = mix(vec3(0.40, 0.47, 0.13), vec3(0.23, 0.38, 0.15), smoothstep(0.25, 0.85, r));
	green = mix(green, vec3(0.50, 0.44, 0.12), smoothstep(1.75, 1.0, h) * 0.55);
	green = mix(vec3(dot(green, vec3(0.3, 0.6, 0.1))), green, 0.82) * 0.74;
	green *= 0.62 + 0.75 * rays;
	green *= mix(1.0, 0.18, smoothstep(0.80, 1.0, r));
	vec3 c = mix(vec3(0.004), green, smoothstep(0.94, 1.10, h));
	c = mix(c, vec3(0.05, 0.035, 0.03), smoothstep(0.98, 1.06, r));
	c *= mix(0.22, 1.0, smoothstep(lid + 0.05, lid - 0.50, n.y));
	ALBEDO = c;
	ROUGHNESS = 0.04;
	SPECULAR = 0.5;
	CLEARCOAT = 0.6;
	CLEARCOAT_ROUGHNESS = 0.02;
	EMISSION = c * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 1.5);
}

void light() {
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT) * 0.8 + 0.2, 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
	vec3 H = normalize(LIGHT + VIEW);
	float s = pow(max(dot(NORMAL, H), 0.0), 900.0);
	SPECULAR_LIGHT += s * 6.0 * ATTENUATION * LIGHT_COLOR / PI;
	if (!LIGHT_IS_DIRECTIONAL) {
		float same = pow(max(dot(LIGHT, VIEW), 0.0), 60.0);
		float inside = 1.0 - smoothstep(0.80, 1.05, hole(normalize(at).xy / 0.80));
		SPECULAR_LIGHT += vec3(0.25, 1.0, 0.45) * same * inside * step(normalize(at).z, 0.0) * 9.0 * ATTENUATION * LIGHT_COLOR / PI;
	}
}
