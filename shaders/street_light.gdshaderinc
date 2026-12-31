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
const float AROUND = 0.5;
const float LAMP_SNOW = 0.54;               // snow throws back ten times as much as asphalt: more of it than this and night turns into day

// How much of the light of the warm and of the white lamps falls on a place. A plant asks for each corner of its
// leaves and not for each dot of the picture.
vec2 street_lamps(vec2 at) {
	if (street_light_on <= 0.0) {
		return vec2(0.0);
	}
	vec2 uv = (at - street_light_rect.xy) * street_light_rect.zw;
	vec2 v = textureLod(street_light_map, uv, 0.0).rg;
	// And what comes back from the lit streets and houses all round: a tree away from the lamps is not black in a town.
	vec2 around = textureLod(street_light_map, uv, 6.0).rg;
	return (v * v * LAMP_MOST + around * AROUND) * street_light_on;
}

// And on leaves so many metres up: the lamps stand among the crowns, and what they do not reach stays dark.
vec3 lamps_on_leaves(vec2 v, float above) {
	return (v.x * LAMP_WARM + v.y * LAMP_WHITE) * (0.85 * (1.0 - 0.86 * smoothstep(4.0, 13.0, above)) * LAMP_GAIN);
}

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

// The same on snow. n: which way the snow faces there, with its lumps and ruts. The picture from above grows brighter
// towards a lamp, so it also tells from which side the light comes: what leans away from there lies in the shade.
// lying: how much of the spot is snow; what is not has the plain light.
vec3 street_light_on_snow(vec3 at, vec3 n, float lying) {
	if (street_light_on <= 0.0) {
		return vec3(0.0);
	}
	vec2 uv = (at.xz - street_light_rect.xy) * street_light_rect.zw;
	vec2 v = textureLod(street_light_map, uv, 0.0).rg;
	vec2 east = textureLod(street_light_map, uv + vec2(3.0 * street_light_rect.z, 0.0), 0.0).rg;
	vec2 south = textureLod(street_light_map, uv + vec2(0.0, 3.0 * street_light_rect.w), 0.0).rg;
	float here = v.x + v.y + 0.02;
	vec2 way = vec2(east.x + east.y + 0.02 - here, south.x + south.y + 0.02 - here) * (3.6 / here);
	way *= 1.6 / max(length(way), 1.6);
	float leans = clamp(n.y + dot(n.xz, way), 0.20, 1.7);
	v *= v * LAMP_MOST;
	// On a white ground the eye takes much of the yellow for white. In full it looked like sand.
	return (v.x * mix(LAMP_WARM, vec3(0.86, 0.74, 0.60), 0.6 * lying) + v.y * LAMP_WHITE) * street_light_on * LAMP_GAIN * mix(1.0, leans * LAMP_SNOW, lying);
}
