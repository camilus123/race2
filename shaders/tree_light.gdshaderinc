// Light on leaves and needles, the same for the model near by and the picture far off.
// A twig is no flat board: light wraps round it. What does not bounce goes through and comes out yellower, most of
// all towards someone who looks against the light.
global uniform float wetness;
global uniform vec3 light_from;       // where the sun stands, or the moon
#ifdef THIN_VARIES
varying vec4 thin_here;               // four in one, as the engine takes 32 varyings and no more
#define thin thin_here.x
#define covered thin_here.y           // how far other boughs stand between the spot and the light
#define own_shade thin_here.z
#define openness thin_here.w
#else
uniform float thin = 0.55;            // how much light comes through a leaf; needles let less through
#endif
varying float through;                // and at this spot: 0 a thick part of the twig, 1 a single leaf

// The share of the sky's light at a spot, with what the leaves round it hand on to each other. `deep`: how much of that
// darkening is left; a crown of light leaves hands on more than this takes for granted.
float sky_share(float open, float deep) {
	return max(mix(1.0, open / (open + 0.32 * (1.0 - open)), deep), 0.08);
}

// How much of the sun's light the crown itself lets through to a spot. Near by the shadow of its twigs says so;
// further off, where that shadow has ended, this does, from how open the spot is, whether it faces the light, how high
// the light stands and whether one looks along with it: what one sees with the sun behind one is mostly what it
// reaches. Fitted to the shadow of the twigs on the trees under seven kinds of light as the game shows them, tone curve
// and all, so that a tree stays as light and as deep as it was (tools/plantbuilder/trees_follow.py looks at that).
#ifndef THIN_VARIES
varying float own_shade;              // how far that has taken over: 0 near by, 1 further off
varying float openness;
#endif
// Where the spot is in the crown, from the foot, in heights of the tree and as if it were as wide as it is tall; and how
// much taller than wide it is.
varying vec3 in_crown;
#ifdef THIN_VARIES
// A dot of the picture averages twigs that face here and there, so that less hangs on where it faces, and more comes
// through from all round and less straight from behind.
varying flat vec4 lets_here;          // lets_more, and 0 to 1: a crown so dense that much of it lies in deep shade, as a spruce's
varying flat vec4 crown_here;         // crown_form, and slender
#define lets_more lets_here.xyz
#define dense_here lets_here.w
const vec4 LETS = vec4(0.426, 0.768, -0.570, 0.185);       // at all; for a spot that is open; for a light from above; for one that is open and faces it
const float THICK = -0.039;         // what it loses on its way through the crown, for each height of the tree
const float OWN_SIDE = 0.018;         // for one that faces the light
const float WITH = 0.195;             // for looking along with it
const float OWN_DEPTH = 1.150;        // how sharply light and shade part
const float DENSE_DEPTH = 1.900;      // OWN_DEPTH of a dense one, and the amount of light that is neither light nor shade
const float DENSE_MIDDLE = 0.380;
const float ROUND = 0.152;
const float STRAIGHT = 0.250;
const float HIGH = 0.062;            // for a spot high up: openness counts the trees round about, the shadow of the twigs does not
const float LAMP = -0.035;
const float COVERED = -0.260;           // for one that has other boughs between it and the light, see tree_far.gdshader
#else
uniform vec3 crown_form = vec3(0.04, -0.04, 0.0);
varying flat float slender;
#define crown_here vec4(crown_form, slender)
uniform vec3 lets_more = vec3(0.0);   // what this tree's crown lets through beyond the others', beyond that from above, and for one who looks along with the light
const vec4 LETS = vec4(0.449, 0.659, -0.362, 0.072);
const float THICK = 0.669;
const float OWN_SIDE = 0.166;
const float WITH = 0.032;
const float OWN_DEPTH = 1.300;
const float ROUND = 0.420;
const float STRAIGHT = 0.950;
const float HIGH = -0.327;
const float LAMP = 0.055;             // the twigs that are left are darker, for the light of the sky; not so for a lamp's
#endif

// How far to go from a spot towards the sun, in heights of the tree, to be in front of the card that throws the tree's
// shadow from afar. It stands upright in the trunk and faces the light, and would put half of the crown in a shade that
// crown_lets() has made already. Seen from the sun the spot stays where it is, so what stands before the tree shades it
// as ever.
const float CLEAR = 0.05;             // and this much further, as the shadow has a soft edge; the card stands as far behind the trunk
float before_card() {
	float flat_part = length(light_from.xz);
	return clamp(CLEAR - dot(in_crown.xz, light_from.xz) / max(crown_here.w * flat_part * flat_part, 0.01), 0.0, 0.7);
}

