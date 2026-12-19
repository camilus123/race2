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
		var track: TrackData = main.track_world.track
		var here := track.distance_at(main.car.global_position, track.nearest_index(main.car.global_position))
		var then: float = main.ghost.time_at(here)
		_check(then >= 0.0 and then < main.race.time, "gap to the ghost known, and the parked car is behind (ghost was here at %.2f s)" % then)
		_check(main.ghost.time_at(here + 5000.0) < 0.0, "no gap for road the ghost never reached")
		# Corner warnings: sweep the road and see that corners of every kind are found.
		var hud: Hud = main.hud
		hud.track = track
		hud._prepare_turns()
		var found := [0, 0, 0]
		var rights := 0
		var total := 0
		var sample := ""
		for i in range(0, track.count() - 1, 25):
			hud._at = i
			var c := hud.next_corner()
			if c.is_empty():
				continue
			total += 1
			rights += 1 if c["right"] else 0
			var tight := 2 if c["radius"] < 50.0 else (1 if c["radius"] < 85.0 else 0)
			found[tight] += 1
			if tight >= 1 and sample == "" and float(c["dist"]) > 60.0 and float(c["dist"]) < 120.0:
				sample = "sharper corner %d m after %d m" % [int(c["dist"]), int(i * track.spacing)]
		print("  corners seen: easy %d, medium %d, tight %d, to the right %d of %d. %s" % [found[0], found[1], found[2], rights, total, sample])
		_check(found[0] > 5 and found[1] > 5, "easy and medium corners are warned of")
		_check(rights > total / 5 and rights < total * 4 / 5, "corners to both sides")
		print("GHOST TEST %s (%d failed)" % ["PASSED" if _fails == 0 else "FAILED", _fails])
		get_tree().quit(_fails)
		_step = 3
	elif _t > 30.0:
		print("GHOST TEST FAILED (timeout at step %d)" % _step)
		get_tree().quit(1)
