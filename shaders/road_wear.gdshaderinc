// The wear of a road: patches of newer asphalt, trenches, cracks, covers, drains, oil, polished wheel tracks, and the way
// all of it stands out of the road or lies below it. Only on the stretches that a track names, see close_look.gd.
uniform vec4 close_range = vec4(0.0, 1.0, 1.0, 0.0);   // metres along the road from and to, metres to come and go in, 0: nowhere
uniform sampler2D relief_tex : filter_linear_mipmap_anisotropic, repeat_enable;     // tools/textures/build_close_look.py
uniform sampler2D worn_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float town_from = 1e9;                         // metres along the road: from there trenches, covers and drains as a street has them
uniform sampler2D edge_tex : filter_linear, repeat_disable;     // for each metre whether the road really ends at its left edge and at its right one
uniform bool has_edges = false;
uniform bool has_joints = false;                       // its green says where two lanes meet, -6 to 6 m from the middle, its blue whether they do
uniform float waves = 2.4;                             // how strong its bumps are before that

float close_along(float y) {
	return close_range.w * smoothstep(close_range.x - close_range.z, close_range.x, y) * (1.0 - smoothstep(close_range.y, close_range.y + close_range.z, y));
}

// A rectangle of other asphalt. Out: x how much inside, y how much on its sealed edge, zw which way that edge leans.
vec4 patch_at(vec2 q, vec2 half_size, float soft) {
	vec2 a = abs(q) - half_size;
	float e = max(a.x, a.y);
	float edge = 1.0 - smoothstep(0.0, 0.045 + soft, abs(e));
	vec2 way = a.x > a.y ? vec2(sign(q.x), 0.0) : vec2(0.0, sign(q.y));
	return vec4(1.0 - smoothstep(-0.02 - soft, 0.02 + soft, e), edge, way * edge);
}

// Where the joint between two lanes lies, in metres from the left edge, and whether there is one.
vec2 joint_at(float y, float wide) {
	if (!has_joints) {
		return vec2(wide * 0.5, 1.0);
	}
	vec2 j = textureLod(edge_tex, vec2((y + 0.5) / float(textureSize(edge_tex, 0).x), 0.5), 0.0).gb;
	return vec2(wide * 0.5 + (j.x - 0.5) * 12.0, smoothstep(0.6, 1.0, j.y));
}

