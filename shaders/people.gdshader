shader_type spatial;
render_mode cull_back;
#include "res://shaders/people.gdshaderinc"

void vertex() {
	kind = UV2.x;
	own = own_look.rgb;
	float which = state.x;
	int now = int(mod(which, 64.0) + 0.5) - 1;
	int before = int(which / 64.0) - 1;
	vec4 clip = clips[now];
	if (kind > 1.5 && abs(kind - clip.w) > 0.25) {
		VERTEX = vec3(0.0, 0.9, 0.0);            // nothing in the hand just now
	} else {
		ivec4 bones = ivec4(CUSTOM0 * 255.0 + 0.5);
		mat4 m = moved_by(clip, state.y, own_look.a, TIME, bones, CUSTOM1);
		float over = TIME - state.w;
		if (before >= 0 && over >= 0.0 && over < 0.4) {
			mat4 old = moved_by(clips[before], state.z, own_look.a, TIME, bones, CUSTOM1);
			m = old + (m - old) * smoothstep(0.0, 0.4, over);
		}
		VERTEX = (vec4(VERTEX, 1.0) * m).xyz;
		NORMAL = normalize((vec4(NORMAL, 0.0) * m).xyz);
		TANGENT = normalize((vec4(TANGENT, 0.0) * m).xyz);
	}
	high = VERTEX.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c;
	float rough = 0.85;
	float shine = 0.3;
	if (kind < 1.5) {
		c = texture(colour_tex, UV).rgb * 0.9;
		NORMAL_MAP = texture(relief_tex, UV).rgb;
		NORMAL_MAP_DEPTH = 1.0;
		if (kind > 0.5) {                            // the head
			rough = 0.52;
			shine = 0.35;
		}
	} else if (UV.x < 0.0) {                         // the cloth of an umbrella; its underside is darker
		c = own * (UV.x < -1.5 ? 0.45 : 1.0);
		rough = 0.6;
	} else {
		c = vec3(UV, UV2.y);
		c *= c;
		rough = 0.35;
		shine = 0.5;
	}
	vec3 N = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	float wet = smoothstep(0.1, 0.8, wetness) * smoothstep(-0.1, 0.7, N.y);
	c *= 1.0 - 0.30 * wet;
	rough = mix(rough, 0.45, wet * 0.6);
	float lies = smoothstep(0.55, 0.9, N.y) * smoothstep(0.2, 0.7, snow) * (kind > 2.5 ? 1.0 : 0.55);
	c = mix(c, SNOW_COLOUR, lies);
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = shine;
	EMISSION = c * street_light(wpos, N, high);
}
