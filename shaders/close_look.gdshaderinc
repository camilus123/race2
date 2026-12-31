// What keeps surfaces from looking flat close by, on the stretches that a track names in its "close_look" block
// (scripts/track/close_look.gd). close_place: the middle of the stretch, its radius, and 0 where there is none.
uniform vec4 close_place = vec4(0.0, 0.0, 1.0, 0.0);

float close_at(vec2 xz) {
	return close_place.w > 0.5 ? 1.0 - smoothstep(close_place.z - 40.0, close_place.z, distance(xz, close_place.xy)) : 0.0;
}
