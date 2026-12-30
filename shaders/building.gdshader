shader_type spatial;
// Mountain buildings: one mesh and one material for a whole house (see scripts/track/places.gd).
// UV is metres along and up the surface, UV2.x says what it is made of, COLOR.rgb its colour.

uniform sampler2D stone_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;             // 0 by day .. 1 when the lamps are on
global uniform float wetness;
#include "res://shaders/snow.gdshaderinc"

varying flat float kind;
varying flat float own;

void vertex() {
	kind = UV2.x;
	own = UV2.y;
}

// 1 on a line that comes back every `every` metres, `wide` metres wide; it fades out where it gets finer than a pixel.
float seam(float x, float every, float wide) {
	float w = fwidth(x) + 1e-5;
	float d = abs(fract(x / every + 0.5) - 0.5) * every;
	return (1.0 - smoothstep(wide * 0.5, wide * 0.5 + w, d)) * (1.0 - smoothstep(every * 0.25, every * 0.6, w));
}

void fragment() {
	vec4 n = texture(noise_tex, UV / 3.7 + own);
	vec4 broad = texture(noise_tex, UV / 17.0 + own * 0.7);
	vec3 c = COLOR.rgb;
	float rough = 0.9;
	vec3 glow = vec3(0.0);
	if (kind < 0.5) {                  // plain: frames, shutters, beams
		c *= 0.85 + 0.3 * n.y;
		rough = 0.75;
	} else if (kind < 1.5) {           // plaster, greyer near the ground
		c *= 0.90 + 0.14 * n.x + 0.12 * (broad.x - 0.5);
	} else if (kind < 2.5) {           // rubble stone
		vec3 s = texture(stone_d, UV / 2.6).rgb;
		c *= s * 2.1 * (0.85 + 0.3 * broad.y);
	} else if (kind < 3.5) {           // upright boards with a batten over each joint
		float board = floor(UV.x / 0.22);
		float tone = fract(sin(board * 12.9898 + own * 7.0) * 43758.5);
		float near = 1.0 - smoothstep(0.05, 0.16, fwidth(UV.x));
		float grain = texture(noise_tex, vec2(UV.x / 0.5, UV.y / 6.0)).z;
		c *= mix(1.0, 0.78 + 0.44 * tone, near) * (0.75 + 0.5 * grain) * (0.9 + 0.2 * broad.z);
		c *= 1.0 - 0.65 * seam(UV.x, 0.22, 0.025);
	} else if (kind < 4.5) {           // roof: rows of tiles or sheets, moss and weather in patches
		float row = floor(UV.y / 0.36);
		float x = UV.x + mod(row, 2.0) * 0.15;
		float tone = fract(sin(floor(x / 0.30) * 7.13 + row * 31.7 + own) * 43758.5);
		float near = 1.0 - smoothstep(0.06, 0.22, max(fwidth(UV.x), fwidth(UV.y)));
		c *= mix(1.0, 0.80 + 0.4 * tone, near) * (0.80 + 0.4 * broad.x) * (0.9 + 0.2 * n.w);
		c *= 1.0 - 0.5 * seam(UV.y, 0.36, 0.035);
		c *= 1.0 - 0.3 * seam(x, 0.30, 0.02);
		rough = 0.72;
	} else {                           // window: UV goes 0 to 1 over the glass
		vec2 q = UV;
		vec2 w = fwidth(q) + 1e-4;
		float bar = max(1.0 - smoothstep(0.03, 0.03 + w.x, abs(q.x - 0.5)), 1.0 - smoothstep(0.022, 0.022 + w.y, abs(q.y - 0.62)));
		float drape = smoothstep(0.30, 0.22, abs(abs(q.x - 0.5) - 0.42) * 2.0 + 0.12 * sin(q.y * 7.0));
		vec3 room = mix(vec3(0.018, 0.022, 0.028), vec3(0.20, 0.19, 0.17), drape * 0.8);
		bool lit = COLOR.a > 0.5;
		vec3 lamp = COLOR.rgb * mix(0.75 + 0.5 * (1.0 - q.y), 0.75, drape);
		glow = lit ? lamp * night * 1.7 * (1.0 - bar) : vec3(0.0);
		c = mix(room, vec3(0.55, 0.53, 0.48), bar);
		rough = mix(0.08, 0.7, bar);
	}
	// Rain darkens walls near the ground and roofs all over.
	c *= 1.0 - 0.28 * smoothstep(0.0, 0.7, wetness) * step(kind, 4.5);
	rough -= 0.25 * smoothstep(0.0, 0.7, wetness) * step(3.5, kind) * step(kind, 4.5);
	if (snow > 0.0 && kind < 4.5) {        // on roofs and sills, not on what is upright
		float white = smoothstep(0.35, 0.60, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y) * smoothstep(0.0, 0.25, snow * 1.2 - n.y * 0.5);
		c = mix(c, SNOW_COLOUR, white);
		rough = mix(rough, 0.85, white);
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = kind > 4.5 ? 0.6 : 0.3;
	EMISSION = glow;
}
