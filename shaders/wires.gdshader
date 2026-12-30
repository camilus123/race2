shader_type spatial;
render_mode unshaded, cull_disabled;
// Telephone wires. In a storm that the Wind setting adds to the weather they swing out about the line between their
// poles; without it they hang still. UV.x: how low the wire hangs here, 1 in the middle of a span. COLOR: rg the way
// the span runs (east, south), b a moment of its own.
#include "res://shaders/wind.gdshaderinc"

global uniform float wind_extra;   // metres a second the setting adds

uniform vec3 colour : source_color = vec3(0.04, 0.04, 0.045);

const float SAG = 1.1;             // metres in the middle of a span, as in road_furniture.gd

void vertex() {
	if (wind_extra > 0.0 && UV.x > 0.0) {
		vec4 air = wind_at(TIME);
		vec2 run = normalize(COLOR.rg * 2.0 - 1.0);
		vec2 aside = vec2(-run.y, run.x);
		vec2 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
		float gust = blowing(air, at) / max(air.z, 0.1);
		float own = COLOR.b * 6.2832;
		float hit = dot(air.xy, aside) * gust * wind_extra / 39.0;
		float angle = 1.1 * hit + 0.22 * min(wind_extra / 20.0, 1.0) * (sin(TIME * 3.0 + own) + 0.4 * sin(TIME * 5.1 + own * 2.0));
		VERTEX.xz += aside * (sin(angle) * SAG * UV.x);
		VERTEX.y += (1.0 - cos(angle)) * SAG * UV.x;
	}
}

void fragment() {
	ALBEDO = colour;
}
