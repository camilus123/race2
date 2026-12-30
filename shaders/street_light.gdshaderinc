// The light of the street lamps of a city, worked out beforehand (tools/trackbuilder/ljubljana/thing_light.py): a picture
// of the city from above, red for the warm lamps and green for the white ones. scripts/track/street_things.gd hands it
// over and says how far the lamps are on. Tracks without it pay one comparison.
//
// In fragment(), at the very end:   EMISSION += ALBEDO * street_light(place in the world, facing in the world, metres above the ground);
global uniform sampler2D street_light_map : filter_linear_mipmap, repeat_disable;
global uniform vec4 street_light_rect;      // its north-west corner, x and z, and one over its size
global uniform float street_light_on;       // 0 by day, 1 at night

const vec3 LAMP_WARM = vec3(1.0, 0.60, 0.27);
const vec3 LAMP_WHITE = vec3(0.80, 0.90, 1.0);
const float LAMP_MOST = 1.6;                // the brightest the picture can hold, as in thing_light.py
const float LAMP_GAIN = 1.0;

vec3 street_light(vec3 at, vec3 n, float above) {
	if (street_light_on <= 0.0) {
		return vec3(0.0);
	}
	vec2 uv = (at.xz + n.xz * 2.4 - street_light_rect.xy) * street_light_rect.zw;      // a wall has the light that falls before it
	vec2 v = textureLod(street_light_map, uv, 0.0).rg;
	v *= v * LAMP_MOST;
	float facing = n.y > 0.0 ? mix(0.62, 1.0, n.y) : mix(0.62, 0.22, -n.y);
	float high = 1.0 - 0.93 * smoothstep(5.0, 13.0, above);         // the lamps shine down: upper floors have what comes back from the street
	return (v.x * LAMP_WARM + v.y * LAMP_WHITE) * facing * high * street_light_on * LAMP_GAIN;
}
