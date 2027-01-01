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
uniform sampler2D lawn_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief_tex : filter_linear_mipmap_anisotropic, repeat_enable;     // these two only where a track has a "close_look" block
uniform sampler2D worn_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tint_tex : filter_linear_mipmap, repeat_disable;     // how the photo's colour differs from what is usual, 0.5 = not at all
uniform sampler2D grown_tex : filter_linear_mipmap, repeat_disable;    // what grows: red rough grass, green wood, the rest lawn
uniform vec4 tint_rect = vec4(0.0, 0.0, 1.0, 1.0);
global uniform vec3 view_origin;
global uniform float wetness;
global uniform float puddles;
global uniform float low_light;
global uniform float rain;

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/close_look.gdshaderinc"
global uniform float snow_depth;      // metres of loose snow on the roads, 0 for a dusting

const int ROAD = 0, PAINT = 1, PATH = 2, SLAB = 3, GRAVEL = 4, LAWN = 5, ROUGH = 6, FIELD = 7, BALLAST = 8, WATER = 9, KERB = 10, CONCRETE = 11,
	PARK = 12, FOREST = 13, COURT = 14, YELLOW = 15, RED = 16, STEEL = 17, SLEEPER = 18, YARD = 19, MARK = 20, OLD_KERB = 21, GUTTER = 22,
	OLD_CONCRETE = 23, STONE = 24, TILES = 25, GIRDER = 26, PLATE = 27, BOARD = 28;      // bridges built after photographs

struct Surface {
	vec3 colour;
	vec3 bump;       // a normal map's value
	float rough;
	float soft;      // 0 paved, 1 grown: how rain and snow treat it
	float white;     // how much of it is snow
};

struct Place {
	vec2 at;         // metres in the plane of the surface
	vec2 dx;
	vec2 dy;
	float d;         // metres from the viewer
	float big;       // slow noise, some 60 m
	float mid;       // some 6 m
	float wild;      // 0 lawn, 1 rough grass: only for what grows
	float woods;     // 1 the floor of a wood
	float across;    // only for the bridges' surfaces: -0.45 to 0.45 from one edge of a beam to the other, or tenths of a metre
	float close;     // 1 where it is drawn with all its wear, see close_look.gdshaderinc
};

// Heads of rivets in a row: 1 on one.
float rivets(vec2 at, float every) {
	vec2 q = vec2((fract(at.x / every) - 0.5) * every, at.y);
	return 1.0 - smoothstep(0.012, 0.022, length(q));
}

vec3 look(sampler2D t, Place p, float size) {
	return textureGrad(t, p.at / size, p.dx / size, p.dy / size).rgb;
}

