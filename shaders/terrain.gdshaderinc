// Coastal terrain: grass and scrub, rock on steep faces, sand at the waterline.
// Textures are mapped in world space at two scales and tinted by large noise so no tiling shows.
// The detailed near terrain is drawn inside swap_radius of the camera and the coarse far terrain outside it.

uniform float swap_radius = 900.0;
uniform bool is_far = false;
uniform float sea_level = 0.0;
global uniform vec3 view_origin;
global uniform float wetness;
uniform sampler2D road_tex : filter_linear, repeat_disable;   // 1 beside the road, 0 away from it
uniform vec4 road_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_road = false;
uniform sampler2D grove_tex : filter_linear, repeat_disable;   // where the tree groves are
uniform vec4 grove_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform bool has_grove = false;

uniform sampler2D grass_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_d : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;
varying vec3 wnrm;
#ifdef BLOCKS
// Level squares whose points take their height from a texture, one line of it for each block, see GroundBlocks.
uniform sampler2D block_heights : filter_nearest, repeat_disable;
uniform sampler2D block_looks : filter_nearest, repeat_disable;   // the normal's east and south parts, how far the coarsest version is lowered, bare soil
uniform int block_side = 33;
uniform float block_step = 0.5;
uniform vec2 melt_0 = vec2(1e6, 2e6);      // metres over which every point of the finest version sinks into the shape of the next one
uniform vec2 melt_1 = vec2(1e6, 2e6);      // and those of the ones after that
uniform vec2 melt_2 = vec2(1e6, 2e6);
varying flat int block_row;
varying vec2 block_spot;                   // the place in the block, in points
const vec2 LOOKS_END = vec2(150.0, 260.0); // metres over which the ground stops being coloured and lit by the finest points and goes by those that are drawn

// What the finest points say of the ground here, whichever version is drawn: grass, earth and rock stay where they are.
vec4 look_here(vec2 spot, int row, int side) {
	spot = clamp(spot, vec2(0.0), vec2(float(side) - 1.001));
	ivec2 q = ivec2(spot);
	vec2 f = spot - vec2(q);
	int k = q.y * side + q.x;
	return mix(mix(texelFetch(block_looks, ivec2(k, row), 0), texelFetch(block_looks, ivec2(k + 1, row), 0), f.x),
			mix(texelFetch(block_looks, ivec2(k + side, row), 0), texelFetch(block_looks, ivec2(k + side + 1, row), 0), f.x), f.y);
}
uniform sampler2D stones_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stones_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D heights_tex : filter_linear_mipmap, repeat_enable;     // how far rock (red) and stony ground (green) stand out
varying float soil;
#endif

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/close_look.gdshaderinc"

vec3 unpack(vec4 t) {
	vec3 n = t.xyz * 2.0 - 1.0;
	n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.05));
	return n;
}

#ifdef BLOCKS
// Follows the eye down into the hollows of a surface: where it really meets it. way: how far the place moves over the
// picture, in repeats, from the highest point down to the deepest.
vec2 sunk(vec2 uv, vec2 way, vec4 which, float lod) {
	const int STEPS = 7;
	float before = 0.0;
	for (int k = 1; k <= STEPS; k++) {
		float deep = float(k) / float(STEPS);
		float gap = deep - (1.0 - dot(textureLod(heights_tex, uv + way * deep, lod), which));
		if (gap >= 0.0) {
			return uv + way * (deep - gap / (gap - before + 1e-4) / float(STEPS));
		}
		before = gap;
	}
	return uv + way;
}
#endif

