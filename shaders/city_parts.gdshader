shader_type spatial;
// What stands out of a building or on its roof: balconies, sills, cornices, chimneys, signs. All of it boxes.
// COLOR: its colour. INSTANCE_CUSTOM: what it is (see build_city.py), a number of its own, light at night, picture.
#include "res://shaders/city.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D signs : filter_linear_mipmap, repeat_disable;         // words, four across and six down

varying flat vec4 what;
varying flat vec3 tint;
varying vec2 at;               // metres on the face
varying flat vec2 face;        // its size
varying flat float front;      // 1 front, 2 top or bottom, 0 the ends and the back

void vertex() {
	what = INSTANCE_CUSTOM;
	tint = COLOR.rgb;
	vec3 size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 p = VERTEX * size;
	if (abs(NORMAL.y) > 0.5) {
		at = p.xz; face = size.xz; front = 2.0;
	} else if (abs(NORMAL.z) > 0.5) {
		at = p.xy * vec2(NORMAL.z, 1.0); face = size.xy; front = NORMAL.z > 0.0 ? 1.0 : 0.0;
	} else {
		at = p.zy; face = size.zy; front = 0.0;
	}
}

void fragment() {
	vec3 n_v = normalize(NORMAL);
	float up = (INV_VIEW_MATRIX * vec4(n_v, 0.0)).y;
	vec2 w = fwidth(at) + 1e-4;
	vec4 n = texture(noise_tex, at / 3.7 + what.y * 9.0);
	vec3 c = tint;
	float rough = 0.85;
	float shine = 0.3;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	float wet = smoothstep(0.0, 0.7, wetness);
	if (what.x < 0.5) {                         // painted
		c *= (0.88 + 0.24 * n.x) * texture(detail_tex, at / 3.0 + what.y).g * 2.0;
		float most = max(tint.r, max(tint.g, tint.b)) + 1e-4;                // letters lit from within: grey ones white, others in their colour
		glow = mix(vec3(0.34, 0.31, 0.26), tint * 3.0, (most - min(tint.r, min(tint.g, tint.b))) / most) * night * what.z;
	} else if (what.x < 1.5) {                  // sheet
		c *= 0.92 + 0.16 * n.x;
		if (what.w > 0.5 && front > 0.5 && front < 1.5) {      // a gate of slats
			c *= 1.0 - 0.35 * seam(at.y, 0.5, 0.03, w.y);
		}
		rough = 0.5;
		shine = 0.5;
	} else if (what.x < 2.5) {                  // a pane to lean on
		c = mix(vec3(0.10, 0.125, 0.125), c, 0.35);
		rough = 0.08;
		shine = 0.9;
	} else if (what.x < 3.5) {                  // concrete
		c *= (0.85 + 0.3 * n.x) * texture(detail_tex, at / 3.0 + what.y).a * 2.0;
	} else if (what.x < 4.5) {                  // upright bars, dark between them
		if (front < 1.5) {
			float bar = max(seam(at.x + face.x * 0.5, 0.115, 0.03, w.x), within(abs(at.y) - face.y * 0.5 + 0.03, 0.03, w.y));
			c = mix(vec3(0.030, 0.030, 0.032), c, bar);
		}
		rough = 0.6;
	} else if (what.x < 5.5) {                  // a sign
		if (front > 0.5 && front < 1.5) {
			float tall = min(face.y * 0.80, face.x * 0.20);      // a narrow sign has a smaller word, not a cut one
			vec2 q = vec2(at.x / (tall * 5.0) + 0.5, 0.5 - at.y / tall);
			float word = 0.0;
			vec2 q_x = dFdx(q) / vec2(4.0, 6.0);       // taken out here: inside the if they are wrong along its edge, a thin frame
			vec2 q_y = dFdy(q) / vec2(4.0, 6.0);
			if (q.x > 0.0 && q.x < 1.0 && q.y > 0.0 && q.y < 1.0) {
				float k = floor(what.w + 0.5);
				word = textureGrad(signs, (vec2(mod(k, 4.0), floor(k / 4.0)) + q) / vec2(4.0, 6.0), q_x, q_y).r;
			}
			vec3 ink = dot(c, vec3(0.3, 0.6, 0.1)) > 0.35 ? vec3(0.03, 0.035, 0.05) : vec3(0.75);
			c = mix(c, ink, word);
			glow = c * night * what.z * 0.9;
		}
		rough = 0.35;
	} else if (what.x < 6.5) {                  // a glazed front
		float bar = max(seam(at.x + face.x * 0.5, 1.5, 0.07, w.x), max(seam(at.y + face.y * 0.5, face.y, 0.14, w.y), seam(at.y + face.y * 0.5 - 2.25, 9.0, 0.06, w.y)));
		vec3 room = vec3(0.05, 0.05, 0.046) * (0.5 + n.y);
		c = mix(room, vec3(0.30), bar);
		glow = vec3(1.0, 0.95, 0.86) * night * what.z * (0.45 + 0.7 * n.y) * (1.0 - bar);
		rough = mix(0.06, 0.5, bar);
		shine = 0.8;
	} else if (what.x < 7.5) {                  // cloth
		c *= mix(1.0, 0.55, step(0.5, fract(at.x / 0.5)) * step(0.5, what.y));
		rough = 0.95;
	} else if (what.x < 8.5) {                  // flowers in boxes
		vec4 leaf = texture(noise_tex, at / 0.6 + what.y);
		c = mix(c * (0.5 + leaf.x), mix(vec3(0.55, 0.05, 0.06), vec3(0.6, 0.25, 0.4), what.y), step(0.60, leaf.y));
		rough = 0.95;
	} else if (what.x < 9.5) {                  // brick
		c *= texture(detail_tex, at / 2.0 + what.y).b * 2.0;
	} else {                                      // a lamp
		glow = c * night * what.z * 3.0;
	}
	c *= 1.0 - 0.25 * wet * step(0.5, up);
	rough -= 0.3 * wet * step(0.5, up);
	if (snow > 0.0) {
		float lies = smoothstep(0.45, 0.8, up) * smoothstep(0.05, 0.4, snow - n.y * 0.2);
		c = mix(c, SNOW_COLOUR, lies);
		rough = mix(rough, 0.85, lies);
	}
	ALBEDO = c;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = shine;
	METALLIC = metal;
	EMISSION = glow + c * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(n_v, 0.0)).xyz, 9.5);
}
