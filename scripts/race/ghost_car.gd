class_name GhostCar
extends Node3D
## Translucent replay of the best run. Frames are 7 floats each: position xyz, rotation quaternion xyzw.

var frames := PackedFloat32Array()
var _visual: CarVisual
var _mat: StandardMaterial3D


func setup(def: CarDefinition) -> void:
	_visual = CarVisual.new()
	add_child(_visual)
	_visual.build(def, false)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.6, 0.85, 1.0, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	_tint(_visual, mat)
	_mat = mat
	for i in 4:   # wheels sit at ride height
		_visual.wheel_nodes[i].position = Vector3(
			(-def.half_track if i % 2 == 0 else def.half_track), def.wheel_radius, def.front_z if i < 2 else def.rear_z)
	visible = false


func _tint(node: Node, mat: Material) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			child.material_override = mat
			child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tint(child, mat)


## 0 = invisible, 1 = normal ghost look.
func set_fade(a: float) -> void:
	_mat.albedo_color.a = 0.28 * clampf(a, 0.0, 1.0)


func frame_count() -> int:
	return frames.size() / 7


func show_at(time: float) -> void:
	var n := frame_count()
	if n < 2:
		visible = false
		return
	var f := time * RaceSession.GHOST_RATE
	var i := int(f)
	if i >= n - 1:
		visible = false
		return
	visible = true
	var t := f - i
	var a := i * 7
	var b := a + 7
	var pa := Vector3(frames[a], frames[a + 1], frames[a + 2])
	var pb := Vector3(frames[b], frames[b + 1], frames[b + 2])
	var qa := Quaternion(frames[a + 3], frames[a + 4], frames[a + 5], frames[a + 6]).normalized()
	var qb := Quaternion(frames[b + 3], frames[b + 4], frames[b + 5], frames[b + 6]).normalized()
	global_transform = Transform3D(Basis(qa.slerp(qb, t)), pa.lerp(pb, t))
