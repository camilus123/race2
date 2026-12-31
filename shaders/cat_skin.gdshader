shader_type spatial;
render_mode cull_back;
// The CAT's skin: under the fur hardly seen, bare on the nose, the lids and the lips. The whiskers use it too.
#include "res://shaders/cat.gdshaderinc"
uniform bool whisker = false;
varying float under;       // length of the fur over it, cm
varying vec3 at;

void vertex() {
	mat4 m = bone_of(ivec4(CUSTOM0 * 255.0 + 0.5), CUSTOM1, ago(TIME));
	vec3 p = VERTEX;
	at = p;
	if (!whisker) {
		p += NORMAL * CUSTOM2.x * mix(breath.x, breath.y, ago(TIME));
		if (IN_SHADOW_PASS) p += NORMAL * CUSTOM2.y * 0.10;
	}
	under = CUSTOM2.y;
	VERTEX = (m * vec4(p, 1.0)).xyz;
	NORMAL = normalize(mat3(m) * NORMAL);
	if (whisker) {         // never thinner than a good part of a dot, or it breaks up into dashes
		float dot_size = 2.0 * length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y) / length(MODEL_MATRIX[0].xyz);
		VERTEX += NORMAL * min(dot_size * 0.22, 0.03);
	}
}

float bump(vec2 p) {
	vec2 i = floor(p);
	vec2 best = vec2(9.0);
	for (int k = 0; k < 9; k++) {
		vec2 c = i + vec2(float(k % 3) - 1.0, float(k / 3) - 1.0);
		vec2 j = c + fract(sin(vec2(dot(c, vec2(127.1, 311.7)), dot(c, vec2(269.5, 183.3)))) * 43758.5);
		float d = length(p - j);
		best = d < best.x ? vec2(d, best.x) : vec2(best.x, min(best.y, d));
	}
	return best.y - best.x;
}

void fragment() {
	float wet = COLOR.a;
	vec3 world_n = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = mix(0.95, 0.34, wet);
	SPECULAR = mix(0.12, 0.5, wet);
	if (whisker) {
		ROUGHNESS = 0.35;
		SPECULAR = 0.5;
		BACKLIGHT = vec3(0.35);
	} else {
		if (wet > 0.95) {                   // the nose is leather: small cobbles
			float b = bump(at.xy * 19.0);
			ALBEDO *= mix(0.72, 1.06, smoothstep(0.02, 0.35, b));
			float e = 0.006;
			vec2 lean = vec2(bump((at.xy + vec2(e, 0.0)) * 19.0) - b, bump((at.xy + vec2(0.0, e)) * 19.0) - b);
			vec3 side = mat3(VIEW_MATRIX) * normalize(MODEL_MATRIX[0].xyz), up = mat3(VIEW_MATRIX) * normalize(MODEL_MATRIX[1].xyz);
			NORMAL = normalize(NORMAL - (side * lean.x + up * lean.y) * 1.6);
		}
		float deep = smoothstep(0.1, 0.8, under);
		ALBEDO *= mix(1.0, 0.75, deep) * mix(1.0, 0.6, wetness * deep);
		AO = mix(1.0, 0.55, deep);
		AO_LIGHT_AFFECT = 0.4;
	}
	EMISSION = ALBEDO * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, world_n, 1.5);
}