// m: metres across from the left edge and along. tracks: how much of a wheel track. push: added to the normal map's red
// and green (red to the right, green against the way of driving).
void wear_road(vec2 m, float wide, float tracks, float dist, inout vec3 c, inout float rough, inout float metal, out vec2 push) {
	push = vec2(0.0);
	float town = step(town_from, m.y);
	float fine = 1.0 - smoothstep(45.0, 130.0, dist);
	float soft = clamp(fwidth(m.x) * 0.7, 0.0, 0.2);
	vec4 a = texture(relief_tex, m / 8.0);
	vec4 b = texture(relief_tex, m.yx / 21.0 + 0.37);        // the same turned over: its slopes swap places as well
	vec2 bumps = (a.xy - 0.5) * 2.0 - (b.yx - 0.5) * 2.6;
	push += bumps * mix(waves, 1.1, town);
	c *= 1.0 + (a.z - 0.5) * 0.20 + (b.z - 0.5) * 0.30;
	// Long stretches laid in different years, one lane at a time, with a joint between.
	vec2 seam = joint_at(m.y, wide);
	float lane_no = seam.y > 0.0 ? step(seam.x, m.x) : 0.0;
	float year = noise(vec2(floor((m.y + lane_no * 31.0) / 74.0), lane_no * 7.0 + 3.0) * 1.7 + 0.5);
	c *= mix(1.0, 0.78 + 0.44 * year, 0.55 + 0.45 * town);
	float joint = (1.0 - smoothstep(0.02, 0.05 + soft, abs(m.x - seam.x + (has_joints ? 0.07 : 0.16) * (noise(vec2(m.y * 0.35, 2.0)) - 0.5)))) * seam.y * smoothstep(0.35, 0.55, noise(vec2(m.y * 0.06, 9.0)));
	c *= 1.0 - (has_joints ? 0.32 : 0.45) * joint;
	// Wheel tracks: polished and dark, pressed a little into the road. In between it stays pale and rough.
	c *= 1.06 - (0.15 + 0.10 * town) * tracks;
	rough *= 1.0 - 0.16 * tracks;
	vec4 w = texture(worn_tex, m / 12.0);
	vec4 w2 = texture(worn_tex, m.yx / 17.3 + 0.21);
	// Bleached and rubbed places.
	c = mix(c, c * 1.22 + 0.006, smoothstep(0.55, 0.85, w.g * 0.6 + w2.g * 0.5) * 0.7);
	// Cracks, where the road is old.
	if (town > 0.5) {                  // a country road has them in its own paint
		float old = smoothstep(0.42, 0.62, fbm2(m * vec2(0.11, 0.035) + 17.0));
		float crack = max(a.w * old, w.b * (0.35 + 0.65 * old) * 0.8);
		c *= 1.0 - 0.55 * crack;
		rough = mix(rough, 1.0, crack * 0.5);
	}
	// Oil that dripped between the wheels, most where cars wait.
	float drips = max(w.r, w2.r * 0.8) * (1.0 - tracks * 0.7) * (0.45 + 0.55 * smoothstep(0.4, 0.7, noise(vec2(m.y * 0.03, 5.0))));
	c *= 1.0 - 0.50 * drips;
	rough = mix(rough, 0.42, drips * 0.6);
	// Grit gathers by the edge.
	float side = min(m.x, wide - m.x);
	float ends = has_edges ? textureLod(edge_tex, vec2((m.y + 0.5) / float(textureSize(edge_tex, 0).x), m.x < wide * 0.5 ? 0.25 : 0.75), 0.0).r : 1.0;
	float grit = ends * (1.0 - smoothstep(0.10, 0.75, side + (w.g - 0.5) * 0.5));
	c = mix(c, vec3(0.115, 0.102, 0.083) * (0.6 + 0.8 * w2.g), grit * 0.55);
	c = mix(c, vec3(0.20, 0.185, 0.16), max(w.a, w2.a) * grit * fine * 0.7);

	// Repairs, each in its own piece of 19 m.
	for (int k = 0; k < 2; k++) {
		float every = k == 0 ? 19.0 : 31.0;
		float seg = floor(m.y / every);
		vec2 id = vec2(seg, 101.0 + float(k) * 37.0);
		if (hash(id) > (town > 0.5 ? 0.45 : 0.66)) {
			float r1 = hash(id + vec2(0.0, 1.0));
			float r2 = hash(id + vec2(0.0, 2.0));
			float r3 = hash(id + vec2(0.0, 3.0));
			vec2 half_size = k == 0 ? vec2(0.45 + 1.1 * r1, 0.7 + 2.6 * r2) : vec2(1.2 + 0.6 * r1, 3.0 + 5.0 * r2);
			half_size.x = min(half_size.x, wide * 0.24);
			vec2 at = vec2(mix(half_size.x + 0.1, wide - half_size.x - 0.1, r3), (seg + 0.5) * every + (hash(id + vec2(0.0, 4.0)) - 0.5) * (every - 2.0 * half_size.y - 0.5));
			vec4 p = patch_at(m - at + (w.g - 0.5) * 0.05, half_size, soft);
			float newer = hash(id + vec2(0.0, 5.0));
			vec3 fresh = newer > 0.35 ? c * mix(0.40, 0.66, newer) : c * 1.32 + 0.010;
			c = mix(c, fresh, p.x * 0.9);
			c = mix(c, vec3(0.011), p.y * 0.75);
			rough = mix(rough, 0.45, p.y * 0.7);
			push += p.zw * vec2(1.0, -1.0) * 0.42 * fine;
		}
	}
	if (town < 0.5) {
		return;
	}
	// Trenches that were dug for pipes and cables: a long one beside the kerb, and short ones right across.
	{
		float seg = floor(m.y / 140.0);
		vec2 id = vec2(seg, 211.0);
		float from = 10.0 + 40.0 * hash(id);
		float to = 90.0 + 45.0 * hash(id + vec2(0.0, 1.0));
		float x = mix(1.4, wide - 1.4, step(0.5, hash(id + vec2(0.0, 2.0)))) + 0.5 * hash(id + vec2(0.0, 3.0));
		float y = m.y - seg * 140.0;
		vec4 p = patch_at(vec2(m.x - x, y - (from + to) * 0.5), vec2(0.42, (to - from) * 0.5), soft);
		float cross_seg = floor(m.y / 47.0);
		vec4 q = patch_at(vec2(m.x - wide * 0.5, m.y - (cross_seg + 0.2 + 0.6 * hash(vec2(cross_seg, 223.0))) * 47.0), vec2(wide, 0.34), soft) * step(0.4, hash(vec2(cross_seg, 227.0)));
		p = p.y + p.x > q.y + q.x ? p : q;
		c = mix(c, c * 0.62, p.x * 0.85);
		c = mix(c, vec3(0.011), p.y * 0.7);
		rough = mix(rough, 0.45, p.y * 0.6);
		push += p.zw * vec2(1.0, -1.0) * 0.36 * fine;
	}
	// Covers in the lane, each in a collar of its own asphalt, and drains by the kerb.
	{
		float seg = floor(m.y / 27.0);
		vec2 id = vec2(seg, 307.0);
		if (hash(id) > 0.35) {
			float lane = wide / max(floor(wide / 3.2 + 0.5), 1.0);
			vec2 at = vec2((floor(hash(id + vec2(0.0, 1.0)) * (wide / lane)) + 0.5) * lane + 0.5 * (hash(id + vec2(0.0, 2.0)) - 0.5), (seg + 0.15 + 0.7 * hash(id + vec2(0.0, 3.0))) * 27.0);
			if (has_joints) {               // in the middle of a lane, not under its line
				vec2 j = joint_at(at.y, wide);
				at.x = j.x + (hash(id + vec2(0.0, 1.0)) > 0.5 ? 1.7 : -1.7) + 0.6 * (hash(id + vec2(0.0, 2.0)) - 0.5);
			}
			vec2 q = m - at;
			float rad = length(q);
			vec4 collar = patch_at(q, vec2(0.52), soft);
			c = mix(c, c * 0.70, collar.x);
			c = mix(c, vec3(0.013), collar.y * 0.6);
			float lid = 1.0 - smoothstep(0.30, 0.32 + soft, rad);
			float ring = (1.0 - smoothstep(0.375, 0.39 + soft, rad)) * (1.0 - lid);
			float studs = smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(q.x * 70.0) * sin(q.y * 70.0));
			c = mix(c, vec3(0.062, 0.057, 0.051) * mix(1.0, 0.55 + 0.9 * studs, fine), lid);
			c = mix(c, vec3(0.105, 0.098, 0.088), ring * 0.8);
			c *= 1.0 - 0.75 * (1.0 - smoothstep(0.004, 0.020 + soft, abs(rad - 0.315)));
			metal = max(metal, lid);
			push += -normalize(q + 1e-4) * vec2(1.0, -1.0) * smoothstep(0.32, 0.39, rad) * (1.0 - smoothstep(0.40, 0.60, rad)) * 0.35 * fine;
			// Rust and water run off it the way the traffic goes.
			c *= 1.0 - 0.20 * (1.0 - smoothstep(0.1, 0.32, abs(q.x))) * smoothstep(0.3, 0.5, q.y) * (1.0 - smoothstep(0.5, 3.5, q.y));
		}
		float gully = floor(m.y / 22.0);
		vec2 q = vec2(side - 0.27, m.y - (gully + 0.5) * 22.0 - 3.0 * hash(vec2(gully, 311.0)));
		vec2 e = abs(q) - vec2(0.21, 0.25);
		float grate = step(0.9, ends) * (1.0 - smoothstep(-0.01, 0.01 + soft, max(e.x, e.y)));
		float bars = smoothstep(0.35, 0.55, abs(fract(q.y * 11.0) - 0.5) * 2.0);
		c *= 1.0 - 0.35 * step(0.9, ends) * (1.0 - smoothstep(0.0, 0.5, max(e.x, e.y)));
		c = mix(c, mix(vec3(0.003), vec3(0.055, 0.050, 0.045), mix(0.5, bars, fine)), grate);
		metal = mix(metal, bars, grate);
	}
}
