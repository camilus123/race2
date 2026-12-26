extends Node
## The puddles' mirror along the whole road: its plane must turn and move evenly, never in leaps, or
## what is mirrored jumps about, and it must lie on the road:
##   godot --headless --path . --fixed-fps 120 -- --mirror-test [--track=vrsic]

const STEP := 0.05             # metres the car goes at a time
const PACE := 5.0              # metres a second: slow, when a leap is seen best
const MOST_TURN := 0.15        # degrees the plane may turn in that
const MOST_MOVE := 0.03        # metres it may rise or sink under the place it is for
const MOST_OFF := 0.25         # metres it may lie off the road's middle line there
const MOST_LEAN := 4.0         # degrees between it and the road over the metres around it

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _run() -> void:
	var t: TrackData = main.track_world.track
	var turn := [0.0, 0.0]     # the most, and where
	var move := [0.0, 0.0]
	var off := [0.0, 0.0]
	var lean := [0.0, 0.0]
	# Along the middle of the right lane, which is where the car is.
	var hint := -1
	var along := -1.0
	var before := Plane()
	var at_before := Vector3.ZERO
	for i in range(1, t.count() - 2):
		var right := t.tangent(i).cross(Vector3.UP).normalized() * t.width_at(i) * 0.25
		var right_next := t.tangent(i + 1).cross(Vector3.UP).normalized() * t.width_at(i + 1) * 0.25
		var from := t.points[i] + right
		var to := t.points[i + 1] + right_next
		var n := maxi(ceili(from.distance_to(to) / STEP), 1)
		for k in n:
			var pos := from.lerp(to, float(k) / n)
			hint = t.nearest_index(pos, hint)
			along = Mirror.gone(along, t.distance_between(pos, hint), STEP / PACE)
			var plane := Mirror.plane_at(t, along)
			if at_before != Vector3.ZERO:
				_most(turn, rad_to_deg(plane.normal.angle_to(before.normal)), along)
				_most(move, absf(plane.distance_to(at_before) - before.distance_to(at_before)), along)
			before = plane
			at_before = pos
		var here := Mirror.plane_at(t, i * t.spacing)
		_most(off, absf(here.distance_to(t.points[i])), i * t.spacing)
		var way := t.points[mini(i + t.steps(3.0), t.count() - 1)] - t.points[maxi(i - t.steps(3.0), 0)]
		_most(lean, rad_to_deg(absf(asin(here.normal.dot(way.normalized())))), i * t.spacing)
	print("Puddle mirror on %s, every %.0f cm:" % [t.id, STEP * 100.0])
	_check("it turns evenly", turn[0] < MOST_TURN, "at most %.3f degrees a step, at %.0f m" % turn)
	_check("it moves evenly", move[0] < MOST_MOVE, "at most %.3f m a step, at %.0f m" % move)
	_check("it lies on the road", off[0] < MOST_OFF, "at most %.2f m off it, at %.0f m" % off)
	_check("it lies as the road does", lean[0] < MOST_LEAN, "at most %.1f degrees apart, at %.0f m" % lean)
	print("MIRROR TEST %s" % ("PASSED" if _failures == 0 else "FAILED: %d" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _most(what: Array, value: float, where: float) -> void:
	if value > what[0]:
		what[0] = value
		what[1] = where
