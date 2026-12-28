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
uniform vec4 own_a = vec4(0.429, 0.687, -0.412, 0.166);
uniform vec4 own_b = vec4(1.2, 0.17, 0.82, 0.35);
#define OWN_DEPTH own_b.x
//         // the picture has deeper shades of its own
// A dot of it averages twigs that face here and there, so that less hangs on where it faces, and more comes through
// from all round and less straight from behind.
#define OWN_SIDE own_b.y
#define ROUND own_b.z
#define STRAIGHT own_b.w
#else
uniform vec2 lets_more = vec2(0.0);   // what this tree's crown lets through beyond the others', and beyond that from above
uniform vec4 own_a = vec4(0.429, 0.687, -0.412, 0.166);
uniform vec4 own_b = vec4(1.5, 0.199, 0.42, 0.95);
#define OWN_DEPTH own_b.x
#define OWN_SIDE own_b.y
#define ROUND own_b.z
#define STRAIGHT own_b.w
#endif

uniform vec4 own_l = vec4(0.0);

float crown_lets(float side, float up, float with) {
	float z = own_a.x + lets_more.x + lets_more.y * up + OWN_SIDE * side + own_a.y * openness + own_a.z * up + own_a.w * side * openness + own_l.y * with;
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
	// Only for the sun: a car's lamps throw no shadow, near by they light a crown right through.
	if (own_shade > 0.0 && LIGHT_IS_DIRECTIONAL) {
		// While the twigs' shadow ends in dots it is a part of itself, and this makes up the rest. The tree's own picture
		// throws its shadow on it too: that is the same shade once more, and not one on top of the other.
		float share = crown_lets(side, dot(vec3(INV_VIEW_MATRIX[0].y, INV_VIEW_MATRIX[1].y, INV_VIEW_MATRIX[2].y), LIGHT), dot(VIEW, LIGHT));
		lit = min(lit, max(share, lit - own_shade * (1.0 - share)));
	} else if (!LIGHT_IS_DIRECTIONAL) {
		lit *= 1.0 + own_shade * own_l.x;
	}
	vec3 c = vec3(front) + vec3(1.10, 1.05, 0.50) * glow;
	// Wet leaves shine a little.
	float shine = pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), 24.0) * wetness * 0.18;
	DIFFUSE_LIGHT += c * lit * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += vec3(shine * 0.12) * lit * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
}
