shader_type spatial;
render_mode depth_draw_always;
// Sea: layered moving ripples, clear turquoise shallows that deepen to blue, foam at the shore.
// It follows the weather: waves run with the wind and grow with it, a gale turns the water grey-green
// (under cloud) with whitecaps, streaks of foam and heavy surf, and rain pocks the surface close by.

uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;   // metres to the nearest land
uniform vec4 shore_rect = vec4(0.0, 0.0, 1.0, 1.0);        // world x, z, width, depth it covers
uniform bool has_shore = false;
uniform vec3 deep_color : source_color = vec3(0.010, 0.085, 0.14);
uniform vec3 shallow_color : source_color = vec3(0.05, 0.36, 0.38);

global uniform vec4 wind;          // xy: the way it blows, z: metres a second, w: metres the gusts have travelled
global uniform float rain;
global uniform float wind_extra;   // metres a second the Wind setting adds to the weather's own
global uniform float cloudy;       // 0 a fair sky .. 1 a closed grey one


// Three sizes of ripple, each carried downwind at its own pace and a little off the wind's line,
// so they cross. `wind.w` is the distance the wind has carried things, so a change of wind speeds
// them up or slows them down without a jump.
float wave(vec2 p) {
	vec2 w = wind.xy;
	vec2 wl = vec2(w.x * 0.9 - w.y * 0.44, w.y * 0.9 + w.x * 0.44);
	vec2 wr = vec2(w.x * 0.87 + w.y * 0.5, w.y * 0.87 - w.x * 0.5);
	float t = TIME;
	return texture(noise_tex, (p - w * (wind.w * 0.5 + t * 0.6)) * 0.0031).r * 0.55
		+ texture(noise_tex, (p - wl * (wind.w * 0.3 + t * 0.4)) * 0.012).r * 0.30
		+ texture(noise_tex, (p - wr * (wind.w * 0.2 + t * 0.3)) * 0.047).r * 0.15;
}

