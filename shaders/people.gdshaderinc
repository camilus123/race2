// People on the streets. Nobody has a skeleton in the engine: where every bone is at each moment of every movement stands
// in a picture (tools/peoplebuilder/bake.py), and the corners of the skin look it up. So a hundred people are a few dozen
// draws, and what moves them on the processor is their place alone.
//
// state: x: 1 + the movement now, + 64 times the one before.
//   y, z: where in the two they are when TIME is 0, in moments. w: the second in which one gave way to the other.
// own_look: a colour of their own, for what they carry; a: how fast they move against how it was recorded.
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
global uniform float wetness;

instance uniform vec4 state = vec4(1.0, 0.0, 0.0, -10.0);
instance uniform vec4 own_look = vec4(0.2, 0.2, 0.25, 1.0);

uniform sampler2D table : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 clips[20];                 // first row, rows, moments a second, what is held: 0, 2 phone, 3 umbrella
uniform sampler2D colour_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D relief_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;

varying float high;
varying flat float kind;
varying flat vec3 own;
varying vec3 wpos;

mat4 one_bone(int b, ivec2 rows, float between) {
	mat4 m = mat4(0.0);
	for (int k = 0; k < 3; k++) {
		m[k] = mix(texelFetch(table, ivec2(b * 3 + k, rows.x), 0), texelFetch(table, ivec2(b * 3 + k, rows.y), 0), between);
	}
	return m;                           // its columns are the rows of the matrix
}

mat4 moved_by(vec4 clip, float start, float rate, float now, ivec4 bones, vec4 weights) {
	float t = mod(start + now * clip.z * rate, clip.y);
	float f = floor(t);
	ivec2 rows = ivec2(int(clip.x + min(f, clip.y - 1.0)), int(clip.x + mod(f + 1.0, clip.y)));
	mat4 m = one_bone(bones.x, rows, t - f) * weights.x;
	if (weights.y > 0.0) m += one_bone(bones.y, rows, t - f) * weights.y;
	if (weights.z > 0.0) m += one_bone(bones.z, rows, t - f) * weights.z;
	if (weights.w > 0.0) m += one_bone(bones.w, rows, t - f) * weights.w;
	return m;
}
