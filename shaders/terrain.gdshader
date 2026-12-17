shader_type spatial;
// Procedural coastal terrain: dry scrub, rock on steep faces, sand at the waterline.
// The detailed near terrain is drawn inside swap_radius of the camera and the coarse far terrain outside it.

uniform float swap_radius = 900.0;
uniform bool is_far = false;
global uniform vec3 view_origin;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.03) * 0.25 + noise(p * 4.01) * 0.125 + noise(p * 8.07) * 0.125;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Cross-fade between detailed and coarse terrain with a dither pattern over a 120 m band.
	// view_origin is set from script so the shadow pass makes the same choice as the main pass.
	float d = distance(wpos.xz, view_origin.xz);
	float fade = smoothstep(swap_radius - 120.0, swap_radius, d);
	float dither = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	bool show_far = fade > dither;
	if (is_far != show_far) {
		discard;
	}
	float slope = 1.0 - normalize(wnrm).y;
	float big = fbm(wpos.xz * 0.004);
	float mid = fbm(wpos.xz * 0.05);
	float fine = fbm(wpos.xz * 0.9);
	vec3 scrub = mix(vec3(0.20, 0.25, 0.11), vec3(0.47, 0.40, 0.19), clamp(big * 1.3 - 0.15 + (mid - 0.5) * 0.5, 0.0, 1.0));
	scrub *= 0.8 + 0.4 * fine;
	vec3 rock = mix(vec3(0.27, 0.24, 0.21), vec3(0.47, 0.43, 0.38), mid) * (0.75 + 0.5 * fine);
	vec3 sand = vec3(0.74, 0.67, 0.52) * (0.9 + 0.2 * fine);
	vec3 c = mix(scrub, rock, smoothstep(0.22, 0.42, slope + (mid - 0.5) * 0.15));
	c = mix(sand, c, smoothstep(2.0, 7.0, wpos.y + (mid - 0.5) * 4.0));
	c = mix(c, vec3(0.10, 0.13, 0.12), 1.0 - smoothstep(-4.0, 1.0, wpos.y));   // wet below the waterline
	ALBEDO = c;
	ROUGHNESS = 0.95;
}
