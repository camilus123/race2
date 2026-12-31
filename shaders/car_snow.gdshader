shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
// The snow on a parked car that is a real one: a second coat over all its parts. The same rule as in things.gdshader, so
// that nothing is seen when a real car takes the place of a drawn one. It stays on the car's own top when it is knocked over.
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

instance uniform vec4 cabin = vec4(0.0);      // half its width, its top, and where along the car it begins and ends

varying vec3 at;
varying vec3 own;
varying vec3 up;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
	own = VERTEX;
}

void fragment() {
	float y = normalize(up).y;
	float dirt = texture(noise_tex, (abs(y) > 0.6 ? at.xz : vec2(at.x + at.z, at.y)) / 3.1).r;
	ALBEDO = SNOW_COLOUR;
	ALPHA = smoothstep(0.40, 0.75, y + dirt * 0.10) * smoothstep(0.1, 0.55, snow);
	// None on the seats and the dashboard. Of all the parts only paint and glass have no place in the table of colours.
	if (UV.y > 0.4 && UV.x > 0.0 && abs(own.x) < cabin.x && own.y < cabin.y && own.z > cabin.z && own.z < cabin.w) {
		ALPHA = 0.0;
	}
	ROUGHNESS = 0.85;
	SPECULAR = 0.4;
	EMISSION = ALBEDO * street_light_on_snow(at, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 1.0);
}
