shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// What one sees through: panes of shelters, wire fences and railings. Wires and bars are worked out for the size of a
// dot, so they turn into a thin veil far off and never flicker. UV: metres along and up. UV2.x: 0 glass, 1 wire, 2 bars.
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
#include "res://shaders/things.gdshaderinc"

varying flat float what;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	what = UV2.x;
	VERTEX = shrunk(VERTEX, MODEL_MATRIX);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = mat3(MODEL_MATRIX) * NORMAL;
}

// The share of a dot that lines of this thickness and distance from each other cover.
float lines(float x, float every, float thick) {
	float w = max(fwidth(x), 1e-4);
	float d = abs(fract(x / every + 0.5) - 0.5) * every;
	float sharp = clamp((thick * 0.5 - d) / w + 0.5, 0.0, 1.0) * min(thick / w + 0.3, 1.0);
	return mix(sharp, thick / every, smoothstep(0.25, 0.6, w / every));
}

void fragment() {
	vec3 c = mix(COLOR.rgb / 12.92, pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), step(0.04045, COLOR.rgb));
	float a;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	if (what < 0.5) {
		c = vec3(0.25, 0.30, 0.30);
		a = 0.16;
		ROUGHNESS = 0.05;
		SPECULAR = 0.8;
	} else if (what < 1.5) {
		vec2 q = vec2(UV.x + UV.y, UV.x - UV.y);
		a = 1.0 - (1.0 - lines(q.x, 0.085, 0.0045)) * (1.0 - lines(q.y, 0.085, 0.0045));
	} else {
		a = lines(UV.x, 0.115, 0.016);
	}
	ALBEDO = c;
	ALPHA = a;
	EMISSION = c * street_light(wpos, normalize(wnrm), 0.0);
}
