extends Node
## A race against the computer drivers from the grid to the last one in, with one more of them in the player's car:
##   godot --headless --path . --fixed-fps 120 -- --race-test [--track=vrsic] [--with-traffic] [--rivals=5]
## Everybody gets to the finish, hardly anybody has to be put back on the road, they stay on it, they overtake, and
## places, times and gaps agree with each other. --race-to=<metres> ends it earlier, for a quick look.
## Exits 0 when everything passes.

var main: Node
var _field: Opponents
var _me: RaceDriver
var _t := 0.0
var _started := false
var _wait := 25.0
var _failures := 0
var _next := 0.0
var _off := {}                   # driver -> seconds with its middle beyond the edge of the road
var _was_off := {}
var _slow := {}                  # and all but standing
var _told_hits := 0
var _my_turn := false
var _still := {}                # seconds each has been standing in one go
var _longest := 0.0             # and the longest of all those
var _hits := 0
var _swaps := 0
var _order: Array = []
var _until := INF
var _done := false
var _cost := 0
var _steps := 0


func _ready() -> void:
	process_physics_priority = 200      # when the field has had its turn
	Opponents.other_cores = not main._args.has("one-core")
	_field = main.opponents
	_until = float(main._args.get("race-to", INF))
	_go.call_deferred()


func _go() -> void:
	await main.start_against()
	_me = RaceDriver.new()
	_me.name = "(player)"
	_me.number = _field.drivers.size()
	_me.car = main.car
	_me.controls = main.controls
	main.controls.scripted = true
	_me.line = _field.line
	_me.pace = _field.line.pace(main.car.def, _field._grip(), Opponents.SKILLS[_field.skill])
	_me.start(main.car.global_transform, _field.grid_metre(_me.number))
	_hits = main.crash_fx.hits
	_started = true
	var own: float = _field._times[main.car.def.id]
	print("RACE %s with %s, %d others, skill %d, ready in %.0f ms, longest step %.0f ms" % [main.track_world.track.id, main.car.def.id, _field.drivers.size(), _field.skill, _field.ready_ms, _field.build_ms])
	for id: String in _field._times:
		print("   %s %.1f s%s" % [id, _field._times[id], "  *" if absf(_field._times[id] / own - 1.0) <= Opponents.CLOSE else ""])
	for dr in _field.drivers:
		print("   %-10s %-18s predicted %.1f s" % [dr.name, dr.car.def.id, _predicted(dr)])
	var behind: Array = _field.standings("me")
	_check("the player starts last", behind[-1].name == "me", "%d of %d" % [behind.map(func(q: Opponents.Standing) -> String: return q.name).find("me") + 1, behind.size()])
	_check("the grid is clear", _apart() > 3.0, "nearest two %.1f m apart" % _apart())


func _predicted(dr: RaceDriver) -> float:
	return dr.pace.clock[_field.line.index(main.track_world.track.finish_dist)] - dr.pace.clock[_field.line.index(main.track_world.track.start_dist)]


func _everybody() -> Array[RaceDriver]:
	var all: Array[RaceDriver] = _field.drivers.duplicate()
	all.append(_me)
	return all


func _apart() -> float:
	var least := INF
	for a in _everybody():
		for b in _everybody():
			if a != b:
				least = minf(least, a.car.global_position.distance_to(b.car.global_position))
	return least


