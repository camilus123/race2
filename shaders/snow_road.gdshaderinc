// Snow on the road with the ruts in it, see SnowBed.
global uniform float snow_depth;                  // metres; 0 for no more than a dusting
uniform sampler2D ruts : filter_linear, repeat_enable;    // red height, green how cleanly rolled, blue across the tyre
uniform vec2 ruts_size = vec2(12.8, 204.8);       // metres across and along that the picture holds
uniform vec4 ruts_stretch = vec4(0.0);            // from and to where along the road it holds
uniform vec4 bed_laid = vec4(0.0);                // the mesh of the snow: where along the road it begins, which way, how far, whether at all
const float PACKED = 0.018;                       // metres of trodden snow left at the bottom of a rut in deep snow

#ifdef STREET
// How much of the snow there is: none in tunnels and under bridges, but for what blows in. roofed: see wear_tex.
float open_sky(float roofed) {
	return smoothstep(0.25, 1.0, 1.0 - roofed);
}

float open_sky_at(sampler2D roofs, float along) {
	return open_sky(textureLod(roofs, vec2((along + 0.5) / float(textureSize(roofs, 0).x), 0.5), 0.0).b);
}
#endif

// How much of a place along the road the picture of the ruts knows: 0 where it ends.
float ruts_known(float along) {
	return smoothstep(ruts_stretch.x, ruts_stretch.x + 6.0, along) * (1.0 - smoothstep(ruts_stretch.y - 40.0, ruts_stretch.y - 1.0, along));
}

// How much of its height the snow's mesh has there: all of it near the camera, nothing where it ends.
float bed_risen(float along) {
	float d = (along - bed_laid.x) * bed_laid.y;
	return bed_laid.w * smoothstep(-6.0, -5.0, d) * (1.0 - smoothstep(bed_laid.z * 0.62, bed_laid.z - 1.0, d));
}

vec4 rut_at(float right_of_middle, float along) {
	return textureLod(ruts, vec2(right_of_middle / ruts_size.x + 0.5, along / ruts_size.y), 0.0);
}

// Deep snow is not level: the wind has left soft waves in it. A share of its depth.
float drifts(vec2 m) {
	return 0.86 + 0.20 * noise(m * vec2(0.9, 0.45) + 3.7) + 0.08 * noise(m * vec2(3.3, 2.1));
}

