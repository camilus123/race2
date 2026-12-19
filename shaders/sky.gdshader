shader_type sky;
// Sky for every time of day: gradient, sun disc and glow, drifting clouds, stars at night.
// Colours are chosen in sky_env.gd from the height of the sun.

uniform vec3 zenith_color = vec3(0.14, 0.34, 0.72);
uniform vec3 horizon_color = vec3(0.55, 0.7, 0.88);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color = vec3(1.0);
uniform float sun_power = 1.0;
uniform vec3 cloud_lit = vec3(1.0);
uniform vec3 cloud_dark = vec3(0.5);
uniform float cloud_cover = 0.36;
uniform vec2 cloud_offset = vec2(0.0);
uniform float stars = 0.0;
uniform float overcast = 0.0;    // 0 = broken cloud, 1 = one grey sheet
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float y = max(d.y, 0.0);
	vec3 c = mix(horizon_color, zenith_color, pow(y, 0.42));
	float sd = max(dot(d, sun_dir), 0.0);
	// Warm glow around the sun, strongest near the horizon.
	float low = 1.0 - smoothstep(0.0, 0.5, y);
	c += sun_color * sun_power * (pow(sd, 6.0) * 0.18 * low + pow(sd, 48.0) * 0.35 + pow(sd, 400.0) * 1.2);

	// Stars.
	if (stars > 0.01 && d.y > 0.0) {
		vec3 cell = floor(d * 520.0);
		float s = step(0.9975, hash3(cell)) * hash3(cell + 3.1);
		c += vec3(0.9, 0.95, 1.0) * s * stars * smoothstep(0.02, 0.25, d.y);
	}

	float disc = smoothstep(0.99955, 0.9998, sd) * sun_power;
	if (d.y > 0.0) {
		// Two cloud layers on a flat plane high above.
		vec2 uv = d.xz / (d.y + 0.11);
		float n = texture(noise_tex, uv * 0.035 + cloud_offset).r * 0.62
			+ texture(noise_tex, uv * 0.11 + cloud_offset * 2.3 + vec2(0.31, 0.57)).r * 0.38;
		float cov = smoothstep(1.0 - cloud_cover - 0.12, 1.0 - cloud_cover + 0.16, n);
		cov = mix(cov, 1.0, overcast * overcast);
		cov *= smoothstep(0.0, 0.10, d.y);
		float shade = smoothstep(1.0 - cloud_cover - 0.1, 1.0 - cloud_cover + 0.4, n);
		vec3 cl = mix(cloud_lit, cloud_dark, shade * 0.85);
		// A rain sky: no bright tops, only lighter and darker grey, a little brighter where the sun is.
		vec3 sheet = mix(cloud_dark * 1.25, cloud_dark * 0.7, smoothstep(0.3, 0.75, n)) * (1.0 + 0.5 * pow(sd, 3.0));
		cl = mix(cl, sheet, overcast);
		cl += sun_color * sun_power * pow(sd, 10.0) * 0.5 * (1.0 - shade) * (1.0 - overcast);   // silver lining towards the sun
		cl = mix(cl, horizon_color, (1.0 - smoothstep(0.0, 0.3, d.y)) * 0.75);   // haze at distance
		c = mix(c, cl, cov * mix(0.92, 1.0, overcast));
		disc *= 1.0 - cov;
	} else {
		c = mix(horizon_color, horizon_color * 0.35, smoothstep(0.0, 0.4, -d.y));
	}
	c += sun_color * disc * 28.0;
	COLOR = c;
}