func _physics_process(dt: float) -> void:
	if not _started or _done:
		return
	var race: RaceSession = main.race
	if race.state == RaceSession.State.COUNTDOWN:
		return
	_t += dt
	_me.sense()
	_me.grip = _field._grip()
	if race.state == RaceSession.State.RACING:
		_my_turn = not _my_turn
		if _my_turn:
			_me.think(_field._others)
			_me.drive(dt * 2.0)
		if _my_turn and _me.lost(dt * 2.0):
			_field._put_back(_me)
	var order: Array = []
	for dr in _everybody():
		var edge: float = main.track_world.track.width_at(dr.place_index()) * 0.5
		if absf(dr.lat) > edge and dr.finished < 0.0 and not (dr == _me and race.state == RaceSession.State.FINISHED):
			_off[dr] = float(_off.get(dr, 0.0)) + dt
			if not _was_off.get(dr, false):
				_was_off[dr] = true
				if _off[dr] < 100.0 and main._args.has("tell"):
					print("   off: %s at %.0f m, lat %.1f of %.1f, %.0f km/h (may %.0f), away %.1f, own way %.1f, %.0f s" % [dr.name, dr.d, dr.lat, edge, dr.speed * 3.6, dr.pace.on_line[_field.line.index(dr.d)] * 3.6, dr.away, dr.place_at(dr.d), _t])
		elif absf(dr.lat) < edge - 0.5:
			_was_off[dr] = false
		if dr.speed < 2.0 and dr.finished < 0.0 and _t > 4.0 and not (dr == _me and race.state == RaceSession.State.FINISHED):
			_slow[dr] = float(_slow.get(dr, 0.0)) + dt
			_still[dr] = float(_still.get(dr, 0.0)) + dt
			_longest = maxf(_longest, _still[dr])
			if fmod(_still[dr], 8.0) < dt and main._args.has("tell"):
				_tell_jam(dr)
		else:
			_still[dr] = 0.0
	if main.crash_fx.hits > _told_hits and main._args.has("tell"):
		_told_hits = main.crash_fx.hits
		_tell_knock()
	if int(_t * 120.0) % 60 == 0:
		order = _field.standings("me").map(func(s: Opponents.Standing) -> String: return s.name)
		for k in mini(order.size(), _order.size()):
			_swaps += int(order[k] != _order[k])
		_order = order
	if _t >= _next:
		_next += 30.0
		var said := PackedStringArray()
		for s in _field.standings("(player)"):
			said.append("%s %.0f%s" % [s.name, s.at, "" if is_nan(s.gap) else " %+.1f" % s.gap])
		print("%4.0f s  %s  hits %d" % [_t, ", ".join(said), main.crash_fx.hits - _hits])
	if race.dist >= _until or (race.state == RaceSession.State.FINISHED and _field.all_in()) or _t > 2400.0:
		if race.dist < _until:
			_wait -= dt
			if _wait > 0.0:
				return
		_finish()


## Which two have just run into each other: the nearest two of which one is a racer.
func _tell_knock() -> void:
	var least := INF
	var said := ""
	for dr in _everybody():
		for o: RaceDriver.Other in _field._others:
			if o.who == dr.car or absf(o.d - dr.d) > 12.0:
				continue
			var apart := maxf(absf(o.d - dr.d) - o.half_long - 2.2, absf(o.lat - dr.lat) - o.half_wide - 0.86)
			if apart < least:
				least = apart
				var what := o.driver.name if o.driver != null else ("me" if o.who is Car else ("wreck" if (o.who as KnockableCar).crashed else "car"))
				said = "%s at %.0f m, lat %.1f (road %.1f, line %.1f) %.1f m/s, may %.0f, way %.0f/%.1f, now %.1f/%.1f, reversing %.1f | %s %+.1f at %.1f, %.1f m/s" % [dr.name, dr.d, dr.lat,
					main.track_world.track.width_at(dr.place_index()), dr.line.line_at(dr.d), dr.speed, dr.limit, dr.want_away, dr.want_share, dr.away, dr.share, dr.reversing, what, o.d - dr.d, o.lat, o.v]
	print("   knock %.0f s: %s" % [_t, said])


