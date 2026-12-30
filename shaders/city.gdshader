shader_type spatial;
// Walls and roofs of a city, one material for all. A wall knows its bays and storeys; the openings in it are worked out
// here, set back into the wall as one looks at it from the side, with frames, blinds, curtains and a room behind.
#include "res://shaders/city.gdshaderinc"
#include "res://shaders/street_light.gdshaderinc"

uniform sampler2D looks : filter_nearest, repeat_disable;       // eight dots for each part of a building, see LOOK below
const int ACROSS = 128;

varying flat vec4 size_of;     // storey, ground floor, window's width and height
varying flat vec4 set_of;      // sill, how deep, panes, number of its own
varying flat vec4 wall_of;     // colour, made of
varying flat vec4 second_of;   // second colour, where it goes
varying flat vec4 frame_of;    // colour of the frames, share with blinds
varying flat vec4 roof_of;     // colour, cover
varying flat vec4 lamp_of;     // share lit, how warm, margin, bay
varying flat vec4 own;         // table's row, pattern, code, slope or number of the face
varying vec4 on_wall;          // metres along and up, height of the top there, length

void vertex() {
	own = CUSTOM0;
	int row = int(own.x + 0.5);
	ivec2 at = ivec2((row % ACROSS) * 8, row / ACROSS);
	size_of = texelFetch(looks, at, 0);
	set_of = texelFetch(looks, at + ivec2(1, 0), 0);
	wall_of = texelFetch(looks, at + ivec2(2, 0), 0);
	second_of = texelFetch(looks, at + ivec2(3, 0), 0);
	frame_of = texelFetch(looks, at + ivec2(4, 0), 0);
	roof_of = texelFetch(looks, at + ivec2(5, 0), 0);
	lamp_of = texelFetch(looks, at + ivec2(6, 0), 0);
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
		int kind = (int(own.y + 0.5) >> (2 * (int(max(bay, 0.0)) % 8))) & 3;

		// The opening: half its width, bottom, top, and how deep it is set in.
		float half_w = min(size_of.z * 0.5, min(bay_w, on_wall.w - 0.3) * 0.5 - 0.03);
		float b = set_of.x;
		float t = b + size_of.w;
		float deep = set_of.y;
		bool is_shop = false;
		bool is_gate = false;
		bool is_door = false;
		if (fl < 0.5) {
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
		} else if (kind == 1) {
			b = 0.06;
		} else if (kind == 2) {
			half_w = bay_w * 0.5 - 0.15; b = 0.05; t = storey - 0.26; deep = 1.25;
		} else if (kind == 3) {
			half_w = min(0.42, bay_w * 0.5 - 0.1); b = t - 0.95;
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
			in_second = within(p.y - (b + t) * 0.5, (t - b) * 0.5, w.y) * step(0.0, bay) * step(bay, n - 1.0) * step(0.5, n) * (kind == 2 ? 0.0 : 1.0);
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
		if (y < 0.55 && made < 3.5 && second_of.w < 3.5) {
			wall = mix(wall * 0.55, wall, smoothstep(0.5 - w.y, 0.5 + w.y, y));     // plinth
		}
		wall *= mix(1.0, dt.x, made < 0.5 ? 0.75 : 0.9);
		wall *= (0.90 + 0.20 * broad.x) * (0.94 + 0.12 * fine.x);
		if (made > 1.5 && made < 2.5) {                                           // joints between slabs of concrete
			float joint = max(seam(y - low, storey, 0.03, w.y) * step(low - 0.2, y), n > 0.5 ? seam(x - margin, bay_w, 0.03, w.x) : seam(x, 3.0, 0.03, w.x));
			wall *= 1.0 - 0.45 * joint;
			rough = 0.85;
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
		wall *= 1.0 - 0.22 * (1.0 - smoothstep(0.1, 1.6, y + fine.y - 0.5)) - 0.10 * smoothstep(0.55, 0.85, streak) * step(made, 3.5);
		if (dt.y != 0.0) {
			vec3 side = cross(up_v, n_v);
			n_v = normalize(n_v + (side * dt.y + up_v * dt.z) * 0.9 * (1.0 - smoothstep(0.01, 0.05, most)));
		}
		wall *= 1.0 - 0.28 * wet * (1.0 - smoothstep(1.0, 5.0, y));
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
				vec3 id = hash3(vec2(bay + own.y * 0.013, fl) + vec2(own.x * 1.37, on_wall.w * 3.1));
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
					} else if (is_gate) {                                   // an up-and-over door
						inner = second_of.rgb * (0.8 + 0.5 * id.x) * (1.0 - 0.35 * seam(pane.x, 0.16, 0.018, pw.x));
						i_rough = 0.6;
					} else {
						// Frame and bars.
						float rim = is_shop ? 0.05 : 0.065;
						float panes = is_shop ? max(1.0, floor(half_g.x * 2.0 / 1.7 + 0.5)) : is_door ? 2.0 : (half_g.x < 0.5 ? 1.0 : set_of.z);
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
						}
						float blind = clamp((g.y - (half_g.y - 2.0 * half_g.y * down)) / pw.y + 0.5, 0.0, 1.0) * step(0.02, down);
						vec3 slat = mix(vec3(0.38, 0.37, 0.35), wall_of.rgb * 0.8, more.z * 0.5) * (1.0 - 0.28 * seam(g.y, 0.055, 0.016, pw.y));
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
						inner = mix(frame_of.rgb, mix(through_glass, slat, blind), glass);
						float clear = glass * (1.0 - blind);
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