Surface surface(int kind, Place p) {
	Surface s;
	s.bump = vec3(0.5, 0.5, 1.0);
	s.rough = 0.88;
	s.soft = 0.0;
	s.white = 0.0;
	float near = 1.0 - smoothstep(25.0, 90.0, p.d);
	if (kind == ROAD || kind == PATH || kind == YARD || kind == PARK || kind == RED || kind == COURT || kind == PAINT || kind == MARK || kind == YELLOW || kind == GUTTER) {
		vec3 a = look(asphalt_d, p, kind == PATH || kind == RED ? 2.1 : 3.1);
		vec3 b = look(asphalt_d, p, 11.7);
		float g = dot(a, vec3(0.333)) * (0.72 + 1.1 * b.g);
		// Streets and car parks are dark, yards of all ages between, pavements pale: that tells them apart.
		if (kind == PATH) {
			s.colour = vec3(g) * vec3(1.0, 0.975, 0.93) * 0.80 * (0.90 + 0.14 * p.big + 0.10 * p.mid);
		} else if (kind == RED) {
			s.colour = vec3(g) * vec3(0.80, 0.52, 0.44) * (0.86 + 0.16 * p.big + 0.14 * p.mid);
		} else if (kind == YARD) {
			s.colour = vec3(g) * vec3(1.0, 0.98, 0.94) * 0.24 * (0.72 + 0.40 * p.big + 0.32 * p.mid);
		} else if (kind == PARK) {
			// Oil and tyres darken where cars stand.
			float stain = near > 0.0 ? smoothstep(0.55, 0.85, noise(p.at * 0.62 + 5.0)) * near : 0.0;
			s.colour = vec3(g) * vec3(1.0, 0.985, 0.96) * 0.19 * (0.84 + 0.22 * p.big + 0.18 * p.mid) * (1.0 - 0.22 * stain);
		} else if (kind == GUTTER) {
			// Along the kerb nobody drives: sand and dust on the asphalt, in patches, and brown dirt between them.
			float dust = smoothstep(0.30, 0.75, noise(p.at * vec2(0.9, 1.1) + 3.0) * 0.55 + noise(p.at * 4.3) * 0.45);
			s.colour = vec3(g) * mix(vec3(0.19, 0.18, 0.165), vec3(0.52, 0.49, 0.43), dust) * (0.86 + 0.2 * p.big + 0.1 * p.mid);
		} else {
			s.colour = vec3(g) * vec3(1.0, 0.985, 0.955) * (kind == COURT ? 0.47 : 0.20) * (0.82 + 0.24 * p.big + 0.18 * p.mid);
		}
		if (near > 0.0 && (kind == ROAD || kind == YARD || kind == PARK)) {
			// Repairs, here and there: asphalt of another age, lying any way round, its edge worn.
			vec2 cell = floor(p.at / 27.0);
			vec2 in_cell = fract(p.at / 27.0) * 27.0 - 8.0 - 11.0 * vec2(hash(cell + 2.0), hash(cell + 4.0));
			float r = hash(cell + 31.0);
			if (r > 0.7) {
				float turn = r * 41.0;
				vec2 q = vec2(cos(turn) * in_cell.x + sin(turn) * in_cell.y, cos(turn) * in_cell.y - sin(turn) * in_cell.x);
				q = abs(q) - vec2(0.6 + 1.6 * hash(cell + 6.0), 0.6 + 3.2 * hash(cell + 8.0));
				s.colour *= 1.0 - (1.0 - smoothstep(-0.10, 0.10, max(q.x, q.y) + 0.12 * (p.mid - 0.5))) * near * 0.15;
			} else if (r < 0.22) {
				// A manhole's lid.
				float rad = length(in_cell);
				float lid = (1.0 - smoothstep(0.29, 0.33, rad)) * near;
				s.colour = mix(s.colour, vec3(0.035, 0.034, 0.032) * (0.8 + 0.6 * step(0.5, fract(in_cell.x * 8.0)) * step(0.5, fract(in_cell.y * 8.0))), lid);
				s.colour *= 1.0 - 0.45 * near * (1.0 - smoothstep(0.02, 0.05, abs(rad - 0.36)));
			}
		}
		if (kind == COURT) {
			s.colour *= vec3(1.75, 1.12, 0.94);
		} else if (kind == PAINT || kind == MARK) {
			s.colour = mix(s.colour, vec3(0.70, 0.70, 0.68), 0.62 + 0.3 * smoothstep(0.25, 0.6, p.mid + (g - 0.2)));
		} else if (kind == YELLOW) {
			s.colour = mix(s.colour, vec3(0.74, 0.52, 0.06), 0.8);
		}
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(asphalt_n, p, 3.1), (kind == PATH || kind == RED ? 0.5 : 0.8) * near);
		s.rough = 0.86;
	} else if (kind == SLAB) {
		vec3 a = look(slab_d, p, 2.4);
		s.colour = mix(vec3(dot(a, vec3(0.333))), a, 0.35) * (0.62 + 0.3 * p.big);
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(slab_n, p, 2.4), near);
	} else if (kind == OLD_KERB) {
		// Fifty years by the wheels: grey-brown concrete, dark with dirt and here and there green.
		vec3 a = look(concrete_d, p, 2.7);
		float stain = noise(p.at * 1.3 + 9.0) * 0.5 + noise(p.at * 5.1) * 0.5;
		s.colour = vec3(dot(a, vec3(0.333))) * mix(vec3(0.70, 0.67, 0.61), vec3(0.34, 0.31, 0.26), smoothstep(0.35, 0.75, stain));
		s.colour = mix(s.colour, s.colour * vec3(0.72, 0.86, 0.50), smoothstep(0.55, 0.80, noise(p.at * 0.7 + 21.0)) * 0.7);
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(concrete_n, p, 2.7), 0.9 * near);
	} else if (kind == KERB || kind == CONCRETE || kind == SLEEPER) {
		vec3 a = look(concrete_d, p, 2.7);
		s.colour = vec3(dot(a, vec3(0.333))) * (kind == KERB ? vec3(1.02, 1.0, 0.96) * 0.95 : vec3(0.78, 0.765, 0.73));
		s.colour *= 0.85 + 0.3 * p.mid;
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(concrete_n, p, 2.7), 0.6 * near);
	} else if (kind == OLD_CONCRETE || kind == TILES) {
		// Concrete that has stood in the exhaust for fifty years: dark, streaked by water, with the marks of its boards.
		float g = dot(look(concrete_d, p, 2.7), vec3(0.333));
		float run = noise(vec2(p.at.x * 2.6, p.at.y * 0.22)) * 0.6 + noise(vec2(p.at.x * 7.0, p.at.y * 0.4)) * 0.4;
		float grime = noise(p.at * 0.55 + 3.0) * 0.6 + noise(p.at * 2.3) * 0.4;
		s.colour = vec3(g) * (kind == TILES ? vec3(0.80, 0.76, 0.69) : vec3(0.52, 0.485, 0.43)) * (0.66 + 0.36 * p.mid);
		float streaks = abs(p.across) > 0.001 ? run : grime;             // water runs down what stands, not along a ceiling
		s.colour *= mix(1.0, kind == TILES ? 0.72 : 0.60, smoothstep(0.42, 0.72, kind == TILES ? grime : streaks));
		if (kind == TILES) {
			// Slabs in rows along the road, "across" says how far from its edge.
			float up = p.across * 10.0 / 0.52;
			float row = floor(up);
			float on = p.at.y / 1.04 + 0.5 * mod(row, 2.0);
			vec2 edge = abs(vec2(fract(up), fract(on)) - 0.5);
			float wide = clamp(p.d * 0.0012, 0.0, 0.1);
			float joint = max(smoothstep(0.46 - wide, 0.485, edge.x), smoothstep(0.475 - wide * 0.5, 0.49, edge.y));
			s.colour *= (0.84 + 0.30 * hash(vec2(row, floor(on)))) * (1.0 - 0.6 * joint * (1.0 - smoothstep(20.0, 70.0, p.d)));
		} else {
			float board = abs(fract(p.at.y / 0.24) - 0.5);
			s.colour *= 1.0 - 0.16 * smoothstep(0.44, 0.49, board) * near;
		}
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(concrete_n, p, 2.7), 0.8 * near);
		s.rough = 0.92;
	} else if (kind == STONE) {
		// Courses of old stone, brick above them, soot under the roof. "across" is the height above the road.
		float up = p.across * 10.0;
		bool brick = up > 3.05;
		vec2 size = brick ? vec2(0.26, 0.077) : vec2(0.92, 0.41);
		float row = floor(up / size.y);
		float on = p.at.x / size.x + (brick ? 0.5 * mod(row, 2.0) : hash(vec2(row, 3.0)) * 0.9);
		vec2 cell = vec2(floor(on), row);
		vec2 edge = (0.5 - abs(vec2(fract(on), fract(up / size.y)) - 0.5)) * size;       // metres from the joint
		float fade = 1.0 - smoothstep(brick ? 6.0 : 22.0, brick ? 22.0 : 75.0, p.d);
		float joint = (1.0 - smoothstep(0.006, brick ? 0.014 : 0.030, min(edge.x, edge.y))) * fade;
		float g = dot(look(concrete_d, p, 1.6), vec3(0.333));
		float age = hash(cell + 17.0);
		vec3 block = brick ? mix(vec3(0.150, 0.096, 0.066), vec3(0.215, 0.140, 0.096), age) : mix(vec3(0.185, 0.148, 0.106), vec3(0.265, 0.215, 0.158), age);
		s.colour = mix(brick ? vec3(0.182, 0.118, 0.081) : vec3(0.225, 0.181, 0.132), block, fade) * (0.55 + 1.1 * g);
		s.colour = mix(s.colour, vec3(0.080, 0.070, 0.056), joint * 0.6);
		float run = noise(vec2(p.at.x * 1.7, up * 0.18)) * 0.65 + noise(vec2(p.at.x * 6.0, up * 0.5)) * 0.35;
		s.colour *= mix(1.0, 0.45, smoothstep(0.45, 0.75, run));
		s.colour *= mix(1.0, 0.62, smoothstep(2.6, 4.4, up)) * mix(0.60, 1.0, smoothstep(0.0, 0.9, up + 0.4 * p.mid));
		s.bump = mix(vec3(0.5, 0.5, 1.0), look(concrete_n, p, 1.6), near);
		s.rough = 0.9;
	} else if (kind == GIRDER || kind == PLATE) {
		// Riveted steel: brown-black girders, a railing of plates in old grey paint. Rust comes through both.
		float rust = noise(p.at * 1.3 + 9.0) * 0.5 + noise(p.at * 5.1) * 0.5;
		float up = p.across * (kind == PLATE ? 1.2 : 0.85);            // metres from the middle, about
		float end = kind == PLATE ? 0.49 : 0.33;
		if (kind == PLATE) {
			float run = noise(vec2(p.at.x * 4.0, p.at.y * 0.6));
			s.colour = mix(vec3(0.30, 0.31, 0.30) * (0.8 + 0.3 * p.mid), vec3(0.15, 0.085, 0.05), smoothstep(0.60, 0.85, rust * 0.6 + run * 0.4) * 0.8);
			float seam = (fract(p.at.x / 1.4) - 0.5) * 1.4;
			s.colour *= 1.0 - 0.45 * (1.0 - smoothstep(0.01, 0.03, abs(abs(seam) - 0.07))) * near;
			s.colour *= 1.0 + 0.45 * near * max(rivets(vec2(p.at.y, seam), 0.11), rivets(vec2(p.at.x, abs(up) - 0.44), 0.11));
		} else {
			s.colour = mix(vec3(0.058, 0.047, 0.038), vec3(0.088, 0.054, 0.034), smoothstep(0.35, 0.80, rust)) * (0.8 + 0.4 * p.mid);
			if (abs(p.across) > 0.001) {
				s.colour *= 1.0 - 0.35 * smoothstep(end - 0.07, end - 0.06, abs(up)) * near;       // the angles along its edges
				s.colour *= 1.0 + 0.8 * near * rivets(vec2(p.at.x, abs(up) - end + 0.03), 0.13);
			}
		}
		s.rough = 0.62;
	} else if (kind == BOARD) {
		s.colour = fract(p.at.x / 0.62) < 0.5 ? vec3(0.50, 0.035, 0.03) : vec3(0.68, 0.68, 0.66);
		s.colour *= 0.75 + 0.25 * p.mid;
		s.rough = 0.5;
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
		// What grows. A lawn is even and green, rough grass has dry and bare places, a wood's floor is dark. How much
		// there is of each comes softly from a map, frayed a little: nature draws no lines.
		vec3 fine = look(lawn_d, p, 2.3);
		vec3 wide = look(lawn_d, p, 13.7);
		float wild = 1.0;
		float woods = 0.0;
		if (kind != FIELD) {
			float fray = (p.mid - 0.5) * 0.7 + (p.big - 0.5) * 0.3;
			wild = smoothstep(0.2, 0.8, p.wild + fray);
			woods = smoothstep(0.2, 0.9, p.woods + fray);
		}
		if (wild + woods > 0.01) {
			float w = max(wild, woods) * 0.45;
			fine = mix(fine, look(rough_d, p, 2.3), w);
			wide = mix(wide, look(rough_d, p, 13.7), w);
		}
		vec3 g = mix(wide, fine * (0.55 + wide * 2.2), 0.75 * near);
		float dry = smoothstep(0.35, 0.75, p.big * 0.7 + p.mid * 0.4);
		if (kind == FIELD) {
			float furrow = 0.5 + 0.5 * sin((p.at.x * 0.8 + p.at.y * 0.6) * 9.0);
			s.colour = mix(vec3(0.135, 0.105, 0.072), g * vec3(0.8, 1.0, 0.5), 0.35 + 0.4 * dry) * mix(1.0, 0.8 + 0.4 * furrow, near);
		} else {
			vec3 lawn = g * mix(vec3(0.26, 0.55, 0.36), vec3(0.38, 0.58, 0.38), dry * 0.7);
			float worn = smoothstep(0.70, 0.80, p.mid) * near;
			lawn = mix(lawn, vec3(0.12, 0.095, 0.065), worn * 0.35);
			vec3 rank = g * mix(vec3(0.26, 0.52, 0.34), vec3(0.38, 0.55, 0.36), dry);
			s.colour = mix(mix(lawn, rank, wild), g * vec3(0.24, 0.36, 0.22), woods);
		}
		s.rough = 0.93;
		s.soft = 1.0;
		if (p.close > 0.0) {
			s.bump = mix(s.bump, look(lawn_n, p, 1.7), 0.9 * near * p.close);
			s.colour *= 1.0 + (look(relief_tex, p, 5.3).z - 0.5) * 0.45 * near * p.close;
		}
	}
	if (p.close > 0.0 && near > 0.0 && s.soft < 0.5 && kind != WATER && kind != STEEL) {
		// Wear: slow bumps, blotches, chewing gum and oil, cracks in the old asphalt, slabs that have settled apart.
		float how = p.close * near;
		vec3 r = look(relief_tex, p, 8.0);
		vec4 w = textureGrad(worn_tex, p.at / 12.0, p.dx / 12.0, p.dy / 12.0);
		vec4 w2 = textureGrad(worn_tex, p.at.yx / 5.1, p.dx.yx / 5.1, p.dy.yx / 5.1);
		float ground = kind == CONCRETE || kind >= OLD_CONCRETE ? 0.0 : 1.0;          // walls and the undersides of bridges: nobody parks or walks there
		bool walked = kind == PATH || kind == SLAB || kind == RED || kind == KERB;
		vec3 c = s.colour * (0.84 + 0.32 * w.g);
		c *= 1.0 - (walked ? 0.24 : 0.36) * ground * max(w.r, w2.r * 0.7);
		c *= 1.0 - (walked ? 0.40 : 0.55) * ground * w.b * smoothstep(0.40, 0.65, p.mid);
		if (walked) {
			vec2 gum = floor(p.at * 4.0);
			vec2 in_gum = fract(p.at * 4.0) - 0.5 - 0.6 * (vec2(hash(gum + 5.0), hash(gum + 9.0)) - 0.5);
			c *= 1.0 - 0.38 * step(0.80, hash(gum)) * (1.0 - smoothstep(0.06, 0.11, length(in_gum)));
		}
		if (kind == SLAB) {
			vec2 one = floor(p.at / 0.6);
			c *= 0.88 + 0.24 * hash(one + 71.0);
			s.bump.xy += (vec2(hash(one + 13.0), hash(one + 29.0)) - 0.5) * 0.07 * how;
		}
		s.colour = mix(s.colour, c, how);
		s.bump.xy += (r.xy - 0.5) * (kind == CONCRETE ? 0.4 : walked ? 1.2 : 2.2) * how * (1.0 - 0.80 * low_light);      // calmer in the light of headlamps, as on the driven road
	}
	return s;
}

