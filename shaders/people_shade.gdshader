shader_type spatial;
render_mode blend_mix, unshaded, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// The dark on the ground under somebody's feet: soft, and gone in the distance before it ends.

varying float near;

void vertex() {
	near = 1.0 - smoothstep(35.0, 65.0, distance(CAMERA_POSITION_WORLD, MODEL_MATRIX[3].xyz));
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float s = 1.0 - smoothstep(0.0, 1.0, r);
	ALBEDO = vec3(0.0);
	ALPHA = 0.62 * s * s * (3.0 - 2.0 * s) * near;
}