void vertex() {
#ifdef BLOCKS
	ivec2 q = ivec2(round(VERTEX.xz / block_step)) + (block_side - 1) / 2;
	int block_at = int(INSTANCE_CUSTOM.x + 0.5);
	vec4 look = texelFetch(block_looks, ivec2(q.y * block_side + q.x, block_at), 0);
	vec2 lean = (look.xy * 255.0 - 128.0) / 127.0;
	float up = texelFetch(block_heights, ivec2(q.y * block_side + q.x, block_at), 0).r - UV.x * look.z * 255.0 * 0.05;
	soil = look.w;
	block_row = block_at;
	block_spot = vec2(q);
	int apart = int(UV2.x + 0.5);          // points between two of this version; 0 where the versions do not melt
	if (apart > 0 && apart < 8) {
		float away = distance((MODEL_MATRIX * vec4(VERTEX.x, up, VERTEX.z, 1.0)).xyz, view_origin);
		vec2 melt = apart == 1 ? melt_0 : apart == 2 ? melt_1 : melt_2;
		float part = smoothstep(melt.x, melt.y, away);
		if (part > 0.0) {
			// Where the next version has no point, this one goes to the middle of the edge that is there: the triangles are
			// cut from the north-east corner to the south-west one.
			ivec2 odd = q & ivec2(apart);
			ivec2 one = ivec2(q.x + odd.x, q.y - odd.y);
			ivec2 two = ivec2(q.x - odd.x, q.y + odd.y);
			ivec2 at_one = ivec2(one.y * block_side + one.x, block_at);
			ivec2 at_two = ivec2(two.y * block_side + two.x, block_at);
			vec4 look_there = (texelFetch(block_looks, at_one, 0) + texelFetch(block_looks, at_two, 0)) * 0.5;
			float there = (texelFetch(block_heights, at_one, 0).r + texelFetch(block_heights, at_two, 0).r) * 0.5
					- (apart == 4 ? look_there.z * 255.0 * 0.05 : 0.0);
			up = mix(up, there, part);
			lean = mix(lean, (look_there.xy * 255.0 - 128.0) / 127.0, part);
			soil = mix(soil, look_there.w, part);
		}
	}
	NORMAL = vec3(lean.x, sqrt(max(1.0 - dot(lean, lean), 0.0001)), lean.y);
	VERTEX.y = up - UV.y;
#endif
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Cross-fade between detailed and coarse terrain with a dither pattern over a 120 m band.
	// view_origin is set from script so the shadow pass makes the same choice as the main pass.
	float d = distance(wpos.xz, view_origin.xz);
	float fade = smoothstep(swap_radius - 120.0, swap_radius, d);
	float dither = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	// The two meshes sit at slightly different depths on steep ground, so let them overlap a little
	// (the far one starts earlier); otherwise single pixels of sky show through.
	float fade_far = smoothstep(swap_radius - 160.0, swap_radius - 40.0, d);
	if (is_far ? (fade_far <= 0.0 || fade_far < dither) : (fade > dither)) {
		discard;
	}
	vec3 N = normalize(wnrm);
#ifdef BLOCKS
	float bare_soil = soil;
	float by_finest = 1.0 - smoothstep(LOOKS_END.x, LOOKS_END.y, d);
	if (by_finest > 0.0) {
		vec4 finest = look_here(block_spot, block_row, block_side);
		vec2 lean = (finest.xy * 255.0 - 128.0) / 127.0;
		N = normalize(mix(N, vec3(lean.x, sqrt(max(1.0 - dot(lean, lean), 0.0001)), lean.y), by_finest));
		bare_soil = mix(soil, finest.w, by_finest);
	}
#endif
	float slope = 1.0 - N.y;
	float big;
	float mid;
	float near_w = 1.0 - smoothstep(20.0, 120.0, d);
	float mid_w = 1.0 - smoothstep(250.0, 900.0, d);

	// --- Grass and scrub, seen from above.
	vec2 uv_a = wpos.xz / 3.3;
	vec2 uv_b = wpos.xz / 31.0 + vec2(0.37, 0.11);
	vec3 grass = ground_grass(grass_d, macro_d, wpos.xz, d, big, mid);
	// Slopes facing away from the midday sun stay greener and carry more scrub.
	float shady = clamp(-N.z * 3.0, 0.0, 1.0) * smoothstep(0.04, 0.25, slope);
	grass = mix(grass, grass * vec3(0.58, 0.80, 0.52), shady * 0.55);
	grass = mix(grass, grass * vec3(1.12, 1.0, 0.82), clamp(N.z * 3.0, 0.0, 1.0) * smoothstep(0.04, 0.25, slope) * 0.4);
	// Tree cover painted on far hills where the groves are; real trees take over closer in.
	if (has_grove && d > 450.0) {
		vec2 guv = (wpos.xz - grove_rect.xy) / grove_rect.zw;
		float g = texture(grove_tex, guv).r;
		float forest = smoothstep(0.56, 0.68, g + (mid - 0.5) * 0.22) * (1.0 - smoothstep(0.2, 0.36, slope))
			* smoothstep(8.0, 14.0, wpos.y - sea_level) * smoothstep(450.0, 1000.0, d);
		float clump = noise(wpos.xz * 0.11);
		forest *= smoothstep(0.25, 0.5, clump + forest * 0.35);
		grass = mix(grass, vec3(0.040, 0.060, 0.022) * (0.7 + 0.9 * clump), forest * 0.9);
	}
	vec3 gn = mix(unpack(texture(grass_n, uv_b)), unpack(texture(grass_n, uv_a)), near_w * 0.8);
	vec3 n_top = vec3(gn.x + N.x, abs(gn.z) * N.y, -gn.y + N.z);

	// --- Rock on steep faces, projected from the two sides.
	vec3 bw = abs(N);
	float wx = bw.x / max(bw.x + bw.z, 0.001);
	float h = wpos.y - sea_level;
	float ragged = mid;
	float grain = noise(wpos.xz * 1.7) - 0.5;
	// Near the sea the slopes are bare rock much sooner, so the coast reads as cliffs and bluffs.
	float coastal = 1.0 - smoothstep(8.0, 34.0, h + (big - 0.5) * 16.0);
	// Noise at two sizes breaks the edge of the rock into ragged patches.
	float rock_w = smoothstep(0.23 - 0.07 * coastal, 0.45 - 0.13 * coastal, slope + (mid - 0.5) * 0.14 + (ragged - 0.5) * 0.22 + grain * 0.12 * near_w);
	rock_w = smoothstep(0.3, 0.8, rock_w);
	float sand_w = 1.0 - smoothstep(2.0, 5.5, h + (mid - 0.5) * 3.0 + (ragged - 0.5) * 2.5 * near_w);
	sand_w = smoothstep(0.30, 0.70, sand_w + grain * 0.5 * near_w);
	sand_w *= 1.0 - smoothstep(0.30, 0.55, slope);

	// Beside the road the ground stays grassed like the verge it joins, giving way to rock or
	// sand in ragged tongues a few metres further out.
	if (has_road) {
		float beside = texture(road_tex, (wpos.xz - road_rect.xy) / road_rect.zw + 0.5 / vec2(textureSize(road_tex, 0))).r;
		beside = smoothstep(0.3, 0.7, beside + ((ragged - 0.5) * 2.4 + grain * 0.8) * beside * (1.0 - beside));
		rock_w *= 1.0 - beside;
		sand_w *= 1.0 - beside;
	}

	// Rock and sand are looked up only where there are some: most of the ground has neither. How fast the place changes
	// from pixel to pixel has to be known before.
	vec3 step_x = dFdx(wpos);
	vec3 step_y = dFdy(wpos);
	vec2 dxx = vec2(step_x.z, -step_x.y);
	vec2 dxy = vec2(step_y.z, -step_y.y);
	vec2 dzx = vec2(step_x.x, -step_x.y);
	vec2 dzy = vec2(step_y.x, -step_y.y);
	vec3 rock = vec3(0.0);
	vec3 n_rock = N;
	vec3 sand = vec3(0.0);
	vec3 n_sand = N;
#ifdef BLOCKS
	float close = close_at(wpos.xz);
	float deep_w = close * (1.0 - smoothstep(18.0, 34.0, d));
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 slide = N - to_eye / max(dot(to_eye, N), 0.30);         // how a look moves along the ground on its way one metre down into it
#endif
	if (rock_w > 0.0) {
		// Two fixed scales blended by distance. (Scaling the coordinates themselves by distance smears
		// the texture into rings around the camera.)
		vec2 uvx = vec2(wpos.z, -wpos.y) / 7.0;
		vec2 uvz = vec2(wpos.x, -wpos.y) / 7.0;
		vec2 uvx_f = vec2(wpos.z, -wpos.y) / 29.0 + vec2(0.31, 0.17);
		vec2 uvz_f = vec2(wpos.x, -wpos.y) / 29.0 + vec2(0.31, 0.17);
#ifdef BLOCKS
		if (deep_w > 0.0 && slope > 0.08) {
			if (wx > 0.35) {
				uvx = sunk(uvx, vec2(slide.z, -slide.y) * 0.045 * deep_w, vec4(1.0, 0.0, 0.0, 0.0), clamp(d * 0.12, 0.0, 4.0));
			}
			if (wx < 0.65) {
				uvz = sunk(uvz, vec2(slide.x, -slide.y) * 0.045 * deep_w, vec4(1.0, 0.0, 0.0, 0.0), clamp(d * 0.12, 0.0, 4.0));
			}
		}
#endif
		vec3 rock_far = mix(textureGrad(rock_d, uvz_f, dzx / 29.0, dzy / 29.0).rgb, textureGrad(rock_d, uvx_f, dxx / 29.0, dxy / 29.0).rgb, wx);
		vec3 rx = unpack(textureGrad(rock_n, uvx_f, dxx / 29.0, dxy / 29.0));
		vec3 rz = unpack(textureGrad(rock_n, uvz_f, dzx / 29.0, dzy / 29.0));
		rock = rock_far;
		if (near_w > 0.0) {
			vec3 rock_near = mix(textureGrad(rock_d, uvz, dzx / 7.0, dzy / 7.0).rgb, textureGrad(rock_d, uvx, dxx / 7.0, dxy / 7.0).rgb, wx);
			rock = mix(rock_far, rock_near * (0.55 + rock_far * 1.3), near_w);
			rx = mix(rx, unpack(textureGrad(rock_n, uvx, dxx / 7.0, dxy / 7.0)), near_w);
			rz = mix(rz, unpack(textureGrad(rock_n, uvz, dzx / 7.0, dzy / 7.0)), near_w);
		}
		rock *= mix(vec3(0.62, 0.57, 0.50), vec3(0.98, 0.91, 0.82), mid);
		// Rock faces: layers of harder and softer rock, and streaks where water runs down them.
		if (slope > 0.12 && d < 900.0) {
			float along = (wpos.x + wpos.z) * 0.7;
			float strata = noise(vec2(wpos.y * 1.9 + (mid - 0.5) * 9.0, (wpos.x + wpos.z) * 0.05));
			float streak = noise(vec2(along * 1.3, wpos.y * 0.11));
			float wide_streak = noise(vec2(along * 0.27, wpos.y * 0.04));
			rock *= mix(1.0, 0.55 + 0.8 * strata, 0.8 * mid_w);
			rock *= 1.0 - 0.5 * smoothstep(0.5, 0.8, streak) * near_w - 0.42 * smoothstep(0.5, 0.75, wide_streak) * mid_w;
			rock = mix(rock, rock * vec3(1.18, 1.02, 0.86), smoothstep(0.6, 0.9, 1.0 - wide_streak) * 0.5 * mid_w);
		}
		rock = mix(rock, rock * vec3(0.72, 0.66, 0.60), coastal * 0.6);
		n_rock = mix(vec3(rz.x + N.x, rz.y + N.y, abs(rz.z) * N.z), vec3(abs(rx.z) * N.x, rx.y + N.y, rx.x + N.z), wx);
	}
	if (sand_w > 0.0) {
		// --- Sand along the shore.
		vec2 uv_s = wpos.xz / 9.0;
		sand = textureGrad(sand_d, uv_s, step_x.xz / 9.0, step_y.xz / 9.0).rgb * vec3(1.25, 1.18, 1.02);
		vec3 sn = unpack(textureGrad(sand_n, uv_s, step_x.xz / 9.0, step_y.xz / 9.0));
		n_sand = vec3(sn.x + N.x, abs(sn.z) * N.y, -sn.y + N.z);
	}
#ifdef BLOCKS
	if (close > 0.0) {
		// Bare earth and stones where water runs down, where the bank is steep and in worn places; the grass ends on it in clods.
		bool upright = slope > 0.27;                      // seen from its side, or the stones would be drawn out down the slope
		float patchy = fbm2(wpos.xz * 0.23 + 3.0);
		float bare = clamp(bare_soil + smoothstep(0.62, 0.78, patchy) * 0.70 + smoothstep(0.10, 0.34, slope) * 0.45 * smoothstep(0.40, 0.65, patchy), 0.0, 1.0);
		grass *= 0.80 + 0.42 * noise(wpos.xz * 2.3) * near_w + 0.12;
		// Where the grass is whole, or all is rock, nobody sees the stones: they are not even looked up there.
		if (rock_w < 1.0 && bare + (grain * 0.35 + 0.175) * near_w > 0.42) {
			vec2 uv_s2 = (upright ? (wx > 0.5 ? vec2(wpos.z, -wpos.y) : vec2(wpos.x, -wpos.y)) : wpos.xz) / 2.6;
			if (deep_w > 0.0 && !upright) {
				uv_s2 = sunk(uv_s2, slide.xz * 0.030 * deep_w, vec4(0.0, 1.0, 0.0, 0.0), clamp(d * 0.12, 0.0, 4.0));
			}
			float stands = textureLod(heights_tex, uv_s2, clamp(d * 0.05, 0.0, 6.0)).g;
			bare = smoothstep(0.42, 0.58, bare + (grain * 0.35 + (0.5 - stands) * 0.35) * near_w);
			vec4 grad_s = (upright ? (wx > 0.5 ? vec4(step_x.zy, step_y.zy) : vec4(step_x.xy, step_y.xy)) : vec4(step_x.xz, step_y.xz)) / 2.6;
			vec3 stony = textureGrad(stones_d, uv_s2, grad_s.xy, grad_s.zw).rgb;
			float pebbles = smoothstep(0.35, 0.60, noise(wpos.xz * 0.55 + wpos.y * 0.4)) * (1.0 - 0.8 * smoothstep(0.25, 0.45, slope));      // stones lie together, between them is earth
			float g = dot(stony, vec3(0.333));
			vec3 earth = mix(vec3(0.180, 0.126, 0.079), vec3(0.242, 0.187, 0.129), mid) * mix(1.0, 0.40 + 2.2 * g, 0.35 + 0.65 * pebbles);
			earth = mix(earth, stony * vec3(1.05, 0.96, 0.84), 0.55 * smoothstep(0.45, 0.8, stands) * pebbles);
			earth *= mix(1.0, 0.62, smoothstep(0.35, 0.9, bare_soil));             // damp at the bottom of a gully
			vec3 en = unpack(textureGrad(stones_n, uv_s2, grad_s.xy, grad_s.zw)) * vec3(vec2(0.35 + 0.65 * pebbles), 1.0);
			// The turf is thicker than the earth beside it and throws a little shade on it.
			float rim = bare * (1.0 - bare) * 4.0;
			grass = mix(grass, earth, bare * close);
			grass *= 1.0 - 0.38 * rim * near_w * close;
			vec3 n_earth = !upright ? vec3(en.x * 1.3 + N.x, abs(en.z) * N.y, -en.y * 1.3 + N.z) : wx > 0.5 ? N + vec3(0.0, en.y, en.x) : N + vec3(en.x, en.y, 0.0);
			n_top = mix(n_top, n_earth, bare * close);
		}
	}
#endif
	vec3 c = mix(grass, rock, rock_w);
	vec3 n = mix(n_top, n_rock, rock_w);
	c = mix(c, sand, sand_w);
	n = mix(n, n_sand, sand_w);
	float wet = 1.0 - smoothstep(-0.4, 0.9 + 2.2 * rock_w, h);
	c *= mix(1.0, 0.45, wet);   // wet at the waterline, higher up the rocks where waves splash
	n = normalize(mix(N, normalize(n), mix(0.35, 1.0, mid_w)));

	c *= mix(1.0, 0.68, smoothstep(0.0, 0.6, wetness));
	// Snow, but not where the waves reach.
	float white = 0.0;
	if (snow > 0.0) {
		white = snow_on_ground(N.y, clamp(mid * 0.6 + (grain + 0.5) * 0.4, 0.0, 1.0)) * smoothstep(1.5, 5.0, h + (mid - 0.5) * 2.0);
		c = mix(in_winter(c), SNOW_COLOUR * (0.92 + 0.16 * big), white);
		n = normalize(mix(n, N, white * 0.8));
	}
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	// Rain makes rock shine; wet grass only a little, or the sun coming out after rain would frost the hills.
	ROUGHNESS = mix(mix(0.92, 0.8, rock_w), 0.45, wet) - mix(0.08, 0.28, rock_w) * smoothstep(0.0, 0.6, wetness);
	ROUGHNESS = mix(ROUGHNESS, 0.85, white);
	SPECULAR = 0.3;
}
