class_name ChaseCamera
extends Camera3D
## Speed-sensitive follow camera. Modes come from data/cameras/default.json.

var target: Car
var modes: Array = []
var mode_index := 0
var look_back := false

var _dir := Vector3.FORWARD


func setup(car: Car, cfg: Dictionary) -> void:
	target = car
	modes = cfg.get("modes", [])
	for i in modes.size():
		if String(modes[i].get("name", "")) == String(cfg.get("default", "")):
			mode_index = i
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	near = 0.1
	far = 40000.0
	snap()


func next_mode() -> void:
	mode_index = (mode_index + 1) % modes.size()
	fov = float(modes[mode_index].get("fov", 65.0))


func mode_name() -> String:
	return String(modes[mode_index].get("name", "?"))


func snap() -> void:
	if target == null or modes.is_empty():
		return
	var f := -target.global_transform.basis.z
	f.y = 0.0
	_dir = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	fov = float(modes[mode_index].get("fov", 65.0))
	_update(1.0)


func _process(dt: float) -> void:
	if target != null and not modes.is_empty():
		_update(dt)


func _update(dt: float) -> void:
	var xf := target.get_global_transform_interpolated()
	var m: Dictionary = modes[mode_index]
	var vel := target.linear_velocity
	var sr := clampf(vel.length() / float(m.get("speed_ref", 60.0)), 0.0, 1.0)
	var want_fov := float(m.get("fov", 65.0)) + float(m.get("fov_kick", 0.0)) * sr * sr
	fov = lerpf(fov, want_fov, 1.0 - exp(-dt * 4.0))

	if m.get("type", "chase") == "fixed":
		var b := xf.basis.orthonormalized()
		var off := Data.vec3(m.get("offset"), Vector3(0, 0.6, -2.0))
		if look_back:
			b = b.rotated(b.y, PI)
			off = Data.vec3(m.get("offset_back"), Vector3(0, 0.95, 2.3))
		global_transform = Transform3D(b, xf * off)
		return

	var want := -xf.basis.z
	want.y = 0.0
	if want.length() < 0.01:
		want = _dir
	want = want.normalized()
	var hv := Vector3(vel.x, 0.0, vel.z)
	if hv.length() > 8.0 and hv.normalized().dot(want) > 0.2:
		want = want.slerp(hv.normalized(), float(m.get("velocity_bias", 0.35)))
	if _dir.dot(want) < -0.98:
		_dir = _dir.rotated(Vector3.UP, 0.2)
	_dir = _dir.slerp(want, 1.0 - exp(-dt * float(m.get("stiffness", 5.0)))).normalized()

	var d := -_dir if look_back else _dir
	var look_h := float(m.get("look_height", 1.0))
	var dist := float(m.get("distance", 5.0)) * (1.0 + float(m.get("speed_pull", 0.0)) * sr)
	var pivot := xf.origin + Vector3.UP * look_h
	global_position = pivot - d * dist + Vector3.UP * (float(m.get("height", 1.6)) - look_h)
	look_at(pivot + d * float(m.get("look_ahead", 4.0)), Vector3.UP)
