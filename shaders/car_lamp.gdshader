shader_type spatial;
// A coloured lamp: a smooth outer lens, fine prisms on its inside, and a bowl with a bulb some way behind it, which
// shifts against the lens as one walks past. All drawn on one flat piece.
// UV: metres from the middle of the lamp's chamber. COLOR: r shading, g and b the chamber's half width and half
// height (1 = half a metre), a how coloured the lens is (0 = clear, a little smoked).

#include "res://shaders/car.gdshaderinc"

uniform vec3 colour : source_color = vec3(0.6, 0.01, 0.01);
uniform vec3 glow : source_color = vec3(1.0, 0.03, 0.015);
uniform float energy = 0.0;
uniform float depth = 0.045;
uniform float prisms = 1.0;       // 0: a smooth modern lamp

varying vec3 to_eye;

void vertex() {
	to_eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz - VERTEX;
}

void fragment() {
	vec3 e = to_eye / max(length(to_eye), 1e-4);
	vec2 size = max(COLOR.gb * 0.5, vec2(0.004));
	// Where the line of sight, bent by the lens, meets the bowl.
	vec2 at = UV - e.xy / max(abs(e.z), 0.35) * depth * 0.7;
	vec2 q = at / size;
	vec2 edge = abs(q);
	float wall = 1.0 - smoothstep(0.80, 1.12, max(edge.x, edge.y));
	float bulb = exp(-dot(at, at) / (0.016 * 0.016));
	float bowl = mix(0.30, 1.0, wall) * (0.62 + 0.45 * exp(-dot(q, q) * 1.3));
	// Prisms: fine upright flutes, crossed by wider ones.
	float a = flutes(UV.x, 0.0052) * prisms;
	float b = flutes(UV.y, 0.0085) * prisms;
	vec3 up = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 side = across(up, NORMAL);
	vec3 smooth_normal = NORMAL;
	NORMAL = normalize(NORMAL + side * a * 0.30 + up * b * 0.22 - side * q.x * 0.35 - up * q.y * 0.35);
	vec3 tint = mix(vec3(0.25, 0.23, 0.21), colour, COLOR.a);
	float grain = 1.0 + 0.16 * a * b + 0.10 * a;
	ALBEDO = 0.8 * tint * (bowl + bulb * 0.5) * grain * COLOR.r;
	// Hardly any metal, and not smooth: prisms that mirrored the sun made a lamp that is off look like one that is on.
	METALLIC = 0.08;
	ROUGHNESS = 0.5;
	SPECULAR = 0.2;
	float sky = open_sky(NORMAL, VIEW, INV_VIEW_MATRIX);
	ALBEDO *= mix(1.0, sky, 0.4);
	CLEARCOAT = open_sky(smooth_normal, VIEW, INV_VIEW_MATRIX);
	CLEARCOAT_ROUGHNESS = 0.03;
	EMISSION = glow * energy * (0.22 + 0.55 * bowl + 1.1 * bulb) * grain;
}
