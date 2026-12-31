// Plants of a track with a cover map: how the versions of a plant for near and far take over from each other.
// Every version works out its own distance from the viewer, the same in the shadow pass as in the picture, and
// the pixels one gives up are exactly the ones the next one takes, so nothing pops and nothing is seen twice.

uniform float shown_from = 0.0;    // metres at which this version takes over (0: from the start)
uniform float shown_to = 100.0;    // and at which it hands over or ends
uniform float band_from = 8.0;     // half the width of the change, metres
uniform float band_to = 8.0;
global uniform vec3 view_origin;

varying flat vec2 shown;

vec2 shown_at(float d) {
	return vec2(shown_from > 0.0 ? smoothstep(shown_from - band_from, shown_from + band_from, d) : 1.0,
			1.0 - smoothstep(shown_to - band_to, shown_to + band_to, d));
}

bool hidden(vec2 share, vec2 pixel) {
	float dither = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
	return dither < 1.0 - share.x || dither >= share.y;
}

// The same with other dots in every frame, which an upscaler that averages over frames melts into an even mix.
bool hidden_now(vec2 share, vec2 pixel, float turn) {
	float dither = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))) + turn);
	return dither < 1.0 - share.x || dither >= share.y;
}
