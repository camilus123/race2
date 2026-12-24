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
	float a = texture(noise_tex, vec2(UV.x * 0.55, (UV.y - t) / 3.1)).y;
	float b = texture(noise_tex, vec2(UV.x * 0.9 + 0.4, (UV.y - t * 1.35) / 1.7)).z;
	float foam = smoothstep(0.62 - 0.24 * COLOR.r, 0.86 - 0.24 * COLOR.r, a * 0.6 + b * 0.55);
	ALBEDO = mix(vec3(0.030, 0.050, 0.048), vec3(0.70, 0.70, 0.67), foam);
	NORMAL = normalize(NORMAL + TANGENT * (a - 0.5) * 0.9 + BINORMAL * (b - 0.5) * 0.9);
	ROUGHNESS = mix(0.08, 0.7, foam);
	SPECULAR = 0.25;
}
