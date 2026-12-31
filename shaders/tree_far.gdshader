shader_type spatial;
render_mode cull_disabled;
// A tree further off: pictures of the very model that stands there near by, taken from eight sides at three heights
// (tools/plantbuilder/tree_pictures.gd). The nearest one stands there whole and turns with the viewer; on the way to
// the next they share the dots of the screen, so that nothing jumps and nothing is smeared while one drives past. They
// hold colour, facing, depth and openness to the sky, and are lit as the model is. Seen from the sun the same pictures
// throw the tree's shadow.
// As MIRROR they are what the puddles' mirror shows of the tree (scripts/world/mirror.gd): at every distance, as seen by
// the mirror's camera below the road, without what lies below the water, and still: no dots, as nothing melts them there.
//KIND
#define THIN_VARIES
#include "res://shaders/tree_detail.gdshaderinc"
#include "res://shaders/far_height.gdshaderinc"
#include "res://shaders/tree_sway.gdshaderinc"
#ifndef SHADE
#include "res://shaders/tree_light.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
uniform float snow_catches = 0.0;     // how much more of the sky a crown counts as seeing when it snows
#endif

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D relief : filter_linear_mipmap, repeat_disable;     // facing (its length: openness) and depth
uniform vec2 sheet = vec2(1.0, 4.0);  // columns of models in the sheet, and models in each
const int MOST = 16;                  // models
uniform float picture_from[MOST];     // for each model, heights away where its picture takes over
uniform float picture_band = 26.0;    // metres
uniform float bends[MOST];            // sway_bend of each model
uniform float bobs[MOST];             // and its sway_boughs
uniform float thins[MOST];            // and how much light its leaves let through
uniform float pales[MOST];            // how much lighter its picture is drawn than it was taken
uniform vec4 leaves[MOST];            // the colour of its leaves, times that of the picture, and deep_far
uniform float dense[MOST];            // how deep the shade in its crown gets, see dense_here in tree_light.gdshaderinc
uniform float edges[MOST];            // how solid a dot of its picture has to be to be drawn
uniform vec3 crowns[MOST];              // crown_form of each
uniform vec3 lets[MOST];               // lets_more of each
const int CUTS = 8;                   // of the card
uniform float outline[432];           // half its width at each cut, for each model and height: MOST x 3 x 9
uniform float shown_to = 3000.0;
uniform float band_to = 400.0;
uniform sampler2D far_height : filter_nearest, repeat_disable;
uniform vec4 far_grid = vec4(0.0, 0.0, 20.0, 0.0);
uniform bool has_far = false;
uniform float swap_radius = 980.0;
uniform float shade_from = 1.4;       // heights away where the shadow of the picture takes over from that of the twigs
uniform float shade_band = 12.0;      // metres
uniform bool knows_length = false;    // the red of its colour is how many metres long the tree's shadow can get

const float SIDES = 8.0;
const vec3 DEPTH_DOT = vec3(0.05, 0.025, 0.012);        // how much of a picture one look at its depth takes in, one look after the other
const vec3 RISE = vec3(-0.2094, 0.3840, 0.9774);       // how high the camera stood: -12, 22 and 56 degrees
const vec2 SIZE = vec2(0.52, 1.04);   // of a picture, in heights of the tree
const float DEEP = 0.40;              // depth runs from -DEEP to DEEP

varying vec4 card_all;                // across in the picture, down in the one taken lower and in the one taken higher; the light of the warm street lamps
#define card card_all.xyz
varying flat vec4 places;             // the two sides, the two heights
varying flat vec4 between;            // how far towards the second of each; thins and edges of this model
varying flat vec4 turns;              // cos and sin of how far the two sides are turned to face the viewer. With DEEP_TURN of the first only, then the tangent of how high the viewer stands
varying flat vec4 wide_m;             // two axes of the model in the world over their length squared
#ifdef SHADE
varying flat vec4 mine;               // the tree's tint, and its model
#else
varying flat vec4 leaf_here;          // of leaves[]
varying vec4 on_it_all;               // the place on the card as in_crown has it, and the light of the white street lamps
#define on_card on_it_all.xyz
#define lamps_white on_it_all.w
#define lamps_warm card_all.w
varying flat vec3 toward;             // to the viewer, one unit of depth in the sizes of in_crown
varying flat vec3 to_light;           // on the picture: right, down, and towards the viewer
#endif
#ifdef DEEP_TURN
// Each picture is drawn as it looks from where the viewer is, by the depth it holds: two next to each other then show the
// same boughs in the same places, and can give way to each other gently.
const vec2 TURN_OVER = vec2(0.07, 0.09);
#else
const vec2 TURN_OVER = vec2(0.015, 0.03);      // half of the stretch over which one picture gives way to the next, round the tree and in height: at once, two at a time look like a ghost
#endif
#ifdef MIRROR
uniform vec3 mirror_eye = vec3(0.0, -1e6, 0.0);        // where the mirror's camera is; no other sees these trees
uniform vec4 water = vec4(0.0, 1.0, 0.0, -1e6);        // the mirror's plane
varying float over_water;
#endif
varying flat vec4 rest;               // 1 / tall, crossfade, metres in a unit of depth, the shadow of the twigs has ended

