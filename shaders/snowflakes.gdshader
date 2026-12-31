shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
// Falling snow, see snowflakes.gd. Every flake has its own place in a block of air that repeats without end; the
// piece of it around the camera is drawn. So flakes hang in the world and the car drives through them, at any speed,
// and none has to be born or die. VERTEX: its place in the block, 0 to 1. UV: the corner. UV2: its size, and its turn
// to be there as the snow gets heavier.

uniform vec3 block = vec3(40.0, 20.0, 40.0);   // metres
uniform vec3 centre = vec3(0.0);
uniform vec3 slid = vec3(0.0);                 // how far the air has carried the flakes against the centre, within one block
uniform vec3 rush = vec3(0.0);                 // metres a second a flake moves as the camera sees it
uniform float clock = 0.0;                     // seconds; stands still in a pause
uniform float amount = 1.0;
uniform vec3 light = vec3(0.6);
uniform float strength = 0.9;
uniform int roofs = 0;                         // boxes of air with a roof over them, where none fall
uniform vec4 roof_at[4];                       // the middle, and half the length
uniform vec4 roof_way[4];                      // x and z of the way it runs, half the width, half the height

varying float clear;

void vertex() {
	vec3 p = mod(VERTEX * block + slid, block) - block * 0.5;
	// They do not fall straight: each swings about, in its own time.
	float turn = UV2.y * 43.0;
	p += vec3(sin(clock * (0.9 + UV2.x) + turn), 0.0, cos(clock * (1.1 + UV2.x * 0.7) + turn * 1.7)) * 0.22;
	vec3 inside = abs(p) / (block * 0.5);
	vec3 v = (VIEW_MATRIX * vec4(centre + p, 1.0)).xyz;
	float away = length(v);
	float size = mix(0.008, 0.019, UV2.x) * (1.0 + away * 0.035);     // never finer than a dot far off
	// While the picture is taken a flake moves on: at speed it is a streak.
	vec3 streak = mat3(VIEW_MATRIX) * rush * 0.011;
	float long = length(streak);
	vec3 along = long > 0.002 ? streak / long : vec3(0.0, 1.0, 0.0);
	vec3 side = cross(along, v / max(away, 0.01));
	side = length(side) > 0.02 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	vec3 up = long > 0.002 ? along : normalize(cross(v, side));
	VERTEX = v + side * (UV.x * 2.0 - 1.0) * size + up * (UV.y * 2.0 - 1.0) * (size + long * 0.5);
	clear = strength * sqrt(size / (size + long * 0.5))
		* smoothstep(1.2, 3.0, away)                              // none right in front of the lens
		* (1.0 - smoothstep(0.75, 1.0, max(inside.x, max(inside.y, inside.z))));
	if (UV2.y > amount || clear < 0.004 || v.z > -0.2) {
		VERTEX = vec3(0.0, 0.0, 1.0);
		clear = 0.0;
	}
	for (int k = 0; k < roofs; k++) {
		vec3 off = centre + p - roof_at[k].xyz;
		vec2 way = roof_way[k].xy;
		if (abs(dot(off.xz, way)) < roof_at[k].w && abs(off.z * way.x - off.x * way.y) < roof_way[k].z && abs(off.y) < roof_way[k].w) {
			VERTEX = vec3(0.0, 0.0, 1.0);
			clear = 0.0;
		}
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	ALBEDO = light;
	ALPHA = clear * (1.0 - smoothstep(0.25, 1.0, dot(q, q)));
}
