shader_type spatial;
// A Slovenian number plate: the empty plate, the arms of the municipality and the characters, all from one picture
// made by tools/signbuilder/build_plates.py, see there for where everything is in it. UV runs over 520 x 112 mm.

#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D plate_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int signs[7];           // the characters: two of the area, then two letters and three figures
uniform int arms = 0;
uniform float energy = 0.0;     // of the lamp over it

const float PX = 1024.0 / 520.0;
const float MIDDLES[7] = { 115.5, 158.5, 255.5, 298.5, 365.5, 408.5, 451.5 };      // mm from the left
const float ARMS_AT = 207.0;
const float DASH_AT = 332.0;
const int DASH = 30;

vec3 sign_at(vec2 mm, float middle, int which, vec2 dx, vec2 dy) {
	vec2 px = vec2(float(which % 11) * 93.0 + 46.5, 400.0 + float(which / 11) * 156.0 + 78.0) + (mm - vec2(middle, 56.0)) * PX;
	return textureGrad(plate_tex, px / 1024.0, dx, dy).rgb;
}

void fragment() {
	vec2 mm = UV * vec2(520.0, 112.0);
	vec2 dx = dFdx(mm) * PX / 1024.0;
	vec2 dy = dFdy(mm) * PX / 1024.0;
	vec3 c = textureGrad(plate_tex, vec2(mm.x, clamp(mm.y, 0.5, 111.5)) * PX / 1024.0, dx, dy).rgb;
	if (abs(mm.y - 56.0) < 39.0) {
		if (abs(mm.x - ARMS_AT) < 25.0) {
			if (abs(mm.y - 56.0) < 30.0) {
				c = textureGrad(plate_tex, (vec2(float(arms) * 102.0 + 51.0, 308.0) + (mm - vec2(ARMS_AT, 56.0)) * PX) / 1024.0, dx, dy).rgb;
			}
		} else if (abs(mm.x - DASH_AT) < 12.0) {
			c = sign_at(mm, DASH_AT, DASH, dx, dy);
		} else {
			for (int i = 0; i < 7; i++) {
				if (abs(mm.x - MIDDLES[i]) <= 21.5) {
					c = sign_at(mm, MIDDLES[i], signs[i], dx, dy);
				}
			}
		}
	}
	ALBEDO = c;
	ROUGHNESS = 0.4;
	EMISSION = c * (0.13 * min(energy, 1.2) + street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 0.0));
}