// Lays the snow over the road's colour c. Tyres press it down: a dusting to the bare, wet asphalt, more of it to grey
// slush, deep snow to a hard white floor. On the lanes it is a little grey, beside them clean, so that the road still
// shows. m: metres across from the left edge and along, lat: right of the middle, lane: metres from the middle of the
// lane, on a street instead how much of a wheel track the spot is; away: from the camera, grain: metres of road in a
// pixel, there: how much of the snow gets to the spot.
// Out: lying how much of the spot is snow, bared how much of it is wiped off, sunk how far below the snow round about,
// slope which way the snow's surface rises, to the right and along.
void snow_on_road(inout vec3 c, vec2 m, float lat, float lane, float on_road, float away, float grain, float there, out float lying, out float bared, out float sunk, out vec2 slope) {
	slope = vec2(0.0);
	float falls = snow * there;
	float rag = noise(m * vec2(0.55, 0.12) + 5.7) * 0.6 + noise(m * vec2(3.1, 0.9)) * 0.4;
	float buried = smoothstep(0.06, 0.12, snow_depth);
	float known = ruts_known(m.y) * step(abs(lat), ruts_size.x * 0.49);
	float seen_close = 1.0 - smoothstep(30.0, 60.0, away);
	float high = 1.0;
	float rolled = 0.0;
	float crumbs = 0.0;
	// Snow breaks off in crumbs, so no edge is quite straight.
	if (seen_close > 0.0) {
		lat += ((noise(m * vec2(23.0, 11.0)) - 0.5) * 0.030 + (noise(m * vec2(5.0, 2.3) + 3.1) - 0.5) * 0.035) * seen_close * (1.0 - 0.6 * buried);
	}
	if (known < 1.0) {
		// Far off, where no picture of the ruts is kept: the two tracks of each lane as they are on the whole.
#ifdef STREET
		high -= smoothstep(0.15, 0.65, lane) * mix(0.85, 0.35, buried);
#else
		float strays = abs(lane + (noise(m * vec2(0.4, 0.045) + 2.3) - 0.5) * 0.30 - 0.72);
		high -= (1.0 - smoothstep(0.10, 0.26, strays)) * on_road * mix(0.85, 0.35, buried);
#endif
	}
	if (known > 0.0) {
		vec4 rut = rut_at(lat, m.y);
		high = mix(high, rut.r, known);
		// Older tracks are not wiped clean: bits have dropped or blown back into them.
		crumbs = (1.0 - smoothstep(0.45, 0.8, rut.g)) * smoothstep(0.50, 0.78, noise(m * vec2(9.0, 2.6)) * 0.55 + noise(m * vec2(31.0, 13.0)) * 0.45) * 0.75 * known;
		if (seen_close > 0.0) {
			const vec2 TEXEL = vec2(0.02, 0.05);
			float deep = max(snow_depth, 0.012) * known * seen_close;
			slope.x = clamp((rut_at(lat + TEXEL.x, m.y).r - rut_at(lat - TEXEL.x, m.y).r) * deep / (2.0 * TEXEL.x), -1.6, 1.6);
			slope.y = clamp((rut_at(lat, m.y + TEXEL.y).r - rut_at(lat, m.y - TEXEL.y).r) * deep / (2.0 * TEXEL.y), -1.6, 1.6);
		}
		// The tread: rows of slanting blocks with grooves round the tyre between them.
		rolled = smoothstep(0.35, 0.9, rut.g) * known * (1.0 - smoothstep(0.006, 0.022, grain));
		if (rolled > 0.0) {
			float row = fract(m.y / 0.055 + abs(rut.b * 2.0 - 1.0) * 0.9) - 0.5;
			float bar = abs(row) * 2.0;
			float round_it = abs(fract(rut.b * 4.0) - 0.5) * 2.0;
			float block = smoothstep(0.25, 0.45, bar) * smoothstep(0.12, 0.30, 1.0 - round_it);
			high += (1.0 - block) * 0.35 * rolled * (1.0 - smoothstep(0.0, 0.5, high));
			slope.y += step(0.25, bar) * step(bar, 0.45) * 0.5 * sign(row) * rolled * (1.0 - buried * 0.3);
		}
	}
	sunk = clamp(1.0 - high, 0.0, 1.0);
	// Where a dusting has worn thin it breaks up into crumbs.
	float ragged = 0.0;
	if (seen_close > 0.0 && buried < 1.0) {
		ragged = (noise(m * vec2(15.0, 9.0)) * 0.55 + noise(m * vec2(41.0, 25.0)) * 0.45 - 0.5) * 0.5 * seen_close * (1.0 - buried);
	}
	lying = smoothstep(0.0, mix(0.30, 0.10, seen_close * (1.0 - buried)), falls * 1.3 - rag * mix(0.68, 0.40, buried) + ragged - sunk * mix(1.05, 0.72, smoothstep(0.02, 0.12, snow_depth)));
	lying = max(lying, crumbs * falls * (1.0 - buried));
	bared = (1.0 - lying) * falls * on_road;
	c = mix(c * (1.0 - 0.18 * bared), SNOW_COLOUR * 0.30, bared * 0.40 * smoothstep(0.45, 0.75, rag) * smoothstep(0.0, 0.05, snow_depth));      // slush
	// Fresh snow is all small lumps; what is pressed is smooth and lets the light through less.
	float lumps = (1.0 - smoothstep(12.0, 26.0, away)) * (1.0 - sunk);
	if (lumps > 0.0) {
		const vec2 ASIDE = vec2(0.03, 0.0);
		float here = noise(m * 13.0);
		slope += vec2(noise((m + ASIDE.xy) * 13.0) - here, noise((m + ASIDE.yx) * 13.0) - here) * 0.45 * lumps;
	}
	vec3 pressed = SNOW_COLOUR * mix(vec3(0.62), vec3(0.74, 0.76, 0.80), buried) * (0.90 + 0.2 * rag);
	vec3 fresh = SNOW_COLOUR * mix(1.0, mix(0.84, 0.95, buried) * (0.94 + 0.12 * rag), on_road);
	c = mix(c, mix(fresh, pressed, smoothstep(0.15, 0.7, sunk)), lying);
}
