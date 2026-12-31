shader_type spatial;
// Everything that stands in the streets of a city: lamps, signs, benches, walls, trains, parked cars far off. One shader
// for all of it, so that it is drawn in few batches. COLOR: the colour. UV2.x: what it is made of, see thing_models.py.
// INSTANCE_CUSTOM: the place of the face in the picture, a colour of its own, the moment of a traffic light, or how white a lamp is.
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"
#include "res://shaders/things.gdshaderinc"
global uniform float wetness;

uniform sampler2D faces : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform bool baked = false;             // one long mesh, with the places in the picture already in UV
uniform float night = 0.0;
uniform float clock = 0.0;              // seconds, for the traffic lights
uniform float cycle = 80.0;
uniform vec4 held = vec4(0.0);           // x, z of the player, metres around within which the way of the drive has green, second the cycle stands at there
uniform vec2 turn = vec2(-1.0, 0.0);     // the junction where those across are let over at the moment: its share of the cycle, and the second it is at

varying flat vec4 own;
varying flat float what;
varying flat vec2 stands;
varying vec3 wpos;
varying vec3 wnrm;
varying float high;

// Red, amber, green for cars, red and green for those on foot, in this order; the same times as in street_things.gd.
float lamp_lit(float lens, float t, float phase) {
	float u = mod(t - (phase > 0.5 ? 43.0 : 0.0), cycle);       // seconds since this way got its green
	float green = phase > 0.5 ? 31.0 : 38.0;
	float walk = mod(t - (phase > 0.5 ? 1.0 : 44.0), cycle);    // people cross while the cars of this way have red
	float walks = phase > 0.5 ? 30.0 : 24.0;
	if (lens < 0.5) return step(green + 3.0, u);
	if (lens < 1.5) return max(step(green, u) * step(u, green + 3.0), step(cycle - 1.5, u));
	if (lens < 2.5) return step(u, green);
	if (lens < 3.5) return step(walks, walk);
	if (lens < 4.5) return step(walk, walks) * (walk > walks - 5.0 ? step(0.5, fract(walk)) : 1.0);
	return 1.0;
}

void vertex() {
	own = baked ? vec4(0.0) : INSTANCE_CUSTOM;
	what = UV2.x;
	stands = MODEL_MATRIX[3].xz;
	high = VERTEX.y;
	VERTEX = shrunk(VERTEX, MODEL_MATRIX);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = mat3(MODEL_MATRIX) * NORMAL;
}

