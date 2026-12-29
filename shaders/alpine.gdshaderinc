// Ground of a track that ships a map of what grows and lies on it (see "cover" in docs/TRACK_PIPELINE.md).
// Shared by the terrain, near and far, and the road's verge, so all of them agree about every place.
// Each layer's texture only gives structure: its colour is set here, so stone is the pale grey of
// limestone and the meadow an alpine green, whatever the photograph was.

uniform sampler2D cover_near : filter_linear_mipmap, repeat_disable;   // red trees, green scrub, blue bare stone, alpha how loose
uniform sampler2D cover_far : filter_linear_mipmap, repeat_disable;
uniform sampler2D tint_near : filter_linear_mipmap, repeat_disable;    // the land's colour against the usual one, 0.5 = as usual
uniform sampler2D tint_far : filter_linear_mipmap, repeat_disable;
uniform vec4 near_rect = vec4(0.0, 0.0, 1.0, 1.0);                     // corner and size in metres
uniform vec4 far_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;     // four kinds of tiling noise, 0.5 on average
uniform sampler2D road_near_tex : filter_linear, repeat_disable;       // tenths of a metre from the road's edge / 255
uniform sampler2D lean_tex : filter_linear, repeat_disable;           // how far from level the ground lies, 0 to 1, smoothed
uniform bool has_lean = false;
uniform sampler2D meadow_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cliff_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tree_range = 3400.0;     // metres to which single trees are drawn; beyond, forest is painted
uniform float scrub_range = 380.0;

float grey(vec3 c) {
	return dot(c, vec3(0.30, 0.55, 0.15));
}

vec3 bump(vec4 t) {
	return vec3(t.xy * 2.0 - 1.0, 1.0);
}

// Limestone looked at from one side: a wide picture of it for the beds, and near the viewer two finer ones for
// the cracks and the grain. Adds its share w of colour and of the relief.
void cliff_from(vec2 uv, float w, float near_w, inout vec3 colour, inout vec2 relief) {
	vec2 gx = dFdx(uv);
	vec2 gy = dFdy(uv);
	vec3 t = textureGrad(cliff_d, uv / 47.0, gx / 47.0, gy / 47.0).rgb;
	vec2 b = bump(textureGrad(cliff_n, uv / 47.0, gx / 47.0, gy / 47.0)).xy;
	if (near_w > 0.0) {
		vec2 q = uv.yx * vec2(1.0, -1.0) / 2.3 + 0.37;          // turned, so that the two never line up
		vec3 close = textureGrad(cliff_d, uv / 7.3, gx / 7.3, gy / 7.3).rgb;
		float grain = grey(textureGrad(cliff_d, q, gx.yx * vec2(1.0, -1.0) / 2.3, gy.yx * vec2(1.0, -1.0) / 2.3).rgb) * 3.65;
		vec2 bq = bump(textureGrad(cliff_n, q, gx.yx * vec2(1.0, -1.0) / 2.3, gy.yx * vec2(1.0, -1.0) / 2.3)).xy;
		t = mix(t, close * (0.4 + t * 2.1) * (0.45 + 0.55 * grain), near_w);
		b = mix(b, (bump(textureGrad(cliff_n, uv / 7.3, gx / 7.3, gy / 7.3)).xy + vec2(-bq.y, bq.x) * 0.8) * 1.3, near_w);
	}
	colour += t * w;
	relief += b * w;
}

// How far from level the ground lies at a place, on a smooth surface through the map's points (their spacing would
// show as corners in every edge drawn from it otherwise).
float lean_at(vec2 uv) {
	vec2 size = vec2(textureSize(lean_tex, 0));
	vec2 q = uv * size - 0.5;
	vec2 i = floor(q);
	vec2 f = q - i;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
	vec2 w3 = f * f * f / 6.0;
	vec2 a = w0 + w1;
	vec2 b = 1.0 - a;
	vec2 at0 = (i - 0.5 + w1 / a) / size;
	vec2 at1 = (i + 1.5 + w3 / b) / size;
	return (textureLod(lean_tex, at0, 0.0).r * a.x + textureLod(lean_tex, vec2(at1.x, at0.y), 0.0).r * b.x) * a.y
			+ (textureLod(lean_tex, vec2(at0.x, at1.y), 0.0).r * a.x + textureLod(lean_tex, at1, 0.0).r * b.x) * b.y;
}

// p a place in the world, N the ground's normal there, d metres from the viewer. `drawn` 0 to 1: how much what is
// steep is told from N, the shape that is drawn, instead of from the map of it.
#include "res://shaders/snow.gdshaderinc"

