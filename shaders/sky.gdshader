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
uniform float snow_haze = 0.0;    // how much falling snow hides the sky
uniform float pale = 1.0;         // how much lighter the clouds are when they are full of snow
uniform float cloud_cover = 0.36;
uniform vec2 cloud_offset = vec2(0.0);
uniform float stars = 0.0;
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform float moon_power = 0.0;
uniform float overcast = 0.0;    // 0 = broken cloud, 1 = one grey sheet
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// Clouds with depth: two pictures of the whole sky drawn by cloud_map.gdshader, see cloud_map.gd.
uniform bool volumetric = false;
uniform sampler2D map_a : filter_linear, repeat_disable;
uniform sampler2D map_b : filter_linear, repeat_disable;
uniform float map_blend = 0.0;
uniform vec4 shift_a = vec4(0.0, 0.0, 0.0, 1500.0);   // xyz: metres the clouds moved since the picture was drawn, w: their height above the eye
uniform vec4 shift_b = vec4(0.0, 0.0, 0.0, 1500.0);
uniform float low_clear = 0.0;   // how much thinner the clouds right above the horizon are, for tracks with mountains there
uniform float cirrus = 0.0;      // how much ice cloud there is high up
uniform float gloom = 0.0;       // 0..1, rain darkens the cloud base
uniform float flash = 0.0;       // lightning lights the clouds from inside
uniform vec3 flash_dir = vec3(1.0, 0.2, 0.0);
uniform vec4 bolt = vec4(0.0);   // a stroke of lightning: xy bearing, z sine of the height it comes down from, w picks its shape
uniform float bolt_power = 0.0;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

