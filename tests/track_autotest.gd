extends Node
## An automatic driver completes a real time trial from countdown to finish, then the test checks the
## clock, splits, leaderboard and ghost files:
##   godot --headless --path . --fixed-fps 120 -- --drive-test
## Exits 0 when everything passes. Uses a separate test save folder.

const LAT_ACCEL := 7.5
const BRAKE_ACCEL := 6.0
const TOP_SPEED := 50.0

var main: Node
var _car: Car
var _c: CarInput
var _track: TrackData
var _race: RaceSession
var _idx := -1
var _sim_time := 0.0
var _max_error := 0.0
var _max_speed := 0.0
var _resets := 0
var _next_report := 4000.0
var _stuck := 0.0
var _moved_in_countdown := 0.0
var _failures := 0
var _done := false


func _ready() -> void:
	_car = main.car
	_c = main.controls
	_c.scripted = true
	_track = main.track_world.track
	_race = main.race
	process_physics_priority = -20
	main.start_race()


func _physics_process(dt: float) -> void:
	if _done:
		return
	var t := _track
	if _race.state == RaceSession.State.COUNTDOWN:
		_c.throttle = 1.0   # must be ignored while the countdown runs
		_moved_in_countdown = maxf(_moved_in_countdown, absf(_car.forward_speed))
		return
	if _race.state == RaceSession.State.FINISHED:
		_finish()
		return
	_sim_time += dt
	_c.handbrake = false
	var pos := _car.global_position
	_idx = t.nearest_index(pos, _idx)
	var dist := _idx * t.spacing
	var speed := _car.forward_speed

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

	if dist - t.start_dist >= _next_report:
		print("  %2.0f km at %s, %3.0f km/h, splits %d" % [_next_report / 1000.0, Save.format_time(_race.time), speed * 3.6, _race.splits.size()])
		_next_report += 4000.0
	if _sim_time > 1800.0 or _resets > 20:
		_check("reaches the finish", false, "gave up at %.0f m" % dist)
		_end()


func _finish() -> void:
	var t := _track
	print("  finished in %s  avg %.0f km/h  top %.0f km/h  max off-centre %.1f m  resets %d" % [
		Save.format_time(_race.time), t.length / maxf(_race.time, 0.1) * 3.6, _max_speed * 3.6, _max_error, _resets])
	_check("stays on the road with no resets", _resets == 0, "%d resets" % _resets)
	_check("car held during the countdown", _moved_in_countdown < 0.5, "%.2f m/s" % _moved_in_countdown)
	_check("clock matches simulated time", absf(_race.time - _sim_time) < 0.05, "%.3f vs %.3f" % [_race.time, _sim_time])
	_check("one split per checkpoint", _race.splits.size() == t.checkpoints.size(), "%d of %d" % [_race.splits.size(), t.checkpoints.size()])
	var rising := true
	for i in range(1, _race.splits.size()):
		rising = rising and _race.splits[i] > _race.splits[i - 1]
	_check("splits increase and end before the finish", rising and _race.splits[-1] < _race.time, str(_race.splits))
	_check("first run ranks first", Save.rank_for(t.id, main._board_id(), _race.time) == 1, "")
	main._submit_score("TEST")
	_check("score stored", Save.board(t.id, main._board_id()).size() == 1, "")
	Save.scores = {}
	Save.load_all()
	var board := Save.board(t.id, main._board_id())
	_check("leaderboard reloads from disk", board.size() == 1 and board[0]["name"] == "TEST"
			and absf(float(board[0]["time"]) - _race.time) < 0.002, str(board).left(120))
	_check("slower time ranks second, faster first", Save.rank_for(t.id, main._board_id(), _race.time + 1.0) == 2
			and Save.rank_for(t.id, main._board_id(), _race.time - 1.0) == 1, "")
	for i in 12:
		Save.add_score(t.id, main._board_id(), "P%d" % i, _race.time + 10.0 + i, [])
	_check("board keeps only the top ten", Save.board(t.id, main._board_id()).size() == 10
			and Save.rank_for(t.id, main._board_id(), _race.time + 500.0) == 0, "")
	var g := Save.load_ghost(t.id, main._board_id())
	_check("ghost saved for the best run", g.size() >= 7 * 100 and absf(g.size() / 7.0 / 20.0 - _race.time) < 1.0, "%d frames" % (g.size() / 7))
	main.ghost.frames = g
	main.ghost.show_at(_race.time * 0.5)
	_check("ghost replays on the road", main.ghost.visible and _on_road(main.ghost.global_position), "")
	_end()


func _on_road(p: Vector3) -> bool:
	var i := _track.nearest_index(p)
	return Vector2(p.x - _track.points[i].x, p.z - _track.points[i].z).length() < _track.road_width


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s %s" % ["ok" if ok else "FAIL", what, detail])


func _end() -> void:
	_done = true
	print("DRIVE TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
