shader_type spatial;
// The ground of a town track beyond the finely cut pieces: a map names the surface of every 2 m, the photo's
// tint colours it. Towards swap_radius the near ground bends over to the shape of the coarse far one.
#include "res://shaders/street.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
#include "res://shaders/far_height.gdshaderinc"

uniform float swap_radius = 980.0;
uniform bool is_far = false;
uniform sampler2D far_height : filter_nearest, repeat_disable;
uniform bool has_far = false;
uniform vec4 far_grid = vec4(0.0, 0.0, 20.0, 0.0);
uniform sampler2D kind_tex : filter_nearest, repeat_disable;
uniform vec4 kind_rect = vec4(0.0, 0.0, 1.0, 1.0);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = NORMAL;
	if (!is_far && has_far) {
		float m = far_share(distance(w.xz, view_origin.xz), swap_radius);
		if (m > 0.0) {
			vec4 there = far_ground(far_height, far_grid, w.xz);
			VERTEX.y += (there.w - w.y - UV.y) * m;
			n = normalize(mix(n, there.xyz, m));
			w.y += (there.w - w.y - UV.y) * m;
			NORMAL = n;
		}
	}
	wpos = w;
	wnrm = n;
}

void fragment() {
	float d = distance(wpos.xz, view_origin.xz);
	if (is_far ? d < swap_radius - 14.0 : d > swap_radius) {
		discard;
	}
	vec3 N = normalize(wnrm);
	Place p;
	p.at = wpos.xz;
	p.dx = dFdx(p.at);
	p.dy = dFdy(p.at);
	p.d = d;
	p.close = close_at(wpos.xz);
	p.big = fbm2(wpos.xz * 0.017);
	p.mid = fbm(wpos.xz * 0.16);
	vec2 at = (wpos.xz - kind_rect.xy) / kind_rect.zw;
	bool mapped = all(greaterThan(at, vec2(0.0))) && all(lessThan(at, vec2(1.0)));
	int first = ROUGH;
	int second = ROUGH;
	float share = 0.0;
	if (mapped) {
		// The four nearest places vote, each by how near it is; a little noise frays the edges between them.
		vec2 size = vec2(textureSize(kind_tex, 0));
		vec2 q = at * size - 0.5 + (vec2(noise(wpos.xz * 1.9), noise(wpos.xz * 1.9 + 37.0)) - 0.5) * 0.35;
		ivec2 i = ivec2(floor(q));
		vec2 f = fract(q);
		int k[4];
		float w[4];
		for (int j = 0; j < 4; j++) {
			ivec2 o = ivec2(j & 1, j >> 1);
			k[j] = int(texelFetch(kind_tex, clamp(i + o, ivec2(0), ivec2(size) - 1), 0).r * 255.0 + 0.5);
			k[j] = grows(k[j]) ? ROUGH : k[j];       // which of them, the softer map tells
			w[j] = (o.x == 1 ? f.x : 1.0 - f.x) * (o.y == 1 ? f.y : 1.0 - f.y);
		}
		float best = -1.0;
		float next = 0.0;
		for (int j = 0; j < 4; j++) {
			float sum = 0.0;
			for (int o = 0; o < 4; o++) {
				sum += k[o] == k[j] ? w[o] : 0.0;
			}
			if (sum > best && k[j] != first || best < 0.0) {
				if (best > 0.0) {
					second = first;
					next = best;
				}
				best = sum;
				first = k[j];
			} else if (k[j] != first && sum > next) {
				next = sum;
				second = k[j];
			}
		}
		float soft = 0.10 + clamp(length(p.dx) + length(p.dy), 0.0, 4.0) * 0.20;
		share = next > 0.0 ? 0.5 - 0.5 * smoothstep(0.0, soft, best - next) : 0.0;
	}
	float woods = 0.0;
	if (!mapped || is_far) {
		// Out in the hills: woods on the slopes, fields and villages on the plain.
		woods = smoothstep(0.10, 0.28, (1.0 - N.y) * 2.5 + smoothstep(330.0, 420.0, wpos.y) * 0.4 + (fbm2(wpos.xz * 0.0031) - 0.5) * 0.45);
	}
	first = on_slope(first, N, p.mid);
	second = on_slope(second, N, p.mid);
	p.wild = 1.0;
	p.woods = 0.0;
	if (mapped && (grows(first) || grows(second))) {
		what_grows(p, wpos.xz);
	}
	Surface s = surface(first, p);
	if (share > 0.01 && second != first) {
		Surface t = surface(second, p);
		s.colour = mix(s.colour, t.colour, share);
		s.bump = mix(s.bump, t.bump, share);
		s.rough = mix(s.rough, t.rough, share);
		s.soft = mix(s.soft, t.soft, share);
	}
	if (mapped) {
		s.colour = toned(s.colour, wpos.xz, 0.9);
	} else {
		float field = noise(wpos.xz * 0.006) + 0.4 * noise(wpos.xz * 0.023);
		s.colour *= mix(vec3(0.75, 0.9, 0.7), vec3(1.35, 1.2, 0.95), field * 0.7);
		s.colour = mix(s.colour, vec3(0.018, 0.034, 0.012) * (0.7 + 0.8 * noise(wpos.xz * 0.07)), woods);
	}
	float puddle = weathered(s, p, N, 0.0, first == ROAD || first == PARK);
	vec2 b = s.bump.xy * 2.0 - 1.0;
	N = normalize(N + vec3(b.x, 0.0, -b.y) * 0.8);
	ALBEDO = s.colour;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	ROUGHNESS = s.rough;
	SPECULAR = mix(mix(0.3, 0.05, s.soft), 0.55, puddle);
	EMISSION = s.colour * (s.white > 0.0 ? street_light_on_snow(wpos, N, s.white) : street_light(wpos, normalize(wnrm), 0.0));
}
