// Things do not vanish at the distance to which they are drawn: over the last part of the way they sink together
// towards their foot, until nothing is left of them. For that a material knows how far its kind is seen.
global uniform vec3 view_origin;
uniform float seen_to = 0.0;            // metres; 0: to the end of the world

vec3 shrunk(vec3 v, mat4 model) {
	if (seen_to <= 0.0) {
		return v;
	}
	float d = distance(model[3].xz, view_origin.xz);
	return v * smoothstep(seen_to, seen_to * 0.84, d);
}
