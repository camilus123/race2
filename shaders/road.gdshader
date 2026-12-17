shader_type spatial;
// Asphalt with painted lines. UV.x: 0..1 across the lanes (outside = shoulder), UV.y: metres along the road.

uniform float road_width = 9.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float across = UV.x * road_width;   // metres from the left edge
	vec2 m = vec2(across, UV.y);
	float grain = noise(m * 9.0) * 0.5 + noise(m * 1.3) * 0.5;
	vec3 asphalt = mix(vec3(0.085, 0.087, 0.09), vec3(0.14, 0.14, 0.145), grain);
	vec3 gravel = mix(vec3(0.33, 0.30, 0.25), vec3(0.46, 0.42, 0.36), noise(m * 5.0));
	// The verge beyond the shoulder fades to the scrub colour of the terrain.
	float verge = smoothstep(0.3, 0.75, max(-UV.x, UV.x - 1.0));
	gravel = mix(gravel, vec3(0.36, 0.33, 0.17) * (0.8 + 0.4 * noise(m * 0.9)), verge);
	float aa = fwidth(across) * 1.2;

	// White edge lines, double yellow centre line.
	float edge = min(abs(across - 0.35), abs(across - (road_width - 0.35)));
	float white = 1.0 - smoothstep(0.06, 0.06 + aa, edge);
	float centre = abs(abs(across - road_width * 0.5) - 0.12);
	float yellow = 1.0 - smoothstep(0.05, 0.05 + aa, centre);
	float wear = 0.75 + 0.25 * noise(m * 2.0);

	vec3 c = asphalt;
	c = mix(c, vec3(0.80, 0.80, 0.78), white * wear);
	c = mix(c, vec3(0.85, 0.62, 0.08), yellow * wear);
	float on_road = smoothstep(-0.02, 0.02, UV.x) * (1.0 - smoothstep(0.98, 1.02, UV.x));
	c = mix(gravel, c, on_road);
	ALBEDO = c;
	ROUGHNESS = mix(0.95, 0.78, on_road);
}