vec4 cloud_picture(sampler2D map, vec4 shift, vec3 d) {
	// The cloud seen this way now was, when the picture was drawn, in a slightly different direction.
	vec3 p = d * (shift.w / max(d.y, 0.03)) - shift.xyz;
	vec3 was = normalize(p);
	float r = 1.0 - pow(max(was.y, 0.0), 0.75);
	return texture(map, 0.5 + 0.49 * r * normalize(was.xz + vec2(1e-6, 0.0)));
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
	// The moon: a small disc and a pale glow around it.
	float md = max(dot(d, moon_dir), 0.0);
	vec3 moon_light = vec3(0.72, 0.8, 1.0) * moon_power;
	c += moon_light * (pow(md, 40.0) * 0.035 + pow(md, 900.0) * 0.12);
	float moon_disc = smoothstep(0.99972, 0.99986, md);
	if (d.y > 0.03 && volumetric && cirrus > 0.0) {
		// Cirrus: ice cloud kilometres above the rest, combed into long threads that all run one way.
		vec2 at = d.xz / (d.y + 0.05) + cloud_offset * 0.4;
		at = vec2(at.x * 0.8253 + at.y * 0.5646, at.y * 0.8253 - at.x * 0.5646);
		float where = textureLod(noise_tex, at * vec2(0.021, 0.034) + vec2(0.2, 0.7), 3.0).r;
		at.y += (where - 0.5) * 3.2;
		float threads = textureLod(noise_tex, at * vec2(0.018, 0.17) + vec2(0.1, 0.0), 1.0).r * 0.6
			+ texture(noise_tex, at * vec2(0.06, 0.61) + vec2(0.5, 0.3)).r * 0.4;
		float veil = smoothstep(0.50, 0.86, where) * smoothstep(0.36, 0.80, threads) * smoothstep(0.03, 0.22, d.y) * cirrus;
		c = mix(c, cloud_lit * 0.92 + sun_color * sun_power * pow(sd, 8.0) * 0.5, veil);
	}
	if (d.y > 0.0 && volumetric) {
		vec4 m = mix(cloud_picture(map_a, shift_a, d), cloud_picture(map_b, shift_b, d), map_blend);
		// The picture is coarse: a little fine grain breaks up its edges. On a layer it lies flat, like the
		// layer; on heaps it is as fine one way as the other, or it would comb them.
		float heaped = 1.0 - smoothstep(0.3, 0.6, overcast);
		vec2 uv = d.xz / mix(d.y + 0.11, (1.0 + d.y) / 2.7, heaped);
		float grain = texture(noise_tex, uv * 0.9 + cloud_offset * 9.0).r * 0.6 + texture(noise_tex, uv * 2.9 + cloud_offset * 29.0 + vec2(0.17, 0.43)).r * 0.4;
		m *= 1.0 - low_clear * (1.0 - smoothstep(0.045, 0.13, d.y));
		float a = clamp(m.a + (grain - 0.5) * mix(0.85, 0.5, heaped) * m.a * (1.0 - m.a) * 4.0, 0.0, 1.0);
		m *= a / max(m.a, 1e-4);
		float far = m.b / max(a, 1e-4);
		// Sunlit parts take the colour of the sunlight, the rest that of the sky around; rain clouds are dark underneath.
		vec3 cl = cloud_lit * m.r * mix(1.12, 0.5, overcast) + cloud_dark * m.g * mix(0.9, 0.55, gloom);
		cl *= pale;
		cl *= mix(1.0, 0.7, overcast);
		cl += sun_color * sun_power * pow(sd, 12.0) * m.r * 0.6 * (1.0 - overcast);   // bright rims towards the sun
		cl += moon_light * pow(md, 10.0) * (m.r * 0.5 + a * (1.0 - a) * 0.6);          // and, at night, towards the moon
		cl *= 1.0 + (grain - 0.5) * mix(0.4, 0.12, heaped) * (1.0 - overcast);                           // the lumps on a heap of cloud
		float haze = max(smoothstep(0.25, 1.0, far), 1.0 - smoothstep(0.0, 0.12, d.y)) * 0.9;
		cl = mix(cl, horizon_color * a, haze);
		// Lightning lights the cloud from inside, brightest around the stroke; thick parts stay darker.
		cl += vec3(0.75, 0.8, 1.0) * flash * (0.35 * a + 0.65 * m.g) * (0.25 + 1.1 * pow(max(dot(d, flash_dir), 0.0), 3.0));
		c = c * (1.0 - a) + cl;
		disc *= pow(1.0 - a, 3.0);
		moon_disc *= pow(1.0 - a, 3.0);
	} else if (d.y > 0.0) {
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
		cl += vec3(0.75, 0.8, 1.0) * flash * (0.25 + 1.1 * pow(max(dot(d, flash_dir), 0.0), 3.0));
		cl = mix(cl, horizon_color, (1.0 - smoothstep(0.0, 0.3, d.y)) * 0.75);   // haze at distance
		c = mix(c, cl, cov * mix(0.92, 1.0, overcast));
		disc *= 1.0 - cov;
		moon_disc *= 1.0 - cov;
	} else {
		c = mix(horizon_color, horizon_color * 0.35, smoothstep(0.0, 0.4, -d.y));
	}
	// The clouds are only half seen, or not at all, through the snow that falls between here and there.
	c = mix(c, horizon_color * mix(1.0, 0.9, smoothstep(0.0, 0.7, d.y)), snow_haze * step(0.0, d.y));
	// The haze along the horizon is lit by lightning too.
	c += vec3(0.75, 0.8, 1.0) * flash * 0.5 * (1.0 - smoothstep(0.0, 0.05, abs(d.y))) * (0.25 + 1.1 * pow(max(dot(d, flash_dir), 0.0), 3.0));
	if (bolt_power > 0.001 && d.y > -0.01 && d.y < bolt.z) {
		// The stroke: a thin jagged line down from the cloud base, with a glow around it.
		vec2 flat_d = normalize(d.xz);
		if (dot(flat_d, bolt.xy) > 0.9) {
			float side = flat_d.x * bolt.y - flat_d.y * bolt.x;
			float down = 1.0 - d.y / bolt.z;
			float wander = (texture(noise_tex, vec2(down * 0.21 + bolt.w, bolt.w * 3.7)).r - 0.5) * 0.16 * down
				+ (texture(noise_tex, vec2(down * 1.7 + bolt.w, 0.37)).r - 0.5) * 0.02;
			float off = abs(side - wander);
			c += vec3(0.8, 0.86, 1.0) * bolt_power * (smoothstep(0.0013, 0.0004, off) * 7.0 + exp(-off * 70.0) * 0.35);
		}
	}
	c += sun_color * disc * 28.0;
	c += vec3(0.95, 0.96, 1.0) * moon_disc * moon_power * step(0.0, d.y) * 2.2;
	COLOR = c;
}
