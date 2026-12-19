shader_type spatial;
render_mode depth_draw_always;
// Sea: layered moving ripples, clear turquoise shallows that deepen to blue, foam at the shore.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;   // metres to the nearest land
uniform vec4 shore_rect = vec4(0.0, 0.0, 1.0, 1.0);        // world x, z, width, depth it covers
uniform bool has_shore = false;
uniform vec3 deep_color : source_color = vec3(0.010, 0.085, 0.14);
uniform vec3 shallow_color : source_color = vec3(0.05, 0.36, 0.38);

varying vec3 wpos;

float wave(vec2 p) {
	float t = TIME;
	return texture(noise_tex, p * 0.0031 + vec2(t * 0.004, t * 0.0025)).r * 0.55
		+ texture(noise_tex, p * 0.012 - vec2(t * 0.009, t * 0.005)).r * 0.30
		+ texture(noise_tex, p * 0.047 + vec2(t * 0.021, -t * 0.013)).r * 0.15;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float e = 0.7;
	float h0 = wave(p);
	float flat_far = 1.0 - smoothstep(300.0, 2500.0, dist) * 0.75;   // calmer towards the horizon
	vec3 n = vec3((h0 - wave(p + vec2(e, 0.0))) * 5.0 * flat_far, 1.0, (h0 - wave(p + vec2(0.0, e))) * 5.0 * flat_far);
	// Swell: long, slow lines of waves from two directions, bent a little so they never look ruled.
	float bend = (texture(noise_tex, p * 0.0016).r - 0.5) * 9.0;
	vec2 dir_a = normalize(vec2(0.86, 0.5));
	vec2 dir_b = normalize(vec2(0.5, 0.87));
	float ph_a = dot(p, dir_a) * 0.062 + TIME * 0.52 + bend;
	float ph_b = dot(p, dir_b) * 0.027 + TIME * 0.33 + bend * 0.6;
	float swell_fade = 1.0 - smoothstep(600.0, 5000.0, dist) * 0.8;
	n.xz -= (dir_a * cos(ph_a) * 0.085 + dir_b * cos(ph_b) * 0.11) * swell_fade;
	float crest = sin(ph_a) * 0.5 + sin(ph_b) * 0.5;
	n = normalize(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// Water depth along the view ray, from the scene depth behind the surface.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -view.z / view.w;
	float water = scene_z + VERTEX.z;
	// Negative means the depth sample belongs to something in front of the sea (the smoothed edge of
	// a hill or rail): treat it as open water so no foam or see-through outlines it.
	water = water < -0.05 ? 40.0 : max(water, 0.0);

	// Distance to the shore from the map, which unlike the depth behind the surface also works
	// far away and at shallow viewing angles.
	float sd = 400.0;
	if (has_shore) {
		vec2 suv = (p - shore_rect.xy) / shore_rect.zw + 0.5 / vec2(textureSize(shore_tex, 0));
		if (suv.x > 0.0 && suv.x < 1.0 && suv.y > 0.0 && suv.y < 1.0) {
			sd = texture(shore_tex, suv).r;
		}
	}
	float shallow = max(exp(-water * 0.22), exp(-sd / 28.0) * 0.9);
	// Open water is not one colour: darker over deep patches and kelp, paler where currents run.
	float patch_a = texture(noise_tex, p * 0.00023 + vec2(0.13, 0.71)).r;
	float patch_b = bend / 9.0 + 0.5;
	vec3 deep = deep_color * mix(0.62, 1.45, smoothstep(0.3, 0.7, patch_a));
	deep = mix(deep, deep + vec3(0.0, 0.035, 0.03), smoothstep(0.55, 0.75, patch_b));
	deep *= 1.0 + crest * 0.10 * swell_fade;
	vec3 col = mix(deep, shallow_color, shallow * 0.9 + h0 * 0.12);
	// See the bottom through very shallow water.
	vec3 behind = texture(screen_tex, SCREEN_UV + n.xz * 0.02 * clamp(water, 0.0, 1.0)).rgb;
	col = mix(col, behind * vec3(0.75, 0.95, 0.9), exp(-water * 1.3) * 0.85);

	// Foam where the water meets the land, breaking up with the ripples.
	float foam_n = texture(noise_tex, p * 0.09 + vec2(TIME * 0.02, 0.0)).r;
	float surge = 0.5 + 0.5 * sin(TIME * 0.7 + h0 * 9.0);
	float foam = smoothstep(1.6 + surge * 1.2, 0.15, water) * smoothstep(0.35, 0.62, foam_n + 0.25 * (1.0 - smoothstep(0.0, 0.6, water)));
	foam += smoothstep(0.80, 0.90, h0) * 0.25 * flat_far;   // a few whitecaps
	// Surf: lines of breaking waves that roll in, and white water washing against the shore.
	float warp = (texture(noise_tex, p * 0.0043).r - 0.5) * 34.0;
	float roll = sin((sd + warp) * 0.17 + TIME * 0.6);
	float breakup = smoothstep(0.30, 0.58, foam_n + 0.12);
	float lines = pow(max(roll, 0.0), 7.0) * (1.0 - smoothstep(20.0, 95.0, sd)) * smoothstep(1.0, 6.0, sd) * breakup;
	// Where the map says land but water still shows (very shallow beach), keep it thin and lacy.
	float open = smoothstep(0.0, 4.0, sd);
	float wash = (1.0 - smoothstep(1.5, 9.0 + surge * 6.0, sd)) * smoothstep(0.22 + 0.36 * (1.0 - open), 0.5 + 0.28 * (1.0 - open), foam_n + 0.2) * mix(0.5, 1.0, open);
	foam = max(foam, max(lines * 0.85, wash));
	col = mix(col, vec3(0.92, 0.95, 0.95), clamp(foam, 0.0, 1.0) * 0.9);

	ALBEDO = col;
	ROUGHNESS = mix(0.07, 0.6, clamp(foam, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
