shader_type spatial;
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

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"

vec3 unpack(vec4 t) {
	vec3 n = t.xyz * 2.0 - 1.0;
	n.z = sqrt(max(1.0 - dot(n.xy, n.xy), 0.05));
	return n;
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
	// The two meshes sit at slightly different depths on steep ground, so let them overlap a little
	// (the far one starts earlier); otherwise single pixels of sky show through.
	float fade_far = smoothstep(swap_radius - 160.0, swap_radius - 40.0, d);
	if (is_far ? (fade_far <= 0.0 || fade_far < dither) : (fade > dither)) {
		discard;
	}
	vec3 N = normalize(wnrm);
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
	// Two fixed scales blended by distance. (Scaling the coordinates themselves by distance smears
	// the texture into rings around the camera.)
	vec2 uvx = vec2(wpos.z, -wpos.y) / 7.0;
	vec2 uvz = vec2(wpos.x, -wpos.y) / 7.0;
	vec2 uvx_f = vec2(wpos.z, -wpos.y) / 29.0 + vec2(0.31, 0.17);
	vec2 uvz_f = vec2(wpos.x, -wpos.y) / 29.0 + vec2(0.31, 0.17);
	vec3 rock_near = mix(texture(rock_d, uvz).rgb, texture(rock_d, uvx).rgb, wx);
	vec3 rock_far = mix(texture(rock_d, uvz_f).rgb, texture(rock_d, uvx_f).rgb, wx);
	vec3 rock = mix(rock_far, rock_near * (0.55 + rock_far * 1.3), near_w);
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
	vec3 rx = mix(unpack(texture(rock_n, uvx_f)), unpack(texture(rock_n, uvx)), near_w);
	vec3 rz = mix(unpack(texture(rock_n, uvz_f)), unpack(texture(rock_n, uvz)), near_w);
	vec3 n_rock = mix(vec3(rz.x + N.x, rz.y + N.y, abs(rz.z) * N.z), vec3(abs(rx.z) * N.x, rx.y + N.y, rx.x + N.z), wx);

	// --- Sand along the shore.
	vec2 uv_s = wpos.xz / 9.0;
	vec3 sand = texture(sand_d, uv_s).rgb * vec3(1.25, 1.18, 1.02);
	vec3 sn = unpack(texture(sand_n, uv_s));
	vec3 n_sand = vec3(sn.x + N.x, abs(sn.z) * N.y, -sn.y + N.z);

	float h = wpos.y - sea_level;
	float ragged = mid;
	float grain = noise(wpos.xz * 1.7) - 0.5;
	// Near the sea the slopes are bare rock much sooner, so the coast reads as cliffs and bluffs.
	float coastal = 1.0 - smoothstep(8.0, 34.0, h + (big - 0.5) * 16.0);
	// Noise at two sizes breaks the edge of the rock into ragged patches.
	float rock_w = smoothstep(0.23 - 0.07 * coastal, 0.45 - 0.13 * coastal, slope + (mid - 0.5) * 0.14 + (ragged - 0.5) * 0.22 + grain * 0.12 * near_w);
	rock_w = smoothstep(0.3, 0.8, rock_w);
	rock = mix(rock, rock * vec3(0.72, 0.66, 0.60), coastal * 0.6);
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
