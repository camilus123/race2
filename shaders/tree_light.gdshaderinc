// Light on leaves and needles, the same for the model near by and the picture far off.
// A twig is no flat board: light wraps round it. What does not bounce goes through and comes out yellower, most of
// all towards someone who looks against the light.
global uniform float wetness;
#ifdef THIN_VARIES
varying float thin_here;
#define thin thin_here
#else
uniform float thin = 0.55;            // how much light comes through a leaf; needles let less through
#endif
varying float through;                // and at this spot: 0 a thick part of the twig, 1 a single leaf

// The share of the sky's light at a spot, with what the leaves round it hand on to each other.
float sky_share(float open) {
	return open / (open + 0.32 * (1.0 - open));
}

// How much of a lamp's or the sun's light the crown itself lets through to a spot. Near by the shadow of its twigs
// says so; further off, where that shadow has ended, this does, from how open the spot is, whether it faces the light
// and how high the light stands. Fitted to the shadow of the twigs on all four trees with the sun in twelve places,
// so that a tree stays as dark and as deep as it was (tools/plantbuilder/trees_follow.py looks at that).
varying float own_shade;              // how far that has taken over: 0 near by, 1 further off
varying float openness;
#ifdef THIN_VARIES
varying flat vec2 lets_here;
#define lets_more lets_here
const float OWN_DEPTH = 1.2;          // the picture has deeper shades of its own
// A dot of it averages twigs that face here and there, so that less hangs on where it faces, and more comes through
// from all round and less straight from behind.
const float OWN_SIDE = 0.17;
const float ROUND = 0.82;
const float STRAIGHT = 0.35;
#else
uniform vec2 lets_more = vec2(0.0);   // what this tree's crown lets through beyond the others', and beyond that from above
const float OWN_DEPTH = 1.5;
const float OWN_SIDE = 0.199;
const float ROUND = 0.42;
const float STRAIGHT = 0.95;
#endif

float crown_lets(float side, float up) {
	float z = 0.429 + lets_more.x + lets_more.y * up + OWN_SIDE * side + 0.687 * openness - 0.412 * up + 0.166 * side * openness;
	return 0.1 + 0.9 * smoothstep(0.0, 1.0, 0.5 + (z - 0.5) * OWN_DEPTH);      // some comes through everywhere
}

void light() {
	float side = dot(NORMAL, LIGHT);
	float front = clamp((side + 0.38) / 1.90, 0.0, 1.0);
#ifdef THIN_VARIES
	front = mix(max(side, 0.0), front, smoothstep(0.0, 0.1, through));      // nothing comes through bark: light falls on it as on the model's
#endif
	float behind = clamp((-side + 0.55) / 1.55, 0.0, 1.0);
	float against = max(dot(-VIEW, LIGHT), 0.0);
	against *= against;
	float glow = thin * through * (behind * ROUND + against * against * STRAIGHT);
	float lit = ATTENUATION;
	if (own_shade > 0.0) {
		// While the twigs' shadow ends in dots it is a part of itself, and this makes up the rest.
		float share = crown_lets(side, dot(vec3(INV_VIEW_MATRIX[0].y, INV_VIEW_MATRIX[1].y, INV_VIEW_MATRIX[2].y), LIGHT));
		lit = max(lit - own_shade * (1.0 - share), lit * share);
	}
	vec3 c = vec3(front) + vec3(1.10, 1.05, 0.50) * glow;
	// Wet leaves shine a little.
	float shine = pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), 24.0) * wetness * 0.18;
	DIFFUSE_LIGHT += c * lit * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += vec3(shine * 0.12) * lit * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
}
