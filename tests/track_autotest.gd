extends Node
## An automatic driver takes the car from start to finish to prove the track is drivable end to end:
##   godot --headless --path . --fixed-fps 120 -- --drive-test
## Exits 0 when it reaches the finish without leaving the road or needing a reset.

const LAT_ACCEL := 7.5
const BRAKE_ACCEL := 6.0
const TOP_SPEED := 50.0

var main: Node
var _car: Car
var _c: CarInput
var _track: TrackData
var _idx := -1
var _time := 0.0
var _max_error := 0.0
var _max_speed := 0.0
var _resets := 0
var _started := false
var _next_report := 2000.0
var _stuck := 0.0


func _ready() -> void:
	_car = main.car
	_c = main.controls
	_c.scripted = true
	_track = main.track_world.track
	process_physics_priority = -20


func _physics_process(dt: float) -> void:
	var t := _track
	var pos := _car.global_position
	_idx = t.nearest_index(pos, _idx)
	var dist := _idx * t.spacing
	var speed := _car.forward_speed
	if not _started:
		_started = _car.grounded_wheels >= 3
		return
	_time += dt

	# Steering: pure pursuit towards a point ahead on the centreline.
	var look_m := 7.0 + maxf(speed, 0.0) * 0.5
	var target := t.points[mini(_idx + int(look_m / t.spacing), t.count() - 1)]
	var local := _car.global_transform.affine_inverse() * target
	var alpha := atan2(local.x, -local.z)
	var wheelbase := _car.def.rear_z - _car.def.front_z
	var wheel_angle := atan(2.0 * wheelbase * sin(alpha) / maxf(Vector2(local.x, local.z).length(), 1.0))
	var max_now := deg_to_rad(lerpf(_car.def.steer_max_deg, _car.def.steer_min_deg,
			pow(clampf(absf(speed) / _car.def.steer_speed_ref, 0.0, 1.0), 0.6)))
	_c.steer = clampf(wheel_angle / max_now, -1.0, 1.0)

	# Speed: slow enough for every corner within braking range.
	var allowed := TOP_SPEED
	var horizon := int((speed * speed / (2.0 * BRAKE_ACCEL) + 30.0) / t.spacing)
	for j in range(_idx, mini(_idx + horizon, t.count() - 1)):
		var corner := sqrt(LAT_ACCEL / maxf(t.curvature[j], 0.0005))
		var d := (j - _idx) * t.spacing
		allowed = minf(allowed, sqrt(corner * corner + 2.0 * BRAKE_ACCEL * d))
	_c.throttle = clampf((allowed - speed) * 0.4, 0.0, 1.0)
	_c.brake = clampf((speed - allowed) * 0.35, 0.0, 1.0)

	var error := Vector2(pos.x - t.points[_idx].x, pos.z - t.points[_idx].z).length()
	_max_error = maxf(_max_error, error)
	_max_speed = maxf(_max_speed, speed)
	_stuck = _stuck + dt if speed < 1.0 else 0.0
	var fell := pos.y < t.points[_idx].y - 4.0
	if error > t.road_width * 0.5 + 2.5 or fell or _stuck > 5.0 or _car.global_transform.basis.y.y < 0.3:
		_resets += 1
		print("  reset #%d at %.0f m (error %.1f m, fell=%s, stuck=%.1f s)" % [_resets, dist, error, fell, _stuck])
		_car.reset_to(t.frame_at(dist + 6.0, 0.35))
		_stuck = 0.0
		_max_error = 0.0

	if dist - t.start_dist >= _next_report:
		print("  %2.0f km at %5.1f s, %3.0f km/h, %d chunks loaded" % [_next_report / 1000.0, _time, speed * 3.6, main.track_world.streamer.loaded_count()])
		_next_report += 2000.0

	if dist >= t.finish_dist or _time > 1800.0 or _resets > 20:
		var finished := dist >= t.finish_dist
		print("  finished=%s  time %.1f s  avg %.0f km/h  top %.0f km/h  max off-centre %.1f m  resets %d" % [
			finished, _time, t.length / maxf(_time, 0.1) * 3.6, _max_speed * 3.6, _max_error, _resets])
		var ok := finished and _resets == 0
		print("DRIVE TEST %s" % ("PASSED" if ok else "FAILED"))
		get_tree().quit(0 if ok else 1)
