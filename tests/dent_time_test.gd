extends Node
## How long after a knock the dent shows, on the player's car and on one vehicle of each kind: the first must take no longer
## than the second, see DentsAhead. Needs a picture, for without one dents are pressed in at once:
##   godot --offscreen --audio-driver Dummy --path . -- --windowed --dent-time-test [--not-ahead]
## --not-ahead: without that work done beforehand, to compare.

const SLOWER := 0.08             # seconds the first may take more than the second

var main: Node
var _failures := 0
var _worst := 0.0                # the longest picture since it was last put to 0


func _ready() -> void:
	_run.call_deferred()


func _process(dt: float) -> void:
	_worst = maxf(_worst, dt)


func _run() -> void:
	var looks: Array = [["the player's %s" % main.car.def.id, main.car.visual]]
	var seen := {}
	for kind: Dictionary in KnockableCar.variants():
		if seen.has(kind["name"]):
			continue
		seen[kind["name"]] = true
		var other := KnockableCar.of_kind(kind, true, 1, [Color.GRAY])
		main.world.add_child(other)
		other.global_position = main.car.global_position + Vector3(30.0 + 8.0 * seen.size(), 30.0, 0.0)
		looks.append([kind["name"], other.visual])
	if main._args.has("not-ahead"):
		main.dents_ahead.queue_free()
		_worst = 0.0
		await get_tree().create_timer(4.0).timeout
		print("  nothing worked out ahead; longest picture in 4 s %.0f ms" % (_worst * 1000.0))
	else:
		_worst = 0.0
		var from := Time.get_ticks_usec()
		var last := from
		var done := -1
		while Time.get_ticks_usec() - last < 2500000:        # it looks for more once a second
			if main.dents_ahead.worked_out != done:
				done = main.dents_ahead.worked_out
				last = Time.get_ticks_usec()
			await get_tree().process_frame
		print("  %d versions worked out ahead in %.1f s; longest picture meanwhile %.0f ms" % [done, (last - from) / 1e6, _worst * 1000.0])
	for l: Array in looks:
		_worst = 0.0
		var first: float = await _dent(l[1], 0.3)
		var second: float = await _dent(l[1], -0.6)
		var ok := first <= second + SLOWER
		_failures += 0 if ok else 1
		print("  %s    %s: the first dent shows after %.2f s, the second after %.2f s; longest picture %.0f ms" % ["ok" if ok else "FAIL", l[0], first, second, _worst * 1000.0])
	print("DENT TIME TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _dent(look: CarVisual, z: float) -> float:
	var t := Time.get_ticks_usec()
	look.dent(Vector3(0.8, 0.55, z), Vector3(-1.0, -0.15, 0.0).normalized(), 0.2)
	while look._task >= 0 or not look._waiting.is_empty():
		await get_tree().process_frame
	var took := (Time.get_ticks_usec() - t) / 1e6
	await get_tree().create_timer(0.3).timeout
	return took
