// Asphalt with painted lines, gravel shoulders and a verge that blends into the terrain.
// UV.x: 0..1 across the lanes (outside = shoulder), UV.y: metres along the road.

uniform float road_width = 9.0;
uniform bool own_widths = false;   // the mesh carries the road's real width at every point, see RoadBuilder
uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_r : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#ifdef STREET
uniform sampler2D paint_near : filter_linear, repeat_disable;               // red: how near white paint is, green: yellow; above 0.5 is paint
uniform sampler2D paint_far : filter_linear_mipmap_anisotropic, repeat_disable;  // the share of a place that is painted
uniform sampler2D wear_tex : filter_linear, repeat_disable;                 // wheel tracks, lightness / 3, under a roof, pavement
uniform vec4 paint_rows = vec4(1600.0, 5.0, 11.2, 0.1);                     // metres in a row, spare metres before it, half a row's width, metres of a texel along
uniform float paint_across = 0.05;               // metres of a texel across
uniform sampler2D slab_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tunnel_lit = 1.0;
uniform vec4 red_rows[2];                       // red bands across: metre at the road's middle, metres further for each to the left, half the width (0: none)
#elif !defined(ALPINE)
uniform sampler2D grass_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_d : source_color, filter_linear_mipmap, repeat_enable;
#endif
uniform sampler2D mirror_tex : filter_linear, repeat_disable;   // the world as a mirror on the road shows it
uniform float mirror_on = 0.0;
uniform float mirror_lamp_from = 0.9;   // brightness above which something in the mirror counts as a lamp
uniform float mirror_lamp_gain = 0.9;
uniform vec4 mirror_plane = vec4(0.0, 1.0, 0.0, 0.0);
uniform mat4 mirror_view;                // from the world to the mirror's picture
uniform vec3 road_tilts[64];             // which way the road faces, every 4 m, see Mirror
uniform bool road_tilts_on = false;
uniform float road_tilts_from = 0.0;     // metres along the road where the first of them is
const float MIRROR_REACH = 2.0;          // metres from the water to what it shows: right for a car standing in it, near enough for the rest
global uniform vec3 view_origin;
global uniform float wetness;   // of the surface: 0 dry, 1 soaked
global uniform float puddles;   // 0..1, how much water stands in the hollows
global uniform float low_light; // 0 by day .. 1 when the sun is down or nearly so and lamps shine along the road
global uniform float rain;      // 0..1, how hard it is raining now

varying vec3 wpos;
varying flat float is_sett;

#include "res://shaders/ground.gdshaderinc"
#ifdef ALPINE
#include "res://shaders/alpine.gdshaderinc"
#else
#include "res://shaders/snow.gdshaderinc"
#endif
#ifdef STREET
#include "res://shaders/street_light.gdshaderinc"
uniform sampler2D slab_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#endif
#ifndef ALPINE
#include "res://shaders/road_wear.gdshaderinc"
#endif
#include "res://shaders/snow_road.gdshaderinc"

