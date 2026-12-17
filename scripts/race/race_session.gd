class_name RaceSession
extends Node
## One time-trial run: countdown, clock, checkpoints with split deltas, finish, ghost recording.
## Progress is measured as distance along the road, so gates cannot be bypassed.

signal countdown_tick(number: int)          # 3, 2, 1, then 0 for GO
signal checkpoint_passed(index: int, time: float, delta: float)   # delta is NAN without a reference
signal finished(time: float)

enum State { IDLE, COUNTDOWN, RACING, FINISHED }

const GHOST_EVERY := 6     # physics ticks between ghost frames (20 per second at 120 Hz)
const GHOST_RATE := 20.0

var state := State.IDLE
var track: TrackData
var car: Car
var time := 0.0
var countdown := 0.0
var dist := 0.0
var splits: Array = []
var reference_splits: Array = []
var reference_time := 0.0
var last_delta := NAN
var last_delta_age := 99.0
var ghost_frames := PackedFloat32Array()

var _idx := -1
var _tick := 0
var _last_count := 4


func begin(t: TrackData, c: Car, reference: Dictionary) -> void:
	track = t
	car = c
	reference_splits = reference.get("splits", [])
	reference_time = reference.get("time", 0.0)
	splits = []
	time = 0.0
	countdown = 3.999
	_last_count = 4
	_idx = -1
	_tick = 0
	last_delta = NAN
	last_delta_age = 99.0
	ghost_frames = PackedFloat32Array()
	dist = track.start_dist
	state = State.COUNTDOWN


func stop() -> void:
	state = State.IDLE


func progress() -> float:
	return clampf((dist - track.start_dist) / track.length, 0.0, 1.0)


func _physics_process(dt: float) -> void:
	if state == State.COUNTDOWN:
		countdown -= dt
		var n := int(countdown)
		if n < _last_count:
			_last_count = n
			countdown_tick.emit(n)
		if countdown < 1.0:
			state = State.RACING
			time = 0.0
		return
	if state != State.RACING:
		return
	time += dt
	last_delta_age += dt
	_idx = track.nearest_index(car.global_position, _idx)
	dist = track.distance_at(car.global_position, _idx)

	if _tick % GHOST_EVERY == 0:
		var xf := car.global_transform
		var q := xf.basis.get_rotation_quaternion()
		ghost_frames.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])
	_tick += 1

	var cps := track.checkpoints
	if splits.size() < cps.size() and dist >= float(cps[splits.size()]):
		var i := splits.size()
		var t := _crossing_time(float(cps[i]))
		splits.append(snappedf(t, 0.001))
		last_delta = t - float(reference_splits[i]) if i < reference_splits.size() else NAN
		last_delta_age = 0.0
		checkpoint_passed.emit(i, t, last_delta)
	if dist >= track.finish_dist:
		time = _crossing_time(track.finish_dist)
		last_delta = time - reference_time if reference_time > 0.0 else NAN
		last_delta_age = 0.0
		state = State.FINISHED
		finished.emit(time)


## The clock value at the moment a line was crossed, finer than one physics tick.
func _crossing_time(line_dist: float) -> float:
	var speed := maxf(car.forward_speed, 1.0)
	return time - clampf((dist - line_dist) / speed, 0.0, 0.05)