vec2 sheet_cells() {
	return sheet * vec2(SIDES, 3.0);
}

// Where a model's pictures begin in the sheet, in pictures.
vec2 corner_of(float model) {
	float column = floor((model + 0.5) / sheet.y);
	return vec2(column * SIDES, (model - column * sheet.y) * 3.0);
}

#ifdef BROAD
uniform float broad[MOST];            // 1: its pictures lie four beside each other in two rows, each twice as wide and half as high
vec2 on_sheet(float model, vec2 which, vec2 at) {
	if (broad[int(model + 0.5)] > 0.5) {
		vec2 half_row = vec2(mod(which.x, 4.0), floor(which.x * 0.25 + 0.01));
		return (corner_of(model) + vec2((half_row.x + at.x) * 2.0, which.y + (half_row.y + at.y) * 0.5)) / sheet_cells();
	}
	return (corner_of(model) + which + at) / sheet_cells();
}
#else
vec2 on_sheet(float model, vec2 which, vec2 at) {        // `which`: the side and the height; `at`: the place in that picture
	return (corner_of(model) + which + at) / sheet_cells();
}
#endif

void vertex() {
	float n = floor(COLOR.a * 16.0 + 0.5);
	mat4 m = MODEL_MATRIX;
	vec3 foot = m[3].xyz;
	float tall = length(m[1].xyz);
	float d = distance(foot.xz, view_origin.xz);
	float away = tree_away(foot, tall);
	int k = int(n);
	float here = IN_SHADOW_PASS ? as_picture(away, tall, shade_from, picture_band) : as_picture(away, tall, picture_from[k], picture_band);
	float still = 1.0 - smoothstep(shown_to - band_to, shown_to + band_to, d);
#ifdef SHADE
	// Of the parts of the shadow map the nearer ones reach far towards the sun, and a tree up there fills a good deal
	// of them for nothing: leave it out where its shadow ends before the ground this part is for.
	if (knows_length && d - COLOR.r > 1.6 / abs(PROJECTION_MATRIX[0][0])) {
		still = 0.0;
	}
#endif
	vec3 eye_at = view_origin;
#ifdef MIRROR
	here = 1.0;
	still = distance(CAMERA_POSITION_WORLD, mirror_eye) < 0.3 ? 1.0 - smoothstep(shown_to - band_to, shown_to, d) : 0.0;
	eye_at = mirror_eye;
#endif
	if (here <= 0.0 || still <= 0.0) {
		VERTEX = vec3(0.0);
	} else {
		if (has_far) {
			float s = far_share(d, swap_radius);
			if (s > 0.0) {
				foot.y = mix(foot.y, far_ground(far_height, far_grid, foot.xz).w, s);
			}
		}
		vec3 mid = vec3(0.0, 0.5, 0.0);
		vec3 to = IN_SHADOW_PASS ? INV_VIEW_MATRIX[2].xyz : eye_at - foot;
		to = vec3(dot(m[0].xyz, to) / dot(m[0].xyz, m[0].xyz), to.y / tall, dot(m[2].xyz, to) / dot(m[2].xyz, m[2].xyz));
		vec3 eye = normalize(IN_SHADOW_PASS ? to : to - mid);
		vec3 side = normalize(vec3(eye.z, 0.0, -eye.x) + vec3(1e-4, 0.0, 0.0));
		float high = asin(clamp(eye.y, -1.0, 1.0));
		int low_row = high < RISE.y ? 0 : 1;
		int cut = k * 3 * (CUTS + 1) + int(UV2.x + 0.5);
		float wide = max(outline[cut + low_row * (CUTS + 1)], outline[cut + (low_row + 1) * (CUTS + 1)]) * 1.05;
		if (UV2.y > 0.5) {
			int own = int(UV2.x + 0.5);
			for (int i = max(own - int(UV2.y + 0.5), 0); i <= min(own + int(UV2.y + 0.5), CUTS); i++) {
				int at_i = cut - own + i;
				wide = max(wide, max(outline[at_i + low_row * (CUTS + 1)], outline[at_i + (low_row + 1) * (CUTS + 1)]) * 1.05);
			}
		}
		// The card stands upright in the trunk, so that its foot is where the trunk's is and not inside the slope.
		// From higher up, boughs show above its top and below its foot: there it is longer.
		float along = (0.5 - UV.y) * SIZE.y * (1.0 + 0.4 * min(abs(tan(high)), 1.5));
		if (IN_SHADOW_PASS) {        // which uses but one of the two
			wide = outline[cut + (low_row + (high > (RISE[low_row] + RISE[low_row + 1]) * 0.5 ? 1 : 0)) * (CUTS + 1)] * 1.05;
		}
		vec3 at = mid + side * (UV.x - 0.5) * wide * SIZE.x + vec3(0.0, along, 0.0);
		if (IN_SHADOW_PASS) {
			// A little behind the trunk. The tree itself looks up its shade in front of it: see before_card().
			at -= eye * 0.05;
		}
#ifndef SHADE
		card_all.w = 0.0;
		on_it_all.w = 0.0;
		if (street_light_on > 0.0 && !IN_SHADOW_PASS) {
			vec2 lamps = street_lamps((m * vec4(at + eye * 0.12, 1.0)).xz);
			card_all.w = lamps.x;
			on_it_all.w = lamps.y;
		}
#endif
		VERTEX = at;
		vec3 moved = trunk_sway(m[3].xyz, clamp(0.5 + along, 0.0, 1.0), tall, d, TIME, bends[k]);
		// The boughs bob on it as those of the model do: at the edges those to both sides, in the middle those that
		// point at the viewer. Where the card is as narrow as a trunk, none.
		float out_there = wide * SIZE.x * 0.45;
		vec3 bough = vec3(0.0, clamp(0.5 + along, 0.0, 1.0), 0.0) + (UV.x == 0.5 ? normalize(vec3(eye.x, 0.0, eye.z) + vec3(0.0, 0.0, 1e-4)) : side * (UV.x * 2.0 - 1.0)) * out_there;
		moved += bobs[k] * bough_sway(m[3].xyz, bough, (m * vec4(bough.x, 0.0, bough.z, 0.0)).xz, tall, d, TIME);
		moved.y += foot.y - m[3].y;
#ifdef MIRROR
		over_water = dot((m * vec4(at, 1.0)).xyz + moved, water.xyz) - water.w;
#endif
		VERTEX += vec3(dot(m[0].xyz, moved) / dot(m[0].xyz, m[0].xyz), moved.y / tall, dot(m[2].xyz, moved) / dot(m[2].xyz, m[2].xyz));
		float turn = atan(eye.z, eye.x) / TAU * SIDES + SIDES;
		vec2 step_to = vec2(fract(turn), high < RISE.y ? clamp((high - RISE.x) / (RISE.y - RISE.x), 0.0, 1.0) : clamp((high - RISE.y) / (RISE.z - RISE.y), 0.0, 1.0));
#ifdef MIRROR
		step_to.x = smoothstep(0.3, 0.7, step_to.x);
#else
		step_to = IN_SHADOW_PASS ? step(vec2(0.5), step_to) : smoothstep(vec2(0.5) - TURN_OVER, vec2(0.5) + TURN_OVER, step_to);
#endif
		between = vec4(step_to, thins[k], edges[k]);
		places = vec4(mod(floor(turn), SIDES), mod(floor(turn) + 1.0, SIDES), high < RISE.y ? 0.0 : 1.0, high < RISE.y ? 1.0 : 2.0);
		card = vec3(0.5 + (UV.x - 0.5) * wide, 0.5 - along * cos(RISE[int(places.z)]) / SIZE.y, 0.5 - along * cos(RISE[int(places.w)]) / SIZE.y);
		float part = fract(turn) * TAU / SIDES;
		turns = vec4(cos(part), sin(part), cos(part - TAU / SIDES), sin(part - TAU / SIDES));
#if defined(DEEP_TURN) && !defined(MIRROR)
		turns.z = tan(clamp(high, -0.5, 1.1));
#endif
		wide_m = vec4(m[0].xz / dot(m[0].xyz, m[0].xyz), m[2].xz / dot(m[2].xyz, m[2].xyz));
#ifndef SHADE
		lets_here = vec4(lets[k], dense[k]);
		leaf_here = leaves[k];
		float slender = tall / length(m[0].xyz);
		crown_here = vec4(crowns[k], slender);
		vec3 even = vec3(slender, 1.0, slender) / tall;
		on_card = mat3(m) * at * even;
		toward = mat3(m) * eye * even;
		vec3 l = normalize(light_from * vec3(slender, 1.0, slender));
		to_light = vec3(dot(l, mat3(m) * side * even) / SIZE.x, -l.y / SIZE.y, dot(l, toward));
#endif
		mine = vec4(tree_tint(m[3].xz) * pales[k], n);
		// Below 0: how much of it is there leaf by leaf, less 2.
		rest = vec4(1.0 / tall, by_leaves > 0.0 && here < 1.0 && still >= 1.0 ? part_of(here) - 2.0 : min(here, still), length(mat3(m) * eye), as_picture(away, tall, shade_from, shade_band));
	}
}

