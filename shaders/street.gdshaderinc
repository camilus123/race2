// The surfaces of a town: asphalt, pavements, car parks, lawns, gravel, ballast, water. The pieces beside
// the driven road (street.gdshader) and the ground further away (terrain_street.gdshader) share them.

uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ballast_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ballast_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tint_tex : filter_linear_mipmap, repeat_disable;     // how the photo's colour differs from what is usual, 0.5 = not at all
uniform vec4 tint_rect = vec4(0.0, 0.0, 1.0, 1.0);
global uniform vec3 view_origin;
global uniform float wetness;
global uniform float puddles;
global uniform float rain;

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"

const int ROAD = 0, PAINT = 1, PATH = 2, SLAB = 3, GRAVEL = 4, LAWN = 5, ROUGH = 6, FIELD = 7, BALLAST = 8, WATER = 9, KERB = 10, CONCRETE = 11,
	PARK = 12, FOREST = 13, COURT = 14, YELLOW = 15, RED = 16, STEEL = 17, SLEEPER = 18;

struct Surface {
	vec3 colour;
	vec3 bump;       // a normal map's value
	float rough;
	float soft;      // 0 paved, 1 grown: how rain and snow treat it
};

struct Place {
	vec2 at;         // metres in the plane of the surface
	vec2 dx;
	vec2 dy;
	float d;         // metres from the viewer
	float big;       // slow noise, some 60 m
	float mid;       // some 6 m
};

vec3 look(sampler2D t, Place p, float size) {
	return textureGrad(t, p.at / size, p.dx / size, p.dy / size).rgb;
}

Surface surface(int kind, Place p) {
	Surface s;
	s.bump = vec3(0.5, 0.5, 1.0);
	s.rough = 0.88;
	s.soft = 0.0;
	float near = 1.0 - smoothstep(25.0, 90.0, p.d);
	if (kind == ROAD || kind == PATH || kind == PARK || kind == RED || kind == COURT || kind == PAINT || kind == YELLOW) {
		vec3 a = look(asphalt_d, p, 3.1);
		vec3 b = look(asphalt_d, p, 11.7);
		float g = dot(a, vec3(0.333)) * (0.72 + 1.1 * b.g);
		float tone = kind == ROAD ? 0.50 : (kind == PARK ? 0.56 : 0.66);
		s.colour = vec3(g) * vec3(1.0, 0.985, 0.955) * tone * (0.82 + 0.24 * p.big + 0.18 * p.mid);
		// Repairs: patches of another age with a sealed edge.
		if (near > 0.0 && kind != PAINT && kind != YELLOW) {
			vec2 cell = floor(p.at / 23.0);
			float r = hash(cell + 31.0);
			if (r > 0.6) {
				vec2 q = abs(fract(p.at / 23.0) * 23.0 - 5.0 - 13.0 * vec2(hash(cell + 2.0), hash(cell + 4.0))) - vec2(0.5 + 2.0 * hash(cell + 6.0), 0.5 + 2.4 * hash(cell + 8.0));
				float e = max(q.x, q.y);
				s.colour *= mix(1.0, 0.74, (1.0 - smoothstep(-0.03, 0.03, e)) * near);
			}
		}
		if (kind == RED) {
			s.colour *= vec3(1.55, 0.72, 0.60);
		} else if (kind == COURT) {
			s.colour *= vec3(1.35, 0.86, 0.72);
		} else if (kind == PAINT) {
			s.colour = mix(s.colour, vec3(0.70, 0.70, 0.68), 0.62 + 0.3 * smoothstep(0.25, 0.6, p.mid + (g - 0.2)));
		} else if (kind == YELLOW) {
			s.colour = mix(s.colour, vec3(0.74, 0.52, 0.06), 0.8);
		}
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(asphalt_n, p, 3.1), 0.8 * near);
		s.rough = 0.86;
	} else if (kind == SLAB) {
		vec3 a = look(slab_d, p, 2.4);
		s.colour = mix(vec3(dot(a, vec3(0.333))), a, 0.35) * (0.62 + 0.3 * p.big);
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(slab_n, p, 2.4), near);
	} else if (kind == KERB || kind == CONCRETE || kind == SLEEPER) {
		vec3 a = look(concrete_d, p, 2.7);
		s.colour = vec3(dot(a, vec3(0.333))) * (kind == KERB ? vec3(1.02, 1.0, 0.96) * 0.95 : vec3(0.78, 0.765, 0.73));
		s.colour *= 0.85 + 0.3 * p.mid;
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(concrete_n, p, 2.7), 0.6 * near);
	} else if (kind == GRAVEL) {
		s.colour = look(gravel_d, p, 2.2) * vec3(0.44, 0.41, 0.35) * (0.75 + 0.5 * p.mid);
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(gravel_n, p, 2.2), near);
		s.rough = 0.95;
		s.soft = 0.6;
	} else if (kind == BALLAST) {
		s.colour = look(ballast_d, p, 2.0) * vec3(0.52, 0.47, 0.42) * (0.8 + 0.4 * p.mid);
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(ballast_n, p, 2.0), near);
		s.rough = 0.95;
		s.soft = 0.6;
	} else if (kind == WATER) {
		s.colour = vec3(0.016, 0.026, 0.017);
		s.rough = 0.07;
	} else if (kind == STEEL) {
		s.colour = vec3(0.16, 0.13, 0.11);
		s.rough = 0.45;
	} else {
		// What grows. A lawn is even and green, rough grass has dry and bare places.
		vec3 fine;
		vec3 wide;
		if (kind == LAWN) {
			fine = look(lawn_d, p, 2.3);
			wide = look(lawn_d, p, 13.7);
		} else {
			fine = mix(look(rough_d, p, 2.3), look(lawn_d, p, 3.1), 0.55);
			wide = mix(look(rough_d, p, 13.7), look(lawn_d, p, 17.3), 0.55);
		}
		vec3 g = mix(wide, fine * (0.55 + wide * 2.2), 0.75 * near);
		float dry = smoothstep(0.35, 0.75, p.big * 0.7 + p.mid * 0.4);
		if (kind == LAWN) {
			s.colour = g * mix(vec3(0.26, 0.55, 0.36), vec3(0.38, 0.58, 0.38), dry * 0.7);
			float worn = smoothstep(0.70, 0.80, p.mid) * near;
			s.colour = mix(s.colour, vec3(0.12, 0.095, 0.065), worn * 0.35);
		} else if (kind == ROUGH) {
			s.colour = g * mix(vec3(0.26, 0.52, 0.34), vec3(0.38, 0.55, 0.36), dry);
		} else if (kind == FOREST) {
			s.colour = g * vec3(0.19, 0.27, 0.17);
		} else {
			float furrow = 0.5 + 0.5 * sin((p.at.x * 0.8 + p.at.y * 0.6) * 9.0);
			s.colour = mix(vec3(0.135, 0.105, 0.072), g * vec3(0.8, 1.0, 0.5), 0.35 + 0.4 * dry) * mix(1.0, 0.8 + 0.4 * furrow, near);
		}
		s.rough = 0.93;
		s.soft = 1.0;
	}
	return s;
}

