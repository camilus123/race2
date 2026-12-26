shader_type spatial;
// All the lamps of one of the other vehicles on the road, in one piece, so that they cost one draw call: lens, prisms and
// a bowl behind it as in car_lamp.gdshader, and the lit number plate.
// UV: metres from the middle of the lamp. COLOR: r shading, g and b how wide and high the lamp is (metres), a what
// it is: 0 headlamp, 1 fog lamp, 2 tail, 3 reversing, 4 and 5 left and right indicator, 6 rear plate (eighths).

#include "res://shaders/car.gdshaderinc"

uniform vec4 energy = vec4(0.0);      // headlamps, tail lamps, left and right indicators
uniform vec3 plate : source_color = vec3(0.88, 0.88, 0.86);

varying vec3 to_eye;

void vertex() {
	to_eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz - VERTEX;
}

void fragment() {
	int kind = int(COLOR.a * 8.0);
	vec3 e = to_eye / max(length(to_eye), 1e-4);
	vec2 size = max(COLOR.gb * 0.5, vec2(0.004));
	bool bright = kind < 2;
	vec2 at = UV - e.xy / max(abs(e.z), 0.35) * (bright ? 0.045 : 0.03);
	vec2 q = at / size;
	// As high as wide: a round one.
	float rim = abs(size.x - size.y) < 0.006 && bright ? length(q) : max(abs(q.x), abs(q.y));
	float wall = 1.0 - smoothstep(0.80, 1.12, rim);
	float bulb = exp(-dot(at, at) / (0.016 * 0.016));
	float bowl = mix(0.30, 1.0, wall) * (0.62 + 0.45 * exp(-dot(q, q) * 1.3));
	float a = flutes(UV.x, bright ? 0.0125 : 0.0052);
	float b = bright ? 0.0 : flutes(UV.y, 0.0085);
	float grain = 1.0 + 0.16 * a * b + 0.10 * a;
	vec3 up = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 side = across(up, NORMAL);
	vec3 outer = NORMAL;
	vec3 tint = vec3(0.25, 0.23, 0.21);
	vec3 glow = vec3(0.0);
	METALLIC = 0.08;
	ROUGHNESS = 0.5;
	SPECULAR = 0.2;
	if (kind == 6) {
		ALBEDO = plate * COLOR.r;
		ROUGHNESS = 0.4;
		EMISSION = plate * 0.13 * min(energy.y, 1.2);
	} else {
		if (bright) {
			// A metal bowl: light where it mirrors the sky, dark where it mirrors the road, and its edge in shadow.
			vec3 dish = normalize(NORMAL - side * q.x * 0.75 - up * q.y * 0.75 + side * a * 0.12);
			float sky = open_sky(dish, VIEW, INV_VIEW_MATRIX);
			tint = vec3(0.50, 0.51, 0.53) * mix(0.55, 1.15, sky);
			glow = vec3(1.0, 0.95, 0.82) * energy.x;
			NORMAL = normalize(NORMAL + side * a * 0.20 - side * q.x * 0.35 - up * q.y * 0.35);
			METALLIC = 0.35;
		} else {
			tint = kind == 2 ? vec3(1.0, 0.007, 0.005) : (kind > 3 ? vec3(0.89, 0.147, 0.004) : tint);
			glow = kind == 2 ? vec3(1.0, 0.0023, 0.0012) * energy.y : (kind > 3 ? vec3(1.0, 0.214, 0.004) * (kind == 4 ? energy.z : energy.w) : glow);
			NORMAL = normalize(NORMAL + side * a * 0.30 + up * b * 0.22 - side * q.x * 0.35 - up * q.y * 0.35);
		}
		ALBEDO = 0.8 * tint * (bowl + bulb * 0.5) * grain * COLOR.r * mix(1.0, open_sky(NORMAL, VIEW, INV_VIEW_MATRIX), 0.4);
		EMISSION = glow * (0.22 + 0.55 * bowl + 1.1 * bulb) * grain;
	}
	CLEARCOAT = open_sky(outer, VIEW, INV_VIEW_MATRIX) * (kind == 6 ? 0.0 : 1.0);
	CLEARCOAT_ROUGHNESS = 0.03;
}
