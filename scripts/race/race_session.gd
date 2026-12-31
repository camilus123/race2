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
# What a track says otherwise under "race" wins over these.
const OFF_COURSE_M := 30.0      # further than this from the centreline, progress stops counting
const OFF_COURSE_HEIGHT_M := 15.0     # or this far above or below it
const REJOIN_AHEAD_M := 150.0   # how far past the furthest point reached the car may rejoin
var off_course_m := OFF_COURSE_M
var off_course_height_m := OFF_COURSE_HEIGHT_M
var rejoin_ahead_m := REJOIN_AHEAD_M
var beyond_edge_m := -1.0         # where a road changes its width a lot: so far beyond its edge instead of off_course_m
var verge_m := -1.0               # up to so far beyond the edge the run goes on for verge_s: a corner cut over the grass
var verge_s := 0.0
var _on_verge := 0.0              # seconds beside the road so far
var _seek_tick := 0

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
var off_course := false
var cut := false               # off course, but on a part of the road further on: some of it was skipped

var _idx := -1
var _tick := 0
var _last_count := 4


func begin(t: TrackData, c: Car, reference: Dictionary) -> void:
	track = t
	car = c
	var rules: Dictionary = track.info.get("race", {})
	off_course_m = rules.get("off_course_m", OFF_COURSE_M)
	off_course_height_m = rules.get("off_course_height_m", OFF_COURSE_HEIGHT_M)
	rejoin_ahead_m = rules.get("rejoin_ahead_m", REJOIN_AHEAD_M)
	beyond_edge_m = rules.get("off_course_beyond_edge_m", -1.0)
	verge_m = rules.get("verge_m", -1.0)
	verge_s = rules.get("verge_s", 0.0)
	_on_verge = 0.0
	reference_splits = reference.get("splits", [])
	reference_time = reference.get("time", 0.0)
	splits = []
	time = 0.0
	countdown = 3.999
	_last_count = 4
	_idx = -1
	off_course = false
	cut = false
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
	_track_progress(dt)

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


## Progress only counts while the car is on or beside the road, and it cannot jump ahead,
## so cutting across country never skips part of the course.
func _track_progress(dt: float) -> void:
	var pos := car.global_position
	if _idx < 0:
		_idx = track.nearest_index(pos)
	var lo := maxi(_idx - 25, 0)
	var hi := mini(_idx + 25, track.count() - 1)
	var best := _idx
	var best_d := INF
	for i in range(lo, hi + 1):
		var d := Vector2(track.points[i].x - pos.x, track.points[i].z - pos.z).length_squared()
		if d < best_d:
			best_d = d
			best = i
	var level := absf(track.points[best].y - pos.y) <= off_course_height_m
	off_course = best_d > _limit(best) * _limit(best) or not level
	if not off_course:
		_on_verge = 0.0
	elif verge_m > 0.0 and level and _on_verge < verge_s and sqrt(best_d) <= track.width_at(best) * 0.5 + verge_m:
		_on_verge += dt
		off_course = false
	if not off_course:
		cut = false
	else:
		# The car may come back to the road well away from where it left, for example after
		# reversing or turning round. Look for it anywhere behind, and a short way ahead (so a
		# shortcut across a headland still does not count). Where the road is stacked in hairpins the
		# track makes that short way shorter still: a driver who drops down the slope to the next leg
		# has to go back to where the road was left.
		_seek_tick += 1
		if _seek_tick % 12 != 0:
			return
		var ahead := track.index_at(dist + rejoin_ahead_m) if dist > 0.0 else _idx + 25
		best_d = INF
		for i in range(0, mini(maxi(ahead, _idx + 25), track.count() - 1) + 1):
			var p := track.points[i]
			var d := Vector2(p.x - pos.x, p.z - pos.z).length_squared()
			if d < best_d and absf(p.y - pos.y) <= off_course_height_m:
				best_d = d
				best = i
		if best_d > _limit(best) * _limit(best):
			var there := track.nearest_index(pos)
			var p := track.points[there]
			cut = there > ahead and Vector2(p.x - pos.x, p.z - pos.z).length() < 6.0 and absf(p.y - pos.y) < 2.0
			return
		off_course = false
	_idx = best
	dist = maxf(dist, track.distance_at(pos, _idx))


## How far from the middle of the road still counts as on course.
func _limit(i: int) -> float:
	return off_course_m if beyond_edge_m < 0.0 else track.width_at(i) * 0.5 + beyond_edge_m


## The clock value at the moment a line was crossed, finer than one physics tick.
func _crossing_time(line_dist: float) -> float:
	var speed := maxf(car.forward_speed, 1.0)
	return time - clampf((dist - line_dist) / speed, 0.0, 0.05)