void fragment() {
	vec3 N = normalize(wnrm);
	vec3 c = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThanEqual(COLOR.rgb, vec3(0.04045)));
	float k = floor(what + 0.5);
	float rough = 0.55;
	float shine = 0.4;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	vec2 side = abs(N.y) > 0.6 ? wpos.xz : vec2(wpos.x + wpos.z, wpos.y);
	float dirt = texture(noise_tex, side / 3.1).r;
	if (k == 1.0) {                                     // zinc
		rough = 0.5; metal = 0.35; c *= 0.85 + 0.25 * dirt;
	} else if (k == 2.0) {                              // rubber, black plastic
		rough = 0.75; shine = 0.25;
	} else if (k == 3.0 || k == 8.0) {                  // a sign or a poster
		vec2 uv = baked ? UV : own.xy + UV * own.zw;
		c = texture(faces, uv).rgb * 0.92;
		rough = k == 3.0 ? 0.42 : 0.12;
		shine = 0.5;
		// The faces of signs throw light back to where it comes from: under the lamps they stand out.
		glow = k == 8.0 ? c * night * 1.1 : c * night * 0.075;
	} else if (k == 4.0) {                              // where a lamp shines
		vec3 light = baked || own.w > 0.001 ? vec3(1.0, 0.95, 0.86) * 0.5 : mix(vec3(1.0, 0.66, 0.34), vec3(0.88, 0.94, 1.0), own.x);
		glow = light * street_light_on * 9.0;
		c *= mix(1.0, 0.6, street_light_on);
	} else if (k == 5.0) {                              // a traffic light
		vec2 q = vec2(fract(UV.x), UV.y);
		float lens = floor(UV.x);
		float lit = lamp_lit(lens, abs(own.x - turn.x) < 0.002 ? turn.y : distance(stands, held.xy) < held.z ? held.w : mod(clock + own.x * cycle, cycle), own.y);
		vec3 light = lens == 1.0 ? vec3(1.0, 0.50, 0.03) : lens == 2.0 || lens == 4.0 ? vec3(0.03, 1.0, 0.42) : vec3(1.0, 0.035, 0.02);
		float shape = 1.0;
		if (lens == 3.0 || lens == 4.0) {               // a figure, standing or walking
			vec2 p = (q - 0.5) * vec2(1.0, -1.0);
			float w = fwidth(p.x) + 0.01;
			float body = length(p - vec2(0.0, 0.30)) - 0.085;
			body = min(body, max(abs(p.x) - 0.075, abs(p.y - 0.06) - 0.14));
			float legs = lens == 3.0 ? 0.045 : 0.05 + max(-0.05 - p.y, 0.0) * 0.42;
			body = min(body, max(abs(abs(p.x) - legs) - 0.035, abs(p.y + 0.2) - 0.17));
			shape = 1.0 - smoothstep(-w, w, body);
		}
		c = light * 0.035;
		glow = light * shape * lit * mix(2.6, 3.4, night);
		rough = 0.2;
	} else if (k == 6.0) {                              // wood
		c *= 0.65 + 0.7 * texture(noise_tex, side * vec2(0.6, 5.0)).g;
		rough = 0.8; shine = 0.25;
	} else if (k == 7.0) {                              // concrete
		c *= (0.80 + 0.35 * dirt) * texture(detail_tex, side / 3.0).a * 2.0;
		c *= mix(0.72, 1.0, smoothstep(0.0, 0.35, baked ? 0.5 : high));
		rough = 0.9; shine = 0.25;
	} else if (k == 9.0) {                              // the windows of trains, and the glass of cars that are far away
		if (UV.x > -5.0) {
			float w = fwidth(UV.x) + 0.001;
			float bar = 1.0 - smoothstep(0.06, 0.06 + w, abs(fract(UV.x / 1.6) - 0.5) * 1.6);
			float seat = floor(UV.x / 1.6);
			glow = vec3(1.0, 0.93, 0.80) * 0.16 * night * step(0.35, own.y) * (1.0 - bar) * (0.7 + 0.5 * fract(seat * 0.618));
			c = mix(vec3(0.012, 0.015, 0.018), vec3(0.03), bar);
		}
		rough = 0.08; shine = 0.8;
	} else if (k == 10.0) {                             // painted in a colour of its own
		c *= mix(own.rgb / 12.92, pow((own.rgb + vec3(0.055)) / 1.055, vec3(2.4)), step(0.04045, own.rgb));
	} else if (k == 11.0) {                             // the paint of a parked car
		c *= mix(own.rgb / 12.92, pow((own.rgb + vec3(0.055)) / 1.055, vec3(2.4)), step(0.04045, own.rgb));
		float open = smoothstep(-0.35, 0.55, N.y);
		CLEARCOAT = 0.85 * open;
		CLEARCOAT_ROUGHNESS = 0.06;
		rough = 0.45; shine = 0.0;
	} else {
		c *= 0.90 + 0.18 * dirt;
	}
	float wet = smoothstep(0.0, 0.7, wetness) * smoothstep(-0.2, 0.6, N.y);
	c *= 1.0 - 0.22 * wet;
	rough = mix(rough, min(rough, 0.25), wet * 0.8);
	float lies = 0.0;
	if (snow > 0.0 && k != 5.0) {
		lies = smoothstep(0.40, 0.75, N.y + dirt * 0.10) * smoothstep(0.1, 0.55, snow);
		c = mix(c, SNOW_COLOUR, lies);
		rough = mix(rough, 0.85, lies);
		metal *= 1.0 - lies;
		glow *= 1.0 - lies;
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = shine;
	METALLIC = metal;
	vec3 lamps = street_light(wpos, N, baked ? 0.0 : high);
	if (lies > 0.0 && (baked || high < 5.0)) {          // the same light as on the snow around it
		lamps = mix(lamps, street_light_on_snow(wpos, N, 1.0), lies);
	}
	EMISSION = glow + c * lamps;
}
