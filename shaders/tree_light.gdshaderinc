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

void light() {
	float side = dot(NORMAL, LIGHT);
	float front = clamp((side + 0.38) / 1.90, 0.0, 1.0);
#ifdef THIN_VARIES
	front = mix(max(side, 0.0), front, smoothstep(0.0, 0.1, through));      // nothing comes through bark: light falls on it as on the model's
#endif
	float behind = clamp((-side + 0.55) / 1.55, 0.0, 1.0);
	float against = max(dot(-VIEW, LIGHT), 0.0);
	against *= against;
	float glow = thin * through * (behind * 0.42 + against * against * 0.95);
	vec3 c = vec3(front) + vec3(1.10, 1.05, 0.50) * glow;
	// Wet leaves shine a little.
	float shine = pow(max(dot(NORMAL, normalize(VIEW + LIGHT)), 0.0), 24.0) * wetness * 0.18;
	DIFFUSE_LIGHT += c * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += vec3(shine * 0.12) * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT / PI;
}
