class_name SnowCaps
## Snow on things that have one of the engine's own materials: rocks, walls, bridges and guard rails. Each gets
## a second coat, white where it faces the sky. Without snow the coat is taken off, so it costs nothing then.

const COAT := """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
#include "res://shaders/snow.gdshaderinc"
varying vec3 at;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float rag = fract(sin(dot(floor(at.xz * 9.0), vec2(12.9898, 78.233))) * 43758.5453) * 0.12;
	ALBEDO = SNOW_COLOUR;
	ALPHA = smoothstep(0.40 + rag, 0.72 + rag, up) * smoothstep(0.1, 0.6, snow);
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
"""

static var _coat: ShaderMaterial
static var _under: Array[WeakRef] = []
static var _lies := false


## Hands back the material, so that it can be put round the place where one is made.
static func on(m: BaseMaterial3D) -> BaseMaterial3D:
	_under.append(weakref(m))
	if _lies:
		m.next_pass = _made()
	return m


static func _made() -> ShaderMaterial:
	if _coat == null:
		_coat = ShaderMaterial.new()
		_coat.shader = Shader.new()
		_coat.shader.code = COAT
	return _coat


static func show(lies: bool) -> void:
	if lies == _lies:
		return
	_lies = lies
	var left: Array[WeakRef] = []
	for w in _under:
		var m := w.get_ref() as BaseMaterial3D
		if m != null:
			m.next_pass = _made() if lies else null
			left.append(w)
	_under = left


## How many things have the coat on, for the tests.
static func coated() -> int:
	return _under.filter(func(w: WeakRef) -> bool: return w.get_ref() != null and (w.get_ref() as BaseMaterial3D).next_pass != null).size()
