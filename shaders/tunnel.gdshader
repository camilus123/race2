shader_type spatial;
render_mode cull_disabled;
// The inside of a tunnel. Its rows of lamps light the walls by calculation, at any distance; the lamps near the
// player are real lights as well, but only for the road and the cars (see Tunnels).
// UV: metres along the wall's outline and along the tunnel. UV2: metres right of the middle and above the floor.
// COLOR: r 1 on the carriageway of the other tube, g 1 on the raised edge, b how far inside.

uniform sampler2D concrete_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 lamp_at = vec2(2.0, 6.4);      // metres to either side of the middle, metres above the floor
uniform float lamp_every = 12.0;
uniform vec3 lamp_colour : source_color = vec3(1.0, 0.87, 0.68);
uniform float lamp_power = 10.0;
uniform bool panels = true;                 // light panels on the walls up to 3 m
#include "res://shaders/ground.gdshaderinc"

varying vec2 lnrm;

void vertex() {
	lnrm = vec2(dot(NORMAL, normalize(cross(TANGENT, vec3(0.0, 1.0, 0.0)))), NORMAL.y);
}

void fragment() {
	float up = UV2.y;
	vec3 t = texture(concrete_d, UV / 3.1).rgb;
	float g = dot(t, vec3(0.333));
	float slow = noise(UV * vec2(0.7, 0.13));
	vec3 c = vec3(g) * vec3(0.95, 0.92, 0.86) * (0.42 + 0.25 * slow);
	float rough = 0.85;
	if (COLOR.r > 0.5) {
		c = vec3(0.085) * (0.7 + 0.5 * slow + g);
	} else if (COLOR.g > 0.5) {
		c = vec3(g) * 0.55;
	} else if (panels && up < 3.0) {
		// Painted panels, dirtier towards the road, with a joint every 4 m.
		float joint = smoothstep(0.0, 0.012 + fwidth(UV.y), abs(fract(UV.y / 4.0) * 4.0 - 2.0));
		c = mix(vec3(0.16), vec3(0.60, 0.59, 0.54) * (0.75 + 0.35 * g), smoothstep(0.1, 1.5, up + slow * 0.7)) * mix(0.5, 1.0, joint);
		c = mix(c, vec3(0.05, 0.12, 0.07), smoothstep(0.02, 0.0, abs(up - 2.86) - 0.05) * 0.5);
		rough = 0.5;
	} else {
		float ring = smoothstep(0.0, 0.015 + fwidth(UV.y), abs(fract(UV.y / 12.0) * 12.0 - 6.0));
		c *= mix(0.6, 1.0, ring);
	}
	ALBEDO = c;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;      // the mesh's own normals all point inwards
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	vec3 light = vec3(0.10);
	float near_lamp = floor(UV.y / lamp_every) * lamp_every;
	for (int k = 0; k < 6; k++) {
		vec3 lamp = vec3(k % 2 == 0 ? -lamp_at.x : lamp_at.x, lamp_at.y, near_lamp + float(k / 2) * lamp_every - 0.5 * lamp_every);
		vec3 to = lamp - vec3(UV2, UV.y);
		float d2 = dot(to, to) + 0.4;
		light += max(dot(to.xy, lnrm), 0.12 * sqrt(d2)) / (d2 * sqrt(d2)) * lamp_power;
	}
	EMISSION = c * light * lamp_colour * COLOR.b;
}
