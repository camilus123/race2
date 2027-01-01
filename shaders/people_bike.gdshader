shader_type spatial;
render_mode cull_back;
// The bikes. UV2.x: what turns, UV: the hub it turns about (tools/peoplebuilder/bike.py). The same numbers as its rider has.
#include "res://shaders/people.gdshaderinc"
const float GEAR = 2.6;
varying vec3 tint;

void vertex() {
	float which = state.x;
	float turn = 0.0;
	if (UV2.x > 0.5) {
		vec4 clip = clips[int(mod(which, 64.0) + 0.5) - 1];
		float a = (state.y + TIME * clip.z * own_look.a) / clip.y * TAU;
		turn = UV2.x < 2.5 ? a * GEAR : a;
		vec2 p = VERTEX.yz - UV;
		if (UV2.x > 3.5) {                          // a pedal goes round but stays level
			float arm = UV2.x < 4.5 ? 0.17 : -0.17;
			VERTEX.yz = UV + p - vec2(arm, 0.0) + vec2(cos(a), sin(a)) * arm;
		} else {
			mat2 r = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
			VERTEX.yz = UV + r * p;
			NORMAL.yz = r * NORMAL.yz;
		}
	}
	tint = mix(CUSTOM0.rgb, own_look.rgb, CUSTOM0.a);
	high = VERTEX.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	ALBEDO = tint;
	ROUGHNESS = 0.38;
	SPECULAR = 0.5;
	EMISSION = tint * street_light(wpos, N, high);
}