// Nobody paves a bank: what the photo shows as bare there is dry grass.
int on_slope(int kind, vec3 up, float mid) {
	return kind == PATH && up.y < 0.94 + 0.06 * (mid - 0.5) ? ROUGH : kind;
}

// The photo's own light and dark, green and brown, laid over the surface.
vec3 toned(vec3 c, vec2 xz, float how_much) {
	vec3 t = textureLod(tint_tex, (xz - tint_rect.xy) / tint_rect.zw, 0.0).rgb * 2.0;
	return c * mix(vec3(1.0), t, how_much);
}

// Rain and snow on it. sheltered: 1 where nothing falls. Gives back how much of a puddle there is.
float weathered(inout Surface s, Place p, vec3 up, float sheltered, bool driven) {
	float out_in = 1.0 - sheltered;
	float damp = smoothstep(0.0, 0.5, wetness) * out_in;
	s.colour *= mix(1.0, mix(0.68, 0.75, s.soft), damp);
	float level = smoothstep(0.985, 0.998, up.y);
	float hollow = fbm(p.at * 0.17 + 11.3) + 0.06 * p.mid;
	float pool = puddles * out_in * level * (1.0 - smoothstep(0.3, 0.9, s.soft));
	float puddle = smoothstep(0.80 - 0.24 * pool, 0.88 - 0.24 * pool, hollow) * pool;
	s.colour = mix(s.colour, s.colour * 0.55 + vec3(0.004, 0.005, 0.006), puddle);
	s.rough = mix(s.rough, mix(0.42, s.rough - 0.08, s.soft), damp);
	s.rough = mix(s.rough, 0.04, puddle);
	s.bump = mix(s.bump, vec3(0.5, 0.5, 1.0), max(damp * 0.35 * (1.0 - s.soft), puddle));
	if (snow > 0.0 && sheltered < 1.0) {
		float rag = clamp(p.mid * 0.6 + noise(p.at * 1.7) * 0.4, 0.0, 1.0);
		float white = snow_on_ground(up.y, rag) * out_in;
		vec3 clean = SNOW_COLOUR * (0.92 + 0.12 * p.big);
		if (driven) {
			// Traffic keeps carriageways grey: slush with bare places.
			float worn = smoothstep(0.35, 0.7, noise(p.at * vec2(0.31, 0.27) + 7.0) * 0.6 + rag * 0.4);
			white *= mix(1.0, 0.45, worn);
			clean *= 0.72;
		}
		if (s.soft > 0.5) {
			s.colour = mix(s.colour, in_winter(s.colour), out_in);
		}
		s.colour = mix(s.colour, clean, white);
		s.rough = mix(s.rough, 0.83, white);
		s.bump = mix(s.bump, vec3(0.5, 0.5, 1.0), white * 0.75);
		puddle *= 1.0 - white;
	}
	return puddle;
}
