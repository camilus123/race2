// The far terrain's ground at a place, exactly as its triangles run, for whatever has to stand on it.

// How far the near ground has gone over to the far ground's shape, `d` metres from the viewer.
float far_share(float d, float swap) {
	return smoothstep(swap - 260.0, swap - 25.0, d);
}

vec3 far_normal(float packed) {
	float a = floor(packed / 2048.0);
	vec2 n = (vec2(a, packed - a * 2048.0) - 1000.0) / 1000.0;
	return vec3(n.x, sqrt(max(1.0 - dot(n, n), 0.0)), n.y);
}

// xyz the normal, w the height. The texture is made by GroundCover.far_ground.
vec4 far_ground(sampler2D ground, vec4 grid, vec2 p) {
	vec2 q = (p - grid.xy) / grid.z;
	ivec2 i = ivec2(floor(q));
	vec2 f = q - vec2(i);
	vec2 a = texelFetch(ground, i, 0).rg;
	vec2 b = texelFetch(ground, i + ivec2(1, 0), 0).rg;
	vec2 c = texelFetch(ground, i + ivec2(0, 1), 0).rg;
	vec2 e = texelFetch(ground, i + ivec2(1, 1), 0).rg;
	// Two triangles: corner, east, south-east and corner, south-east, south.
	vec3 w = f.x > f.y ? vec3(1.0 - f.x, f.x - f.y, f.y) : vec3(1.0 - f.y, f.y - f.x, f.x);
	vec2 side = f.x > f.y ? b : c;
	return vec4(normalize(far_normal(a.g) * w.x + far_normal(side.g) * w.y + far_normal(e.g) * w.z), a.r * w.x + side.r * w.y + e.r * w.z);
}