void alpine_ground(vec3 p, vec3 N, float d, float drawn, out vec3 colour, out vec3 normal, out float rough, out float stone) {
	vec2 dx = dFdx(p.xz);
	vec2 dy = dFdy(p.xz);
	vec2 nuv = (p.xz - near_rect.xy) / near_rect.zw;
	bool inside = all(greaterThan(nuv, vec2(0.002))) && all(lessThan(nuv, vec2(0.998)));
	vec4 broad = texture(noise_tex, p.xz / 610.0);
	vec4 mid = texture(noise_tex, p.xz / 97.0 + 0.37);
	float near_w = 1.0 - smoothstep(25.0, 130.0, d);
	// What is steep is looked at from the side it faces, or everything on it would be drawn out into streaks.
	// The change from one side to the other wanders about, so that it does not show as a line.
	float upright = 1.0 - smoothstep(0.62, 0.82, abs(N.y) + (mid.w - 0.5) * 0.10);
	bool east = abs(N.x) > abs(N.z) * (0.75 + 0.5 * mid.x);
	if (upright > 0.0) {
		// N is smoothed over the points around. Where the face itself looks quite another way, on a drop as steep
		// as a wall, the picture would still be drawn out.
		vec2 face = abs(cross(dFdx(p), dFdy(p)).xz);
		east = east ? face.x > face.y * 0.3 : face.x * 0.3 > face.y;
	}
	vec4 fine = vec4(0.5);
	if (near_w > 0.0) {
		// Turf and rock are told apart with this, so it runs on without a jump from one side to the next.
		fine = textureGrad(noise_tex, p.xz / 13.0 + 0.71, dx / 13.0, dy / 13.0);
		if (upright > 0.0) {
			vec4 from_east = textureGrad(noise_tex, p.zy / 13.0 + 0.71, dFdx(p.zy) / 13.0, dFdy(p.zy) / 13.0);
			vec4 from_south = textureGrad(noise_tex, p.xy / 13.0 + 0.71, dFdx(p.xy) / 13.0, dFdy(p.xy) / 13.0);
			float south = N.z * N.z / (N.x * N.x + N.z * N.z + 1e-5);
			fine = mix(fine, mix(from_east, from_south, smoothstep(0.3, 0.7, south)), upright);
		}
	}

	// The map has a pixel every few metres. Looking it up a little off, by noise, frays its edges.
	vec2 fray = (mid.xy - 0.5) * 7.0 + (fine.xy - 0.5) * 2.5;
	vec4 cover;
	vec3 tint;
	if (inside) {
		cover = texture(cover_near, nuv + fray / near_rect.zw);
		tint = texture(tint_near, nuv).rgb;
	} else {
		vec2 fuv = (p.xz - far_rect.xy) / far_rect.zw;
		cover = texture(cover_far, fuv + fray * 2.0 / far_rect.zw);
		tint = texture(tint_far, fuv).rgb;
	}
	tint = mix(vec3(1.0), tint * 2.0, 0.75);
	float gap = inside ? texture(road_near_tex, nuv).r * 25.5 : 25.5;       // metres from the road's edge
	float beside = 1.0 - smoothstep(1.5, 6.5, gap);
	beside = smoothstep(0.25, 0.75, beside + (mid.z - 0.5) * 0.9 + (fine.z - 0.5) * 0.5);
	float trees = cover.r * (1.0 - 0.55 * beside);
	float scrub = cover.g;
	float slope = 1.0 - N.y;
	if (has_lean && inside && drawn < 1.0) {
		slope = mix(lean_at(nuv), slope, drawn);
	}
	// Nothing grows on ground this steep: it is rock, whatever the map says.
	float steep = smoothstep(0.27, 0.42, slope + (mid.y - 0.5) * 0.22 + (fine.y - 0.5) * 0.30 + (fine.w - 0.5) * 0.12);
	float bare = clamp(cover.b * (1.0 - 0.8 * beside), 0.0, 1.0);
	bare = smoothstep(0.22, 0.62, bare + (mid.w - 0.5) * 0.45 + (fine.w - 0.5) * 0.35);
	float loose = clamp(cover.a * 1.2 - 0.1, 0.0, 1.0) * (1.0 - smoothstep(0.20, 0.30, slope + (fine.x - 0.5) * 0.06));
	bare = max(bare, steep);
	loose *= 1.0 - steep;
	stone = bare;

	colour = vec3(0.0);
	normal = vec3(0.0);

	// --- What grows: meadow, forest floor, and from far away the plants themselves.
	float sod = 1.0;              // how high the grass stands here, about 1
	vec3 turf = vec3(0.060, 0.080, 0.024);
	if (bare < 0.99 || near_w > 0.0) {
		// Seen from above, or from the side where a bank is too steep for that.
		vec2 uv = p.xz;
		vec2 gx = dx;
		vec2 gy = dy;
		if (upright > fine.x * 0.6 + 0.2) {
			uv = east ? p.zy : p.xy;
			gx = east ? dFdx(p.zy) : dFdx(p.xy);
			gy = east ? dFdy(p.zy) : dFdy(p.xy);
		}
		float a = grey(textureGrad(meadow_d, uv / 14.7 + 0.3, gx / 14.7, gy / 14.7).rgb) * 4.0;
		if (near_w > 0.0) {
			vec3 blade = textureGrad(meadow_d, uv / 1.9, gx / 1.9, gy / 1.9).rgb;
			a = mix(a, grey(blade) * 4.0 * (0.6 + 0.4 * a), near_w);
		}
		sod = clamp(a, 0.3, 1.8);
		float dry = clamp((broad.x - 0.5) * 2.2 + (mid.z - 0.5) * 1.6 + 0.38 + (p.y - 1250.0) * 0.0004, 0.0, 1.0);
		vec3 meadow = mix(vec3(0.046, 0.082, 0.018), vec3(0.098, 0.106, 0.034), dry) * clamp(pow(a, 1.0 + 0.9 * near_w), 0.25, 2.2);
		meadow *= 0.75 + 0.5 * mid.x;
		vec3 plants = meadow;
		turf = mix(turf, meadow, near_w);
		float under = clamp(trees * 1.5 + scrub * 0.6, 0.0, 1.0);
		under = smoothstep(0.25, 0.75, under + (mid.x - 0.5) * 0.5 + (fine.z - 0.5) * 0.4);
		if (under > 0.01) {
			float f = grey(textureGrad(floor_d, uv / 3.1, gx / 3.1, gy / 3.1).rgb) * 4.6;
			// Needles and old leaves, moss in between.
			vec3 litter = mix(vec3(0.070, 0.050, 0.028), vec3(0.040, 0.056, 0.016), smoothstep(0.42, 0.62, mid.y + (fine.w - 0.5) * 0.3));
			plants = mix(plants, litter * clamp(f * f, 0.2, 2.4), under);
		}
		// Between single trees far off one sees the undergrowth and the shade, not the needles on the ground.
		float forest = trees * (inside ? max(smoothstep(tree_range * 0.72, tree_range, d), 0.8 * smoothstep(90.0, 260.0, d)) : 1.0);
		float bushes = scrub * smoothstep(scrub_range * 0.55, scrub_range, d);
		normal = N;
		if (forest + bushes > 0.02) {
			// Crowns a few metres across, dark in between, lit from the side like the real ones.
			vec2 q = p.xz / 260.0;
			float e = 0.006;
			float c0 = texture(noise_tex, q).w;
			vec2 lean = vec2(texture(noise_tex, q + vec2(e, 0.0)).w - c0, texture(noise_tex, q + vec2(0.0, e)).w - c0);
			float w = clamp(forest + bushes, 0.0, 1.0);
			vec3 needles = mix(vec3(0.030, 0.048, 0.018), vec3(0.052, 0.074, 0.024), clamp(broad.y * 1.6 - 0.3 + (mid.x - 0.5), 0.0, 1.0));
			vec3 pine = vec3(0.045, 0.072, 0.020);
			vec3 crown = mix(needles, pine, bushes / max(forest + bushes, 0.001)) * (0.35 + 1.3 * c0);
			float cover_w = smoothstep(0.15, 0.55, w + (c0 - 0.5) * 0.7);
			plants = mix(plants, crown, cover_w);
			normal = normalize(N - vec3(lean.x, 0.0, lean.y) * 2.5 * cover_w);
		} else if (near_w > 0.0) {
			normal = normalize(N + vec3(fine.x - 0.5, 0.0, fine.y - 0.5) * 0.5 * near_w);
		}
		colour = plants;
	}
	rough = 0.93;

	// --- Loose stone: scree fans, gravel beds, the edges of paths.
	float high = 1.0;             // how far the stone stands out here, about 1
	if (bare > 0.01) {
		vec3 rock = vec3(0.0);
		vec3 n_rock = N;
		if (loose > 0.01) {
			float s1 = grey(texture(scree_d, p.xz / 23.0 + 0.4).rgb) * 4.2;
			float s = s1;
			vec3 sn = vec3(0.0, 0.0, 1.0);
			if (near_w > 0.0) {
				s = mix(s1, grey(textureGrad(scree_d, p.xz / 2.6, dx / 2.6, dy / 2.6).rgb) * 4.2 * (0.75 + 0.25 * s1), near_w);
				sn = mix(sn, bump(textureGrad(scree_n, p.xz / 2.6, dx / 2.6, dy / 2.6)), near_w);
			}
			// Coarse and fine stone run down a fan in long tongues; old ones have gone grey.
			vec3 c = mix(vec3(0.34, 0.33, 0.31), vec3(0.23, 0.224, 0.21), smoothstep(0.35, 0.7, mid.x));
			rock = c * clamp(s * s * 0.8 + 0.15, 0.1, 2.0) * (0.8 + 0.4 * broad.z);
			n_rock = vec3(sn.x + N.x, sn.z * N.y, -sn.y + N.z);
			high = s;
		}
		// --- Solid limestone, from the two sides: thick beds, dark streaks where water runs, rust here and there.
		if (loose < 0.99) {
			// From above too: on a slope half way to level the sides alone would draw it out into streaks.
			vec3 bw = pow(abs(N), vec3(5.0));
			bw /= bw.x + bw.y + bw.z;
			bw = max(bw - 0.08, 0.0);
			bw /= bw.x + bw.y + bw.z;
			vec3 r = vec3(0.0);
			vec3 nr = N;
			if (bw.z > 0.0) {
				vec2 b = vec2(0.0);
				cliff_from(vec2(p.x, -p.y), bw.z, near_w, r, b);
				nr += vec3(b.x, b.y, 0.0);
			}
			if (bw.x > 0.0) {
				vec2 b = vec2(0.0);
				cliff_from(vec2(p.z, -p.y), bw.x, near_w, r, b);
				nr += vec3(0.0, b.y, b.x);
			}
			if (bw.y > 0.0) {
				vec2 b = vec2(0.0);
				cliff_from(p.xz + 3.1, bw.y, near_w, r, b);
				nr += vec3(b.x, 0.0, -b.y);
			}
			float g = grey(r) * 3.65;
			vec3 c = mix(vec3(g), r / vec3(0.301, 0.272, 0.237), 0.35) * vec3(0.265, 0.260, 0.250);
			// Beds dip a little to the south, as they do in these mountains, and are not all as hard.
			float bed = p.y + p.z * 0.12 - p.x * 0.05 + (broad.x - 0.5) * 60.0;
			float layer = texture(noise_tex, vec2(bed / 71.0, (p.x + p.z) / 1900.0)).x;
			float ledge = texture(noise_tex, vec2(bed / 29.0, (p.x - p.z) / 700.0)).y;
			c *= 0.62 + 0.72 * layer;
			c *= 1.0 - 0.32 * smoothstep(0.50, 0.80, ledge) * (1.0 - smoothstep(500.0, 2500.0, d));
			float run = texture(noise_tex, vec2((p.x * 0.8 + p.z * 0.7) / 53.0, p.y / 420.0)).z;
			c *= 1.0 - 0.45 * smoothstep(0.55, 0.75, run);
			c = mix(c, c * vec3(1.16, 1.0, 0.80), smoothstep(0.60, 0.80, mid.w) * 0.6);
			// Grass holds on to every ledge that is not quite upright.
			float tuft = smoothstep(0.44, 0.56, mid.y + (fine.x - 0.5) * 0.5) * smoothstep(0.45, 0.72, 1.0 - slope) * (1.0 - smoothstep(1750.0, 2150.0, p.y));
			tuft = mix(tuft * 0.8, smoothstep(0.42, 0.56, tuft + (sod - g) * 0.30), near_w);
			c = mix(c, turf, tuft);
			high = g;
			rock = mix(c, rock, loose);
			n_rock = mix(nr, n_rock, loose);
		}
		// Near by one of the two lies on top: stones stand out of the turf, turf fills the cracks between them.
		bare = mix(bare, smoothstep(0.38, 0.62, bare + (high - sod) * 0.30), near_w * step(bare, 0.99));
		colour = mix(colour, rock, bare);
		normal = mix(normal, n_rock, bare);
		rough = mix(rough, 0.86, bare);
	}
	colour *= tint;
	if (snow > 0.0) {
		// Under the trees less of it comes down.
		float white = snow_on_ground(1.0 - slope, clamp(mid.y * 0.6 + fine.w * 0.4 + 0.35 * trees * near_w, 0.0, 1.0));
		colour = mix(in_winter(colour), SNOW_COLOUR * (0.92 + 0.16 * broad.x), white);
		normal = mix(normal, N, white * 0.8);
		rough = mix(rough, 0.85, white);
		stone *= 1.0 - white;
	}
	normal = normalize(mix(N, normalize(normal), mix(0.75, 1.0, near_w)));
}
