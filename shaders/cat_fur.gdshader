shader_type spatial;
render_mode cull_disabled;
// The CAT's fur: every hair is a ribbon of its own that turns to the camera. The mesh only numbers their
// corners (x: how far up the hair, y: which side of it, z: which hair); where a hair
// stands, which way it lies and what colour it has comes from textures, one texel a hair. They are
// sorted into patches, each drawn by itself, and mixed within one: drawing fewer gives a thinner coat, `wider` makes up for it.
#include "res://shaders/cat.gdshaderinc"
uniform sampler2D root_tex : filter_nearest, repeat_disable;     // xyz place, a length
uniform sampler2D way_tex : filter_nearest, repeat_disable;      // xyz the way its tip lies, a thickness
uniform sampler2D skin_tex : filter_nearest, repeat_disable;     // rgb the skin's normal, a breath
uniform sampler2D mid_tex : filter_nearest, repeat_disable;      // as an 8 bit picture would have it; a chance
uniform sampler2D tip_tex : filter_nearest, repeat_disable;
uniform sampler2D bone_tex : filter_nearest, repeat_disable;
uniform sampler2D weight_tex : filter_nearest, repeat_disable;
uniform int each = 64;             // hairs in one instance
instance uniform int first;        // instance of the patch of coat this is
instance uniform float wider = 1.0;
uniform int mirrored = 4;           // of so many hairs the mirror of the puddles shows one: its picture is small and rippled
uniform float thick = 0.036;       // cm, of an ordinary hair at its root
uniform float sway = 1.0;
varying vec3 along;                // the hair's own direction, in view space
varying vec3 skin;                 // and the way the skin under it faces
varying float up_hair;             // 0 root, 1 tip
varying vec3 tint;
varying float flake;
varying float gloss;               // how much this one shines when wet

vec3 linear(vec3 c) { return pow(c, vec3(2.2)); }

void vertex() {
	int hair = (first + INSTANCE_ID) * each + int(VERTEX.z);
	float t = VERTEX.x;                // 0 root, 1 tip
	float side = VERTEX.y;
	bool in_mirror = (CAMERA_VISIBLE_LAYERS & 1u) == 0u && mirrored > 1;
	if (in_mirror && hair % mirrored != 0) {
		VERTEX = vec3(0.0);
		NORMAL = vec3(0.0, 1.0, 0.0);
		along = skin = NORMAL;
		tint = vec3(0.0);
		up_hair = flake = gloss = 0.0;
	} else {
		ivec2 at = ivec2(hair & 1023, hair >> 10);
		vec4 root = texelFetch(root_tex, at, 0);
		vec4 way = texelFetch(way_tex, at, 0);
		vec4 sk = texelFetch(skin_tex, at, 0);
		float back = ago(TIME);
		mat4 m = bone_of(ivec4(texelFetch(bone_tex, at, 0) * 255.0 + 0.5), texelFetch(weight_tex, at, 0), back);
		vec3 n = normalize(mat3(m) * (sk.rgb * 2.0 - 1.0));
		vec3 p = (m * vec4(root.xyz + normalize(sk.rgb * 2.0 - 1.0) * sk.a * mix(breath.x, breath.y, back), 1.0)).xyz;
		vec3 d = normalize(mat3(m) * way.xyz);
		mat3 look = mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX);
		vec3 pv = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
		float size = length(MODEL_MATRIX[0].xyz);
		mat3 into = transpose(mat3(MODEL_MATRIX)) / size;          // from the world's directions to its own
		vec3 nv = look * n / size;
		// What faces well away is hidden behind the body.
		if (dot(nv, normalize(pv)) > 0.55) {
			VERTEX = vec3(0.0);
			NORMAL = vec3(0.0, 1.0, 0.0);
			along = skin = NORMAL;
			tint = vec3(0.0);
			up_hair = flake = gloss = 0.0;
		} else {
			vec4 mid = texelFetch(mid_tex, at, 0);
			vec4 tip = texelFetch(tip_tex, at, 0);
			float L = root.w;
			// Rain lays it flat and pulls it down; wind strokes over it.
			vec3 world_p = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
			vec3 fall = into * vec3(0.0, -1.0, 0.0);
			float soaked = wetness * smoothstep(0.3, 1.2, L);
			d = normalize(d + (fall - n * dot(fall, n)) * 0.55 * soaked - n * dot(d, n) * 0.55 * soaked);
			vec4 air = wind_at(TIME);
			float blow = blowing(air, world_p.xz);
			float ripple = sin(dot(world_p, vec3(1.7, 2.3, 1.9)) + TIME * (2.0 + 0.2 * air.z)) * 0.5 + sin(dot(world_p, vec3(4.1, -3.3, 3.7)) + TIME * 5.3 + tip.a * 3.0) * 0.3;
			vec3 push = into * vec3(air.x, 0.0, air.y);
			float bend = sway * smoothstep(0.25, 1.6, L) * clamp(blow * 0.022, 0.0, 0.7);
			d = normalize(d + (push * (0.55 + 0.6 * ripple) + n * ripple * 0.5) * bend * (0.7 + 0.6 * mid.a));
			float sinks = dot(d, n);
			d = normalize(d + n * max(0.07 - sinks, 0.0));
			vec3 d0 = normalize(d + n * (0.75 - 0.4 * soaked));
			vec3 place = p + L * (d0 * t + (d - d0) * t * t);
			// Long hairs lie in loose tufts, and wet ones stick together in them.
			float held = max(soaked * 0.62, 0.30 * smoothstep(0.9, 2.0, L));
			if (held > 0.01) {
				const float TUFT = 1.15;
				vec3 cell = floor(root.xyz / TUFT);
				vec3 to = (cell + 0.5 + 0.35 * sin(cell.yzx * 12.9 + cell.zxy * 7.7)) * TUFT - root.xyz;
				vec3 sn = normalize(sk.rgb * 2.0 - 1.0);
				place += mat3(m) * (to - sn * dot(to, sn)) * held * t;
			}
			gloss = mid.a * tip.a;
			vec3 run = normalize(d0 + (d - d0) * 2.0 * t);
			vec3 rv = look * run / size;
			vec3 v = (MODELVIEW_MATRIX * vec4(place, 1.0)).xyz;
			vec3 across = normalize(cross(rv, normalize(v)) + vec3(1e-5));
			float dot_size = 2.0 * -v.z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
			float w = thick * way.a * wider * (in_mirror ? pow(float(mirrored), 0.62) : 1.0) * size * (1.0 - 0.45 * t);
			w = max(w, dot_size * 0.55);
			v += across * side * w * 0.5;
			VERTEX = (v - MODELVIEW_MATRIX[3].xyz) * mat3(MODELVIEW_MATRIX) / (size * size);
			NORMAL = n;
			along = rv;
			skin = nv;
			up_hair = t;
			vec3 a = linear(mid.rgb), b = linear(tip.rgb);
			tint = (a * UV.x + b * UV.y) * (0.86 + 0.28 * tip.a);
			tint *= mix(1.0, 0.52, wetness * 0.9);
			vec3 wn = normalize(mat3(MODEL_MATRIX) * n);
			flake = snow * smoothstep(0.25, 0.8, wn.y + 0.25 * (mid.a - 0.5)) * smoothstep(0.25, 0.8, t) * step(0.25, mid.a);
		}
	}
}

