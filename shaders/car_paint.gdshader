shader_type spatial;
render_mode cull_disabled;
// Car paint: a deep colour that does not shine by itself, under a clear, sharp lacquer. Silver has metal flakes in
// the colour: it takes part of its brightness from what it mirrors, so it is brighter towards
// the sky. Only part: with more metal the bumpers and lower sides, which mirror the road, looked like another paint.

#include "res://shaders/car.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.6, 0.02, 0.03);
uniform float flakes : hint_range(0.0, 1.0) = 0.0;
// Snow that has gathered on a car that is driven: 0 none, 1 a closed coat. Each car has its own amount.
instance uniform float coat : hint_range(0.0, 1.0) = 0.0;

varying vec3 at;        // on the car itself, so that the snow stays where it is as the car goes along
varying vec3 facing;

float speck(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float patches(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(0.0, 1.0, fract(p));
	return mix(mix(speck(i), speck(i + vec2(1.0, 0.0)), f.x), mix(speck(i + vec2(0.0, 1.0)), speck(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	at = VERTEX;
	facing = NORMAL;
}

void fragment() {
	ALBEDO = paint * COLOR.rgb;
	SPECULAR = 0.0;
	ROUGHNESS = 0.45;
	METALLIC = 0.6 * flakes;
	ALBEDO *= mix(1.0, mix(0.64, 1.14, open_sky(NORMAL, VIEW, INV_VIEW_MATRIX)), flakes);
	// Seen almost flat any lacquer turns into a mirror; held back a little, so that the paint keeps its colour there.
	float flat_on = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	CLEARCOAT = 0.9 * open_sky(NORMAL, VIEW, INV_VIEW_MATRIX) * (1.0 - 0.62 * pow(flat_on, 3.0));
	CLEARCOAT_ROUGHNESS = 0.03;
	if (coat > 0.0 && FRONT_FACING) {
		// Less on the bonnet, which is warm.
		float level = smoothstep(0.62, 0.90, normalize(facing).y);
		float much = coat * mix(1.0, 0.72, smoothstep(0.5, 1.1, -at.z) * smoothstep(1.25, 1.05, at.y));
		float rag = 0.65 * patches(at.xz * 3.7) + 0.35 * patches(at.xz * 17.0 + 5.0);
		float lies = level * smoothstep(0.0, 0.42, much * 1.25 - rag * 0.85) * 0.88;
		ALBEDO = mix(ALBEDO, SNOW_COLOUR, lies);
		METALLIC *= 1.0 - lies;
		ROUGHNESS = mix(ROUGHNESS, 0.85, lies);
		SPECULAR = 0.3 * lies;
		CLEARCOAT *= 1.0 - lies;
	}
	EMISSION = ALBEDO * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, normalize(mat3(INV_VIEW_MATRIX) * NORMAL), 0.0);
}
