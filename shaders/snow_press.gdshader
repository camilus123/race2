shader_type canvas_item;
render_mode unshaded, blend_mix;
// One stroke of a wheel in the picture of the snow on the road, see SnowBed. In the picture: red how high the snow
// lies as a share of its depth, green how cleanly the tyre rolled, blue where across the tyre a spot was, 0 to 1.
// UV.x: metres from the middle of the stroke, UV.y: half the tyre's width, or -1 for fresh snow.
// COLOR: red the height pressed down to, green how cleanly, blue how soft the edges are, in metres.
varying vec4 what;

void vertex() {
	what = COLOR;
}

void fragment() {
	if (UV.y < 0.0) {
		COLOR = vec4(1.0, 0.0, 0.5, 1.0);
	} else {
		float off = abs(UV.x);
		float half_wide = UV.y;
		float soft = 0.010 + what.b;
		float inside = 1.0 - smoothstep(half_wide - soft, half_wide + soft, off);
		// What is pushed out piles up beside the tyre. Old and buried tracks have no such edge left.
		float lip = smoothstep(half_wide, half_wide + 0.03, off) * (1.0 - smoothstep(half_wide + 0.035, half_wide + 0.10, off)) * (1.0 - smoothstep(0.03, 0.10, what.b));
		float share = inside + (1.0 - inside) * lip * 0.75 * (1.0 - 0.8 * what.r);
		float high = mix(1.35, what.r, inside / max(share, 0.001));
		COLOR = vec4(high, what.g * inside, UV.x / half_wide * 0.5 + 0.5, share);
	}
}
