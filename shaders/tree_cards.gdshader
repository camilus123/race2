shader_type spatial;
render_mode cull_disabled, world_vertex_coords, specular_disabled;
// A tree further off: one upright picture of the real model, with the model's own normals, turned to whoever looks.

#include "res://shaders/plants.gdshaderinc"
#include "res://shaders/far_height.gdshaderinc"
#include "res://shaders/tree_sway.gdshaderinc"

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D relief : filter_linear_mipmap, repeat_disable;
uniform vec2 cells = vec2(8.0, 2.0);
uniform sampler2D far_height : filter_nearest, repeat_disable;
uniform vec4 far_grid = vec4(0.0, 0.0, 20.0, 0.0);
uniform bool has_far = false;
uniform float swap_radius = 980.0;

uniform vec4 bends = vec4(0.14);              // sway_bend of each kind of tree, as its model has it

varying vec3 side_v;
varying vec3 up_v;
varying vec3 out_v;

void vertex() {
	float n = floor(COLOR.a * 16.0 + 0.5);       // the picture's place in the sheet comes with the instance, as COLOR.a
	vec3 foot = MODEL_MATRIX[3].xyz;
	float d = distance(foot.xz, view_origin.xz);
	shown = shown_at(d);
	if (shown.x <= 0.0 || shown.y <= 0.0) {
		VERTEX = foot;
	} else {
		if (has_far) {
			float m = far_share(d, swap_radius);
			if (m > 0.0) {
				foot.y = mix(foot.y, far_ground(far_height, far_grid, foot.xz).w, m);
			}
		}
		float wide = length(MODEL_MATRIX[0].xyz) * 0.52;
		float tall = length(MODEL_MATRIX[1].xyz) * 1.04;
		vec3 to = IN_SHADOW_PASS ? INV_VIEW_MATRIX[2].xyz : normalize(view_origin - foot);
		vec3 side = normalize(vec3(to.z, 0.0, -to.x) + vec3(1e-4, 0.0, 0.0));
		vec3 up = normalize(vec3(0.0, 1.0, 0.0) + 0.6 * cross(to, side));
		VERTEX = foot + side * (UV.x - 0.5) * wide + up * (1.0 - UV.y) * tall - vec3(0.0, 0.02 * tall, 0.0)
				+ trunk_sway(foot, (1.0 - UV.y) * 1.04 - 0.02, tall / 1.04, d, TIME, bends[int(n) / 4]);      // as the model does
		side_v = (VIEW_MATRIX * vec4(side, 0.0)).xyz;
		up_v = (VIEW_MATRIX * vec4(up, 0.0)).xyz;
		out_v = (VIEW_MATRIX * vec4(cross(side, up), 0.0)).xyz;
	}
	UV = (vec2(mod(n, cells.x), floor(n / cells.x)) + mix(vec2(0.004), vec2(0.996), UV)) / cells;
}

void fragment() {
	vec4 a = texture(picture, UV);
	// Smaller copies of the picture lose their thin parts, so the edge moves out with them.
	float lod = textureQueryLod(picture, UV).x;
	if (a.a * (1.0 + 0.22 * lod) < 0.5 || hidden(shown, FRAGCOORD.xy)) {
		discard;
	}
	vec3 n = texture(relief, UV).xyz * 2.0 - 1.0;
	ALBEDO = a.rgb * COLOR.rgb;
	NORMAL = normalize(side_v * n.x + up_v * n.y + out_v * max(n.z, 0.1));
	ROUGHNESS = 0.95;
	BACKLIGHT = a.rgb * COLOR.rgb * 0.5;
}