// How far the light has come through the crown to this spot, in heights of the tree. The crown is taken for a round body
// whose width squared at a height y is crown_form.x + crown_form.y * y + crown_form.z * y * y.
float way_from(vec3 at, vec3 to_light) {
	vec4 f = crown_here;
	vec2 l = to_light.xz * f.w;
	float a = max(dot(l, l) - f.z * to_light.y * to_light.y, 0.001);
	float b = dot(at.xz, l) - (0.5 * f.y + f.z * at.y) * to_light.y;
	float c = dot(at.xz, at.xz) - f.x - (f.y + f.z * at.y) * at.y;
	float w = sqrt(max(b * b - a * c, 0.0));
	return clamp((w - b - max(-w - b, 0.0)) / a, 0.0, 0.6);
}

float way_through(vec3 to_light) {
	return way_from(in_crown, to_light);
}

// How far the crown shades a spot on the bark, 0 to 1. That round body reaches down to the ground, the leaves only to the
// height `from`: below it the light comes in from the side.
float crown_over(vec3 to_light, float from) {
	vec3 way = to_light * vec3(crown_here.w, 1.0, crown_here.w);
	return smoothstep(0.0, 0.10, way_from(in_crown + way * (max(from - in_crown.y, 0.0) / max(to_light.y, 0.05)), to_light));
}

float crown_lets(float side, vec3 to_light, float with) {
	float up = to_light.y;
	float z = LETS.x + lets_more.x + (LETS.z + lets_more.y) * up + OWN_SIDE * side + LETS.y * openness + LETS.w * side * openness + (WITH + lets_more.z) * with + HIGH * (in_crown.y - 0.5) - THICK * way_through(to_light);
#ifdef THIN_VARIES
	z -= COVERED * covered;
#endif
#ifdef THIN_VARIES
	return 0.1 + 0.9 * smoothstep(0.0, 1.0, 0.5 + (z - mix(0.5, DENSE_MIDDLE, dense_here)) * mix(OWN_DEPTH, DENSE_DEPTH, dense_here));      // some comes through everywhere
#else
	return 0.1 + 0.9 * smoothstep(0.0, 1.0, 0.5 + (z - 0.5) * OWN_DEPTH);      // some comes through everywhere
#endif
}

// A lamp throws no shadow and would light every leaf of a crown at once: a wall of light in the headlights. This share is
// what the leaves in front would leave of it, and about what the old trees gave back.
const float FROM_LAMP = 0.5;

#ifdef THIN_VARIES
uniform float froms[16];              // crown_from of each model
varying flat vec4 mine;               // the tree's tint, and its model
#define crown_from froms[int(mine.w + 0.5)]
#endif

#ifdef WOOD
uniform float crown_from = 0.0;       // at what height its leaves begin
void light() {
	float lit = ATTENUATION;
	if (LIGHT_IS_DIRECTIONAL) {
		lit *= 1.0 - 0.9 * own_shade * crown_over(mat3(INV_VIEW_MATRIX) * LIGHT, crown_from);
	}
	DIFFUSE_LIGHT += lit * max(dot(NORMAL, LIGHT), 0.0) * LIGHT_COLOR / PI;
	float shine = pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), mix(8.0, 40.0, wetness));
	SPECULAR_LIGHT += vec3(shine * mix(0.01, 0.06, wetness)) * lit * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
}
#else
void light() {
	float side = dot(NORMAL, LIGHT);
#if defined(IN_CROWN) || defined(THIN_VARIES)
	float front = clamp((side + 0.38) / 1.38, 0.0, 1.0);        // all of it on a leaf that faces the light
#else
	float front = clamp((side + 0.38) / 1.90, 0.0, 1.0);
#endif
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
		// While the twigs' shadow ends in dots it is a part of itself, and this makes up the rest. What another tree
		// shades is not made darker still.
		float share = crown_lets(side, mat3(INV_VIEW_MATRIX) * LIGHT, dot(VIEW, LIGHT));
#ifdef THIN_VARIES
		share = mix(1.0 - 0.9 * crown_over(mat3(INV_VIEW_MATRIX) * LIGHT, crown_from), share, smoothstep(0.0, 0.1, through));
#endif
		lit = min(lit, max(share, lit - own_shade * (1.0 - share)));
	} else if (!LIGHT_IS_DIRECTIONAL) {
#ifdef THIN_VARIES
		float leaf = smoothstep(0.0, 0.1, through);           // the trunk stands in the light, as the model's does
		lit *= mix(1.0, FROM_LAMP * (1.0 + own_shade * LAMP), leaf);
#else
		lit *= FROM_LAMP * (1.0 + own_shade * LAMP);
#endif
	}
	vec3 c = vec3(front) + vec3(1.10, 1.05, 0.50) * glow;
	// Wet leaves shine a little.
	float shine = pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), 24.0) * wetness * 0.18;
	DIFFUSE_LIGHT += c * lit * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += vec3(shine * 0.12) * lit * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
}
#endif
