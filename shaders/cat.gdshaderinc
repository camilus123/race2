// What the CAT's skin and fur have in common: the bones that move it, breath, and how fur takes light.
// scripts/world/cat.gd works the bones out and hands them over, those of this frame and of the one before.
#include "res://shaders/wind.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
global uniform float wetness;
uniform mat4 bones[34];
uniform mat4 bones_was[34];
uniform vec2 breath = vec2(0.0);      // how far it has breathed in: now, and a frame ago
uniform float per_second = 60.0;      // frames, as fast as they come now
uniform float ground = 0.0;           // height of the ground it stands on

// The engine asks for the frame before by putting TIME back (see wind.gdshaderinc): 0 now, 1 then.
float ago(float time) {
	return clamp((wind_time - time) * per_second, 0.0, 1.0);
}

mat4 bone_of(ivec4 b, vec4 w, float back) {
	if (back <= 0.0) {                 // as it mostly is
		mat4 now = bones[b.x] * w.x;
		if (w.y > 0.002) now += bones[b.y] * w.y;
		if (w.z > 0.002) now += bones[b.z] * w.z;
		if (w.w > 0.002) now += bones[b.w] * w.w;
		return now;
	}
	mat4 m = (bones[b.x] * (1.0 - back) + bones_was[b.x] * back) * w.x;
	if (w.y > 0.002) m += (bones[b.y] * (1.0 - back) + bones_was[b.y] * back) * w.y;
	if (w.z > 0.002) m += (bones[b.z] * (1.0 - back) + bones_was[b.z] * back) * w.z;
	if (w.w > 0.002) m += (bones[b.w] * (1.0 - back) + bones_was[b.w] * back) * w.w;
	return m;
}
