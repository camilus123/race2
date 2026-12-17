extends Node
## Checks that "Try again" on the results screen shows the ghost of the run just finished.

var main: Node
var _t := 0.0
var _step := 0
var _fails := 0


func _check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _physics_process(dt: float) -> void:
	_t += dt
	main.controls.scripted = true
	main.controls.steer = 0.0
	main.controls.brake = 0.0
	main.controls.handbrake = false
	main.controls.throttle = 0.6 if _step == 1 else 0.0
	if _step == 0:
		main.start_race()
		main.controls.scripted = true
		main.controls.throttle = 0.5
		_step = 1
		_t = 0.0
	elif _step == 1 and main.race.state == RaceSession.State.RACING and main.race.time > 3.0:
		# Pretend the finish line was crossed now.
		main.race.state = RaceSession.State.FINISHED
		main.race.time = 100.0
		main._on_finished(100.0)
		_check(main._result_rank == 1, "first run ranks first")
		main._restart()
		_check(main.race.state == RaceSession.State.COUNTDOWN, "try again starts a countdown")
		_check(Save.board(main.track_world.track.id, main.CAR_ID).size() == 1, "score stored on try again")
		_check(main.ghost.frame_count() > 20, "ghost loaded on try again (%d frames)" % main.ghost.frame_count())
		main.controls.throttle = 0.0   # stay behind so the ghost pulls away
		_step = 2
		_t = 0.0
	elif _step == 2 and main.race.state == RaceSession.State.RACING and main.race.time > 2.5:
		_check(main.ghost.visible, "ghost visible while racing")
		print("GHOST TEST %s (%d failed)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
		get_tree().quit(_fails)
		_step = 3
	elif _t > 30.0:
		print("GHOST TEST FAILED (timeout at step %d)" % _step)
		get_tree().quit(1)
