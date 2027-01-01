shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/people.gdshaderinc"

void vertex() {
	float which = state.x;
	ivec4 bones = ivec4(CUSTOM0 * 255.0 + 0.5);
	int before = int(which / 64.0) - 1;
	mat4 m = moved_by(clips[int(mod(which, 64.0) + 0.5) - 1], state.y, own_look.a, TIME, bones, CUSTOM1);
	float over = TIME - state.w;
	if (before >= 0 && over >= 0.0 && over < 0.4) {
		mat4 old = moved_by(clips[before], state.z, own_look.a, TIME, bones, CUSTOM1);
		m = old + (m - old) * smoothstep(0.0, 0.4, over);
	}
	VERTEX = (vec4(VERTEX, 1.0) * m).xyz;
	NORMAL = normalize((vec4(NORMAL, 0.0) * m).xyz);
	high = VERTEX.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(colour_tex, UV);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;      // seen from behind, a strip is lit as from the front
	vec3 N = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	ALBEDO = t.rgb * 0.9 * (1.0 - 0.3 * smoothstep(0.1, 0.8, wetness));
	ROUGHNESS = 0.6;
	SPECULAR = 0.25;
	EMISSION = ALBEDO * street_light(wpos, N, high);
}
