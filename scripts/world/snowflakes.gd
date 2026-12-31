class_name Snowflakes
extends MeshInstance3D
## Falling snow round the camera: one mesh of many small squares, which shaders/snowflakes.gdshader puts in place.

const MOST := 14000
const BLOCK := Vector3(40.0, 20.0, 40.0)
const FALL := 1.6                # metres a second a flake sinks in still air

var covered := false          # deep in a tunnel: none are drawn
const ROOFS := 4               # the nearest boxes of air under a roof that they are kept out of, see Tunnels.roofs
var _mat := ShaderMaterial.new()
var _clock := 0.0
var _carried := Vector3.ZERO      # how far the air has moved, within one block


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 411
	var at := PackedVector3Array()
	var corner := PackedVector2Array()
	var own := PackedVector2Array()
	var index := PackedInt32Array()
	for i in MOST:
		var p := Vector3(rng.randf(), rng.randf(), rng.randf())
		var o := Vector2(rng.randf(), (i + 0.5) / MOST)
		for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			at.append(p)
			corner.append(c)
			own.append(o)
		for k: int in [0, 1, 2, 0, 2, 3]:
			index.append(i * 4 + k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = at
	arrays[Mesh.ARRAY_TEX_UV] = corner
	arrays[Mesh.ARRAY_TEX_UV2] = own
	arrays[Mesh.ARRAY_INDEX] = index
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)      # it is wherever the camera is
	mesh = m
	_mat.shader = load("res://shaders/snowflakes.gdshader")
	_mat.set_shader_parameter("block", BLOCK)
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visible = false


## Where in the block the flakes are, seen from a centre: always within one block, or far from the start of a track
## the numbers would get too coarse and the flakes would tremble.
static func slide(carried: Vector3, centre: Vector3) -> Vector3:
	return (carried - centre + BLOCK * 0.5).posmodv(BLOCK)


func _keep_out(from: Vector3) -> void:
	var near: Array = []
	for r: Dictionary in Tunnels.roofs:
		var d := from.distance_to(r["at"]) - float(r["long"])
		if d < 60.0:
			near.append([d, r])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var at := PackedVector4Array()
	var way := PackedVector4Array()
	for k in ROOFS:
		var r: Dictionary = near[k][1] if k < near.size() else {"at": Vector3.ZERO, "way": Vector3.RIGHT, "long": -1.0, "wide": 0.0, "high": 0.0}
		var p: Vector3 = r["at"]
		at.append(Vector4(p.x, p.y + float(r["high"]), p.z, r["long"]))
		way.append(Vector4((r["way"] as Vector3).x, (r["way"] as Vector3).z, r["wide"], float(r["high"]) + 0.5))
	_mat.set_shader_parameter("roof_at", at)
	_mat.set_shader_parameter("roof_way", way)
	_mat.set_shader_parameter("roofs", mini(near.size(), ROOFS))


## snowing: 0 none .. 1 a snowstorm. air: the wind here. going: how the camera moves. light: of the day, on a flake.
func follow(dt: float, snowing: float, air: Vector3, cam: Camera3D, going: Vector3, light: Color) -> void:
	visible = snowing > 0.004 and not covered
	if not visible:
		return
	_clock = fposmod(_clock + dt, 3600.0)
	_mat.set_shader_parameter("clock", _clock)
	var flight := Vector3(air.x, -FALL, air.z)
	_carried = (_carried + flight * dt).posmodv(BLOCK)
	var ahead := -cam.global_transform.basis.z
	ahead.y = 0.0
	var centre := cam.global_position + ahead.normalized() * BLOCK.z * 0.32 + Vector3.UP * 2.5
	_mat.set_shader_parameter("centre", centre)
	if not Tunnels.roofs.is_empty():
		_keep_out(cam.global_position)
	_mat.set_shader_parameter("slid", slide(_carried, centre))
	_mat.set_shader_parameter("rush", flight - going)
	_mat.set_shader_parameter("amount", clampf(snowing, 0.0, 1.0))
	_mat.set_shader_parameter("light", Vector3(light.r, light.g, light.b))
