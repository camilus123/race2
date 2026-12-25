// Mountain terrain from a cover map: see alpine.gdshaderinc. The detailed near terrain is drawn inside
// swap_radius of the camera and the coarse far terrain outside it. Towards the edge the near ground bends
// over to the shape of the far one, so the two meet without a dither, which would show dotted against the sky.

uniform float swap_radius = 980.0;
uniform bool is_far = false;
uniform sampler2D far_height : filter_nearest, repeat_disable;   // the far terrain's corners, see far_height.gdshaderinc
uniform bool has_far = false;
uniform vec4 far_grid = vec4(0.0, 0.0, 20.0, 0.0);               // first corner, metres between corners
global uniform vec3 view_origin;
global uniform float wetness;

varying vec3 wpos;
varying vec3 wnrm;

#include "res://shaders/alpine.gdshaderinc"
#include "res://shaders/far_height.gdshaderinc"

#ifdef BLOCKS
// The ground beside the road: level squares whose points take their height from a texture, one line of it for
// each block of 33 by 33 points. See GroundBlocks.
uniform sampler2D block_heights : filter_nearest, repeat_disable;
uniform sampler2D block_looks : filter_nearest, repeat_disable;   // the normal's east and south parts, and how far the coarsest version is lowered
uniform int block_side = 33;
uniform float block_step = 0.5;
#endif

void vertex() {
#ifdef BLOCKS
	ivec2 q = ivec2(round(VERTEX.xz / block_step)) + (block_side - 1) / 2;
	ivec2 at = ivec2(q.y * block_side + q.x, int(INSTANCE_CUSTOM.x + 0.5));
	vec4 look = texelFetch(block_looks, at, 0);
	vec2 lean = (look.xy * 255.0 - 128.0) / 127.0;
	NORMAL = vec3(lean.x, sqrt(max(1.0 - dot(lean, lean), 0.0001)), lean.y);
	VERTEX.y = texelFetch(block_heights, at, 0).r - UV.y - UV.x * look.z * 255.0 * 0.05;
#endif
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = NORMAL;
	if (!is_far && has_far) {
		float m = far_share(distance(w.xz, view_origin.xz), swap_radius);
		if (m > 0.0) {
			vec4 there = far_ground(far_height, far_grid, w.xz);
			VERTEX.y += (there.w - w.y - UV.y) * m;       // UV.y: how far a hem hangs below its edge
			n = normalize(mix(n, there.xyz, m));
			w.y += (there.w - w.y - UV.y) * m;
			NORMAL = n;
		}
	}
	wpos = w;
	wnrm = n;
}

void fragment() {
	float d = distance(wpos.xz, view_origin.xz);
	if (is_far ? d < swap_radius - 14.0 : d > swap_radius) {
		discard;
	}
	vec3 c;
	vec3 n;
	float rough;
	float stone;
	alpine_ground(wpos, normalize(wnrm), d, is_far ? 1.0 : (has_far ? far_share(d, swap_radius) : 0.0), c, n, rough, stone);
	ALBEDO = c * mix(1.0, mix(0.68, 0.60, stone), smoothstep(0.0, 0.6, wetness));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = rough - mix(0.08, 0.26, stone) * smoothstep(0.0, 0.6, wetness);
	SPECULAR = 0.3;
}
