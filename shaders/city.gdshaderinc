// What all buildings of a city share (scripts/track/city.gd, tools/trackbuilder/ljubljana/build_city.py).
global uniform float wetness;
global uniform vec3 light_from;       // where the sun stands, or the moon
#include "res://shaders/snow.gdshaderinc"

uniform sampler2D detail_tex : filter_linear_mipmap_anisotropic, repeat_enable;      // red: roof tiles over 2.6 m, green: plaster over 3 m, blue: brick over 2 m, alpha: concrete over 3 m; 0.5 = as the colour is
uniform sampler2D relief_tex : filter_linear_mipmap_anisotropic, repeat_enable;      // facing: tiles in red and green, brick in blue and alpha
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;            // 0 by day .. 1 when the lamps are on

float hash1(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec3 hash3(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// 1 on a line that comes back every `every` metres, `wide` metres wide; a line finer than a dot of the screen keeps its share.
float seam(float x, float every, float wide, float w) {
	float d = abs(fract(x / every + 0.5) - 0.5) * every;
	float line = clamp((wide * 0.5 - d) / w + 0.5, 0.0, 1.0) * min(1.0, wide / w);
	return mix(line, wide / every, smoothstep(0.25, 0.6, w / every));
}

// How much of a dot of the screen lies within `half_wide` of the middle.
float within(float d, float half_wide, float w) {
	return clamp((half_wide - abs(d)) / w + 0.5, 0.0, 1.0);
}
