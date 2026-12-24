extends Node
## Where a road folds back over itself, checks that a place on it is told from the legs above and below,
## and that going straight down the slope to a leg further on is not progress:
##   godot --headless --path . --fixed-fps 120 -- --leg-test --track=vrsic

const SPOTS := 8               # pairs of legs the car is really sent down between

var main: Node
var _failures := 0
var _t: TrackData


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _flat(a: int, b: int) -> float:
	return Vector2(_t.points[a].x - _t.points[b].x, _t.points[a].z - _t.points[b].z).length()


## A place `side` metres right of point i, half a metre above the road as a car is.
func _beside(i: int, side: float) -> Vector3:
	var right := _t.tangent(i).cross(Vector3.UP).normalized()
	return _t.points[i] + right * side + Vector3.UP * (0.5 + side * tan(_t.bank[i]))


func _run() -> void:
	_t = main.track_world.track
	var n := _t.count()
	var worst_cold := 0.0
	var worst_warm := 0.0
	for side: float in [-1.0, 0.0, 1.0]:
		var hint := -1
		for i in n:
			var p := _beside(i, side * (_t.width_at(i) * 0.5 - 0.8))
			worst_cold = maxf(worst_cold, absi(_t.nearest_index(p) - i) * _t.spacing)
			hint = _t.nearest_index(p, hint)
			worst_warm = maxf(worst_warm, absi(hint - i) * _t.spacing)
	_check("every place in the lanes is found from nothing", worst_cold < 12.0, "at most %.0f m off along the road" % worst_cold)
	_check("and followed from the last one", worst_warm < 12.0, "at most %.0f m off along the road" % worst_warm)

	# Pairs of legs close together on the map: the lower or upper one must not take over.
	var pairs: Array[Vector2i] = []
	var close := 0
	var taken := 0
	var far_along := _t.steps(60.0)
	var i := 0
	while i < n:
		var best := -1
		var least := 22.0
		for j in range(i + far_along, mini(i + _t.steps(600.0), n)):
			var d := _flat(i, j)
			if d < least and absf(_t.points[i].y - _t.points[j].y) > 3.0:
				least = d
				best = j
		if best >= 0:
			close += 1
			if absi(_t.nearest_index(_beside(i, 0.0), i) - i) > 2 or absi(_t.nearest_index(_beside(best, 0.0), best) - best) > 2 \
					or absi(_t.nearest_index(_beside(best, 0.0), i) - best) > 2:
				taken += 1
			if i * _t.spacing > _t.start_dist and best * _t.spacing < _t.finish_dist and (pairs.is_empty() or i - pairs[-1].x > _t.steps(150.0)):
				pairs.append(Vector2i(i, best))
		i += _t.steps(5.0)
	_check("legs beside each other are told apart", taken == 0, "%d places with another leg within 22 m, %d mixed up" % [close, taken])
	if _t.stacked:
		_check("there are such legs to try", pairs.size() >= SPOTS, "%d" % pairs.size())

	# In a race the car goes down from one leg to the next, a step at a time over the ground.
	if not pairs.is_empty():
		main.start_race()
		var race: RaceSession = main.race
		var car: Car = main.car
		while race.state != RaceSession.State.RACING:
			await get_tree().physics_frame
		for k in SPOTS:
			var pair := pairs[k * pairs.size() / SPOTS]
			var from := pair.x * _t.spacing
			race.dist = from
			race._idx = pair.x
			for s in 61:
				var at := _t.points[pair.x].lerp(_t.points[pair.y], s / 60.0)
				at.y = maxf(_t.near.height_at(at.x, at.z), _t.points[pair.y].y if s == 60 else -INF) + 0.4
				car.reset_to(Transform3D(_t.frame_at(from, 0.0).basis, at))
				await get_tree().physics_frame
			var landed := _t.frame_at(pair.y * _t.spacing, 0.4)
			for s in 60:
				car.reset_to(landed)
				await get_tree().physics_frame
			var gained := race.dist - from
			var told := race.cut and race.off_course
			car.reset_to(_t.frame_at(from, 0.4))
			for s in 30:
				await get_tree().physics_frame
			var again := not race.off_course and absi(race._idx - pair.x) < _t.steps(8.0)
			_check("down from %.0f m to %.0f m (%.0f m lower)" % [from, pair.y * _t.spacing, _t.points[pair.x].y - _t.points[pair.y].y],
				gained <= race.rejoin_ahead_m + 5.0 and told and again, "%.0f m gained, told so=%s, counted again after going back=%s" % [gained, told, again])
	print("LEG TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
