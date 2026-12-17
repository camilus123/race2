shader_type spatial;
// Coastal terrain: grass and scrub, rock on steep faces, sand at the waterline.
// Textures are mapped in world space at two scales and tinted by large noise so no tiling shows.
// The detailed near terrain is drawn inside swap_radius of the camera and the coarse far terrain outside it.

uniform float swap_radius = 900.0;
uniform bool is_far = false;
uniform float sea_level = 0.0;
global uniform vec3 view_origin;

uniform sampler2D grass_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_d : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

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
	float big = fbm(wpos.xz * 0.004);
	float mid = fbm(wpos.xz * 0.05);
	float near_w = 1.0 - smoothstep(20.0, 120.0, d);
	float mid_w = 1.0 - smoothstep(250.0, 900.0, d);

	// --- Grass and scrub, seen from above.
	vec2 uv_a = wpos.xz / 3.3;
	vec2 uv_b = wpos.xz / 31.0 + vec2(0.37, 0.11);
	vec3 g_far = texture(grass_d, uv_b).rgb;
	vec3 grass = mix(g_far, texture(grass_d, uv_a).rgb, near_w * 0.8);
	vec3 macro = texture(macro_d, wpos.xz / 190.0).rgb;
	grass *= mix(1.0, dot(macro, vec3(0.33)) * 3.4, 0.5);
	// Green in the damp folds, dry gold on the open slopes.
	float dry = clamp(big * 1.5 - 0.25 + (mid - 0.5) * 0.6, 0.0, 1.0);
	grass *= mix(vec3(0.95, 1.45, 0.62), vec3(1.75, 1.6, 0.95), dry);
	// Darker scrub patches so distant hills are not one flat colour.
	float scrub = smoothstep(0.52, 0.66, fbm(wpos.xz * 0.021 + 7.3));
	grass = mix(grass, grass * vec3(0.42, 0.55, 0.36), scrub * (0.35 + 0.4 * (1.0 - near_w)));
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
	rock *= mix(vec3(0.75, 0.70, 0.62), vec3(1.15, 1.08, 0.98), mid);
	vec3 rx = mix(unpack(texture(rock_n, uvx_f)), unpack(texture(rock_n, uvx)), near_w);
	vec3 rz = mix(unpack(texture(rock_n, uvz_f)), unpack(texture(rock_n, uvz)), near_w);
	vec3 n_rock = mix(vec3(rz.x + N.x, rz.y + N.y, abs(rz.z) * N.z), vec3(abs(rx.z) * N.x, rx.y + N.y, rx.x + N.z), wx);

	// --- Sand along the shore.
	vec2 uv_s = wpos.xz / 9.0;
	vec3 sand = texture(sand_d, uv_s).rgb * vec3(1.25, 1.18, 1.02);
	vec3 sn = unpack(texture(sand_n, uv_s));
	vec3 n_sand = vec3(sn.x + N.x, abs(sn.z) * N.y, -sn.y + N.z);

	float h = wpos.y - sea_level;
	float rock_w = smoothstep(0.20, 0.40, slope + (mid - 0.5) * 0.16);
	float sand_w = 1.0 - smoothstep(1.5, 6.0, h + (mid - 0.5) * 4.0);
	sand_w *= 1.0 - smoothstep(0.45, 0.7, slope);

	vec3 c = mix(grass, rock, rock_w);
	vec3 n = mix(n_top, n_rock, rock_w);
	c = mix(c, sand, sand_w);
	n = mix(n, n_sand, sand_w);
	float wet = 1.0 - smoothstep(-0.4, 0.9, h);
	c *= mix(1.0, 0.45, wet);   // wet at the waterline
	n = normalize(mix(N, normalize(n), mix(0.35, 1.0, mid_w)));

	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = mix(mix(0.92, 0.8, rock_w), 0.45, wet);
	SPECULAR = 0.3;
}
