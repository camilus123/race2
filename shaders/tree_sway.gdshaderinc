// How a tree moves in the wind, in three layers: the trunk leans and rocks, the boughs bob on it, the needles tremble
// on the boughs. The trees, their pictures further off and the shapes that throw their shadows all use this, so a
// shadow moves with its tree. Every tree has a phase of its own from where it stands, and the gusts travel over the
// land from tree to tree. A layer ends where it has become too small to see.
#include "res://shaders/wind.gdshaderinc"

uniform float sway_bend = 0.14;               // how far the trunk leans in a 20 m/s wind, in radians
uniform float sway_boughs = 1.0;              // how much its boughs bob; a crown whose twigs reach far out needs less for the same
// Of a whole set of trees, so that one moves as its older ones did: see "sway" in trees.json.
uniform float sway_haste = 7.0;               // how fast a trunk rocks
uniform float sway_rock = 1.0;                // how far it rocks about its lean
uniform float sway_metres = 0.0;              // 1: a bend is given in metres at the top, the same for a small and a large tree of a kind
uniform float sway_needles = 1.0;             // how much the leaves tremble, times sway_boughs

const vec2 NEEDLES_TO = vec2(45.0, 75.0);     // metres: whole up to the first, gone from the second
const vec2 BOUGHS_TO = vec2(100.0, 145.0);
const vec2 TRUNKS_TO = vec2(300.0, 600.0);

float own_phase(vec3 foot) {
	return foot.x * 1.7 + foot.z * 2.3;       // smooth, so rounding cannot part a tree from its shadow
}

// Metres the trunk is moved at `up` (0 the foot, 1 the top) of a tree `tall` metres high, `d` metres from the viewer.
// `bend`: its kind's sway_bend.
vec3 trunk_sway(vec3 foot, float up, float tall, float d, float time, float bend) {
	float share = 1.0 - smoothstep(TRUNKS_TO.x, TRUNKS_TO.y, d);
	if (share <= 0.0 || up <= 0.0) {
		return vec3(0.0);                     // the foot stays where it is
	}
	vec4 air = wind_at(time);
	float force = pow(blowing(air, foot.xz) / 20.0, 1.5) * (sway_metres > 0.5 ? bend / tall : bend) * share;
	float own = own_phase(foot);
	float pace = time * sway_haste / sqrt(max(tall, 1.0));                // a tall tree rocks slowly
	float along = 0.62 + sway_rock * (0.24 * sin(pace + own) + 0.10 * sin(pace * 1.73 + own * 1.9));
	float across = sway_rock * 0.16 * sin(pace * 0.91 + own * 1.3);
	// It bends like a rod, more towards the top, and keeps its length. The angle has a soft limit.
	float angle = 1.3 * (1.0 - exp(-force * along / 1.3)) * up;
	vec3 to = vec3(air.x, 0.0, air.y) * sin(angle) + vec3(-air.y, 0.0, air.x) * (force * across * up);
	to.y = cos(angle) - 1.0;
	return to * tall * up;
}

// Metres the bough and its needles are moved on top of that. `v`: the place in the model, one unit tall; `out_m`:
// metres from the trunk, east and south.
vec3 bough_sway(vec3 foot, vec3 v, vec2 out_m, float tall, float d, float time) {
	float share = 1.0 - smoothstep(BOUGHS_TO.x, BOUGHS_TO.y, d);
	float r = length(out_m);
	float reach = max(r - 0.25, 0.0) * smoothstep(0.02, 0.08, v.y);        // nothing on the trunk itself
	if (share <= 0.0 || reach <= 0.0) {
		return vec3(0.0);
	}
	vec4 air = wind_at(time);
	float blow = blowing(air, foot.xz);
	float force = min(blow / 20.0, 1.6) * share;
	vec2 way = out_m / r;
	float own = own_phase(foot) + way.x * 2.1 + way.y * 2.7 + v.y * tall * 0.9;      // each bough at its own moment
	float bob = 0.70 * sin(time * 3.1 + own) + 0.30 * sin(time * 5.3 + own * 1.7);
	vec3 to = vec3(air.x, 0.0, air.y) * (reach * force * (0.07 + 0.05 * bob));
	to.y = reach * force * 0.13 * bob;
	// Needles tremble at a steady pace, a few centimetres at most.
	float fine = sway_needles * (1.0 - smoothstep(NEEDLES_TO.x, NEEDLES_TO.y, d)) * min(0.0025 * blow, 0.05) * smoothstep(0.0, 0.8, reach);
	if (fine > 0.0) {
		float leaf = (v.x * 2.3 + v.z * 1.9 + v.y * 1.1) * tall + foot.x;
		float shake = sin(time * 6.1 + leaf) + 0.5 * sin(time * 9.7 + leaf * 1.7);
		to += vec3(air.x - air.y * 0.6, 0.35, air.y + air.x * 0.6) * (shake * fine);
	}
	return to;
}

// The whole of it for a vertex of a model that is one unit tall and stands upright; `m` is its MODEL_MATRIX.
vec3 tree_sway(vec3 v, mat4 m, float d, float time) {
	if (d >= TRUNKS_TO.y) {
		return v;
	}
	float tall = length(m[1].xyz);
	vec3 foot = m[3].xyz;
	vec3 to = trunk_sway(foot, clamp(v.y, 0.0, 1.0), tall, d, time, sway_bend)
			+ sway_boughs * bough_sway(foot, v, (m * vec4(v.x, 0.0, v.z, 0.0)).xz, tall, d, time);
	// Back into the model, whose three axes stand at right angles.
	return v + vec3(dot(m[0].xyz, to) / dot(m[0].xyz, m[0].xyz), to.y / tall, dot(m[2].xyz, to) / dot(m[2].xyz, m[2].xyz));
}
