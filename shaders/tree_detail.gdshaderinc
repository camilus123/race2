// How much of a tree is drawn, by how large it is on the screen. All levels of a tree are the same mesh: every twig
// and branch has a rank from 0 to 1, and only those below keep_at() are there. The lighter meshes merely leave out
// what has gone anyway, so nothing changes at the moment one takes over from the other. A twig that goes shrinks to
// the place on its branch where it grows, while those that stay grow wider and cover for it.
// The shadow pass works with the same numbers as the picture. TreeModels has the same sums for the engine's ranges.
global uniform vec3 view_origin;
global uniform float tree_detail;     // 1 at 62 degrees and 1440 lines; more where a tree is smaller on the screen
global uniform float dither_turn;     // added to the pattern of a crossfade this frame; 0 without a temporal upscaler

const float FADE = 0.12;              // share of the ranks that is shrinking at any one time

// 0.9 to 1.1: trees of one size do not all change at once. Smooth, so that rounding cannot part near and far.
float tree_own(vec2 foot) {
	return 1.0 + 0.1 * sin(foot.x * 2.31 + foot.y * 3.17);
}

// How many of its own heights away a tree is, for that view. 26 metres of tree at 1 are 1198 pixels tall.
float tree_away(vec3 foot, float tall) {
	return distance(view_origin, foot + vec3(0.0, 0.5 * tall, 0.0)) * tree_detail / (tall * tree_own(foot.xz));
}

float keep_at(float away, float full_to, float pace) {
	return pow(clamp(full_to / max(away, 0.01), 0.0, 1.0), pace);
}

// 1 whole, 0 gone.
float left_of(float rank, float keep) {
	return clamp((keep * (1.0 + FADE) - rank) / FADE, 0.0, 1.0);
}

// Part of the way from model to picture: 0 all model, 1 all picture. `to` in heights, the band in metres.
float as_picture(float away, float tall, float to, float band) {
	float half_band = min(band * 0.5 / tall, to * 0.45);
	return smoothstep(to - half_band, to + half_band, away);
}

uniform float by_leaves = 0.0;        // 1: a tree changes from model to picture leaf by leaf instead of dot by dot

// How much of either is there with `share` of the way done: the new one is nearly whole before the old one goes, so that
// no gap opens between them.
float part_of(float share) {
	return clamp(share * 1.7, 0.0, 1.0);
}

// How large a twig or bough that grows at `at` still is: each shrinks in its turn.
float twig_left(vec3 at, float part) {
	float turn = fract(sin(dot(at, vec3(127.1, 311.7, 74.7))) * 4375.8545);
	return clamp((part * 1.35 - turn) / 0.35, 0.0, 1.0);
}

float speck(vec2 at) {
	at = fract(at * vec2(0.1031, 0.1137));
	at += dot(at, at.yx + 33.33);
	return fract((at.x + at.y) * at.x * 7.13);
}

float specks(vec2 at) {
	vec2 i = floor(at);
	vec2 f = at - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(speck(i), speck(i + vec2(1.0, 0.0)), f.x), mix(speck(i + vec2(0.0, 1.0)), speck(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Which part of a picture comes first, 0 to 1, in patches of the size of its leaves. `at` in heights of the tree.
float leaf_turn(vec2 at) {
	return clamp((specks(at * 34.0) * 0.6 + specks(at * 81.0 + 7.0) * 0.4 - 0.5) * 1.9 + 0.5, 0.01, 0.99);
}

float dots(vec2 pixel) {
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))) + dither_turn);
}

// Each tree a little lighter, darker, yellower or bluer than the next. Smooth, for the same reason as above.
vec3 tree_tint(vec2 foot) {
	float a = sin(foot.x * 1.13 + foot.y * 2.71);
	float b = sin(foot.x * 1.91 - foot.y * 1.37 + 1.0);
	return vec3(1.0 + 0.10 * a + 0.06 * b, 1.0 + 0.10 * a, 1.0 + 0.10 * a - 0.06 * b);
}

vec3 turned(vec3 n, mat4 m) {         // a facing of the model in the world, however the model is stretched
	return mat3(m) * (n / vec3(dot(m[0].xyz, m[0].xyz), dot(m[1].xyz, m[1].xyz), dot(m[2].xyz, m[2].xyz)));
}