void vertex() {
	is_sett = own_widths ? COLOR.r : 0.0;
	// Under the snow's own mesh the road gives way a little, so that it never shows through.
#ifdef STREET
	VERTEX.y -= 0.05 * smoothstep(0.0, 0.4, bed_risen(UV.y)) * smoothstep(0.0, 0.1, open_sky_at(wear_tex, UV.y));
#else
	VERTEX.y -= 0.05 * smoothstep(0.0, 0.4, bed_risen(UV.y));
#endif
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Cobbles: rows of small square setts across the road, every other row shifted by half a stone, the
// rows a little bent. Out: x how much of a joint, y a number of its own for each stone, zw which way
// the stone's rounded top leans.
vec4 setts(vec2 m) {
	vec2 g = vec2(m.x, m.y + 0.10 * sin(m.x * 1.9 + noise(m * 0.35) * 2.0)) / 0.125;
	g.x += 0.5 * mod(floor(g.y), 2.0) + 0.12 * hash(vec2(floor(g.y), 5.0));
	vec2 cell = floor(g);
	vec2 q = fract(g) - 0.5;
	vec2 e = abs(q) + 0.035 * (hash(cell + 3.0) - 0.5);
	float joint = smoothstep(0.37, 0.46, max(e.x, e.y) + 0.10 * e.x * e.y);
	return vec4(joint, hash(cell), q * smoothstep(0.12, 0.45, max(e.x, e.y)));
}

#ifdef STREET
// The paint maps hold the road in rows of 1600 m below each other.
vec2 paint_uv(float along, float left, vec2 size) {
	float row = floor(along / paint_rows.x);
	return vec2(along - row * paint_rows.x + paint_rows.y, row * paint_rows.z * 2.0 + paint_rows.z - left) / (size * vec2(paint_rows.w, paint_across));
}
#endif

void fragment() {
	float wide = own_widths ? UV2.x : road_width;   // the road's width at this point
	float across = own_widths ? UV.x : UV.x * wide;   // metres from the left edge
	vec2 edge_uv = vec2(across / wide, UV.y);
	vec2 m = vec2(across, UV.y);
	vec2 uv = m / 3.0;
	vec2 uv_big = m / 17.0 + vec2(0.4, 0.2);

#ifdef STREET
	float off_left = wide * 0.5 - across;           // metres to the left of the middle
	vec4 use = texture(wear_tex, vec2((UV.y + 0.5) / float(textureSize(wear_tex, 0).x), (10.5 - off_left) / 21.0));
	float roofed = use.b;
	float under_roof = roofed;
#else
	float under_roof = 0.0;
#endif
	// Asphalt: fine texture plus slow patches, darker wheel tracks in each lane.
	// Two copies of the texture at different angles and sizes, swapped in irregular patches, so the
	// same crack never lines up down the road.
	vec2 uv2 = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * m / 4.3 + vec2(0.63, 0.21);
	float pick = smoothstep(0.42, 0.58, fbm(m * vec2(0.23, 0.11) + 3.1));
	vec3 asphalt_raw = mix(texture(asphalt_d, uv).rgb, texture(asphalt_d, uv2).rgb, pick);
	// Cracks and pits take less light than the stones around them.
	float cavity = smoothstep(0.06, 0.30, dot(asphalt_raw, vec3(0.333)));
	vec3 asphalt = asphalt_raw * (0.7 + 0.6 * texture(asphalt_d, uv_big).g);
	asphalt *= 0.62 + 0.3 * noise(m * vec2(0.9, 0.05));
	float lane = abs(abs(across - wide * 0.5) - wide * 0.25);
	float tracks = 1.0 - smoothstep(0.25, 0.75, abs(lane - 0.75));
#ifdef STREET
	float lane_tracks = tracks;      // where the water stands is worked out the same way in Puddles
	tracks = use.r;
	cavity = 1.0;
	asphalt = vec3(dot(asphalt_raw, vec3(0.333)) * (0.72 + 1.1 * texture(asphalt_d, uv_big).g)) * vec3(1.0, 0.985, 0.955);
	asphalt *= 0.20 * clamp(0.5 + use.g * 1.5, 0.85, 1.12) * (0.86 + 0.28 * noise(m * vec2(0.5, 0.04)));
#endif
	asphalt *= 1.0 - 0.14 * tracks;
	// Dirt gathers along the edges of the asphalt.
#ifdef STREET
	const float DIRT = 0.07;         // often the next lane's asphalt goes on there
#else
	const float DIRT = 0.2;
#endif
	asphalt *= 1.0 - DIRT * (1.0 - smoothstep(0.0, 0.8, min(across, wide - across) + (noise(m * vec2(1.3, 0.3)) - 0.5) * 0.5));
	float rough = mix(texture(asphalt_r, uv).g, texture(asphalt_r, uv2).g, pick);

	// A narrow strip of gravel and dirt beside the lanes, then the grass of the terrain next to it.
	// The edge is ragged, with tongues of grass reaching towards the asphalt.
	float out_m = max(-edge_uv.x, edge_uv.x - 1.0) * wide;
	float ragged = (fbm(m * vec2(0.9, 0.22)) - 0.5) * 1.3 + (noise(m * 3.1) - 0.5) * 0.25;
	float verge = smoothstep(0.55, 1.35, out_m + ragged);
#ifdef STREET
	verge = 0.0;
#endif
	vec3 gravel = texture(gravel_d, m / 2.2).rgb * vec3(0.50, 0.45, 0.38);
	gravel *= 0.8 + 0.4 * noise(m * vec2(0.7, 0.13));
#ifdef ALPINE
	vec3 up_world = vec3(0.0, 1.0, 0.0);
	vec3 grass_n = up_world;
	if (verge > 0.0) {
		// Over the drop beside a bridge the verge stands as steep as a wall and has to be painted from its side.
		if (own_widths && UV2.y > 0.0) {
			vec3 face = cross(dFdx(wpos), dFdy(wpos));
			face /= max(length(face), 1e-9);
			face *= face.y < 0.0 ? -1.0 : 1.0;
			up_world = normalize(mix(up_world, face, 1.0 - smoothstep(0.35, 0.6, face.y)));
		}
		vec3 grass;
		float grass_rough;
		float bare;
		alpine_ground(wpos, up_world, distance(wpos.xz, view_origin.xz), 1.0, grass, grass_n, grass_rough, bare);
		gravel = mix(gravel, grass, verge);
	}
#elif !defined(STREET)
	float g_big;
	float g_mid;
	vec3 grass = ground_grass(grass_d, macro_d, wpos.xz, distance(wpos.xz, view_origin.xz), g_big, g_mid);
	gravel = mix(gravel, grass, verge);
#endif
	float aa = fwidth(across) * 1.2;

	// White edge lines, double yellow centre line, worn by the texture underneath.
	float edge = min(abs(across - 0.35), abs(across - (wide - 0.35)));
	float white = 1.0 - smoothstep(0.06, 0.06 + aa, edge);
	float centre = abs(abs(across - wide * 0.5) - 0.12);
	float yellow = 1.0 - smoothstep(0.05, 0.05 + aa, centre);
	float wear = clamp(0.55 + 0.6 * noise(m * 2.0) - 0.5 * (1.0 - rough), 0.0, 1.0);

#ifdef STREET
	{
		vec2 size = vec2(textureSize(paint_near, 0));
		vec2 at = paint_uv(UV.y, off_left, size);
		vec2 dx = vec2(dFdx(UV.y), -dFdx(off_left)) / (size * vec2(paint_rows.w, paint_across));
		vec2 dy = vec2(dFdy(UV.y), -dFdy(off_left)) / (size * vec2(paint_rows.w, paint_across));
		float far_off = max(smoothstep(0.05, 0.12, fwidth(across)), smoothstep(0.8, 2.0, fwidth(UV.y)));
		vec2 lines = vec2(0.0);
		if (far_off < 1.0) {
			vec2 s = textureLod(paint_near, at, 0.0).rg;
			vec2 soft = clamp(fwidth(s) * 0.7, 0.012, 0.3);
			lines = smoothstep(0.5 - soft, 0.5 + soft, s);
		}
		if (far_off > 0.0) {
			lines = mix(lines, textureGrad(paint_far, at, dx, dy).rg, far_off);
		}
		white = lines.r;
		yellow = lines.g;
		wear = clamp(0.80 + 0.45 * noise(m * vec2(1.7, 0.6)) - 0.22 * tracks - 0.35 * (0.5 - dot(asphalt_raw, vec3(0.333))), 0.35, 0.95);
	}
#endif
	// --- Signs of use, placed by a hash of the stretch of road they are on.
	float metal = 0.0;
	if (edge_uv.x > -0.03 && edge_uv.x < 1.03 && length(VERTEX) < 260.0) {
	// Repair patches: rectangles of newer, darker asphalt with a sealed edge.
	{
		float seg = floor(UV.y / 37.0);
		float r1 = hash(vec2(seg, 3.0));
#ifdef STREET
		if (r1 > 0.82) {
#else
		if (r1 > 0.55) {
#endif
			float r2 = hash(vec2(seg, 9.0));
			float r3 = hash(vec2(seg, 17.0));
			vec2 centre = vec2(mix(1.3, wide - 1.3, r2), seg * 37.0 + 6.0 + r3 * 25.0);
			vec2 half_size = vec2(0.7 + r3 * 1.2, 1.5 + r2 * 4.5);
			vec2 q = abs(m - centre) - half_size;
#ifdef STREET
			// Worn in: no more than a shade darker, its edge neither straight nor sealed all round.
			float e = max(q.x, q.y) + 0.10 * (noise(m * 1.3) - 0.5);
			float inside = (1.0 - smoothstep(-0.12, 0.08, e)) * 0.36;
			float rim = (1.0 - smoothstep(0.0, 0.05, abs(e))) * 0.22 * smoothstep(0.45, 0.7, noise(m * 0.9 + 7.0));
#else
			float inside = 1.0 - smoothstep(-0.03, 0.03, max(q.x, q.y));
			float rim = 1.0 - smoothstep(0.0, 0.07, abs(max(q.x, q.y)));
#endif
			asphalt = mix(asphalt, asphalt * vec3(0.62, 0.62, 0.64) + 0.006, inside * 0.85);
			asphalt = mix(asphalt, vec3(0.012), rim * 0.8);
			rough = mix(rough, rough * 0.85, inside);
		}
	}
	// Tar seams: wandering sealed cracks that run along the road for a while.
	{
		float seg = floor(UV.y / 61.0);
		float r1 = hash(vec2(seg, 23.0));
#ifdef STREET
		if (r1 > 0.80) {
#else
		if (r1 > 0.35) {
#endif
			float along = fract(UV.y / 61.0);
			float x0 = mix(0.8, wide - 0.8, hash(vec2(seg, 29.0)));
#ifdef STREET
			float x = x0 + (noise(vec2(UV.y * 0.22, seg)) - 0.5) * 0.25;
#else
			float x = x0 + (noise(vec2(UV.y * 0.22, seg)) - 0.5) * 1.6;
#endif
			float seam = (1.0 - smoothstep(0.02, 0.05, abs(across - x))) * smoothstep(0.0, 0.06, along) * (1.0 - smoothstep(0.55 + r1 * 0.4, 0.6 + r1 * 0.4, along));
#ifdef STREET
			seam *= 0.6;
#endif
			asphalt = mix(asphalt, vec3(0.010), seam * 0.9);
			rough = mix(rough, 0.35, seam);
		}
	}
	// Skid marks: a pair of dark streaks, strongest in the middle.
	{
		float seg = floor(UV.y / 83.0);
		float r1 = hash(vec2(seg, 41.0));
		if (r1 > 0.6) {
			float along = fract(UV.y / 83.0);
			float len = 0.18 + 0.3 * hash(vec2(seg, 43.0));
			float t01 = along / len;
			float x0 = mix(1.2, wide - 2.9, hash(vec2(seg, 47.0))) + (t01 - 0.5) * (hash(vec2(seg, 53.0)) - 0.5) * 2.2;
			float tyre = max(1.0 - smoothstep(0.07, 0.11, abs(across - x0)), 1.0 - smoothstep(0.07, 0.11, abs(across - x0 - 1.45)));
			float fade = smoothstep(0.0, 0.25, t01) * (1.0 - smoothstep(0.8, 1.0, t01));
			asphalt *= 1.0 - tyre * fade * 0.55 * (0.6 + 0.4 * noise(m * vec2(9.0, 0.7)));
		}
	}
	// Manhole covers and, near the edge, drain grates.
	{
		float seg = floor(UV.y / 173.0);
		float r1 = hash(vec2(seg, 61.0));
		if (r1 > 0.5) {
			vec2 centre = vec2(r1 > 0.75 ? mix(1.6, wide - 1.6, hash(vec2(seg, 67.0))) : 0.75, seg * 173.0 + 20.0 + 130.0 * hash(vec2(seg, 71.0)));
			vec2 q = m - centre;
			if (r1 > 0.75) {
				float rad = length(q);
				float lid = 1.0 - smoothstep(0.31, 0.33, rad);
				float ring = (1.0 - smoothstep(0.36, 0.38, rad)) * (1.0 - lid);
				float studs = step(0.5, fract(q.x * 9.0)) * step(0.5, fract(q.y * 9.0));
				asphalt = mix(asphalt, vec3(0.05, 0.048, 0.045) * (0.8 + 0.5 * studs), lid);
				asphalt = mix(asphalt, vec3(0.02), ring);
				metal = lid;
			} else {
				vec2 a = abs(q) - vec2(0.22, 0.34);
				float grate = 1.0 - smoothstep(-0.01, 0.01, max(a.x, a.y));
				float bars = step(0.45, fract(q.y * 11.0));
				asphalt = mix(asphalt, mix(vec3(0.004), vec3(0.06, 0.058, 0.055), bars), grate);
				metal = grate * bars;
			}
		}
	}
	}
	vec2 push = vec2(0.0);
#ifndef ALPINE
	float close = close_along(UV.y);
	if (close > 0.0 && length(VERTEX) < 240.0 && edge_uv.x > -0.01 && edge_uv.x < 1.01) {
		close *= 1.0 - smoothstep(160.0, 240.0, length(VERTEX));
		vec3 worn_c = asphalt;
		float worn_rough = rough;
		wear_road(m, wide, tracks, length(VERTEX), worn_c, worn_rough, metal, push);
		asphalt = mix(asphalt, worn_c, close);
		rough = mix(rough, worn_rough, close);
		push *= close;
	}
#endif
	vec3 c = asphalt;
#ifdef STREET
	if (use.a > 0.5) {
		push = vec2(0.0);
		// The rim is pavement here.
		vec3 flags = texture(slab_d, m / 2.4).rgb;
		c = mix(vec3(dot(flags, vec3(0.333))), flags, 0.35) * (0.70 + 0.3 * noise(m * 0.2));
		c = mix(c, c * 0.45, 1.0 - smoothstep(0.5, 0.62, use.a));
		tracks = 0.0;
	}
#else
	if (own_widths) {
		white *= step(0.5, COLOR.g);
		yellow *= step(0.5, COLOR.b);
	}
#endif
	vec4 stone = vec4(0.0);
	if (is_sett > 0.5) {
		stone = setts(m);
		// Far off the stones are too small to see one by one and only their average is left.
		float seen = 1.0 - smoothstep(0.35, 1.1, max(fwidth(m.x), fwidth(m.y)) / 0.125);
		stone.x = mix(0.30, stone.x, seen);
		stone.y = mix(0.5, stone.y, seen);
		stone.zw *= seen;
		vec3 granite = mix(vec3(0.105, 0.10, 0.095), vec3(0.23, 0.22, 0.205), stone.y) * (0.75 + 0.5 * noise(m * vec2(0.8, 0.5)));
		granite *= 0.85 + 0.6 * dot(asphalt_raw, vec3(0.333));
		c = mix(granite, vec3(0.045, 0.043, 0.036), stone.x * 0.85);
		c *= 1.0 - 0.10 * tracks;
		white = 0.0;
		yellow = 0.0;
	}
#ifdef STREET
	for (int i = 0; i < 2; i++) {
		if (red_rows[i].z > 0.0) {
			float beyond = abs(UV.y - red_rows[i].x - red_rows[i].y * off_left) - red_rows[i].z;
			float soft = max(fwidth(UV.y), 0.02);
			c = mix(c, vec3(0.33, 0.085, 0.065) * (0.75 + 0.5 * dot(asphalt_raw, vec3(0.333))), (1.0 - smoothstep(-soft, soft, beyond)) * wear * 0.92);
		}
	}
#endif
	c = mix(c, vec3(0.78, 0.78, 0.75), white * wear);
	c = mix(c, vec3(0.80, 0.58, 0.07), yellow * wear);
	float on_road = smoothstep(-0.02, 0.02, edge_uv.x) * (1.0 - smoothstep(0.98, 1.02, edge_uv.x));
#ifdef STREET
	on_road = 1.0;        // the strip beside the lanes lies under the kerb or beside more asphalt
#endif
	c = mix(gravel, c, on_road);
	// --- Rain. A wet road is darker and shiny; water gathers in the wheel tracks and in hollows.
	float damp = smoothstep(0.0, 0.5, wetness);
	float pool = puddles;
#ifdef STREET
	damp *= 1.0 - roofed;
	pool *= (1.0 - roofed) * (1.0 - step(0.5, use.a));
	float open_snow = snow * (1.0 - roofed);
#else
	float open_snow = snow;
#endif
#ifdef STREET
	tracks = lane_tracks;
#endif
	float hollow = fbm(m * vec2(0.30, 0.07) + 11.3) + tracks * 0.10 - 0.25 * (1.0 - smoothstep(0.0, 0.5, min(across, wide - across)));
	float puddle = smoothstep(0.80 - 0.24 * pool, 0.88 - 0.24 * pool, hollow) * pool * on_road;
	c *= mix(1.0, mix(0.68, 0.70, verge * (1.0 - on_road)), damp);
	// The asphalt around a puddle is soaked darker, and the water is clear enough to see the bottom.
	float rim = smoothstep(0.68 - 0.24 * pool, 0.86 - 0.24 * pool, hollow) * pool * on_road;
	c *= 1.0 - 0.22 * rim * (1.0 - puddle);
	c = mix(c, c * 0.55 + vec3(0.004, 0.005, 0.006), puddle);
	// --- Snow.
	float lying = 0.0;
	float bared = 0.0;
	float sunk = 0.0;
	vec2 slope = vec2(0.0);
	if (open_snow > 0.0) {
#ifdef STREET
		snow_on_road(c, m, across - wide * 0.5, use.r, on_road, length(VERTEX), max(fwidth(across), fwidth(UV.y) * 0.6), open_sky(roofed), lying, bared, sunk, slope);
#else
		snow_on_road(c, m, across - wide * 0.5, lane, on_road, length(VERTEX), max(fwidth(across), fwidth(UV.y) * 0.6), 1.0, lying, bared, sunk, slope);
#endif
	}
	vec3 nm = mix(texture(gravel_n, m / 2.2).rgb, mix(texture(asphalt_n, uv).rgb, texture(asphalt_n, uv2).rgb, pick), on_road);
	if (is_sett > 0.5) {
		nm = mix(nm, normalize(vec3(stone.z, -stone.w, 0.55)) * 0.5 + 0.5, on_road);
	}
	nm = mix(nm, vec3(0.5, 0.5, 1.0), verge * (1.0 - on_road));
	// Water lies in the hollows and evens them out. Light from headlamps runs along the road and would make waves of them.
	nm.xy += push * 0.5 * on_road * (1.0 - 0.80 * damp) * (1.0 - 0.86 * max(low_light, under_roof));
#if !defined(ALPINE) && !defined(STREET)
	if (close > 0.0 && verge > 0.0 && length(VERTEX) < 160.0) {
		// The verge is no table either: tufts, hollows and clods under the grass.
		float how = close * verge * (1.0 - on_road) * (1.0 - smoothstep(60.0, 160.0, length(VERTEX)));
		nm.xy += ((texture(grass_n, m / 3.3).xy - 0.5) * 0.9 + (texture(relief_tex, m / 4.7).xy - 0.5) * 3.0 + (texture(relief_tex, m / 13.0).xy - 0.5) * 2.4) * how;
		c *= mix(1.0, 0.70 + 0.60 * texture(relief_tex, m / 4.7).z, how);
	}
#endif
#ifdef STREET
	if (use.a > 0.5 && close > 0.0) {
		nm = mix(nm, texture(slab_n, m / 2.4).rgb, close);
	}
#endif
	// Still water is flat, except for the rings where drops land.
	vec3 water_n = vec3(0.5, 0.5, 1.0);
	vec2 ring_sum = vec2(0.0);
	if (puddle > 0.01 && rain > 0.01 && length(VERTEX) < 35.0) {
		for (int k = 0; k < 2; k++) {
			vec2 g = m * (4.5 + float(k) * 2.7) + float(k) * 17.0;
			vec2 cell = floor(g);
			float t0 = fract(TIME * (1.1 + 0.3 * float(k)) + hash(cell + 0.37));
			vec2 off = fract(g) - 0.25 - 0.5 * vec2(hash(cell), hash(cell + 5.1));
			float d = length(off);
			float wave = sin((d - t0 * 0.45) * 60.0) * smoothstep(0.08, 0.0, abs(d - t0 * 0.45)) * (1.0 - t0);
			ring_sum += normalize(off + 1e-4) * wave * step(1.0 - rain, hash(cell + 9.0 + floor(TIME * (1.1 + 0.3 * float(k)) + hash(cell + 0.37))));
		}
		ring_sum *= 1.0 - smoothstep(20.0, 35.0, length(VERTEX));
		water_n.xy += ring_sum * 0.14;
	}
	ALBEDO = c;
	NORMAL_MAP = mix(mix(nm, vec3(0.5, 0.5, 1.0), max(damp * 0.35 * on_road, lying * 0.75)), water_n, puddle);
	NORMAL_MAP_DEPTH = 0.8;
	// The outer edge of the verge folds down under the terrain. Light it as level ground so it
	// does not show as a darker stripe where the two meet.
	float fold = own_widths ? smoothstep(0.3, 0.9, UV2.y) : smoothstep(0.55, 0.88, max(-edge_uv.x, edge_uv.x - 1.0));
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, fold));
	// Water lies as the road does over some metres. The mesh leans outwards at the road's edges and its
	// normals differ from one metre to the next, which would throw what is mirrored about.
	vec3 face = vec3(0.0, 1.0, 0.0);
	if (road_tilts_on && puddle > 0.0) {
		float place = clamp((UV.y - road_tilts_from) / 4.0, 0.0, 62.999);
		face = normalize(mix(road_tilts[int(place)], road_tilts[int(place) + 1], fract(place)));
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(face, 0.0)).xyz, puddle * (1.0 - smoothstep(90.0, 115.0, length(VERTEX)))));
	}
	if (lying > 0.0) {
		// The snow's own shape, laid onto the way the road faces.
		vec3 to_right = normalize(TANGENT);
		vec3 onward = normalize(cross(NORMAL, to_right));
		NORMAL = normalize(NORMAL - (to_right * slope.x + onward * slope.y) * lying);
	}
	float road_rough = mix(mix(0.6, 0.9, rough), 0.45, metal);
	road_rough = mix(road_rough, 0.24 + 0.32 * rough, damp);   // wet asphalt shines but is no mirror
	road_rough = mix(road_rough, 0.03, puddle);
	ROUGHNESS = mix(mix(0.95, 0.92, verge) - 0.3 * damp, road_rough, on_road);
	ROUGHNESS = mix(mix(ROUGHNESS, 0.40, bared * 0.7), 0.82, lying);
