shader_type spatial;
render_mode cull_disabled;
// A mountain stream: a ribbon over its bed, broken water running down it. UV.x across 0..1, UV.y metres down
// it, COLOR.r how steep, COLOR.g 1 where water always runs; the others fill in the rain.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
global uniform float wetness;

varying flat float flow;

void vertex() {
	flow = max(COLOR.g, smoothstep(0.55, 0.95, wetness));
	VERTEX.y -= 0.6 * (1.0 - flow);
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float shore = texture(noise_tex, vec2(UV.x * 0.3, UV.y / 9.0)).x;
	if (x > 0.45 + 0.9 * shore * flow || flow < 0.05) {
		discard;
	}
	float quick = mix(1.1, 3.0, COLOR.r);
	float t = TIME * quick;
	// In metres, so that waves are as wide as they are long. What stands still is the bed: stones the water
	// breaks over, with foam below each. What moves is small.
	vec2 m = vec2(UV.x * mix(1.6, 2.6, COLOR.g), UV.y);
	float bed = texture(noise_tex, m / 3.7).x;
	float below = texture(noise_tex, (m - vec2(0.0, 0.25)) / 3.7).x;
	float a = texture(noise_tex, vec2(m.x, m.y - t) / 1.9).y;
	float b = texture(noise_tex, vec2(m.x + 0.7, m.y - t * 1.35) / 0.83).z;
	float broken = smoothstep(0.52, 0.72, below) + 0.55 * COLOR.r;
	float foam = smoothstep(0.62, 0.92, broken * 0.55 + (a - 0.5) * 0.7 + (b - 0.5) * 0.9 + 0.12);
	// Rounded stones, none in line with another.
	vec2 g = m / 0.55;
	g.x += 0.5 * mod(floor(g.y), 2.0);
	vec2 cell = floor(g);
	vec4 own = texture(noise_tex, (cell + 0.5) * vec2(0.137, 0.219));
	vec2 off = fract(g) - 0.5 - (own.xy - 0.5) * 0.5;
	float size = 0.36 * smoothstep(0.50, 0.75, own.z * 0.5 + bed * 0.5 + 0.08);
	float stone = 1.0 - smoothstep(size * 0.85, size, length(off * vec2(1.0, 0.8)) + (texture(noise_tex, m / 0.7).w - 0.5) * 0.12 + (size < 0.05 ? 1.0 : 0.0));
	vec3 water = mix(vec3(0.030, 0.050, 0.044), vec3(0.085, 0.098, 0.080), texture(noise_tex, m / 0.9).x);
	ALBEDO = mix(mix(water, vec3(0.62, 0.64, 0.62), foam), vec3(0.17, 0.17, 0.155), stone);
	NORMAL = normalize(NORMAL + (TANGENT * (a - 0.5) + BINORMAL * (b - 0.5)) * 0.35);
	ROUGHNESS = mix(mix(0.22, 0.8, foam), 0.55, stone);
	SPECULAR = 0.25;
}