void fragment() {
	vec3 T = normalize(along);
	vec3 S = normalize(skin);
	vec3 white = SNOW_COLOUR;
	ALBEDO = mix(tint, white, flake * 0.85);
	// Its light comes from the side of the hair that is turned here, bent well towards the skin's.
	NORMAL = S;
	ROUGHNESS = 0.7;
	SPECULAR = 0.0;
	float deep = mix(0.30, 1.0, smoothstep(0.0, 0.75, up_hair));
	vec3 n = normalize(mat3(INV_VIEW_MATRIX) * S);
	AO = deep * mix(0.55, 1.0, smoothstep(-0.9, 0.6, n.y));
	EMISSION = ALBEDO * deep * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, n, 1.5);
}

void light() {
	vec3 T = normalize(along);
	vec3 S = normalize(skin);
	float tl = dot(T, LIGHT), tv = dot(T, VIEW);
	float sl = sqrt(max(1.0 - tl * tl, 0.0));
	float nl = dot(S, LIGHT);
	float deep = mix(0.22, 1.0, smoothstep(0.0, 0.8, up_hair));
	float lit = ATTENUATION;
	float wrap = clamp((nl + 0.28) / 1.28, 0.0, 1.0);
	vec3 c = LIGHT_COLOR / PI * lit;
	DIFFUSE_LIGHT += c * deep * wrap * mix(1.0, sl, 0.45) * 1.10;
	// Two highlights that run round the hairs: a pale one from their outside, a wider one that has been through them.
	vec3 H = normalize(LIGHT + VIEW);
	float a1 = dot(normalize(T + S * 0.10), H), a2 = dot(normalize(T - S * 0.16), H);
	float shine = pow(sqrt(max(1.0 - a1 * a1, 0.0)), mix(70.0, 120.0, wetness));
	float glow = pow(sqrt(max(1.0 - a2 * a2, 0.0)), 18.0);
	float front = smoothstep(-0.15, 0.35, nl);
	SPECULAR_LIGHT += c * deep * front * (shine * mix(0.055, 0.02 + 0.22 * gloss * gloss, wetness) + glow * 0.22 * ALBEDO);
	// Against the light the thin edge of the coat lights up.
	float behind = pow(clamp(dot(-LIGHT, VIEW), 0.0, 1.0), 3.0);
	float edge = pow(1.0 - clamp(dot(S, VIEW), 0.0, 1.0), 2.5);
	SPECULAR_LIGHT += c * up_hair * behind * edge * sl * (ALBEDO * 3.2 + 0.16);
}