## Who stands where, around a racer that has not got on for a while.
func _tell_jam(dr: RaceDriver) -> void:
	var said := PackedStringArray()
	for o: RaceDriver.Other in _field._others:
		if o.who == dr.car or absf(o.d - dr.d) > 22.0:
			continue
		var what := o.driver.name if o.driver != null else ("me" if o.who is Car else ("wreck" if (o.who as KnockableCar).crashed else "car"))
		said.append("%s %+.1f at %.1f, %.1f m/s, %.1fx%.1f" % [what, o.d - dr.d, o.lat, o.v, o.half_wide * 2.0, o.half_long * 2.0])
	print("   jam %.0f s: %s at %.0f m, lat %.1f (road %.1f, line %.1f), nose %.1f, may %.1f, away %.0f/%.1f, reversing %.1f | %s" % [_t, dr.name, dr.d, dr.lat,
		main.track_world.track.width_at(dr.place_index()), dr.line.line_at(dr.d), rad_to_deg((-dr.car.global_transform.basis.z).signed_angle_to(main.track_world.track.tangent(dr.place_index()), Vector3.UP)),
		dr.limit, dr.want_away, dr.want_share, dr.reversing, "; ".join(said)])


func _finish() -> void:
	_done = true
	var t: TrackData = main.track_world.track
	var whole := _until == INF
	var resets := 0
	var off := 0.0
	var worst := 0.0
	for dr in _everybody():
		var time: float = dr.finished if dr != _me else (main.race.time if main.race.state == RaceSession.State.FINISHED else -1.0)
		print("   %-10s %-18s %s  predicted %.1f  put back %d, off the road %.1f s, standing %.1f s, %.1f m off its way at most, ends %.0f m before the end" % [dr.name, dr.car.def.id,
				"%.1f s" % time if time >= 0.0 else "at %.0f m" % dr.furthest, _predicted(dr), dr.resets, _off.get(dr, 0.0), _slow.get(dr, 0.0), dr.worst_off, (t.count() - 1) * t.spacing - dr.d])
		resets += dr.resets
		off += float(_off.get(dr, 0.0))
		worst = maxf(worst, _slow.get(dr, 0.0))
	print("places changed %d times, knocks %d (%d of them against walls), scrapes %d" % [_swaps, main.crash_fx.hits - _hits, main.crash_fx.walls, main.crash_fx.scrapes])
	var n := _everybody().size()
	if whole:
		_check("everybody gets to the finish", _field.all_in() and main.race.state == RaceSession.State.FINISHED, "%d of %d" % [_field.drivers.filter(func(d: RaceDriver) -> bool: return d.finished >= 0.0).size() + 1, n])
		var s := _field.standings("me")
		var right := true
		for k in range(1, s.size()):
			right = right and s[k].time >= s[k - 1].time and s[k].place == k + 1
		_check("the order is that of the times", right, ", ".join(s.map(func(q: Opponents.Standing) -> String: return "%d %s %.2f" % [q.place, q.name, q.time])))
		var mine := s.filter(func(q: Opponents.Standing) -> bool: return q.driver == null)
		_check("the player's place at the line stays", mine[0].place == _field.player_place, "%d, then %d" % [_field.player_place, mine[0].place])
		_check("they stop before the end of the road", _field.drivers.all(func(d: RaceDriver) -> bool: return absf(d.speed) < 1.5 and d.d < (t.count() - 1) * t.spacing - 2.0), "")
	var km: float = main.race.dist / 1000.0 * n
	_check("hardly anybody is put back", resets <= ceili(km / 40.0), "%d times in %.0f km" % [resets, km])
	_check("they stay on the road", off < km * 0.25, "%.1f s beside it in %.0f km" % [off, km])
	# On the narrow pass with cars coming the other way somebody has to wait now and then.
	var most := 60.0 if main.track_world.track.stacked and main._args.has("with-traffic") else 25.0
	if main._args.has("with-traffic") and main.track_world.track.info.has("city"):
		# In the town whole queues wait at the lights, again and again: there one long stop counts, not all of them together.
		_check("nobody is stuck", _longest < 25.0, "%.0f s in one go at most, %.0f s altogether" % [_longest, worst])
	else:
		_check("nobody stands about", worst < most, "%.0f s at most, %.0f s in one go" % [worst, _longest])
	print("RACE TEST %s" % ("PASSED" if _failures == 0 else "FAILED (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _check(what: String, ok: bool, detail: String) -> void:
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])
	if not ok:
		_failures += 1
