// The wind as every plant's shader sees it. The weather sets it, once a frame (Weather and WindClock).
//
// For the upscaler the engine runs vertex() twice: once for this frame and once for the frame before, with only TIME
// put back. A value the weather hands over is the same in both, so whatever a gust moved used to have no motion of
// its own and FSR 4 smeared it. wind_at(TIME) gives each of the two its own frame's wind.
global uniform vec4 wind;          // xy: the way it blows (x east, y south), z: metres a second, w: metres the gusts have travelled
global uniform vec4 wind_pace;     // how fast each of these is changing, a second
global uniform float wind_time;    // TIME of the frame `wind` belongs to
global uniform float wind_gust;

// Should the count of TIME be a little off, both frames are off alike: the movement between them stays right.
vec4 wind_at(float time) {
	return wind + wind_pace * clamp(time - wind_time, -0.5, 0.5);
}

// Metres a second at a place, gusts included. The same sum is in scripts/world/wind.gd.
float blowing(vec4 air, vec2 at) {
	float s = air.w - dot(at, air.xy);
	float across = dot(at, vec2(-air.y, air.x));
	float gust = 0.5 + 0.25 * sin(s * 0.021 + 1.3 + sin(across * 0.013) * 1.7) + 0.15 * sin(s * 0.057 + 4.1 + across * 0.02) + 0.10 * sin(s * 0.13 + 0.7);
	return air.z * (1.0 + wind_gust * (2.0 * gust - 1.0));
}
