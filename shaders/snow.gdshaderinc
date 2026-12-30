// Snow that lies on things. Everything that can have some asks here, so that all of it is one snow.
global uniform float snow;            // how much lies: 0 none, about 0.75 after a snowfall, 1 in a snowstorm

const vec3 SNOW_COLOUR = vec3(0.72, 0.77, 0.85);

// How much of a spot is covered. up: how far it faces the sky, the y of its facing in the world. rag: noise from 0 to 1
// that frays the edge. Level ground is covered first; what is steep stays bare, but for its ledges.
float snow_on_ground(float up, float rag) {
	return smoothstep(0.0, 0.28, snow * 1.3 - rag * 0.45 - smoothstep(0.12, 0.52, 1.0 - up) * 1.05) * step(0.001, snow);
}

// The same on a plant. open: how much of the sky the spot sees.
float snow_on_plant(float up, float open) {
	return smoothstep(-0.30, 0.50, up) * smoothstep(0.15, 0.60, open) * snow * 0.90;
}

// What is not covered loses its summer green: rime and a grey light take the colour out of it.
vec3 in_winter(vec3 c) {
	float grey = dot(c, vec3(0.30, 0.59, 0.11));
	return mix(c, grey * vec3(0.98, 1.0, 1.06), 0.80 * snow);
}