#ifdef STREET
	// Far down a tunnel, beyond the reach of its lamps' real lights.
	EMISSION += c * vec3(1.0, 0.92, 0.79) * 0.55 * roofed * tunnel_lit * smoothstep(100.0, 160.0, length(VERTEX));
	if (open_snow > 0.0) {
		EMISSION += ALBEDO * street_light_on_snow(wpos, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, lying) * (1.0 - roofed) * (1.0 - 0.45 * sunk * smoothstep(0.02, 0.12, snow_depth));
	} else {
		EMISSION += ALBEDO * street_light(wpos, vec3(0.0, 1.0, 0.0), 0.0) * (1.0 - roofed);
	}
#endif
	METALLIC = metal * on_road * 0.8 * (1.0 - lying);
	AO = mix(1.0, mix(0.42, 1.0, cavity), on_road * (1.0 - lying)) * (1.0 - 0.45 * sunk * smoothstep(0.02, 0.12, snow_depth));
	AO_LIGHT_AFFECT = 0.7;
	SPECULAR = mix(mix(0.35, 0.3, verge), mix(0.35, 0.6, max(damp * 0.6, puddle)), on_road);
	// --- True mirror images of cars and roadside things, laid into the standing water.
	if (mirror_on > 0.5 && pool > 0.0) {
		float off_plane = abs(dot(wpos, mirror_plane.xyz) - mirror_plane.w);
		float near = (1.0 - smoothstep(0.5, 1.2, off_plane)) * (1.0 - smoothstep(90.0, 130.0, length(VERTEX)));
		float amount = puddle * near * on_road;   // only the standing water is a mirror
		if (amount > 0.005) {
			// The picture was taken in one flat plane and the road is not flat. So follow the ray from
			// the eye off the water as the water lies here, and find in the picture what is out there.
			vec3 ray = reflect(normalize(wpos - CAMERA_POSITION_WORLD), face);
			vec4 spot = mirror_view * vec4(wpos + ray * MIRROR_REACH, 1.0);
			vec2 at = vec2(0.5, -0.5) * spot.xy / max(spot.w, 0.01) + 0.5;
			vec2 rest = min(at, 1.0 - at);
			amount *= smoothstep(0.0, 0.02, min(rest.x, rest.y)) * step(0.01, spot.w);   // nothing past the picture's edge
			at += ring_sum * 0.012;
			vec4 seen = texture(mirror_tex, at);
			float ndv = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
			float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
			float cover = seen.a * amount;
			// Lamps: far brighter than anything else, so water shows them clearly from any angle,
			// drawn out up and down the picture by the ripples.
			vec3 lamps = seen.rgb * smoothstep(mirror_lamp_from, mirror_lamp_from * 2.0, max(seen.r, max(seen.g, seen.b)));
			vec3 streak = vec3(0.0);
			float jitter = 0.5 + hash(FRAGCOORD.xy);   // breaks the copies up into one smear
			for (int k = 0; k < 4; k++) {
				float dy = (k < 2 ? 0.010 : 0.026) * (k % 2 == 0 ? 1.0 : -1.0) * jitter;
				vec3 tap = texture(mirror_tex, at + vec2(0.0, dy)).rgb;
				streak += tap * smoothstep(mirror_lamp_from, mirror_lamp_from * 2.0, max(tap.r, max(tap.g, tap.b))) * (k < 2 ? 0.5 : 0.22);
			}
			// The picture fades to nothing at its edges, so its colour already carries its cover.
			EMISSION += (seen.rgb * mix(fresnel, 1.0, 0.25) + (lamps + streak) * mirror_lamp_gain) * amount;
			// What the mirror shows stands in front of the sky, so the sky's reflection gives way.
			SPECULAR *= 1.0 - cover;
			ROUGHNESS = mix(ROUGHNESS, 1.0, cover * 0.7);
		}
	}
}
