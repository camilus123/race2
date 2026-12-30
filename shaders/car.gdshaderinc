// What a car's surfaces have in common.

// How much of what a surface mirrors is open sky. The picture of the sky that reflections are taken from is
// pale haze at the horizon and below it, for it knows nothing of the land: a door seen at a flat angle mirrored
// that haze and went white, whatever its paint. On a real road there are slopes, trees and the road itself, all
// much darker than the sky.
float open_sky(vec3 normal, vec3 view, mat4 inv_view) {
	vec3 r = mat3(inv_view) * reflect(-view, normal);
	return mix(0.16, 1.0, smoothstep(-0.02, 0.24, r.y));
}

// The direction along the surface at right angles to `up`; any one will do where the surface lies flat. Never not a
// number: a single such pixel would be spread over the picture by the glow.
vec3 across(vec3 up, vec3 normal) {
	vec3 side = cross(up, normal);
	float l = length(side);
	return l > 1e-4 ? side / l : vec3(1.0, 0.0, 0.0);
}

// A row of fine flutes, `pitch` metres each: the slope across them. Fades out before they get too small to draw.
float flutes(float x, float pitch) {
	return sin(x / pitch * TAU) * clamp(1.6 - fwidth(x) / pitch * 4.0, 0.0, 1.0);
}
