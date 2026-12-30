extends Node
## An automatic driver completes a real time trial from countdown to finish, then the test checks the
## clock, splits, leaderboard and ghost files:
##   godot --headless --path . --fixed-fps 120 -- --drive-test
## Exits 0 when everything passes. Uses a separate test save folder.

const LAT_ACCEL := 7.5
const BRAKE_ACCEL := 6.0
const TOP_SPEED := 50.0
const WIDE := 1.0 / 3.0       # of half the road: that far off its middle is still fine
const HAIRPIN := 0.03         # radians per metre: from here on a bend counts as one
const MAX_CUT := 1.2          # metres the line to the point ahead may cut across a bend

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
var _off_edge := 0.0            # seconds with a wheel beyond the edge of the road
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
	if main._args.has("bench-from"):       # measure the frame rate from here on, not from the start
		_car.reset_to(_track.frame_at(float(main._args["bench-from"]), 0.35))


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
	# In a hairpin the point ahead comes closer, so that the way straight to it does not cut the bend
	# by more than a metre or so.
	var look_m := 7.0 + maxf(speed, 0.0) * 0.5
	var tightest := 0.0
	for j in range(maxi(_idx - t.steps(5.0), 0), mini(_idx + t.steps(look_m), t.count() - 1)):     # until the bend is well behind
		tightest = maxf(tightest, t.curvature[j])
	look_m = minf(look_m, sqrt(MAX_CUT * 8.0 / maxf(tightest, 0.0005)))
	var target := t.points[mini(_idx + int(look_m / t.spacing), t.count() - 1)]
	# Well off the middle, as when it ran wide out of a hairpin, it aims to the other side and does not
	# speed up until it is back.
	var right := t.tangent(_idx).cross(Vector3.UP).normalized()
	var lateral := (pos - t.points[_idx]).dot(right)
	var wide := maxf(absf(lateral) - WIDE * t.width_at(_idx) * 0.5, 0.0)
	target -= right * signf(lateral) * wide * 1.5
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
	if tightest > HAIRPIN:
		allowed = minf(allowed, sqrt(LAT_ACCEL / tightest) * 1.15)
	if wide > 0.0:
		allowed = minf(allowed, maxf(speed - wide * 3.0, 6.0))
	_c.throttle = clampf((allowed - speed) * 0.4, 0.0, 1.0)
	_c.brake = clampf((speed - allowed) * 0.35, 0.0, 1.0)

	var error := Vector2(pos.x - t.points[_idx].x, pos.z - t.points[_idx].z).length()
	_max_error = maxf(_max_error, error)
	if error > t.width_at(_idx) * 0.5 - _car.def.half_track:
		_off_edge += dt
	_max_speed = maxf(_max_speed, speed)
	_stuck = _stuck + dt if speed < 1.0 else 0.0
	var fell := pos.y < t.points[_idx].y - 4.0
	if error > t.width_at(_idx) * 0.5 + 2.5 or fell or _stuck > 5.0 or _car.global_transform.basis.y.y < 0.3:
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
	print("  finished in %s  avg %.0f km/h  top %.0f km/h  max off-centre %.1f m  a wheel off the edge for %.1f s  resets %d" % [
		Save.format_time(_race.time), t.length / maxf(_race.time, 0.1) * 3.6, _max_speed * 3.6, _max_error, _off_edge, _resets])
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
	_turn_up_wind()
	_end()


## The Wind setting turned up in the middle of a run: from then on it counts as one in a strong wind, to its end.
func _turn_up_wind() -> void:
	var before := float(Save.settings["wind"])
	Save.set_setting("wind", 1.0)
	main.start_race()
	# The run just driven may have been in a storm itself: whichever board it is not on is given a slower time.
	var other: String = main._board_id()
	if Save.board(_track.id, other).is_empty():
		Save.add_score(_track.id, other, "CALM", 2000.0, [])
		main.start_race()
	var plain: String = main._board_id()
	var rival := _race.reference_time
	var frames: int = main.ghost.frame_count()
	get_tree().paused = true
	Save.set_setting("wind", 3.0)
	main._follow_wind_setting()
	Save.set_setting("wind", 1.0)
	get_tree().paused = false
	main._follow_wind_setting()
	_check("pulling the slider there and back in a pause changes nothing", main._board_id() == plain and _race.reference_time == rival, "")
	Save.set_setting("wind", 3.0)
	main._follow_wind_setting()
	var before_start: String = main._board_id()
	Save.set_setting("wind", 1.0)
	main._follow_wind_setting()
	_check("before the start it goes both ways", before_start != plain and main._board_id() == plain and _race.reference_time == rival, "")
	_race.state = RaceSession.State.RACING
	Save.set_setting("wind", 3.0)
	main._follow_wind_setting()
	var windy: String = main._board_id()
	var there := Save.board(_track.id, windy)
	var best := float(there[0]["time"]) if not there.is_empty() else 0.0
	_check("wind turned up in a run gives it other best times and another ghost", windy != plain and rival > 0.0 and rival != best
			and _race.reference_time == best and main.ghost.frame_count() != frames, "%s, then %s" % [plain, windy])
	Save.set_setting("wind", 1.0)
	main._follow_wind_setting()
	_check("turning it down again does not take that back", main._board_id() == windy, "")
	main.start_race()
	_check("the next run is an ordinary one", main._board_id() == plain and _race.reference_time == rival and main.ghost.frame_count() == frames, "")
	Save.set_setting("wind", before)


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
