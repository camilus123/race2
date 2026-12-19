// Shared by the terrain and the road verge so the two match exactly where they meet.

// Whole-number hash. (The usual sin() hash loses precision a few kilometres from the origin, and
// then two shaders, or two neighbouring cells, can disagree about the same point, which shows as
// straight-edged patches.)
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float(n >> 8u) * (1.0 / 16777216.0);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.03) * 0.25 + noise(p * 4.01) * 0.125 + noise(p * 8.07) * 0.125;
}

// Two octaves: enough for the broad patches, at half the cost of fbm.
float fbm2(vec2 p) {
	return noise(p) * 0.62 + noise(p * 2.03) * 0.38;
}

// Grassland colour at a world position, `d` metres from the viewer: dry gold and green grass,
// damp green hollows, dark scrub, bare dirt and drifts of wildflowers.
vec3 ground_grass(sampler2D grass_tex, sampler2D macro_tex, vec2 xz, float d, out float big, out float mid) {
	float near_w = 1.0 - smoothstep(20.0, 120.0, d);
	big = fbm(xz * 0.004);
	mid = fbm(xz * 0.05);
	vec3 fine = texture(grass_tex, xz / 3.3).rgb;
	vec3 grass = mix(texture(grass_tex, xz / 31.0 + vec2(0.37, 0.11)).rgb, fine, near_w * 0.8);
	grass *= mix(1.0, dot(texture(macro_tex, xz / 190.0).rgb, vec3(0.33)) * 3.4, 0.5);
	// Green in the damp folds, dry gold on the open slopes.
	float dry = clamp(big * 1.5 - 0.25 + (mid - 0.5) * 0.6, 0.0, 1.0);
	grass *= mix(vec3(0.80, 1.36, 0.56), vec3(1.55, 1.46, 0.90), dry);
	// Lush green patches.
	float damp = smoothstep(0.50, 0.64, fbm2(xz * 0.0125 + 3.7));
	grass = mix(grass, grass * vec3(0.52, 0.92, 0.46), damp * 0.85);
	// Darker scrub so distant hills are not one flat colour.
	float scrub = smoothstep(0.52, 0.66, fbm2(xz * 0.021 + 7.3));
	grass = mix(grass, grass * vec3(0.42, 0.55, 0.36), scrub * (0.35 + 0.4 * (1.0 - near_w)));
	// Bare dirt where the grass has worn thin.
	float bare = smoothstep(0.65, 0.75, fbm2(xz * 0.034 + 11.7) + (noise(xz * 0.9) - 0.5) * 0.12 * near_w);
	// Tufts of grass survive inside the bare patches.
	bare *= mix(1.0, smoothstep(0.3, 0.7, noise(xz * 0.8)), 0.6);
	vec3 dirt = vec3(0.19, 0.145, 0.10) * (0.7 + 1.2 * dot(mix(texture(grass_tex, xz / 31.0).rgb, fine, near_w), vec3(0.33)));
	grass = mix(grass, dirt, bare * mix(0.3, 0.7, near_w));
	// Wildflowers: drifts of orange, yellow and violet. Single blooms up close, a wash of colour far off.
	float field = smoothstep(0.56, 0.68, fbm2(xz * 0.017 + 41.0)) * (1.0 - bare);
	float kind = noise(xz * 0.009 + 90.0);
	vec3 bloom = mix(mix(vec3(0.95, 0.42, 0.04), vec3(0.92, 0.78, 0.10), smoothstep(0.42, 0.48, kind)), vec3(0.36, 0.22, 0.62), smoothstep(0.53, 0.59, kind));
	vec2 cell = floor(xz * 7.0);
	vec2 in_cell = fract(xz * 7.0) - 0.5 - (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 0.6;
	float size = 0.10 + 0.14 * hash(cell + 1.7);
	float dot_w = step(0.87, hash(cell)) * (1.0 - smoothstep(size * 0.6, size, length(in_cell)));
	float close = 1.0 - smoothstep(12.0, 50.0, d);
	grass = mix(grass, bloom * (0.75 + 0.4 * hash(cell + 5.5)), field * mix(0.07, max(dot_w * 0.9, 0.03), close));
	return grass;
}
