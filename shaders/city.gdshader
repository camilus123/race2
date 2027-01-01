shader_type spatial;
// Walls and roofs of a city, one material for all. A wall knows its bays and storeys; the openings in it are worked out
// here, set back into the wall as one looks at it from the side, with frames, blinds, curtains and a room behind.
#include "res://shaders/city.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

#include "res://shaders/close_look.gdshaderinc"

uniform sampler2D grain_tex : filter_linear_mipmap_anisotropic, repeat_enable;     // relief: red and green plaster, blue and alpha concrete, over 3 m
uniform sampler2D dirt_tex : filter_linear_mipmap_anisotropic, repeat_enable;      // over 4 m by 8: streaks of rain, blotches, cracks and lost plaster, soot
uniform sampler2D looks : filter_nearest, repeat_disable;       // sixteen dots for each part of a building, as build_city.py's row() fills them
const int ACROSS = 128;
const int TEXELS = 16;

varying flat vec4 size_of;     // storey, ground floor, window's width and height
varying flat vec4 set_of;      // sill, how deep, panes, number of its own
varying flat vec4 wall_of;     // colour, made of
varying flat vec4 second_of;   // second colour, where it goes
varying flat vec4 frame_of;    // colour of the frames, share with blinds
varying flat vec4 roof_of;     // colour, cover
varying flat vec4 lamp_of;     // share lit, how warm, margin, bay
varying flat float mirror;     // panes with a coat in the second colour, as on glass offices; 0: plain ones
varying flat vec4 coat_of;     // how the plaster was put on, how dirty, height of the foot, what the foot is made of
varying flat vec4 trim_of;     // colour of what frames the windows, and where it goes
varying flat vec4 foot_of;     // colour of the foot, windows of the stairs
varying flat vec4 shut_of;     // colour of shutters, which kind
varying flat float other_wide; // windows of the other width, as a share of the usual one
varying flat vec4 own;         // table's row, pattern, code, slope or number of the face
varying vec4 on_wall;          // metres along and up, height of the top there, length

void vertex() {
	own = CUSTOM0;
	int row = int(own.x + 0.5);
	ivec2 at = ivec2((row % ACROSS) * TEXELS, row / ACROSS);
	size_of = texelFetch(looks, at, 0);
	set_of = texelFetch(looks, at + ivec2(1, 0), 0);
	wall_of = texelFetch(looks, at + ivec2(2, 0), 0);
	second_of = texelFetch(looks, at + ivec2(3, 0), 0);
	frame_of = texelFetch(looks, at + ivec2(4, 0), 0);
	roof_of = texelFetch(looks, at + ivec2(5, 0), 0);
	lamp_of = texelFetch(looks, at + ivec2(6, 0), 0);
	mirror = texelFetch(looks, at + ivec2(7, 0), 0).w;
	coat_of = texelFetch(looks, at + ivec2(8, 0), 0);
	trim_of = texelFetch(looks, at + ivec2(9, 0), 0);
	foot_of = texelFetch(looks, at + ivec2(10, 0), 0);
	shut_of = texelFetch(looks, at + ivec2(11, 0), 0);
	other_wide = texelFetch(looks, at + ivec2(12, 0), 0).x;
	if (CAMERA_VISIBLE_LAYERS == 12u && own.z >= 0.0 && UV.y < -0.2) {      // the puddles' mirror looks from below the road
		VERTEX.y -= UV.y + 0.2;
	}
	on_wall = vec4(UV, UV2);
}

vec3 detail_of(float made, vec2 q) {        // share of the wall's colour, and its relief
	if (made < 0.5 || (made > 3.5 && made < 4.5)) {
		return vec3(texture(detail_tex, q / 3.0).g * 2.0, 0.0, 0.0);
	} else if (made < 1.5) {
		vec2 r = texture(relief_tex, q / 2.0).ba - 0.5;
		return vec3(texture(detail_tex, q / 2.0).b * 2.0, r);
	}
	return vec3(texture(detail_tex, q / 3.0).a * 2.0, 0.0, 0.0);
}