void fragment() {
	// Where on the sea this pixel is, worked out from the line of sight and the level of the water.
	// (Taking it from the corners of the sea's few, many kilometres wide triangles was only good to
	// a metre or so when seen from low down by the shore, and the error changed with every small
	// move of the camera: the waves and the surf jumped about from one frame to the next.)
	vec4 sight = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 0.5, 1.0);
	vec3 ray = normalize(sight.xyz / sight.w);
	vec3 ray_world = mat3(INV_VIEW_MATRIX) * ray;
	float dist = (MODEL_MATRIX[3].y - CAMERA_POSITION_WORLD.y) / (abs(ray_world.y) < 1e-5 ? -1e-5 : ray_world.y);
	dist = dist > 0.0 ? dist : length(VERTEX);
	vec2 p = CAMERA_POSITION_WORLD.xz + ray_world.xz * dist;
	float e = 0.7;
	float h0 = wave(p);
	// 0 in a light breeze .. 1 in a gale; `grey` is how far the weather has taken the colour out of the water.
	float rough = smoothstep(4.0, 19.0, wind.z);
	// It takes a grey sky for that: on a clear day in a storm the sea is a deep blue full of white.
	float sunny = clamp(wind_extra / 5.0, 0.0, 1.0) * (1.0 - smoothstep(0.0, 0.7, cloudy));    // 1 = a storm under a clear sky
	float grey = clamp(max(rough * (1.0 - sunny), rain), 0.0, 1.0);
	float flat_far = 1.0 - smoothstep(300.0, 2500.0, dist) * 0.75;   // calmer towards the horizon
	float chop = mix(4.2, 10.0, rough) * flat_far;                    // wind waves are steeper in a blow
	vec3 n = vec3((h0 - wave(p + vec2(e, 0.0))) * chop, 1.0, (h0 - wave(p + vec2(0.0, e))) * chop);
	// Swell: long, slow lines of waves that come in with the wind, one set a little off the other,
	// bent so they never look ruled. Small in fair weather, heavy in a gale.
	float bend = (texture(noise_tex, p * 0.0016).r - 0.5) * 9.0;
	vec2 dir_a = vec2(wind.x * 0.94 - wind.y * 0.34, wind.y * 0.94 + wind.x * 0.34);
	vec2 dir_b = vec2(wind.x * 0.98 + wind.y * 0.17, wind.y * 0.98 - wind.x * 0.17);
	float ph_a = dot(p, dir_a) * 0.062 - TIME * 0.52 + bend;
	float ph_b = dot(p, dir_b) * 0.027 - TIME * 0.33 + bend * 0.6;
	float swell_fade = 1.0 - smoothstep(600.0, 5000.0, dist) * 0.8;
	float wild = smoothstep(24.0, 45.0, wind.z);      // beyond any ordinary gale: the Wind setting turned up
	float swell = mix(0.7, 2.3, rough) * (1.0 + 0.5 * wild);
	n.xz -= (dir_a * cos(ph_a) * 0.085 + dir_b * cos(ph_b) * 0.11) * swell_fade * swell;
	float crest = sin(ph_a) * 0.5 + sin(ph_b) * 0.5;
	n = normalize(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// Water depth along the view ray, from the scene depth behind the surface.
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -view.z / view.w;
	float water = scene_z + ray.z * dist;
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
	// Under a storm the blue goes: grey-green open water, murky shallows.
	vec3 deep = mix(deep_color, vec3(0.030, 0.052, 0.050), grey) * mix(0.62, 1.45, smoothstep(0.3, 0.7, patch_a));
	deep = mix(deep, deep + vec3(0.0, 0.035, 0.03) * (1.0 - 0.6 * grey), smoothstep(0.55, 0.75, patch_b));
	deep *= 1.0 + crest * mix(0.10, 0.30, rough) * swell_fade;
	vec3 col = mix(deep, mix(shallow_color, vec3(0.085, 0.15, 0.13), grey), shallow * 0.9 + h0 * 0.12);
	// See the bottom through very shallow water.
	vec3 behind = texture(screen_tex, SCREEN_UV + n.xz * 0.02 * clamp(water, 0.0, 1.0)).rgb;
	col = mix(col, behind * vec3(0.75, 0.95, 0.9), exp(-water * 1.3) * 0.85);

	// Foam where the water meets the land, breaking up with the ripples.
	float foam_n = texture(noise_tex, p * 0.09 + vec2(TIME * 0.02, 0.0)).r;
	float surge = 0.5 + 0.5 * sin(TIME * 0.7 + h0 * 9.0);
	float foam = smoothstep(1.6 + surge * 1.2, 0.15, water) * smoothstep(0.35, 0.62, foam_n + 0.25 * (1.0 - smoothstep(0.0, 0.6, water)));
	// Whitecaps: a few in a breeze, many in a gale, on the tops of the wind waves and along the
	// crests of the swell, drawn out into streaks down the wind.
	float streak = texture(noise_tex, vec2(dot(p, wind.xy) * 0.004, dot(p, vec2(-wind.y, wind.x)) * 0.045) + vec2(wind.w * 0.002, 0.0)).r;
	float caps = smoothstep(mix(0.80, 0.63, rough), mix(0.90, 0.80, rough), h0 + (streak - 0.5) * 0.25 * rough) * mix(0.25, 0.6, rough * rough);
	caps += smoothstep(0.55, 0.95, crest + (foam_n - 0.5) * 0.5) * smoothstep(0.45, 0.62, streak) * rough * 0.45;
	caps += smoothstep(0.60, 0.72, streak) * smoothstep(0.42, 0.55, foam_n) * rough * rough * 0.14;    // foam left lying in lines
	if (sunny > 0.0) {
		// In full sun the streaks above are too hard: here the crests break into patches of lace with soft trails.
		vec2 drift = wind.xy * (wind.w * 0.12 + TIME * 0.5);
		float lace = texture(noise_tex, (p - drift) * 0.017).r * 0.55 + texture(noise_tex, (p - drift * 0.7) * 0.071).r * 0.45;
		vec2 q = p + (vec2(lace, h0) - 0.5) * 14.0;
		float trail = texture(noise_tex, vec2(dot(q, wind.xy) * 0.006 - wind.w * 0.001, dot(q, vec2(-wind.y, wind.x)) * 0.021), 1.5).r;
		float soft = smoothstep(0.35, 1.0, crest + (h0 - 0.5) * 1.4) * smoothstep(0.44, 0.66, lace) * 0.75;
		soft += smoothstep(0.60, 0.76, h0 + (lace - 0.5) * 0.35) * 0.55;
		soft += smoothstep(0.50, 0.72, trail) * smoothstep(0.38, 0.62, lace) * 0.16;
		caps = mix(caps, soft * rough, sunny);
	}
	foam += caps * flat_far * (1.0 + 0.8 * wild);
	// Surf: lines of breaking waves that roll in, and white water washing against the shore.
	// A gale brings them in from further out, more of them and wider.
	float warp = bend * 3.8;
	float roll = sin((sd + warp) * 0.17 + TIME * 0.6);
	float breakup = smoothstep(mix(0.30, 0.18, rough), 0.58, foam_n + 0.12);
	float lines = pow(max(roll, 0.0), mix(7.0, 3.5, rough)) * (1.0 - smoothstep(20.0, mix(95.0, 190.0, rough), sd)) * smoothstep(1.0, 6.0, sd) * breakup;
	// Where the map says land but water still shows (very shallow beach), keep it thin and lacy.
	float open = smoothstep(0.0, 4.0, sd);
	float wash = (1.0 - smoothstep(1.5, (9.0 + surge * 6.0) * (1.0 + rough * 1.6), sd)) * smoothstep(0.22 + 0.36 * (1.0 - open), 0.5 + 0.28 * (1.0 - open), foam_n + 0.2) * mix(0.5, 1.0, open);
	foam = max(foam, max(lines * 0.85, wash));
	col = mix(col, vec3(0.92, 0.95, 0.95), clamp(foam, 0.0, 1.0) * 0.9);

	// Rain: close by every drop makes its ring, which shows as a fine, restless grain; further off
	// the surface only loses its shine.
	float calm_shine = 0.07;
	if (rain > 0.01 && dist < 90.0) {
		float near = (1.0 - smoothstep(25.0, 90.0, dist)) * rain;
		vec2 q = p * 1.9;
		float t = TIME * 7.0;
		float pock = texture(noise_tex, q + vec2(floor(t) * 0.37, floor(t) * 0.61)).r;
		float pock2 = texture(noise_tex, q + vec2(floor(t + 0.5) * 0.53, floor(t + 0.5) * 0.29) + 0.4).r;
		float ring = mix(pock, pock2, abs(fract(t) - 0.5) * 2.0);
		col += vec3(0.05, 0.055, 0.06) * smoothstep(0.62, 0.8, ring) * near;
		calm_shine += 0.2 * near * smoothstep(0.4, 0.7, ring);
		NORMAL = normalize(NORMAL + vec3(ring - 0.5, 0.0, pock - pock2) * 0.25 * near);
	}

	ALBEDO = col;
	// A dull sea under cloud: less glitter, a broader, weaker shine.
	ROUGHNESS = mix(mix(calm_shine, calm_shine + 0.34, grey), 0.6, clamp(foam, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = mix(0.6, 0.3, grey);
}
