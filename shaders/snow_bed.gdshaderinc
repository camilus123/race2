// The snow on the road as a mesh of its own, near the camera: a flat grid laid over the road, see SnowBed.
// Of the road below there is hardly anything to be seen, so it is painted here with a single picture of asphalt.
// VERTEX.x: 0 the left foot of the verge, 1 the shoulder's edge, 2 and 3 the lanes' edges, 4 and 5 the same on the right.
#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/snow.gdshaderinc"
#include "res://shaders/snow_road.gdshaderinc"
#ifdef STREET
#include "res://shaders/street_light.gdshaderinc"
uniform sampler2D wear_tex : filter_linear, repeat_disable;       // as in road.gdshaderinc
varying vec3 wpos;
varying float there;                     // how much of the snow gets there
const float EDGE = 0.9;                  // metres in which it thins out towards a kerb or the next road's snow, which has no height
#endif
uniform sampler2D asphalt_d : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_rows : filter_nearest, repeat_disable;     // the road's cross-section at each of its points
uniform int rows_wide = 1024;
uniform int rows_count = 2;
uniform float rows_apart = 1.0;
uniform vec3 home;                       // where in the world the mesh itself is

vec4 road_row(int i, int k) {
	return texelFetch(road_rows, ivec2(i % rows_wide, (i / rows_wide) * 7 + k), 0);
}

void vertex() {
	float along = clamp(bed_laid.x + bed_laid.y * VERTEX.z, 0.0, float(rows_count - 1) * rows_apart - 0.01);
	float f = along / rows_apart;
	int i = min(int(f), rows_count - 2);
	float part = f - float(i);
	int k = min(int(VERTEX.x), 4);
	float over = VERTEX.x - float(k);
	vec4 a = mix(road_row(i, k), road_row(i, k + 1), over);
	vec4 b = mix(road_row(i + 1, k), road_row(i + 1, k + 1), over);
	vec4 at = mix(a, b, part);
	vec4 says = mix(road_row(i, 6), road_row(i + 1, 6), part);
	vec3 along_way = normalize(b.xyz - a.xyz);
	vec3 right = normalize(mix(road_row(i, k + 1).xyz - road_row(i, k).xyz, road_row(i + 1, k + 1).xyz - road_row(i + 1, k).xyz, part));
	NORMAL = normalize(cross(right, along_way));
	TANGENT = right;
	BINORMAL = along_way;
	UV = vec2(at.w, along);
	UV2 = vec2(says.x, 0.0);
	// Towards the foot of the verge it thins out, as the land there has no height of snow.
	float thick = snow_depth * bed_risen(along) * (1.0 - smoothstep(0.75, 2.0, abs(VERTEX.x - 2.5) - 0.5));
	float high = mix(1.0, rut_at(at.w - says.x * 0.5, along).r, ruts_known(along));
	float lies = max(PACKED, snow_depth) * drifts(vec2(at.w, along));
#ifdef STREET
	there = open_sky_at(wear_tex, along);
	float gets = smoothstep(0.0, 0.1, there);
	float to_edge = min(at.w, says.x - at.w);
	thick *= smoothstep(0.0, 0.35, there) * mix(0.12, 1.0, smoothstep(0.0, EDGE, to_edge));
	at.y -= 0.3 * (1.0 - gets);          // out of sight below the road where none lies
#endif
	VERTEX = at.xyz - home + vec3(0.0, thick / max(snow_depth, 0.001) * (PACKED + (lies - PACKED) * high), 0.0);
#ifdef STREET
	wpos = VERTEX + home;
#endif
}

void fragment() {
	float wide = UV2.x;
	vec2 m = UV;
#ifdef STREET
	if (there < 0.02) {
		discard;
	}
	float to_left = wide * 0.5 - m.x;
	float lane = textureLod(wear_tex, vec2((m.y + 0.5) / float(textureSize(wear_tex, 0).x), (10.5 - to_left) / 21.0), 0.0).r;
#else
	float lane = abs(abs(m.x - wide * 0.5) - wide * 0.25);
	const float there = 1.0;
#endif
	float on_road = smoothstep(-0.15, 0.05, m.x) * (1.0 - smoothstep(wide - 0.05, wide + 0.15, m.x));
	vec3 c = texture(asphalt_d, m / 3.0).rgb * 0.62;
	float lying;
	float bared;
	float sunk;
	vec2 slope;
	snow_on_road(c, m, m.x - wide * 0.5, lane, on_road, length(VERTEX), max(fwidth(m.x), fwidth(m.y) * 0.6), there, lying, bared, sunk, slope);
	ALBEDO = c;
	vec3 up = NORMAL * (dot(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz) < 0.0 ? -1.0 : 1.0);      // its rows may run either way
	vec3 to_right = normalize(TANGENT);
	NORMAL = normalize(up - (to_right * slope.x + normalize(cross(up, to_right)) * slope.y) * max(lying, 0.3));
	ROUGHNESS = mix(0.45, 0.82, lying);
	SPECULAR = 0.35;
	AO = 1.0 - 0.45 * sunk * smoothstep(0.02, 0.12, snow_depth);
	AO_LIGHT_AFFECT = 0.7;
#ifdef STREET
	EMISSION = c * street_light_on_snow(wpos, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, lying) * (1.0 - 0.45 * sunk * smoothstep(0.02, 0.12, snow_depth));
#endif
}