void fragment() {
	vec3 up_v = VIEW_MATRIX[1].xyz;
	vec3 n_v = normalize(NORMAL);
	vec3 up_world = (INV_VIEW_MATRIX * vec4(n_v, 0.0)).xyz;
	vec4 broad = texture(noise_tex, on_wall.xy / 19.0 + set_of.w * 7.0);
	float wet = smoothstep(0.0, 0.7, wetness);
	vec3 c;
	vec3 glow = vec3(0.0);
	float rough = 0.9;
	float shine = 0.3;
	float metal = 0.0;
	float ao = 1.0;
	float level = up_world.y;               // how far the spot faces the sky, for snow
	float close = close_at((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	if (own.z < 0.0) {
		vec2 q = on_wall.xy;
		vec2 w = fwidth(q) + 1e-4;
		float most = max(w.x, w.y);
		vec4 fine = texture(noise_tex, q / 4.1 + set_of.w);
		vec3 right_v = normalize(cross(up_v - n_v * dot(up_v, n_v) + vec3(1e-5, 0.0, 0.0), n_v));
		c = roof_of.rgb;
		if (own.z < -2.5) {                 // solar panels
			vec2 cell = q / vec2(1.0, 1.65);
			float edge = max(seam(q.x, 1.0, 0.045, w.x), seam(q.y, 1.65, 0.045, w.y));
			float grid = max(seam(q.x, 0.166, 0.006, w.x), seam(q.y, 0.166, 0.006, w.y));
			c = mix(vec3(0.010, 0.014, 0.032) * (0.8 + 0.5 * hash1(floor(cell))), vec3(0.16), grid * 0.35);
			c = mix(c, vec3(0.42), edge);
			rough = mix(0.12, 0.45, edge);
			shine = 0.6;
		} else if (own.z < -1.5) {          // the roof's edge and what is under it
			c = mix(wall_of.rgb * 0.85, frame_of.rgb, 0.35) * (0.85 + 0.3 * fine.y);
			c *= 1.0 - 0.35 * seam(q.x, 0.14, 0.012, w.x) * step(up_world.y, -0.5);
			ao = up_world.y < -0.5 ? 0.6 : 1.0;
			rough = 0.8;
		} else if (roof_of.w < 0.5) {       // tiles
			vec2 t = q / 2.6 + vec2(set_of.w, own.w * 0.37);
			float tile = texture(detail_tex, t).r * 2.0;
			vec2 r = (texture(relief_tex, t).rg - 0.5) * (1.0 - smoothstep(0.02, 0.10, most));
			c *= mix(1.0, tile, 0.85) * (0.80 + 0.40 * broad.x) * (0.88 + 0.24 * fine.z);
			c = mix(c, vec3(dot(c, vec3(0.33))) * vec3(0.9, 0.95, 0.8), 0.35 * smoothstep(0.55, 0.75, broad.y));
			n_v = normalize(n_v + (right_v * r.x + cross(n_v, right_v) * r.y) * 1.3);
			rough = 0.82 - 0.30 * wet;
		} else if (roof_of.w < 1.5) {       // felt in strips
			c *= (0.85 + 0.3 * broad.x) * (0.88 + 0.24 * fine.x);
			c *= 1.0 - 0.25 * seam(q.x, 1.0, 0.05, w.x);
			rough = 0.9 - 0.45 * wet;
		} else if (roof_of.w < 2.5) {       // sheet with standing seams
			float ridge = seam(q.x, 0.55, 0.05, w.x);
			c *= (0.90 + 0.2 * broad.x) * (1.0 - 0.35 * ridge);
			rough = 0.45 + 0.15 * fine.x - 0.15 * wet;
			shine = 0.5;
			metal = 0.25;
		} else if (roof_of.w < 3.5) {       // gravel
			c *= (0.82 + 0.36 * broad.x) * (0.7 + 0.6 * texture(noise_tex, q / 0.9).y);
			rough = 0.95 - 0.3 * wet;
		} else {                            // planted
			c = mix(vec3(0.07, 0.10, 0.035), vec3(0.16, 0.14, 0.07), broad.x) * (0.7 + 0.6 * fine.x);
		}
		c *= 1.0 - 0.25 * wet;
	} else {
		float x = on_wall.x;
		float y = on_wall.y;
		float n = mod(own.z, 256.0);
		float first = mod(floor(own.z / 256.0), 64.0);
		float ground = mod(floor(own.z / 16384.0), 8.0);
		float door = floor(own.z / 131072.0);
		float storey = size_of.x;
		float low = size_of.y;
		float margin = lamp_of.z;
		float bay_w = (on_wall.w - 2.0 * margin) / max(n, 1.0);
		vec2 w = fwidth(on_wall.xy) + 1e-4;
		float most = max(w.x, w.y);

		float fl = y < low ? 0.0 : 1.0 + floor((y - low) / storey);
		float from = fl < 0.5 ? 0.0 : low + (fl - 1.0) * storey;       // where the storey begins
		float tall = fl < 0.5 ? low : storey;
		float bay = floor((x - margin) / bay_w);
		vec2 p = vec2(x - margin - (bay + 0.5) * bay_w, y - from);      // from the middle of the bay, from the floor
		int pattern = int(own.y + 0.5);
		float marks = float(pattern & 65535);
		int kind = (pattern >> (2 * (int(max(bay, 0.0)) % 8))) & 3;

		// The opening: half its width, bottom, top, and how deep it is set in.
		float half_w = min(size_of.z * 0.5, min(bay_w, on_wall.w - 0.3) * 0.5 - 0.03);
		float b = set_of.x;
		float t = b + size_of.w;
		float deep = set_of.y;
		bool is_shop = false;
		bool is_gate = false;
		bool is_door = false;
		bool is_blocks = false;      // glass blocks before the stairs
		bool by_hand = (pattern & 65536) != 0;           // a front made after a real one: its openings are as the table says
		if (by_hand) {
			half_w = size_of.z * 0.5;
			is_door = fl < 0.5 && bay == door;
			is_shop = fl < 0.5 && ground > 0.5 && ground < 1.5;
			kind = 0;
		} else if (fl < 0.5) {
			if (bay == door) {
				is_door = true;
				half_w = min(0.85, bay_w * 0.5 - 0.1); b = 0.10; t = 2.45;
			} else if (ground < 0.5) {
				float rise = (low - storey) * 0.8;
				b += rise; t += rise;
				kind = 0;
			} else if (ground < 1.5) {
				is_shop = true;
				half_w = bay_w * 0.5 - 0.10; b = 0.18; t = low - 0.88; deep = 0.22;
			} else if (ground < 2.5) {
				half_w = min(half_w, 0.45); b = 1.55; t = 2.05; kind = 0;
			} else {
				is_gate = true;
				half_w = min(bay_w * 0.5 - 0.16, 1.35); b = 0.0; t = min(2.2, low - 0.3); deep = 0.10;
			}
		} else if (foot_of.w > 0.5 && bay == door && (kind == 0 || kind == 3)) {
			kind = 0;
			if (foot_of.w > 1.5) {                 // from the first floor to the top
				is_blocks = true;
				half_w = min(0.62, bay_w * 0.5 - 0.1); b = -0.02; t = storey + 0.02; deep = 0.07;
			} else {                               // on the landings, half a storey off
				float up_by = low + storey * 0.5;
				fl = y < up_by ? -1.0 : 1.0 + floor((y - up_by) / storey);
				from = up_by + (fl - 1.0) * storey;
				p.y = y - from;
				half_w = min(half_w, 0.5); b = 0.75; t = 1.95;
			}
		} else if (kind == 1) {
			b = 0.06;
		} else if (kind == 2) {
			half_w = bay_w * 0.5 - 0.15; b = 0.05; t = storey - 0.26; deep = 1.25;
		} else if (kind == 3) {
			half_w = min(0.42, bay_w * 0.5 - 0.1); b = t - 0.95;
		}
		if (kind == 0 && !by_hand && !is_door && !is_shop && !is_gate && !is_blocks && ((pattern >> (17 + int(max(bay, 0.0)) % 4)) & 1) == 1 && (fl < 0.5 ? ground < 0.5 : bay != door || foot_of.w < 0.5)) {
			half_w = min(half_w * other_wide, bay_w * 0.5 - 0.03);
		}
		// Wings of wood: open beside the window, here and there shut.
		vec3 wing = hash3(vec2(bay * 3.0 + own.x * 0.61, fl * 7.0 + on_wall.w));
		float wing_w = shut_of.w > 0.5 && shut_of.w < 1.5 && kind == 0 && fl > 0.5 && !by_hand ? min(half_w, bay_w * 0.5 - half_w - 0.03) : 0.0;
		bool is_shut = wing_w > 0.22 && wing.x < 0.13;
		if (is_shut) {
			deep = 0.05;
		}
		if (close > 0.0 && deep < 1.0 && !is_gate && !is_shut && !is_blocks) {
			deep = mix(deep, max(deep * 1.5, 0.24), close);
		}
		// Not where the wall ends below it, be it sloping, nor under the first storey that has windows.
		float top_left = on_wall.z + own.w * (-half_w - p.x);
		float top_right = on_wall.z + own.w * (half_w - p.x);
		bool open = n > 0.5 && bay >= 0.0 && bay < n && fl >= first && y > -0.5 && half_w > 0.15 && from + t + 0.12 < min(top_left, top_right);

		// The wall itself.
		float made = wall_of.w;
		vec3 dt = detail_of(made, on_wall.xy + vec2(set_of.w * 13.0, 0.0));
		vec4 fine = texture(noise_tex, on_wall.xy / 5.3 + set_of.w * 3.0);
		vec3 wall = wall_of.rgb;
		float in_second = 0.0;
		if (second_of.w > 0.5 && fl > 0.5 && second_of.w < 1.5) {              // a band under and between the windows of a storey
			in_second = within(p.y - (b + t) * 0.5, (t - b) * 0.5, w.y) * step(0.0, bay) * step(bay, n - 1.0) * step(0.5, n) * step(0.15, half_w) * (kind == 2 ? 0.0 : 1.0);         // none where no window has room
		} else if (second_of.w > 1.5 && second_of.w < 2.5) {                     // panels under the windows
			in_second = within(p.x, half_w, w.x) * step(0.5, fl) * step(p.y, b) * step(0.0, bay) * step(bay, n - 1.0);
		} else if (second_of.w > 2.5 && second_of.w < 3.5) {                     // the ground floor
			in_second = 1.0 - smoothstep(-w.y, w.y, y - low + 0.12);
		} else if (second_of.w > 3.5) {                                           // the top, and a strip at the foot
			in_second = max(smoothstep(-w.y, w.y, y - on_wall.z + 0.9), 1.0 - smoothstep(-w.y, w.y, y - 0.9));
		}
		if (made > 3.5 && made < 4.5) {
			in_second = 1.0;
		}
		wall = mix(wall, second_of.rgb, in_second);
		// Plaster that was put on lately is even; the old is patchy.
		float even = made < 0.5 || (made > 1.5 && made < 3.5) ? mix(0.20, 1.0, coat_of.y) : 1.0;
		float seen_near = 1.0 - smoothstep(0.03, 0.14, most);
		if (y < coat_of.z + w.y && made < 3.5 && second_of.w < 3.5) {               // the foot
			vec3 foot = foot_of.rgb;
			if (coat_of.w > 1.5) {
				vec2 tile = vec2(x / 0.24, y / 0.12);
				foot *= (0.86 + 0.28 * mix(0.5, hash1(floor(tile)), seen_near)) * (1.0 - 0.35 * max(seam(x, 0.24, 0.014, w.x), seam(y, 0.12, 0.014, w.y)));
			} else if (coat_of.w > 0.5) {
				float course = floor(y / 0.35);
				float along = x + 0.43 * mod(course, 2.0) + 0.2 * hash1(vec2(course, own.x));
				foot *= (0.84 + 0.32 * mix(0.5, hash1(vec2(floor(along / 0.86 + 0.5), course)), seen_near)) * (1.0 - 0.45 * max(seam(along, 0.86, 0.02, w.x), seam(y, 0.35, 0.02, w.y)));
			}
			wall = mix(foot, wall, smoothstep(coat_of.z - w.y, coat_of.z + w.y, y));
		}
		wall *= mix(1.0, dt.x, (made < 0.5 ? 0.75 : 0.9) * even);
		wall *= mix(1.0, (0.90 + 0.20 * broad.x) * (0.94 + 0.12 * fine.x), mix(0.35, 1.0, even));
		if (made < 0.5) {
			if (coat_of.x > 2.5) {                                                    // the ground floor scored into blocks
				if (y < low - 0.24 && y > coat_of.z) {
					float course = floor((low - 0.24 - y) / 0.44);
					float along = x + 0.55 * mod(course, 2.0);
					wall *= (0.96 + 0.08 * mix(0.5, hash1(vec2(floor(along / 1.1 + 0.5), course + own.x)), seen_near)) * (1.0 - 0.30 * max(seam(low - 0.24 - y, 0.44, 0.035, w.y), seam(along, 1.1, 0.03, w.x)));
				}
			} else if (coat_of.x > 1.5) {                                             // combed upwards
				wall *= 1.0 + 0.22 * (texture(noise_tex, vec2(x / 1.1, y / 14.0) + set_of.w).w - 0.5) * seen_near;
			} else if (coat_of.x > 0.5) {                                             // thrown on, rough
				vec2 q = on_wall.xy + set_of.w * 31.0;            // two sizes askew to each other, so that nothing comes back in rows
				wall *= 1.0 + 0.9 * (texture(noise_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q / 1.13).w * texture(noise_tex, q / 0.71).w - 0.25) * (1.0 - smoothstep(0.012, 0.05, most));
			}
		}
		if (made > 1.5 && made < 2.5) {                                           // joints between slabs of concrete
			float joint = max(seam(y - low, storey, 0.03, w.y) * step(low - 0.2, y), n > 0.5 ? seam(x - margin, bay_w, 0.03, w.x) : seam(x, 3.0, 0.03, w.x));
			vec2 slab = vec2(n > 0.5 ? floor((x - margin) / bay_w) : floor(x / 3.0 + 0.5), fl);
			wall *= 1.0 + 0.11 * (hash1(slab + own.x * 1.3) - 0.5) * (1.0 - smoothstep(0.4, 1.2, most));      // no two slabs quite alike
			if (coat_of.x > 1.5) {                                                   // cast with upright ribs
				float rib = sin(x * 6.2832 / 0.16);
				wall *= 1.0 + 0.16 * rib * (1.0 - smoothstep(0.03, 0.08, w.x));
			} else if (coat_of.x > 0.5) {                                            // gravel washed free
				vec2 q = on_wall.xy + set_of.w * 31.0;
				wall *= 1.0 + 1.3 * (texture(noise_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q / 0.83).w * texture(noise_tex, q / 0.47).w - 0.25) * (1.0 - smoothstep(0.008, 0.035, most));
			}
			wall *= 1.0 - 0.45 * joint;
			rough = 0.85;
		} else if (made > 2.5 && made < 3.5 && coat_of.x > 0.5) {                 // sheet in flat panels, lying or upright
			bool lying = coat_of.x < 1.5;
			vec2 panel = lying ? vec2(6.0, 1.0) : vec2(1.0, 30.0);
			wall *= 1.0 + 0.05 * (hash1(floor(on_wall.xy / panel) + own.x) - 0.5) * (1.0 - smoothstep(0.2, 0.6, most));
			wall *= 1.0 - 0.40 * max(seam(x + panel.x * 0.5, panel.x, 0.03, w.x), lying ? seam(y + 0.5, 1.0, 0.03, w.y) : 0.0);
			rough = 0.42;
			shine = 0.45;
		} else if (made > 2.5 && made < 3.5) {                                    // sheet, in upright waves
			float wave = sin(x * 6.2832 / 0.25);
			float seen = 1.0 - smoothstep(0.06, 0.14, w.x);
			wall *= 1.0 + 0.10 * wave * seen;
			wall *= 1.0 - 0.25 * seam(x, 6.0, 0.03, w.x);
			n_v = normalize(n_v + cross(up_v, n_v) * cos(x * 6.2832 / 0.25) * 0.35 * seen);
			rough = 0.5;
			shine = 0.45;
		} else if (made > 3.5 && made < 4.5) {
			rough = 0.18;
			shine = 0.6;
			if (n < 0.5) {                                                           // milky glass in panels, each a little different
				vec2 cell = vec2(1.5, 3.2);
				vec3 one = hash3(floor(on_wall.xy / cell) + own.x);
				float known = 1.0 - smoothstep(0.3, 0.9, most);
				wall *= 1.0 + (one.x - 0.5) * 0.16 * known;
				wall *= 1.0 - 0.45 * max(seam(x, cell.x, 0.035, w.x), seam(y, cell.y, 0.06, w.y));
				n_v = normalize(n_v + (one - 0.5) * 0.02 * known);
				rough = 0.28;
			}
		} else if (made > 4.5) {                                                   // boards
			float board = floor(x / 0.18);
			wall *= (0.75 + 0.5 * hash1(vec2(board, set_of.w * 91.0))) * (1.0 - 0.6 * seam(x, 0.18, 0.02, w.x));
		}
		// Rain and dirt: darker near the ground, streaks under what sticks out.
		float streak = texture(noise_tex, vec2(x / 2.3, y / 26.0) + set_of.w * 5.0).z;
		wall *= 1.0 - 0.22 * mix(0.3, 1.0, coat_of.y) * (1.0 - smoothstep(0.1, 1.6, y + fine.y - 0.5)) - 0.10 * coat_of.y * smoothstep(0.55, 0.85, streak) * step(made, 3.5);
		if (dt.y != 0.0) {
			vec3 side = cross(up_v, n_v);
			n_v = normalize(n_v + (side * dt.y + up_v * dt.z) * 0.9 * (1.0 - smoothstep(0.01, 0.05, most)));
		}
		wall *= 1.0 - 0.28 * wet * (1.0 - smoothstep(1.0, 5.0, y));
		if (close > 0.0 && made < 2.5) {
			vec3 side = cross(up_v, n_v);
			vec2 q = on_wall.xy + vec2(set_of.w * 13.0, 0.0);
			vec4 near_g = texture(grain_tex, q / 3.0);
			vec4 wide_g = texture(grain_tex, q.yx / 11.0 + 0.4);
			vec2 lean = made > 0.5 && made < 1.5 ? vec2(0.0) : (made < 0.5 ? near_g.rg : near_g.ba) - 0.5;
			vec2 broad_lean = wide_g.gr - 0.5;               // walls are never quite even: seen along them by a low sun
			vec2 tilt = lean * 1.6 * (1.0 - smoothstep(0.02, 0.09, most)) + broad_lean * 0.6 * (1.0 - smoothstep(0.08, 0.35, most));
			// Rain runs down from the roof's edge and from both ends of every sill, and splashes up from the pavement.
			vec4 dirt = texture(dirt_tex, vec2(x / 4.0 + set_of.w * 7.0, -y / 8.0));
			vec4 dirt2 = texture(dirt_tex, vec2(x / 9.3, -y / 21.0) + set_of.w * 3.0);
			float below_roof = on_wall.z - y;
			float runs = dirt.r * (0.30 + 0.70 * (1.0 - smoothstep(0.0, 4.5, below_roof)));
			if (open && p.y < b && b > 0.3) {
				float ends = 1.0 - smoothstep(0.05, 0.30, abs(abs(p.x) - half_w + 0.02));
				float under = (1.0 - smoothstep(0.0, 1.3, b - p.y)) * step(abs(p.x), half_w + 0.20);
				runs = max(runs, under * (0.55 * ends + 0.8 * dirt.r));
				wall *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 0.16, b - p.y)) * step(abs(p.x), half_w + 0.06);      // the sill's shade
			}
			float splash = 1.0 - smoothstep(0.05, 0.55 + 0.75 * dirt.a, y);
			vec3 grime = vec3(0.075, 0.068, 0.055);
			vec3 worn = wall * mix(1.0, (0.86 + 0.28 * dirt2.g) * (0.95 + 0.10 * dirt.g), even);
			worn = mix(worn, worn * 0.50 + grime * 0.25, runs * 0.66 * mix(0.10, 1.0, coat_of.y));
			worn = mix(worn, worn * 0.42 + grime * vec3(0.9, 1.0, 0.8) * 0.45, splash * 0.75 * mix(0.35, 1.0, coat_of.y));
			// Cracks and lost plaster, more of it low down and on old houses.
			float broken = dirt.b * smoothstep(0.45, 0.70, dirt2.g + 0.25 * (1.0 - smoothstep(1.0, 4.0, y))) * (1.0 - smoothstep(0.03, 0.12, most));
			worn = mix(worn, mix(worn * 0.45, vec3(0.20, 0.17, 0.145), smoothstep(0.4, 0.7, broken) * step(broken, 0.6)), broken * 0.7 * smoothstep(0.45, 0.85, coat_of.y));
			// A moulding round the windows of plastered houses: its edges catch the light.
			if (open && made < 0.5 && fl > 0.5 && kind < 2 && trim_of.w > 0.5 && trim_of.w < 2.5 && !is_blocks) {
				vec2 e = abs(p - vec2(0.0, (b + t) * 0.5)) - vec2(half_w, (t - b) * 0.5);
				float d = max(e.x, e.y);
				float on = within(d - 0.065, 0.065, max(most, 0.004));
				vec2 way = e.x > e.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y - (b + t) * 0.5));
				tilt += way * (within(d - 0.120, 0.014, most) * 1.1 - within(d - 0.010, 0.014, most) * 0.7) * (1.0 - smoothstep(0.03, 0.10, most));
				worn *= 1.0 - 0.30 * (1.0 - smoothstep(0.13, 0.20, d)) * step(0.13, d);
			}
			// Drainpipes from the roof down to the ground, one every few windows.
			if (on_wall.w > 5.0 && !by_hand) {
				float every = n > 0.5 ? max(floor(mix(11.0, 27.0, fract(set_of.w * 5.7)) / bay_w + 0.5), 1.0) * bay_w : 15.0;
				float from_x = n > 0.5 ? margin : 0.4;
				float at_x = clamp(floor((x - from_x) / every + 0.5) * every + from_x, 0.30, on_wall.w - 0.30);
				float d = x - at_x;
				vec3 sun_v = (VIEW_MATRIX * vec4(light_from, 0.0)).xyz;
				float shade_x = -dot(sun_v, side) / max(dot(sun_v, normalize(NORMAL)), 0.25) * 0.11;
				worn *= 1.0 - 0.50 * within(d - clamp(shade_x, -0.25, 0.25), 0.055, w.x + 0.02);
				float pipe = within(d, 0.055, w.x);
				float ring = within(mod(y + 0.7, 2.1) - 1.05, 0.030, w.y);
				vec3 zinc = mix(vec3(0.24, 0.235, 0.22), vec3(0.115, 0.075, 0.05), step(0.6, fract(set_of.w * 7.3)));
				worn = mix(worn, zinc * (1.0 - 0.35 * ring) * (0.85 + 0.3 * dirt.g), pipe);
				tilt = mix(tilt, vec2(d / 0.055 * 1.3, 0.0), pipe);
				rough = mix(rough, 0.45, pipe);
			}
			wall = mix(wall, worn, close);
			n_v = normalize(n_v + (side * tilt.x + up_v * tilt.y) * close);
		}
		// What frames the windows, and wings of wood beside them. Drawn from afar too: it is what one knows a house by.
		if (!by_hand && made < 0.5 && trim_of.w > 0.5 && n > 0.5 && y > low && y < on_wall.z - 0.3 && (trim_of.w > 3.5 || (bay >= 0.0 && bay < n && half_w > 0.15 && !is_blocks))) {
			float on = 0.0;
			if (trim_of.w < 2.5) {
				vec2 e = abs(p - vec2(0.0, (b + t) * 0.5)) - vec2(half_w, (t - b) * 0.5);
				on = open && kind != 2 ? within(max(e.x, e.y) - 0.07, 0.07, max(most, 0.004)) : 0.0;
			} else if (trim_of.w < 3.5) {
				on = kind == 2 || kind == 1 ? 0.0 : within(p.x, half_w + 0.10, w.x);
			} else {
				float up = mod(y - low, storey);      // straight on past windows of every kind
				on = max(within(up - set_of.x + 0.09, 0.06, w.y), within(up - set_of.x - size_of.w - 0.09, 0.06, w.y));
			}
			wall = mix(wall, trim_of.rgb * mix(1.0, 0.90 + 0.20 * broad.y, coat_of.y), on * 0.92);
		}
		if (wing_w > 0.22 && open) {
			float mid_y = (b + t) * 0.5;
			vec2 e = vec2(abs(p.x) - half_w - 0.03 - wing_w * 0.5, p.y - mid_y);
			vec2 half_e = vec2(wing_w * 0.5 - 0.01, (t - b) * 0.5 + 0.03);
			float on = is_shut ? 0.0 : within(e.x, half_e.x, w.x) * within(e.y, half_e.y, w.y);
			wall *= 1.0 - 0.38 * (is_shut ? 0.0 : within(e.x - 0.03 * sign(p.x), half_e.x + 0.03, w.x + 0.02) * within(e.y + 0.05, half_e.y + 0.02, w.y + 0.02));       // its shade
			float board = within(e.x, half_e.x - 0.06, w.x) * max(within(e.y - half_e.y * 0.5, half_e.y * 0.5 - 0.05, w.y), within(e.y + half_e.y * 0.5, half_e.y * 0.5 - 0.05, w.y));
			vec3 wood = shut_of.rgb * (0.88 + 0.24 * wing.y) * (1.0 - 0.38 * board * seam(e.y, 0.06, 0.024, w.y)) * (1.0 - 0.12 * board);
			wall = mix(wall, wood, on);
		}
		c = wall;

		if (open) {
			vec2 mid = vec2(0.0, (b + t) * 0.5);
			vec2 half_s = vec2(half_w, (t - b) * 0.5);
			float cover = within(p.x, half_s.x, w.x) * within(p.y - mid.y, half_s.y, w.y);
			float share = 4.0 * half_s.x * half_s.y / (bay_w * tall);
			float far = smoothstep(0.22, 0.55, max(w.x / bay_w, w.y / tall));
			cover = mix(cover, share, far);
			// Darker close round it, as dirt gathers there and little light comes in.
			if (cover > 0.003) {
				vec3 facing = normalize(NORMAL);
				vec3 right_v = cross(up_v, facing);
				vec3 way = vec3(-dot(VIEW, right_v), -dot(VIEW, up_v), max(dot(VIEW, facing), 0.06));      // the way one looks: right, up, into the wall
				vec2 slope = way.xy / way.z;
				float inset = deep * (1.0 - smoothstep(0.10, 0.22, most));
				vec2 q = clamp(p - mid, -half_s, half_s);
				vec2 pane = q + slope * inset;
				vec3 id = hash3(vec2(bay + marks * 0.013, fl) + vec2(own.x * 1.37, on_wall.w * 3.1));
				vec3 sun = vec3(dot((VIEW_MATRIX * vec4(light_from, 0.0)).xyz, right_v), light_from.y, dot((VIEW_MATRIX * vec4(light_from, 0.0)).xyz, facing));
				vec2 lit_by = sun.xy / max(sun.z, 0.05);
				vec3 inner;
				float i_rough = 0.7;
				float i_shine = 0.4;
				vec3 i_glow = vec3(0.0);
				vec3 i_n = facing;
				float i_level = 0.0;
				if (abs(pane.x) > half_s.x || abs(pane.y) > half_s.y) {
					// The side of the opening.
					vec2 to_edge = (half_s * sign(slope) - q) / (slope + sign(slope) * 1e-4);
					vec2 hit;
					if (to_edge.x < to_edge.y) {
						i_n = -right_v * sign(slope.x);
						hit = vec2(to_edge.x, (q + slope * to_edge.x).y);
						inner = wall_of.rgb * 0.92;
					} else {
						i_n = -up_v * sign(slope.y);
						hit = vec2(to_edge.y, (q + slope * to_edge.y).x);
						inner = (slope.y < 0.0 && kind != 2) ? vec3(0.34) : wall_of.rgb * 0.85;
						i_level = slope.y < 0.0 ? 1.0 - hit.x / max(inset, 0.3) * 0.5 : 0.0;
					}
					ao = 1.0 - 0.55 * hit.x / max(inset, 0.35);
					if (kind == 2 && fl > 0.5) {
						ao = 1.0 - 0.6 * smoothstep(0.0, 1.2, hit.x);
					}
				} else {
					vec2 pw = w * (1.0 + 0.5 * inset);
					vec2 half_g = half_s;
					vec2 g = pane;
					bool back_wall = false;
					// What shades the pane: the edge of the wall in front of it.
					vec2 out_at = pane + lit_by * inset;
					vec2 past = (half_s - abs(out_at)) / max(0.03 + inset * 0.05, 0.02);
					float shade = sun.z > 0.0 ? clamp(min(past.x, past.y) + 0.5, 0.0, 1.0) : 1.0;
					ao = mix(0.35, 1.0, shade);
					if (kind == 2 && fl > 0.5 && !is_door) {              // the back of a loggia: a door and a window in it
						vec2 g2 = pane - vec2(0.0, -0.12);
						half_g = vec2(max(half_s.x - 0.38, 0.3), half_s.y - 0.16);
						back_wall = abs(g2.x) > half_g.x || abs(g2.y) > half_g.y;
						g = g2;
						ao *= 0.75;
					}
					if (back_wall) {
						inner = wall_of.rgb * 0.88;
					} else if (is_shut) {
						inner = shut_of.rgb * (0.88 + 0.24 * wing.y) * (1.0 - 0.38 * seam(pane.y, 0.06, 0.024, pw.y)) * (1.0 - 0.5 * within(pane.x, 0.012, pw.x));
					} else if (is_blocks) {
						vec2 no = floor(vec2(pane.x + half_s.x, y) / 0.2);
						float known = 1.0 - smoothstep(0.06, 0.2, most);
						inner = vec3(0.20, 0.235, 0.23) * (0.75 + 0.6 * mix(0.5, hash1(no + own.x), known));
						inner = mix(inner, vec3(0.42), max(seam(pane.x + half_s.x, 0.2, 0.022, pw.x), seam(y, 0.2, 0.022, pw.y)));
						i_glow = step(hash1(vec2(own.x, floor(fl * 0.5))), 0.45) * vec3(1.0, 0.80, 0.52) * 0.30 * night * (0.6 + 0.6 * mix(0.5, hash1(no + 3.0), known));
						i_rough = 0.22;
						i_shine = 0.6;
					} else if (is_gate) {                                   // an up-and-over door
						inner = second_of.rgb * (0.8 + 0.5 * id.x) * (1.0 - 0.35 * seam(pane.x, 0.16, 0.018, pw.x));
						i_rough = 0.6;
					} else {
						// Frame and bars.
						float rim = is_shop ? 0.05 : 0.065;
						float panes = is_shop ? max(1.0, floor(half_g.x * 2.0 / 1.7 + 0.5)) : is_door ? 2.0 : (half_g.x < 0.5 ? 1.0 : half_g.x > size_of.z * 0.56 ? set_of.z + 1.0 : set_of.z);
						float wide = 2.0 * half_g.x / panes;
						float px = (g.x + half_g.x) / wide;
						float in_x = (fract(px) - 0.5) * wide;
						float glass = within(in_x, wide * 0.5 - rim, pw.x) * within(g.y, half_g.y - rim, pw.y);
						if (is_shop) {
							glass *= 1.0 - within(g.y - half_g.y + 0.55, 0.03, pw.y);
						} else if (is_door) {
							glass *= 1.0 - within(g.y + half_g.y - 0.85, 0.05, pw.y) * 0.8;
						} else if (set_of.z > 1.5 && set_of.y > 0.22) {      // an old window's crossbar
							glass *= 1.0 - within(g.y - half_g.y * 0.38, 0.035, pw.y);
						}
						glass = mix(glass, 0.78, smoothstep(0.05, 0.12, most));
						// Blinds let down from above, or curtains.
						vec3 more = hash3(vec2(own.x * 0.77 + bay * 3.0, fl * 5.0 + on_wall.w));
						float down = more.x < frame_of.w ? (more.y < 0.3 ? 1.0 : more.y * 0.8) : 0.0;
						if (is_shop || is_door) {
							down = 0.0;
						} else if (by_hand) {
							down = max(frame_of.w - 1.0, 0.0);
						}
						float blind = clamp((g.y - (half_g.y - 2.0 * half_g.y * down)) / pw.y + 0.5, 0.0, 1.0) * step(0.02, down);
						vec3 slat = mix(vec3(0.38, 0.37, 0.35), wall_of.rgb * 0.8, more.z * 0.5) * (1.0 - 0.28 * seam(g.y, 0.055, 0.016, pw.y));
						if (shut_of.w > 1.5) {
							slat = shut_of.rgb * (0.85 + 0.3 * more.z) * (1.0 - 0.28 * seam(g.y, 0.055, 0.016, pw.y));
						}
						if (by_hand) {
							slat = vec3(0.56, 0.56, 0.55) * (1.0 - 0.28 * seam(g.y, 0.055, 0.016, pw.y));
						}
						// The room: its walls, floor and ceiling a few metres in.
						vec2 room = vec2(max(bay_w * 0.5, half_g.x + 0.3), tall * 0.5);
						vec2 from_mid = vec2(pane.x, pane.y + mid.y - tall * 0.5);
						float room_deep = is_shop ? 6.0 : 3.6;
						vec2 far_x = (room * sign(slope) - from_mid) / (slope + sign(slope) * 1e-4);
						float hit = min(min(far_x.x, far_x.y), room_deep);
						vec3 in_room = vec3(from_mid + slope * hit, hit);
						vec3 paper = vec3(0.60, 0.55, 0.47) * (0.75 + 0.45 * hash1(vec2(own.x + bay, fl * 3.7)));
						paper *= mix(vec3(1.06, 1.0, 0.90), vec3(0.94, 1.0, 1.05), hash1(vec2(bay * 5.0, own.x + fl)));
						if (hit == far_x.y) {
							paper = slope.y < 0.0 ? vec3(0.26, 0.19, 0.13) : vec3(0.72);
						} else if (hit >= room_deep - 0.001) {
							if (is_shop) {                       // shelves with goods, in muted colours, and dark things between
								vec2 shelf = vec2(in_room.x * 5.5 + more.z * 7.0, in_room.y * 3.0);
								vec2 thing = floor(shelf);
								vec3 goods = mix(vec3(0.42, 0.36, 0.30), hash3(thing + own.x), 0.16) * (0.25 + 0.75 * hash1(thing * 3.1 + own.x));
								float stands = step(0.35, hash1(vec2(floor(shelf.x / 7.0), own.x + bay))) * step(in_room.y + room.y, 2.1);
								goods *= 1.0 - 0.7 * step(0.86, fract(shelf.y));
								paper = mix(paper * 0.8, mix(goods, vec3(0.20, 0.18, 0.16), smoothstep(0.1, 0.3, most)), stands);
							} else {                             // something dark or light against the back wall
								vec2 thing = floor(vec2(in_room.x * 1.1 + more.z * 7.0, in_room.y * 0.8 + 0.7));
								float some = hash1(thing + own.x);
								paper *= some > 0.55 ? 0.35 + 0.9 * hash1(thing * 3.1 + own.x) : 1.0;
							}
						}
						float drape = (is_shop || is_door || lamp_of.y < 0.5) ? 0.0 : step(0.35, more.z);
						float cloth = drape * (0.55 + 0.45 * smoothstep(0.35, 0.95, abs(g.x) / half_g.x)) * (0.85 + 0.15 * sin(g.x * 46.0) * (1.0 - smoothstep(0.02, 0.06, pw.x)));
						vec3 net = vec3(0.62, 0.60, 0.55);
						vec3 behind = mix(paper * 0.10, net * 0.32, cloth * 0.75);
						float day_glow = 0.0;
						if (close > 0.0 && is_shop) {
							// Lamps are on in a shop by day too, and what it sells stands close behind the pane.
							vec3 inside = paper * 0.30;
							day_glow = 0.10 * close;
							vec2 on_show = pane + slope * 0.45;
							float stand = floor(on_show.x / 0.85);
							vec3 own_h = hash3(vec2(stand + own.x * 1.7, bay * 3.0 + on_wall.w));
							vec2 q2 = vec2((fract(on_show.x / 0.85) - 0.5) * 0.85, on_show.y + half_g.y);
							float soft = max(pw.x, 0.004);
							vec3 goods = mix(vec3(0.42, 0.40, 0.38), hash3(vec2(stand * 5.0, own.x + bay)), 0.35) * (0.4 + 0.8 * own_h.y);
							float table = within(q2.x, 0.34, soft) * step(q2.y, 0.25 + 0.35 * own_h.y);
							inside = mix(inside, vec3(0.42, 0.38, 0.33) * (0.5 + own_h.z), table);
							if (own_h.x > 0.62) {                 // a figure in clothes
								float body = 1.0 - smoothstep(1.0 - soft * 4.0, 1.0 + soft * 4.0, length((q2 - vec2(0.0, 1.15)) / vec2(0.20 - 0.05 * smoothstep(1.0, 1.3, q2.y), 0.46)));
								float head = 1.0 - smoothstep(0.09, 0.10 + soft, length(q2 - vec2(0.0, 1.68)));
								inside = mix(inside, goods * 0.7, body);
								inside = mix(inside, vec3(0.62, 0.56, 0.50), head);
							} else {                              // boxes and jars, two on top of each other
								vec2 box = vec2(q2.x / 0.17, (q2.y - 0.25 - 0.35 * own_h.y) / (0.20 + 0.16 * own_h.z));
								vec2 no = floor(box + vec2(0.5, 0.0));
								float there = step(0.0, no.y) * step(no.y, 1.0) * step(abs(no.x), 1.0) * step(0.25, hash1(no + stand * 3.0)) * within(fract(box.x + 0.5) - 0.5, 0.40, soft * 5.0) * step(fract(box.y), 0.90);
								inside = mix(inside, mix(goods, hash3(no + stand * 7.0 + own.x), 0.5) * 0.75, there);
							}
							// A poster or two on the inside of the glass.
							float px_no = floor(px);
							vec3 bill = hash3(vec2(px_no * 3.0 + bay, own.x * 2.3 + on_wall.w));
							vec2 b2 = vec2(in_x + (bill.y - 0.5) * wide * 0.3, g.y - 0.12 - 0.25 * bill.z);
							float paper_on = step(0.62, bill.x) * within(b2.x, 0.24, soft) * within(b2.y, 0.34, soft);
							vec3 print = mix(vec3(0.80, 0.78, 0.72), bill.zxy * 0.8, step(0.0, b2.y) * 0.8);
							print *= 1.0 - 0.5 * step(b2.y, -0.05) * step(0.5, fract(b2.y * 16.0)) * step(abs(b2.x), 0.18);
							inside = mix(inside, print * 0.8, paper_on);
							behind = mix(behind, inside, close * (1.0 - smoothstep(0.08, 0.25, most) * 0.6));
						}
						// Lit at night, each in its own light.
						bool lamp_on = is_shop ? id.z < 0.8 : is_door ? id.z < 0.7 : id.z < lamp_of.x;
						vec3 warm = mix(vec3(0.72, 0.86, 1.0), vec3(1.0, 0.60, 0.27), clamp(lamp_of.y + (id.y - 0.5) * 0.7, 0.0, 1.0));
						if (is_shop) {
							warm = mix(vec3(1.0, 0.92, 0.80), vec3(0.86, 0.94, 1.0), id.y);
						}
						float bright = (is_shop ? 0.75 + 0.5 * id.x : 0.35 + 1.1 * id.x * id.x) * night;
						float from_lamp = 1.0 / (0.55 + 0.35 * dot(in_room - vec3(0.0, room.y * 0.8, 1.5), in_room - vec3(0.0, room.y * 0.8, 1.5)));
						vec3 shining = lamp_on ? warm * bright * mix(paper * (0.35 + 1.2 * from_lamp), net * 0.75, cloth * 0.8) : vec3(0.0);
						shining = mix(shining, lamp_on ? warm * bright * 0.05 : vec3(0.0), blind);
						shining += behind * day_glow * (1.0 - night) * 2.0;
						if (day_glow > 0.0 && lamp_on) {
							shining = mix(shining, behind * warm * bright * 2.6, 0.6 * night);
						}
						// Seen from afar only its light is left.
						// In the pane the sky, or low down what stands across the street.
						vec3 tilt = (hash3(vec2(bay * 7.0 + floor(px), fl * 11.0 + own.x)) - 0.5) * (is_shop ? 0.008 : 0.022);
						vec3 pane_n = normalize(facing + right_v * tilt.x + up_v * tilt.y);
						vec3 back = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, pane_n), 0.0)).xyz;
						float skyline = 0.10 + 0.34 * texture(noise_tex, vec2(atan(back.x, back.z) * 0.9 + own.x * 0.013, 0.37)).x - y * 0.012;
						float sees_sky = smoothstep(skyline, skyline + 0.03 + most, back.y);
						vec3 across = vec3(0.17, 0.16, 0.145) * (0.7 + 0.6 * texture(noise_tex, back.xz * 0.7 + 0.2).y);
						float fresnel = 0.10 + 0.75 * pow(1.0 - clamp(dot(VIEW, pane_n), 0.0, 1.0), 4.0);
						vec3 through_glass = mix(behind, across, fresnel * (1.0 - sees_sky));
						if (mirror > 0.0) {
							through_glass = mix(through_glass, second_of.rgb * (0.45 + 1.1 * texture(noise_tex, back.xy * 0.45 + 0.1).x), mirror * (1.0 - 0.75 * night));
						}
						inner = mix(frame_of.rgb, mix(through_glass, slat, blind), glass);
						float clear = glass * (1.0 - blind);
						if (shut_of.w > 1.5 && !is_shop && !is_door && !by_hand) {          // the box the blinds roll into
							float roll = clamp((g.y - half_g.y + 0.17) / pw.y + 0.5, 0.0, 1.0);
							inner = mix(inner, shut_of.rgb * (1.0 - 0.4 * within(g.y - half_g.y + 0.17, 0.012, pw.y)), roll);
							clear *= 1.0 - roll;
							glass *= 1.0 - roll;
						}
						i_rough = mix(0.55, 0.05, clear);
						i_shine = mix(0.4, 1.0 * sees_sky, clear);
						i_n = normalize(mix(facing, pane_n, glass));
						i_glow = shining * glass;
						ao = mix(ao, max(ao, 0.7), clear);
					}
				}
				if (inset < deep * 0.98 && kind == 2) {
					ao = mix(ao, 0.55, 1.0 - inset / max(deep, 0.01));
				}
				c = mix(c, inner, cover);
				glow = i_glow * cover;
				rough = mix(rough, i_rough, cover);
				shine = mix(shine, i_shine, cover);
				n_v = normalize(mix(n_v, i_n, cover));
				ao = mix(1.0, ao, cover);
				level = mix(level, i_level, cover);
			}
		}
	}
	if (snow > 0.0) {
		float rag = texture(noise_tex, on_wall.xy / 2.7 + 0.3).x * 0.6 + broad.y * 0.4;
		float lies = own.z < 0.0 ? snow_on_ground(level > 0.2 ? mix(level, 1.0, 0.55) : 0.0, rag) : smoothstep(0.35, 0.7, level) * smoothstep(0.05, 0.4, snow - rag * 0.2);
		if (own.z < -2.5) {
			lies *= smoothstep(0.55, 0.95, snow);
		}
		c = mix(c, SNOW_COLOUR, lies);
		rough = mix(rough, 0.85, lies);
		shine = mix(shine, 0.3, lies);
		metal *= 1.0 - lies;
	}
	ALBEDO = c;
	NORMAL = n_v;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	SPECULAR = shine;
	METALLIC = metal;
	EMISSION = glow + c * street_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, up_world, own.z < 0.0 ? 20.0 : on_wall.y);
	AO = ao;
	AO_LIGHT_AFFECT = 1.0;
}
