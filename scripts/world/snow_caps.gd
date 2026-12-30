class_name SnowCaps
## Snow on things that have one of the engine's own materials: rocks, walls, bridges and guard rails. Each gets
## a second coat, white where it faces the sky. Without snow the coat is taken off, so it costs nothing then.

const COAT := """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
#include "res://shaders/snow.gdshaderinc"
uniform float level = 0.40;      // how far a surface has to face the sky to hold snow
varying vec3 at;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float rag = fract(sin(dot(floor(at.xz * 9.0), vec2(12.9898, 78.233))) * 43758.5453) * 0.12;
	ALBEDO = SNOW_COLOUR;
	ALPHA = smoothstep(level + rag, level + 0.32 + rag, up) * smoothstep(0.1, 0.6, snow);
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
"""

static var _coats := {}            # one for each level
static var _under: Array[WeakRef] = []
static var _lies := false


## Hands back the material, so that it can be put round the place where one is made. A narrow rail has hardly a
## level spot and still gathers snow: it takes a lower level.
static func on(m: BaseMaterial3D, level := 0.40) -> BaseMaterial3D:
	m.set_meta("snow_level", level)
	_under.append(weakref(m))
	if _lies:
		m.next_pass = _made(m)
	return m


static func _made(m: BaseMaterial3D) -> ShaderMaterial:
	var level: float = m.get_meta("snow_level")
	if not _coats.has(level):
		var coat := ShaderMaterial.new()
		coat.shader = Shader.new()
		coat.shader.code = COAT
		coat.set_shader_parameter("level", level)
		_coats[level] = coat
	return _coats[level]


static func show(lies: bool) -> void:
	if lies == _lies:
		return
	_lies = lies
	var left: Array[WeakRef] = []
	for w in _under:
		var m := w.get_ref() as BaseMaterial3D
		if m != null:
			m.next_pass = _made(m) if lies else null
			left.append(w)
	_under = left


## Whether there is snow on the things now.
static func lies() -> bool:
	return _lies


## How many things have the coat on, for the tests.
static func coated() -> int:
	return _under.filter(func(w: WeakRef) -> bool: return w.get_ref() != null and (w.get_ref() as BaseMaterial3D).next_pass != null).size()
