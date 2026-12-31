class_name ChaseCamera
extends Camera3D
## Speed-sensitive follow camera. Modes come from data/cameras/default.json.

var target: Car
var modes: Array = []
var mode_index := 0
var look_back := false

var land: TerrainRaster     # set on steep ground: the camera comes closer where a bank stands between it and the car

var _dir := Vector3.FORWARD
var _lift := 0.0            # how far it has been raised to stay above the ground
var _slope := Vector3.ZERO  # how much the ground under the car climbs per metre along x and z

const CLEAR_OF_BODY := 0.2 # metres a camera fixed to the car keeps in front of its nose or behind its tail
const CLEARANCE := 0.55    # metres kept between the camera and the ground
const ROOF := 15.0         # metres above the car that are searched for a bridge
const UNDER_ROOF := 0.4    # metres kept below one
const SLOPE_RATE := 3.0    # how fast it tilts with the road: slow enough to leave out bumps
const STEEPEST := 0.3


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
	_slope = _climb(target.global_transform.basis.y)
	_update(1.0)


## The slope of ground that faces this way.
func _climb(up: Vector3) -> Vector3:
	if up.y < 0.7:
		return Vector3.ZERO
	return (Vector3(-up.x, 0.0, -up.z) / up.y).limit_length(STEEPEST)


## Tilts slowly with the road. It goes by where the wheels touch it and not by the body, which dips
## under the brakes; with a wheel in the air it stays as it was.
func _follow_slope(dt: float) -> void:
	if target.grounded_wheels < target.wheels.size():
		return
	var ahead := Vector3.ZERO
	var across := Vector3.ZERO
	for w in target.wheels:
		ahead += w.contact if w.front else -w.contact
		across += w.contact if w.origin.x > 0.0 else -w.contact
	_slope = _slope.lerp(_climb(across.cross(ahead).normalized()), 1.0 - exp(-dt * SLOPE_RATE))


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
		# Never inside the car, whatever its length: at least a hand's breadth clear of nose or tail.
		var clear := target.def.collision_size.z * 0.5 + absf(target.def.collision_center.z) + CLEAR_OF_BODY
		off.z = maxf(off.z, clear) if off.z > 0.0 else minf(off.z, -clear)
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
	var share := 1.0 - exp(-dt * float(m.get("stiffness", 5.0)))
	# Between two directions that are all but the same the engine finds no axis to turn about, and complains.
	_dir = (_dir.lerp(want, share) if _dir.dot(want) > 0.99999 else _dir.slerp(want, share)).normalized()

	_follow_slope(dt)
	var d := -_dir if look_back else _dir
	var up := Vector3.UP
	if not _slope.is_zero_approx():
		# Seen from the car, everything stays where it is on a level road.
		var side := d.cross(Vector3.UP)
		d = (d + Vector3.UP * _slope.dot(d)).normalized()
		up = side.cross(d)
	var look_h := float(m.get("look_height", 1.0))
	var dist := float(m.get("distance", 5.0)) * (1.0 + float(m.get("speed_pull", 0.0)) * sr)
	var pivot := xf.origin + up * look_h
	var pos := pivot - d * dist + up * (float(m.get("height", 1.6)) - look_h)
	# On a slope the ground can rise to where the camera wants to be. Go up over it, quickly, and
	# come back down gently once it is clear.
	var need := 0.0
	var room := INF             # how far it can go up
	var roofed := false
	var indoors := Tunnels.depth_at(xf.origin) > 0.0
	if is_inside_tree() and not indoors:
		var space := get_world_3d().direct_space_state
		# Is there ground between the car and the camera? Then find its top there. If not, the
		# camera is in the open and only has to keep off the ground right under it. (Looking for
		# ground from high above would take a bridge or a road overhead for it.)
		var blocked := space.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, pos, Breakables.GROUND))
		# Under a bridge it looks no higher than the bridge, or it would find the top of it and stand up there.
		var from := pos + Vector3.UP * 1.5
		var over := space.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, pivot + Vector3.UP * ROOF, Breakables.GROUND))
		if not over.is_empty():
			roofed = true
			room = maxf(float(over.position.y) - UNDER_ROOF - pos.y, 0.0)
		if not blocked.is_empty():
			from.y = minf(maxf(pivot.y, pos.y) + ROOF, pos.y + room)
		else:
			var top := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos, from, Breakables.GROUND))
			if not top.is_empty():
				from.y = float(top.position.y) - 0.05
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, pos + Vector3.DOWN * CLEARANCE, Breakables.GROUND))
		if not hit.is_empty():
			need = maxf(0.0, float(hit.position.y) + CLEARANCE - pos.y)
		# A rise between the two can still hide the car: go higher until it is in view.
		for step in 8:
			if need <= 0.0 and blocked.is_empty():
				break
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, pos + Vector3.UP * need, Breakables.GROUND)).is_empty():
				break
			need += 0.4
		need = minf(need, room)
	_lift = need if (need > _lift or dt >= 1.0) else lerpf(_lift, need, 1.0 - exp(-dt * 3.0))
	_lift = minf(_lift, room)
	global_position = pos + Vector3.UP * _lift
	if (indoors or roofed) and is_inside_tree():
		# In a tunnel or under a bridge there is no going up: it comes closer until the wall is behind it.
		var to := global_position - pivot
		var wall := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, pivot + to.normalized() * (to.length() + 0.6), Breakables.GROUND))
		if not wall.is_empty():
			global_position = pivot + to.normalized() * maxf(pivot.distance_to(wall.position) - 0.6, 0.5)
	elif land != null and is_inside_tree():
		var way := global_position - pivot
		var reach := way.length() + 0.8
		var bank := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(pivot, pivot + way.normalized() * reach, Breakables.GROUND))
		if not bank.is_empty():
			global_position = pivot + way.normalized() * maxf(pivot.distance_to(bank.position) - 0.8, 0.6)
		# With the car itself pressed into a steep bank there may be nothing to see between them.
		global_position.y = maxf(global_position.y, land.height_at(global_position.x, global_position.z) + 0.45)
	look_at(pivot + d * float(m.get("look_ahead", 4.0)), Vector3.UP)
