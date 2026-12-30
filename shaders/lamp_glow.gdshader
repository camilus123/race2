shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// The shine about each street lamp, all of them in one batch. It never gets smaller than a dot or two, so the lamps of a
// long street stay a steady chain of lights far off. INSTANCE_CUSTOM: how white, how strong, and where the lamp looks.
global uniform vec3 view_origin;
global uniform float rain;
global uniform float snow;
global uniform float street_light_on;

uniform float gain = 1.0;

varying flat vec3 light;

void vertex() {
	vec3 mid = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec4 seen = VIEW_MATRIX * vec4(mid, 1.0);
	float d = length(seen.xyz);
	float dot_size = 2.0 * -seen.z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);       // metres that one dot covers there
	float size = 0.62 + 0.35 * rain;
	float drawn = max(size, dot_size * 1.7);
	seen.xy += VERTEX.xy * drawn;
	seen.xyz *= 1.0 - 0.45 / max(d, 1.0);                  // in front of its own lamp
	POSITION = PROJECTION_MATRIX * seen;
	vec3 to = normalize(INV_VIEW_MATRIX[3].xyz - mid);
	float below = smoothstep(0.35, -0.25, to.y);           // it shines down, not up
	float fewer = (size * size) / (drawn * drawn);
	light = mix(vec3(1.0, 0.58, 0.24), vec3(0.76, 0.88, 1.0), INSTANCE_CUSTOM.x) * INSTANCE_CUSTOM.y;
	light *= below * mix(fewer, 1.0, 0.25) * exp(-d * (0.00055 + 0.0011 * rain + 0.0008 * snow)) * street_light_on * gain;
	if (street_light_on <= 0.0) {
		POSITION = vec4(0.0, 0.0, -2.0, 1.0);
	}
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float shape = pow(max(1.0 - r, 0.0), 3.0) * 0.55 + 1.6 * smoothstep(0.32, 0.05, r);
	ALBEDO = light * shape;
}
