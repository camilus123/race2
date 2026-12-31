shader_type spatial;
// The ground beside the driven road, cut into its real surfaces (streets.bin).
// UV.x: which surface (see street.gdshaderinc), UV.y: 1 where a roof or bridge keeps rain and snow off.
#include "res://shaders/street.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

varying vec3 wpos;
varying vec3 wnrm;
varying flat int kind;
varying float dry;
varying float across;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
	kind = int(UV.x + 0.5);
	across = UV.x - floor(UV.x + 0.5);
	dry = UV.y;
}

void fragment() {
	vec3 N = normalize(wnrm);
	Place p;
	bool upright = N.y < 0.5;
	vec2 side = abs(N.x) > abs(N.z) ? vec2(wpos.z, -wpos.y) : vec2(wpos.x, -wpos.y);
	p.at = abs(N.y) < 0.5 ? side : wpos.xz;
	p.dx = dFdx(p.at);
	p.dy = dFdy(p.at);
	p.d = distance(wpos, CAMERA_POSITION_WORLD);
	p.across = across;
	p.close = close_at(wpos.xz);
	p.big = fbm2(wpos.xz * 0.017);
	p.mid = fbm(wpos.xz * 0.16);
	// A wall stands dead upright; what is merely steep is a bank, and grows over.
	int what = N.y < 0.05 ? kind : on_slope(kind, N, p.mid);
	if (grows(what)) {
		what_grows(p, wpos.xz);
	}
	Surface s = surface(what, p);
	if (kind != WATER && kind != STEEL && kind != PAINT && kind != MARK && kind != YELLOW && kind != CONCRETE && kind < OLD_CONCRETE && !upright) {
		s.colour = toned(s.colour, wpos.xz, 0.8);
	}
	float puddle = 0.0;
	if (kind == WATER) {
		vec2 w = wpos.xz;
		vec2 slope = vec2(noise(w * 0.9 + TIME * 0.5) - noise(w * 0.9 + vec2(3.1, TIME * 0.4)), noise(w * 1.3 - TIME * 0.45) - noise(w * 1.1 + vec2(TIME * 0.3, 7.0)));
		N = normalize(vec3(slope.x * 0.035, 1.0, slope.y * 0.035));
	} else {
		puddle = weathered(s, p, N, dry, kind == ROAD || kind == PAINT || kind == PARK || kind == YELLOW || kind == GUTTER);
		if (s.bump != vec3(0.5, 0.5, 1.0)) {
			vec2 b = s.bump.xy * 2.0 - 1.0;
			vec3 t = upright ? (abs(N.x) > abs(N.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)) : vec3(1.0, 0.0, 0.0);
			vec3 u = upright ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, -1.0);
			N = normalize(N + (t * b.x + u * b.y) * 0.8);
		}
		N = normalize(mix(N, vec3(0.0, 1.0, 0.0), puddle));
	}
	ALBEDO = s.colour;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
	ROUGHNESS = s.rough;
	if (kind >= OLD_CONCRETE) {
		AO = mix(1.0, kind == TILES ? 0.7 : 0.42, dry);           // under these decks little of the sky is seen
	}
	METALLIC = kind == STEEL ? 0.6 : 0.0;
	SPECULAR = mix(mix(0.32, 0.05, s.soft), 0.6, puddle);     // blades hide the glare of a low sun from each other
	EMISSION = s.colour * (s.white > 0.0 ? street_light_on_snow(wpos, N, s.white) : street_light(wpos, normalize(wnrm), upright ? 1.0 : 0.0)) * (1.0 - dry);
}
