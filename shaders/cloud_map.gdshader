shader_type canvas_item;
render_mode blend_disabled, unshaded;
// Clouds with real depth, worked out a small piece at a time into a picture of the whole sky.
// Every point of the picture is a direction; along it the shader walks through a layer of cloud,
// asking at each step how thick the cloud is there and how much sunlight reaches that spot.
// Out: r = sunlight scattered towards the eye, g = light from the rest of the sky,
// b = how far away the cloud is (0 near .. 1 at the horizon), a = how much sky it hides.

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler3D detail_tex : filter_linear, repeat_enable;
uniform float map_size = 2048.0;
uniform vec3 origin = vec3(0.0);        // where the eye is, world metres
uniform vec2 drift = vec2(0.0);         // metres the wind has carried the clouds so far
uniform float churn = 0.0;              // slow change of shape, in metres of travel through the noise
uniform vec3 light_dir = vec3(0.0, 1.0, 0.0);
uniform float cover = 0.4;              // 0 clear .. 1 closed
uniform float base_h = 1400.0;          // metres above the sea
uniform float thick = 900.0;
uniform float dense = 1.0;
uniform float sheet = 0.0;              // 0 separate heaps .. 1 one layer with a lumpy underside

const float FAR = 42000.0;
const int STEPS = 128;
const int LIGHT_STEPS = 5;

vec3 map_dir(vec2 uv) {
	vec2 q = (uv - 0.5) / 0.49;
	float r = length(q);
	float y = pow(max(1.0 - r, 0.0), 1.0 / 0.75);
	float h = sqrt(max(1.0 - y * y, 0.0));
	return vec3(q.x / max(r, 1e-5) * h, y, q.y / max(r, 1e-5) * h);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// How much cloud there is at a point. `fine` adds the small shapes that eat into the edges.
float cloud(vec3 p, bool fine) {
	float hf = (p.y - base_h) / thick;
	if (hf <= 0.0 || hf >= 1.0) {
		return 0.0;
	}
	vec2 w = p.xz - drift;
	float big = textureLod(noise_tex, w / 13000.0 + vec2(churn * 0.000004, 0.0), 2.0).r;
	float mid = textureLod(noise_tex, w / 4300.0 + vec2(0.37, 0.61) - vec2(0.0, churn * 0.00001), 3.5).r;
	float level = 1.0 - cover;
	if (big * 0.56 + mid * 0.32 + 0.25 < level - 0.04) {
		return 0.0;             // open sky here whatever the lumps add: no need to look further
	}
	// A slow third dimension, so that a cloud is not the same shape all the way up.
	vec3 q0 = vec3(w.x, p.y * 1.6, w.y) / 5200.0 + vec3(0.0, churn * 0.00002, 0.0);
	float lump = textureLod(detail_tex, q0, 0.0).r;
	float lump2 = textureLod(detail_tex, q0 * 2.7 + 0.43, 0.0).r;
	float n = big * 0.56 + mid * 0.32 + (0.5 - lump) * 0.34 + (0.5 - lump2) * mix(0.26, 0.10, sheet);
	// Cover: where the noise is above a level there is cloud; the level sinks as the sky closes.
	float d = smoothstep(level - 0.04, level + 0.16, n);
	// Heaps are flat underneath and tallest in their middle; a layer fills its whole height.
	// A closed layer is not a slab either: its underside hangs lower in places and its top rolls.
	float belly = sheet * 0.26 * (1.0 - smoothstep(0.30, 0.70, mid + (0.5 - lump) * 0.5));
	float top = mix(mix(0.30, 1.0, d), mix(0.55, 1.0, smoothstep(0.3, 0.7, big)), sheet);
	float rise = smoothstep(belly, belly + mix(0.10, 0.16, sheet), hf);
	float fall = 1.0 - smoothstep(top * 0.55, top, hf);
	d *= rise * fall;
	if (d <= 0.0) {
		return 0.0;
	}
	if (fine) {
		vec3 q = vec3(w.x, p.y * 1.3, w.y) / mix(1250.0, 1700.0, sheet) + vec3(0.0, churn * 0.00006, 0.0);
		float e = textureLod(detail_tex, q, 0.0).r * 0.42 + textureLod(detail_tex, q * 2.9 + 0.31, 0.0).r * 0.33
			+ textureLod(detail_tex, q * 7.3 + 0.67, 0.0).r * 0.25;
		// Fair-weather heaps are ragged: their tops boil and their edges fray, more so higher up.
		float eat = min(e * mix(mix(1.0, 1.4, hf), 0.62, sheet), 0.97);
		// Heaps have firm edges: once inside one it is solid cloud within a few tens of metres.
		d = clamp((d - eat) / (1.0 - eat) * mix(2.0, 1.8, sheet), 0.0, 1.0);
	}
	return d * dense;
}

void fragment() {
	vec2 uv = FRAGCOORD.xy / map_size;
	vec3 d = map_dir(uv);
	vec4 out_c = vec4(0.0);
	if (d.y > 0.004) {
		float t0 = max(base_h - origin.y, 0.0) / d.y;
		float t1 = min((base_h + thick - origin.y) / d.y, FAR);
		if (t1 > t0) {
			float dt = (t1 - t0) / float(STEPS);
			float t = t0 + dt * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
			float through = 1.0;
			float sun = 0.0;
			float sky_l = 0.0;
			float far_sum = 0.0;
			float cos_sun = dot(d, light_dir);
			// Light scatters mostly onwards: clouds between the eye and the sun glow at their edges.
			float g1 = 0.62;
			float phase = mix((1.0 - g1 * g1) / pow(1.0 + g1 * g1 - 2.0 * g1 * cos_sun, 1.5), 1.0, 0.72) * 0.5 + 0.35;
			for (int i = 0; i < STEPS; i++) {
				vec3 p = origin + d * t;
				float c = cloud(p, true);
				if (c > 0.002) {
					// Sunlight on its way to this spot.
					float od = 0.0;
					float ls = 70.0;
					vec3 lp = p;
					for (int k = 0; k < LIGHT_STEPS; k++) {
						lp += light_dir * ls;
						od += cloud(lp, k < 2) * ls;
						ls *= 1.75;
					}
					float lit = max(exp(-od * 0.011), exp(-od * 0.0028) * 0.55);
					float hf = clamp((p.y - base_h) / thick, 0.0, 1.0);
					lit *= mix(0.34, 1.0, smoothstep(0.0, 0.7, c / dense + hf));   // dimmer deep in the folds
					float step_through = exp(-c * dt * 0.012);
					float add = through * (1.0 - step_through);
					sun += add * lit * phase;
					// Light from the whole sky reaches a spot the less, the more cloud lies above it.
					sky_l += add * (0.36 + 0.64 * exp(-od * 0.0011));
					far_sum += add * t;
					through *= step_through;
					if (through < 0.01) {
						through = 0.0;
						break;
					}
				}
				t += dt;
			}
			float a = 1.0 - through;
			// Far cloud sinks into the haze.
			float fade = 1.0 - smoothstep(FAR * 0.55, FAR, t0);
			float mean_t = far_sum / max(a, 1e-4);
			out_c = vec4(sun, sky_l, clamp(mean_t / FAR, 0.0, 1.0) * a, a) * fade;
		}
	}
	COLOR = out_c;
}
