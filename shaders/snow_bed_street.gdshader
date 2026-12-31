shader_type spatial;
render_mode cull_disabled;
// The same on a street: roofs over it, lamps beside it, kerbs along it and lanes of its own.
#define STREET
#include "res://shaders/snow_bed.gdshaderinc"