bool grows(int kind) {
	return kind == LAWN || kind == ROUGH || kind == FOREST;
}

void what_grows(inout Place p, vec2 xz) {
	vec2 g = textureLod(grown_tex, (xz - tint_rect.xy) / tint_rect.zw, 0.0).rg;
	p.wild = g.r;
	p.woods = g.g;
}

// Nobody paves a bank: what the photo shows as bare there is dry grass.
int on_slope(int kind, vec3 up, float mid) {
	if (kind == BALLAST) {
		return up.y < 0.82 ? CONCRETE : BALLAST;      // the slope under a railway bridge is paved
	}
	if (kind == PATH || kind == RED) {
		return up.y < 0.80 ? ROUGH : kind;           // laid along a bank it leans a little, and its edge stays straight
	}
	return (kind == YARD || kind == SLAB || kind == PARK || kind == COURT) && up.y < 0.94 + 0.06 * (mid - 0.5) ? ROUGH : kind;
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
		float white = snow_on_ground(up.y, rag) * out_in * smoothstep(0.15, 0.45, up.y);       // none on what is as steep as a wall
		vec3 clean = SNOW_COLOUR * (0.92 + 0.12 * p.big);
		float leans = 1.0 - up.y;
		float bank = driven ? 0.0 : smoothstep(0.05, 0.14, leans);
		if (bank > 0.0) {
			// On a bank snow holds or slides off whole: its edge is sharp and ragged, never a veil. Grass holds it on steeper
			// ground than concrete does. Far off the edge is as wide as a pixel, or it would glitter.
			float torn = p.mid * 0.30 + noise(p.at * 0.9 + 3.1) * 0.25 + noise(p.at * 3.7) * 0.25 + noise(p.at * 11.0) * 0.20;
			float holds = snow * 1.3 - torn * 0.55 - mix(smoothstep(0.16, 0.42, leans), smoothstep(0.30, 0.62, leans), s.soft) * 1.35;
			float blur = 0.03 + clamp((length(p.dx) + length(p.dy)) * 0.6, 0.0, 0.22);
			white = mix(white, out_in * smoothstep(0.10 - blur, 0.10 + blur, holds), bank);
			clean *= 1.0 - 0.16 * bank * (1.0 - smoothstep(0.10, 0.30, holds));       // thin at its edge
		}
		if (driven) {
			// Trodden here and there by the traffic, and otherwise the snow of the driven road, see snow_on_road().
			float buried = smoothstep(0.06, 0.12, snow_depth);
			float ragged = noise(p.at * 0.42 + 5.7) * 0.6 + noise(p.at * 1.9) * 0.4;
			// Thin snow is worn through in small spots only, so that no bare field ends at the driven road's edge.
			float wide_spots = noise(p.at * vec2(0.31, 0.27) + 7.0);
			float worn = mix(wide_spots * 0.25 + noise(p.at * 1.9) * 0.35 + noise(p.at * 7.0) * 0.4, wide_spots * 0.6 + noise(p.at * 1.3) * 0.25 + noise(p.at * 6.0) * 0.15, buried);
			float sunk = smoothstep(mix(0.62, 0.40, buried), mix(0.80, 0.70, buried), worn) * 0.85;
			white = out_in * smoothstep(0.0, 0.25, snow * 1.3 * out_in - ragged * mix(0.68, 0.40, buried) - sunk * mix(1.05, 0.72, smoothstep(0.02, 0.12, snow_depth)));
			clean = SNOW_COLOUR * mix(mix(0.84, 0.95, buried) * (0.94 + 0.12 * ragged), mix(0.62, 0.85, buried) * (mix(0.86, 0.90, buried) + mix(0.24, 0.16, buried) * ragged), smoothstep(0.15, 0.7, sunk));
		}
		if (s.soft > 0.5) {
			s.colour = mix(s.colour, in_winter(s.colour), out_in);
		}
		s.colour = mix(s.colour, clean, white);
		s.rough = mix(s.rough, 0.83, white);
		s.bump = mix(s.bump, vec3(0.5, 0.5, 1.0), white * 0.75);
		float lumps = driven ? white * (1.0 - smoothstep(0.02, 0.07, length(p.dx) + length(p.dy))) : 0.0;
		if (lumps > 0.0) {
			// The same small lumps as in the snow of the driven road.
			float here = noise(p.at * 13.0);
			s.bump.xy += vec2(here - noise((p.at + vec2(0.03, 0.0)) * 13.0), noise((p.at + vec2(0.0, 0.03)) * 13.0) - here) * 0.28 * lumps;
		}
		puddle *= 1.0 - white;
		s.white = white;
	}
	return puddle;
}