#ifdef SHADE
// A shadow needs one picture and its outline only. There are many of these cards, one behind the other.
void fragment() {
	bool higher = between.y > 0.5;
	float down = higher ? card.z : card.y;
	vec2 uv = on_sheet(mine.w, vec2(between.x > 0.5 ? places.y : places.x, higher ? places.w : places.z), vec2(clamp(card.x, 0.004, 0.996), clamp(down, 0.004, 0.996)));
	if (texture(picture, uv).a < between.w || abs(down - 0.5) > 0.496 || (rest.y < 1.0 && dots(FRAGCOORD.xy) < 1.0 - rest.y)) {
		discard;
	}
}
#else
void fragment() {
	// The size of a dot in the picture, from the card: between two pictures it would jump. And above every discard:
	// below one, neighbours that are gone give no size, and whole slabs of the tree are missing.
	vec2 dx = dFdx(card.xy) / sheet_cells();
	vec2 dy = dFdy(card.xy) / sheet_cells();
#ifdef BROAD
	if (broad[int(mine.w + 0.5)] > 0.5) {
		dx *= vec2(2.0, 0.5);
		dy *= vec2(2.0, 0.5);
	}
#endif
#ifdef MIRROR
	// From below, every tree is seen as in the lowest pictures. Two of them, one laid over the other.
	vec2 on_it = vec2(clamp(card.x, 0.004, 0.996), card.y);
	vec2 left = on_sheet(mine.w, places.xz, on_it);
	vec2 right = on_sheet(mine.w, places.yz, on_it);
	vec4 colour = mix(textureGrad(picture, left, dx, dy), textureGrad(picture, right, dx, dy), between.x);
	if (over_water < 0.0 || on_it.y < 0.004 || on_it.y > 0.996 || colour.a < mix(1.0, between.w, rest.y)) {
		discard;
	}
	vec4 facing = mix(textureGrad(relief, left, dx, dy), textureGrad(relief, right, dx, dy), between.x);
	vec3 n = facing.xyz * 2.0 - 1.0;
	float open = clamp(length(n), 0.05, 1.0);
	n /= open;
	covered = 0.0;
	vec2 t = between.x > 0.5 ? turns.zw : turns.xy;
#else
	vec2 leaf_at = vec2((card.x - 0.5) * SIZE.x, card.y * SIZE.y) + mine.xy * 9.0;
	if (rest.y < 0.0 ? leaf_turn(leaf_at) > rest.y + 2.0 : dots(FRAGCOORD.xy) < 1.0 - rest.y) {     // just the dots the model leaves
		discard;
	}
	// Other dots for the choice of the picture, or the two would go together.
	bvec2 second = greaterThan(between.xy, vec2(0.5));
	if (by_leaves == 0.0) {
		second = lessThan(vec2(dots(FRAGCOORD.yx + 31.0), dots(FRAGCOORD.xy + vec2(67.0, 113.0))), between.xy);
	} else if (abs(between.x - 0.5) < 0.5 || abs(between.y - 0.5) < 0.5) {
		second = lessThan(vec2(leaf_turn(leaf_at + 3.0)), between.xy);
	}
	vec2 uv = vec2(card.x, second.y ? card.z : card.y);
#ifdef DEEP_TURN
	float leans = second.y ? RISE[int(places.w)] : RISE[int(places.z)];
	const vec2 ONE_SIDE = vec2(cos(TAU / SIDES), sin(TAU / SIDES));
	vec2 turned_by = second.x ? vec2(turns.x * ONE_SIDE.x + turns.y * ONE_SIDE.y, turns.y * ONE_SIDE.x - turns.x * ONE_SIDE.y) : turns.xy;
	vec2 leaning = vec2(cos(leans), sin(leans));
	float across = (card.x - 0.5) * SIZE.x;
	float upward = (0.5 - uv.y) * SIZE.y;        // on the picture, as one at that height sees the card
	vec2 seen_at = vec2(across, upward);
	float out_of = 0.0;                          // how far in front of the trunk what is seen there stands
	vec2 whose = vec2(second.x ? places.y : places.x, second.y ? places.w : places.z);
	for (int i = 0; i < 3; i++) {
		// Coarse at first, so that it does not end up at the far side of a gap.
		vec2 look_at = clamp(vec2(0.5 + seen_at.x / SIZE.x, 0.5 - seen_at.y / SIZE.y), vec2(0.02), vec2(0.98));
		float held = (textureGrad(relief, on_sheet(mine.w, whose, look_at), dx * 2.0 + vec2(DEPTH_DOT[i], 0.0) / sheet_cells(), dy * 2.0 + vec2(0.0, DEPTH_DOT[i]) / sheet_cells()).a * 2.0 - 1.0) * DEEP;
		out_of = clamp(held * leaning.x - seen_at.y * leaning.y, -0.45, 0.45);
		seen_at = vec2((across - out_of * turned_by.y) / turned_by.x, upward + out_of * (turns.z * leaning.x - leaning.y));
	}
	uv = vec2(0.5 + seen_at.x / SIZE.x, 0.5 - seen_at.y / SIZE.y);
	if (uv.x < 0.004 || uv.x > 0.996) {
		discard;
	}
#endif
	if (uv.y < 0.004 || uv.y > 0.996) {
		discard;
	}
	vec2 which = vec2(second.x ? places.y : places.x, second.y ? places.w : places.z);
	vec2 on_it = vec2(clamp(uv.x, 0.004, 0.996), uv.y);
	uv = on_sheet(mine.w, which, on_it);
	vec4 colour = textureGrad(picture, uv, dx, dy);
	if (colour.a < between.w) {
		discard;
	}
	vec4 facing = textureGrad(relief, uv, dx, dy);
	vec3 n = facing.xyz * 2.0 - 1.0;
	float open = clamp(length(n), 0.05, 1.0);
	n /= open;
	// The boughs in front of others shade them. Two steps from here towards the light: is something there nearer to
	// the viewer than the ray is?
	covered = 0.0;
	vec3 lit_from = to_light;
#ifdef DEEP_TURN
	lit_from.x = to_light.x * turned_by.x - to_light.z * turned_by.y / SIZE.x;
	lit_from.z = to_light.x * SIZE.x * turned_by.y + to_light.z * turned_by.x;
#endif
	if (rest.w > 0.0) {
		for (int i = 0; i < 2; i++) {
			float far_on = i == 0 ? 0.03 : 0.075;       // heights of the tree
			float there = textureGrad(relief, on_sheet(mine.w, which, clamp(on_it + lit_from.xy * far_on, 0.004, 0.996)), dx, dy).a;
			covered = max(covered, smoothstep(0.0, 0.05, (there - facing.a) * 2.0 * DEEP - lit_from.z * far_on));
		}
	}
	vec2 t = second.x ? turns.zw : turns.xy;
#endif
#if !defined(DEEP_TURN) || defined(MIRROR)
	n.xz = vec2(n.x * t.x - n.z * t.y, n.x * t.y + n.z * t.x);
#endif
	vec3 to = vec3(wide_m.x * n.x + wide_m.z * n.z, n.y * rest.x, wide_m.y * n.x + wide_m.w * n.z);
	float leaf = smoothstep(1.02, 1.15, colour.g / max(colour.r, 0.001));      // or bark
	if (by_leaves > 0.0) {
		leaf *= smoothstep(0.66, 0.54, colour.b / max(colour.g, 0.001));      // the green growth on it is greyer than any leaf
	}
	ALBEDO = colour.rgb * mine.rgb * mix(vec3(1.0), leaf_here.rgb, leaf) * (1.0 - 0.18 * wetness);
	// What a dot of the picture averages faces the viewer less than what one sees of the model.
	NORMAL = normalize(normalize((VIEW_MATRIX * vec4(to, 0.0)).xyz) - normalize(VERTEX) * 0.05);
	float deep = (facing.a * 2.0 - 1.0) * DEEP;
	// The depth was taken from above or below, so that of an upright trunk runs from its foot to its top. The crown's light
	// was fitted with that in it, the trunk stands where the model's does.
#ifdef MIRROR
	float rise = RISE[int(places.z)];
#else
	float rise = second.y ? RISE[int(places.w)] : RISE[int(places.z)];
#endif
	deep = mix((deep - (on_card.y - 0.5) * sin(rise)) * cos(rise), deep, leaf);
#if defined(DEEP_TURN) && !defined(MIRROR)
	deep += out_of * (turned_by.x - 1.0) - seen_at.x * turned_by.y;
#endif
	LIGHT_VERTEX = VERTEX - normalize(VERTEX) * (deep * rest.z);
	in_crown = on_card + toward * deep;
	thin = between.z;
	through = 0.74 * mix(0.55, 1.0, open) * leaf;
	if (snow > 0.0) {
		float up = normalize(to).y;
		float sky = open;
#ifndef MIRROR
		if (by_leaves > 0.0) {
			// Leaf by leaf the snow on a broad crown, whose picture is drawn wider than it was taken, looked like dashes: it
			// lies on whole boughs instead.
			vec2 dot_size = max(abs(dx), abs(dy)) * vec2(textureSize(relief, 0));
			float lod = max(log2(max(max(dot_size.x, dot_size.y), 1e-4)), 4.0);
			vec2 step_down = vec2(0.0, exp2(lod) * 0.8 / float(textureSize(relief, 0).y));
			vec3 bough = (textureLod(relief, uv - step_down, lod).xyz + textureLod(relief, uv, lod).xyz + textureLod(relief, uv + step_down, lod).xyz) * (2.0 / 3.0) - 1.0;
			sky = mix(open, clamp(length(bough), 0.05, 1.0), 0.8);
			up = mix(up, normalize(vec3(length(bough.xz) * length(wide_m.xy), bough.y * rest.x, 0.0) + 1e-5).y, 0.8);
			// And its edge is that of clumps of leaves, as wide as they are high however wide this tree is.
			up += (leaf_turn(vec2((card.x - 0.5) * SIZE.x / crown_here.w, on_card.y) + mine.xy * 9.0) - 0.5) * 0.7;
		}
#endif
		float white = snow_on_plant(up, sky + snow_catches);
		ALBEDO = mix(in_winter(ALBEDO), SNOW_COLOUR, white);
		through *= (1.0 - white) * (1.0 - 0.6 * snow);
	}
	AO = mix(open, sky_share(open, leaf_here.a) * mix(1.0, mix(0.85, 1.0, smoothstep(0.25, 0.8, open)), dense_here), leaf);       // bark as on the model
	AO_LIGHT_AFFECT = mix(0.3, 0.4, leaf);
	if (street_light_on > 0.0) {
		EMISSION = ALBEDO * lamps_on_leaves(vec2(lamps_warm, lamps_white), on_card.y / rest.x) * mix(0.25, 1.0, open);
	}
	own_shade = rest.w;
	LIGHT_VERTEX += (VIEW_MATRIX * vec4(light_from * (before_card() * rest.w / rest.x), 0.0)).xyz;
	openness = open;
	ROUGHNESS = mix(0.9, 0.6, wetness);
	SPECULAR = 0.15;
}
#endif
