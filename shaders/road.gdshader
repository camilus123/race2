shader_type spatial;
// Asphalt with painted lines, gravel shoulders and a verge that blends into the terrain.
// UV.x: 0..1 across the lanes (outside = shoulder), UV.y: metres along the road.

uniform float road_width = 9.0;
uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_r : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_d : source_color, filter_linear_mipmap, repeat_enable;
global uniform vec3 view_origin;

varying vec3 wpos;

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

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float across = UV.x * road_width;   // metres from the left edge
	vec2 m = vec2(across, UV.y);
	vec2 uv = m / 3.0;
	vec2 uv_big = m / 17.0 + vec2(0.4, 0.2);

	// Asphalt: fine texture plus slow patches, darker wheel tracks in each lane.
	// Two copies of the texture at different angles and sizes, swapped in irregular patches, so the
	// same crack never lines up down the road.
	vec2 uv2 = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819)) * m / 4.3 + vec2(0.63, 0.21);
	float pick = smoothstep(0.42, 0.58, fbm(m * vec2(0.23, 0.11) + 3.1));
	vec3 asphalt = mix(texture(asphalt_d, uv).rgb, texture(asphalt_d, uv2).rgb, pick) * (0.7 + 0.6 * texture(asphalt_d, uv_big).g);
	asphalt *= 0.62 + 0.3 * noise(m * vec2(0.9, 0.05));
	float lane = abs(abs(across - road_width * 0.5) - road_width * 0.25);
	float tracks = 1.0 - smoothstep(0.25, 0.75, abs(lane - 0.75));
	asphalt *= 1.0 - 0.14 * tracks;
	float rough = mix(texture(asphalt_r, uv).g, texture(asphalt_r, uv2).g, pick);

	vec3 gravel = texture(gravel_d, m / 2.2).rgb * vec3(0.62, 0.57, 0.5);
	// The verge beyond the shoulder takes the grass of the terrain next to it.
	// It is all grass over its outer 2.5 m, so the line where it meets the terrain does not show.
	float out_m = max(-UV.x, UV.x - 1.0) * road_width;
	float verge = smoothstep(2.6, 4.4, out_m + (noise(m * 0.6) - 0.5) * 1.2);
	// Keep this in step with the grass in terrain.gdshader.
	float vd = distance(wpos.xz, view_origin.xz);
	float near_w = 1.0 - smoothstep(20.0, 120.0, vd);
	float big = fbm(wpos.xz * 0.004);
	float mid = fbm(wpos.xz * 0.05);
	vec3 grass = mix(texture(grass_d, wpos.xz / 31.0 + vec2(0.37, 0.11)).rgb, texture(grass_d, wpos.xz / 3.3).rgb, near_w * 0.8);
	grass *= mix(1.0, dot(texture(macro_d, wpos.xz / 190.0).rgb, vec3(0.33)) * 3.4, 0.5);
	float dry = clamp(big * 1.5 - 0.25 + (mid - 0.5) * 0.6, 0.0, 1.0);
	grass *= mix(vec3(0.95, 1.45, 0.62), vec3(1.75, 1.6, 0.95), dry);
	float scrub = smoothstep(0.52, 0.66, fbm(wpos.xz * 0.021 + 7.3));
	grass = mix(grass, grass * vec3(0.42, 0.55, 0.36), scrub * (0.35 + 0.4 * (1.0 - near_w)));
	gravel = mix(gravel, grass, verge);
	float aa = fwidth(across) * 1.2;

	// White edge lines, double yellow centre line, worn by the texture underneath.
	float edge = min(abs(across - 0.35), abs(across - (road_width - 0.35)));
	float white = 1.0 - smoothstep(0.06, 0.06 + aa, edge);
	float centre = abs(abs(across - road_width * 0.5) - 0.12);
	float yellow = 1.0 - smoothstep(0.05, 0.05 + aa, centre);
	float wear = clamp(0.55 + 0.6 * noise(m * 2.0) - 0.5 * (1.0 - rough), 0.0, 1.0);

	vec3 c = asphalt;
	c = mix(c, vec3(0.78, 0.78, 0.75), white * wear);
	c = mix(c, vec3(0.80, 0.58, 0.07), yellow * wear);
	float on_road = smoothstep(-0.02, 0.02, UV.x) * (1.0 - smoothstep(0.98, 1.02, UV.x));
	c = mix(gravel, c, on_road);
	ALBEDO = c;
	vec3 nm = mix(texture(gravel_n, m / 2.2).rgb, mix(texture(asphalt_n, uv).rgb, texture(asphalt_n, uv2).rgb, pick), on_road);
	NORMAL_MAP = mix(nm, vec3(0.5, 0.5, 1.0), verge * (1.0 - on_road));
	NORMAL_MAP_DEPTH = 0.8;
	ROUGHNESS = mix(mix(0.95, 0.92, verge), mix(0.6, 0.9, rough), on_road);
	SPECULAR = mix(mix(0.35, 0.3, verge), 0.35, on_road);
}
