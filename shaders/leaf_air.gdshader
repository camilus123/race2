shader_type spatial;
render_mode cull_disabled, shadows_disabled, vertex_lighting, specular_disabled;
// Leaves and bits of grass on the wind, see weather.gd. They turn as they fly, so one sees them now flat, now from the edge.
#include "res://shaders/street_light.gdshaderinc"
uniform float bright = 1.0;

varying vec3 at;
varying vec3 tint;

void vertex() {
	at = MODEL_MATRIX[3].xyz;
	float far = distance(at, INV_VIEW_MATRIX[3].xyz);
	float size = length(MODEL_MATRIX[0].xyz) * smoothstep(1.0, 3.5, far);      // none flies into the lens
	float roll = INSTANCE_CUSTOM.x;
	vec2 q = VERTEX.xy * vec2(1.0, 0.25 + 0.75 * abs(sin(roll * 1.7 + float(INSTANCE_ID))));
	q = mat2(vec2(cos(roll), sin(roll)), vec2(-sin(roll), cos(roll))) * q * size;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(at + INV_VIEW_MATRIX[0].xyz * q.x + INV_VIEW_MATRIX[1].xyz * q.y, 1.0)).xyz;
	NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * INV_VIEW_MATRIX[2].xyz);
	tint = COLOR.rgb * COLOR.rgb;
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float edge = (1.0 - q.x * q.x) * (0.85 + 0.15 * q.x);       // pointed at both ends, wider towards the stalk
	if (abs(q.y) > edge) {
		discard;
	}
	ALBEDO = tint * bright * (0.8 + 0.4 * abs(q.y));
	ROUGHNESS = 1.0;
	EMISSION = ALBEDO * street_light(at, vec3(0.0, 1.0, 0.0), 1.0);
}
