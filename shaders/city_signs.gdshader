shader_type spatial;
// Signs on houses: boxes with a picture on the front (tools/trackbuilder/ljubljana/signs.py). All pictures are parts of one.
// COLOR: where in the picture, left, top, wide, high. INSTANCE_CUSTOM: 1 = letters cut out, a number of its own, light at night, 0.
#include "res://shaders/city.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D signs : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

varying flat vec4 place;
varying flat vec4 what;
varying vec2 at;               // metres on the face, from its middle
varying flat vec2 face;        // its size
varying flat float front;      // 1 front, 2 top or bottom, 0 the ends and the back

void vertex() {
	what = INSTANCE_CUSTOM;
	place = COLOR;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 p = VERTEX * size;
	if (abs(NORMAL.y) > 0.5) {
		at = p.xz; face = size.xz; front = 2.0;
	} else if (abs(NORMAL.z) > 0.5) {
		at = p.xy * vec2(NORMAL.z, 1.0); face = size.xy; front = NORMAL.z > 0.0 ? 1.0 : 0.0;
	} else {
		at = p.zy; face = size.zy; front = 0.0;
	}
	if (what.x > 0.5 && front != 1.0) {
		VERTEX = vec3(0.0);        // cut-out letters are their front alone
	}
}

void fragment() {
	vec3 n_v = normalize(NORMAL);
	float up = (INV_VIEW_MATRIX * vec4(n_v, 0.0)).y;
	vec4 n = texture(noise_tex, at / 3.7 + what.y * 9.0);
	vec2 q = clamp(vec2(at.x / face.x + 0.5, 0.5 - at.y / face.y), 0.0, 1.0);
	vec2 spot = place.xy + q * place.zw;
	vec2 way_x = dFdx(at / face) * vec2(1.0, -1.0) * place.zw;      // on every side the same sum, so that no rim shows between them
	vec2 way_y = dFdy(at / face) * vec2(1.0, -1.0) * place.zw;
	vec3 c;
	float lit = 0.0;
	if (front > 0.5 && front < 1.5) {
		vec4 t = textureGrad(signs, spot, way_x, way_y);
		if (what.x > 0.5 && t.a < 0.5) {
			discard;
		}
		c = t.rgb;
		lit = 1.0;
	} else {                                   // its sides: a darker tone of its rim
		c = textureLod(signs, place.xy + vec2(0.5, 0.97) * place.zw, 2.0).rgb * 0.55;
	}
	c *= 0.60 * (0.94 + 0.12 * n.x);           // the sun of the game is strong, see BRIGHT in looks.py
	float wet = smoothstep(0.0, 0.7, wetness);
	float rough = 0.38 - 0.2 * wet;
	c *= 1.0 - 0.25 * wet * step(0.5, up);
	vec3 glow = c * lit * night * what.z * 1.55;
	if (snow > 0.0) {
		float lies = smoothstep(0.45, 0.8, up) * smoothstep(0.05, 0.4, snow - n.y * 0.2);
		if (front > 0.5 && front < 1.5) {      // a little of it clings to the foot and the corners of the face
			float foot = 1.0 - smoothstep(0.0, 0.05 + 0.05 * n.z, at.y + face.y * 0.5);
			lies = max(lies, foot * smoothstep(0.35, 0.8, snow) * 0.8);
		}
		c = mix(c, SNOW_COLOUR, lies);
		glow *= 1.0 - lies;
		rough = mix(rough, 0.85, lies);
	}
	ALBEDO = c;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = 0.4;
	EMISSION = glow + c * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(n_v, 0.0)).xyz, 9.5);
}
