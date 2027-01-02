extends Node
## The checks of --traffic-test for a track whose traffic drives in lanes (LaneTraffic): the whole drive among busy
## traffic, a pass at 200 km/h, and the player and wrecks standing in every kind of place.
##   godot --headless --path . --fixed-fps 120 -- --traffic-test --track=ljubljana
## `--map=<file.json>` instead writes down where the cars are around some places, to be drawn onto the aerial photo.
## `--part=long,fast,stand,wreck,queue,ends,merge,lights` runs only some of it, `--part=sides` what stands close beside the lanes, `--part=ground` whether the ground is where the wheels are, `--place=3` or `--place=3-6` only those places of the standing ones,
## `--seed=7` throws the dice differently and starts the lights at another second, `--tell` says what those did who end up in each other.

var main: Node
var t: TrackData
var traffic: LaneTraffic
var _failures := 0

var _story := {}            # with --tell: the last second and a half of everybody
var _together := {}
var _overlaps: PackedStringArray = []
var _wrong: PackedStringArray = []
var _outside: PackedStringArray = []
var _crashed := {}
var _was := {}
var _put_back := 0
var _nearest := INF
var _lanes_changed := 0
var _blinked := 0
var _seen := 0.0
var _looks := 0
var _least_seen := 99
var _by := {}                # how close each kind of vehicle has come to the standing player's side, in tenths of a metre


func _say(ok: bool, what: String, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _ready() -> void:
	_run.call_deferred()


func _clear() -> void:
	_together.clear()
	_overlaps.clear()
	_wrong.clear()
	_outside.clear()
	_crashed.clear()
	_was.clear()
	_put_back = 0
	_nearest = INF
	_lanes_changed = 0
	_blinked = 0
	_seen = 0.0
	_looks = 0
	_least_seen = 99
	_by.clear()


## One look at everybody, once the cars are where their drivers are.
func _watch() -> void:
	traffic._join()
	var out: Array = []
	for d in traffic.drivers:
		var dr := d as LaneTraffic.LaneDriver
		if not dr.active or not dr.car.visible or dr.d < 0.0:
			_was.erase(dr)
			continue
		out.append(dr)
		if dr.car.crashed:
			if not _crashed.has(dr):
				var its: Vector3 = main.car.global_transform.affine_inverse() * dr.car.global_position
				_crashed[dr] = "%s at %s %d m, %.1f right, %.1f m/s, going round %s, %.1f right and %.1f behind the player" % [dr.kind["name"], dr.road.name, dr.u, dr.lat, dr.speed, dr.round_until > 0.0, its.x, its.z]
				if OS.get_cmdline_user_args().has("--tell"):
					print("    TOUCHES ", dr.car.get_colliding_bodies().map(func(b: Node) -> String: return "%s %s, %s" % [b.get_path(), b.get_class(), (b as KnockableCar).def.model if b is KnockableCar else ""]), " ", _how(dr))
				if _story.has(dr):
					print("    HIT\n      ", "\n      ".join(_story[dr]))
					for near in _story:
						if near != dr and near.car.visible and near.car.global_position.distance_to(dr.car.global_position) < 14.0:
							print("    BESIDE IT, %.1f m\n      " % near.car.global_position.distance_to(dr.car.global_position), "\n      ".join(_story[near]))
			continue
		var here := dr.car.global_position
		if here.distance_squared_to(main.car.global_position) < 100.0:
			var name: String = dr.kind["name"]
			var tenths := 0
			while tenths < int(_by.get(name, 10)) and not Traffic._touch(here, -dr.car.global_basis.z, dr.car.def.collision_size, main.car.global_transform, main.car.def.collision_center, main.car.def.collision_size, tenths * 0.1):
				tenths += 1
			_by[name] = mini(_by.get(name, 10), tenths)
		var old: Array = _was.get(dr, [])
		if old.is_empty() or here.distance_to(old[0]) > 4.0:       # further than it can have driven: put down anew
			_put_back += 1
			_nearest = minf(_nearest, here.distance_to(main.car.global_position))
		else:
			if old[1] == dr.road and old[2] != dr.lane:
				_lanes_changed += 1
				if old[3] == dr.lane:
					_blinked += 1
			# Which way it goes, against the way its road is driven.
			var way: Vector3 = here - old[0]
			way.y = 0.0             # two roads may meet a few centimetres apart in height
			if way.length() > 0.05 and way.normalized().dot(dr.road.along[int(dr.u)]) < 0.3:
				_wrong.append("%s %d m" % [dr.road.name, dr.u])
				if OS.get_cmdline_user_args().has("--tell"):
					print("    WRONG WAY %s, %.2f m, was on %s, %.1f m from the player" % [_how(dr), way.length(), (old[1] as LaneTraffic.Road).name, here.distance_to(main.car.global_position)])
		_was[dr] = [here, dr.road, dr.lane, dr.to_lane]
		# Between the outermost lanes of its road.
		var left := INF
		var right := -INF
		for lane in dr.road.lanes:
			if dr.u > lane.from - 30.0 and dr.u < lane.to + 30.0:
				left = minf(left, lane.at(dr.u) - lane.wide * 0.5)
				right = maxf(right, lane.at(dr.u) + lane.wide * 0.5)
		var half := dr.wide * 0.5
		if dr.round_until < 0.0 and (dr.lat - half < left - 0.3 or dr.lat + half > right + 0.3) and dr.recover <= 0.0 and dr.speed > 5.0:
			_outside.append("%s %s %d m, %.1f right" % [dr.road.name, dr.lane.name, dr.u, dr.lat])
	if OS.get_cmdline_user_args().has("--tell") and _looks % 3 == 0:
		for dr: LaneTraffic.LaneDriver in out:
			var said: Array = _story.get(dr, [])
			said.append("%d: %s %s %.1f m %.2f right (%.2f to %.2f) %.1f m/s, limit %.1f, gap %.1f, for %s, ends %s, round %.0f, holds %d, live %s, %.0f m from the player" % [_looks, dr.road.name, dr.lane.name, dr.s, dr.lat, dr.lo, dr.hi, dr.speed, dr.limit, dr.leader_gap, dr.to_lane.name if dr.to_lane != null else "-", dr.must, dr.round_until, dr.mark, dr.car.live, dr.car.global_position.distance_to(main.car.global_position)])
			_story[dr] = said.slice(-40)
	_looks += 1
	var close := 0
	for i in out.size():
		var a: LaneTraffic.LaneDriver = out[i]
		if a.car.global_position.distance_squared_to(main.car.global_position) < 400.0 * 400.0:
			close += 1
		for j in i:
			var b: LaneTraffic.LaneDriver = out[j]
			if a.car.crashed or b.car.crashed or a.car.global_position.distance_squared_to(b.car.global_position) > 200.0:
				continue
			var pair := [a, b]
			if Traffic._touch(a.car.global_position, -a.car.global_basis.z, a.car.def.collision_size, b.car.global_transform, Vector3.ZERO, b.car.def.collision_size, -0.03):
				if not _together.has(pair) and _story.has(a) and _story.has(b):
					print("    ONE\n      ", "\n      ".join(_story[a]), "\n    OTHER\n      ", "\n      ".join(_story[b]))
				if not _together.has(pair) and OS.get_cmdline_user_args().has("--tell"):
					print("    OVERLAP %s\n      and %s" % [_how(a), _how(b)])
				if not _together.has(pair):
					_overlaps.append("%s (%s %s %d m, %.0f m/s, %.1f right) and %s (%s %s %d m, %.0f m/s, %.1f right)" % [a.kind["name"], a.road.name, a.lane.name, a.u, a.speed, a.lat, b.kind["name"], b.road.name, b.lane.name, b.u, b.speed, b.lat])
				_together[pair] = true
			else:
				_together.erase(pair)
	_seen += close
	_least_seen = mini(_least_seen, close)


## A driver in one line, to look into something with.
func _how(dr: LaneTraffic.LaneDriver) -> String:
	var ahead := -dr.car.global_basis.z
	return "%s %s %s %.1f m, %.2f right (lane %.2f), %.1f m/s, points %.1f deg off the road, lane goes %.1f, live %s, slides %.2f, sits %s, recovers %.1f, size %s" % [dr.kind["name"], dr.road.name, dr.lane.name, dr.u, dr.lat, dr.lane.at(dr.u), dr.speed, rad_to_deg(dr.road.along[int(dr.u)].signed_angle_to(ahead, Vector3.UP)), rad_to_deg(atan(-(dr.lane.at(dr.u + 2.0) - dr.lane.at(dr.u - 2.0)) / 4.0)), dr.car.live, dr.slide, dr.sits, dr.recover, dr.car.def.collision_size]


func _some(list: PackedStringArray) -> String:
	return "" if list.is_empty() else ": " + "; ".join(list.slice(0, 5))


## Along the whole drive, high above it: cars are left behind and come back further on all the time.
func _long() -> void:
	var car: Car = main.car
	for speed: float in [30.0, 14.0]:
		_clear()
		car.freeze = true
		traffic.amount = 2
		traffic.enabled = true
		var d := 130.0
		traffic.reset()
		var tick := 0
		while d < t.finish_dist:
			d += speed / 120.0
			var xf := t.frame_at(d, 0.0)
			car.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 25.0)
			car.linear_velocity = -xf.basis.z * speed
			await get_tree().physics_frame
			tick += 1
			if tick % 4 == 0:
				_watch()
		_say(_overlaps.is_empty() and _put_back > 40, "no car is ever inside another along the whole drive at %.0f km/h" % (speed * 3.6), "%d s, %d put on the road, %d overlaps%s" % [tick / 120, _put_back, _overlaps.size(), _some(_overlaps)])
		_say(_wrong.is_empty(), "nobody drives the wrong way", "%d%s" % [_wrong.size(), _some(_wrong)])
		_say(_outside.is_empty(), "everybody keeps to the road", "%d%s" % [_outside.size(), _some(_outside)])
		_say(_crashed.is_empty(), "nobody crashes", str(_crashed.values()).left(300))
		_say(_nearest > 180.0, "nobody appears near the player", "nearest %.0f m" % _nearest)
		_say(_lanes_changed > 5 and _blinked == _lanes_changed, "lanes are changed, always with the indicator", "%d times, %d with it" % [_lanes_changed, _blinked])
		_say(_seen / _looks > 1.5, "there is somebody about", "%.1f cars within 400 m on average, at least %d" % [_seen / _looks, _least_seen])
	car.freeze = false


## 200 km/h along the bypass and 120 through the streets in every lane: whoever comes into the player's lane
## closely before the bonnet would be hit.
func _fast() -> void:
	var car: Car = main.car
	var q := traffic.roads[0]
	var layer := car.collision_layer
	var mask := car.collision_mask
	car.collision_layer = 0
	car.collision_mask = 0
	for case: Array in [["D", 1420.0, 5700.0, 55.6], ["C", 640.0, 2500.0, 55.6], ["E", 1420.0, 5700.0, 55.6], ["H", 6000.0, 8600.0, 33.3], ["Q", 11020.0, 13100.0, 33.3], ["T", 12700.0, 15620.0, 33.3]]:
		var lane := traffic._lane(q, case[0], case[1])
		_clear()
		var speed: float = case[3]
		var u: float = case[1]
		car.freeze = true
		traffic.reset()
		var cut: PackedStringArray = []
		var in_front := {}
		var passed := {}
		while u < float(case[2]):
			u += speed / 120.0
			var lat := lane.at(u)
			var xf := Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP), traffic._place(q, u, lat) + Vector3.UP * 2.6)
			car.global_transform = xf
			car.linear_velocity = q.along[int(u)] * speed
			await get_tree().physics_frame
			_watch()
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				if not dr.active or dr.d < 0.0 or dr.dir < 0:
					continue
				var gap := dr.s - u - dr.half - 2.2
				var edge := 1.1 if in_front.get(dr, false) else 0.8     # who is on its way out of the lane does not come in again by a centimetre
				var mine := dr.lat + dr.wide * 0.5 > lat - edge and dr.lat - dr.wide * 0.5 < lat + edge and dr.road.number == 0
				if gap > -4.0 and gap < 1.0:
					passed[dr] = true
				if mine and gap > 0.0 and not in_front.get(dr, false) and _looks > 60:
					var time := gap / maxf(speed - dr.speed, 0.1)
					if time < 2.0 and absf(lane.at(u + gap) - lat) < 1.0:
						cut.append("%s at %d m, %.0f m ahead, %.1f s" % [dr.kind["name"], u, gap, time])
						if _story.has(dr):
							print("    CUT IN, the player at %.0f m\n      " % u, "\n      ".join(_story[dr]))
				in_front[dr] = mine
		_say(cut.is_empty() and _overlaps.is_empty(), "%.0f km/h in lane %s from %d to %d m" % [speed * 3.6, case[0], case[1], case[2]], "%d passed, %d moved closely in front%s, %d overlaps%s" % [passed.size(), cut.size(), _some(cut), _overlaps.size(), _some(_overlaps)])
	car.freeze = false
	car.collision_layer = layer
	car.collision_mask = mask


## [what, road, metre, metres right, turned by]
const PLACES := [
	["in the middle lane of the bypass", 0, 3500.0, 0.0, 0.0], ["across two lanes of the bypass", 0, 4500.0, 0.0, 1.57], ["in the tunnel", 0, 1900.0, 1.8, 0.0],
	["where a lane ends", 0, 1290.0, 4.0, 0.0], ["where the A1 joins", 0, 1440.0, 0.0, 0.3], ["where the motorway parts", 0, 5770.0, -3.0, 0.8],
	["in Zaloška", 0, 7500.0, 1.5, 0.0], ["across Zaloška", 0, 8000.0, 0.0, 1.57], ["at the corner into Kajuhova", 0, 8712.0, 0.0, 0.5], ["across Kajuhova", 0, 9100.0, 0.0, 1.57],
	["in Šmartinska", 0, 10800.0, 1.5, 0.0], ["across Šmartinska", 0, 10800.0, 0.0, 1.57], ["where the station street narrows", 0, 11340.0, 0.0, 0.0], ["in Tivolska", 0, 12500.0, 0.0, 0.0],
	["at the corner into Celovška", 0, 13190.0, 0.0, 1.0], ["across Celovška", 0, 14600.0, 0.0, 1.57],
	["against the oncoming cars of Šmartinska", 1, 5250.0, 0.0, 3.14], ["across the opposite way of the bypass", 1, 12000.0, 0.0, 1.57], ["in the middle of the Tivolska junction", 1, 2770.0, 0.0, 0.8],
	["in the middle of the Zaloška junction", 1, 7255.0, 0.0, 0.8]]

func _stand() -> void:
	var car: Car = main.car
	var only: Array = range(PLACES.size())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--place="):
			var ends := a.get_slice("=", 1).split("-")
			only = range(int(ends[0]), int(ends[ends.size() - 1]) + 1)
	for k in PLACES.size():
		if k not in only:
			continue
		var p: Array = PLACES[k]
		var q := traffic.roads[int(p[1])]
		_clear()
		var at := traffic._place(q, p[2], p[3])
		main.track_world.streamer.prime(at)
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[int(p[2])], Vector3.UP).rotated(Vector3.UP, p[4]), at + Vector3.UP * 0.1))
		car.freeze = true
		traffic.reset()
		var hit := {}
		var passed := {}
		var before := {}
		var stopped := 0
		for tick in 120 * 90:
			await get_tree().physics_frame
			if tick % 4 != 0:
				continue
			_watch()
			if tick == 120 * 80 and OS.get_cmdline_user_args().has("--tell"):
				_who_waits(q, p[2], tick)
			stopped = 0
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				if not dr.active or dr.d < 0.0 or not dr.car.visible:
					continue
				if dr.speed < 0.3:
					stopped += 1
				if dr.road.stream == q.stream:
					var on := dr.s > float(p[2]) + 6.0
					if on and before.get(dr, on) == false and absf(dr.s - float(p[2])) < 40.0:
						passed[dr] = true
					before[dr] = on
				if Traffic._touch(dr.car.global_position, -dr.car.global_basis.z, dr.car.def.collision_size, car.global_transform, car.def.collision_center, car.def.collision_size, -0.02):
					hit[dr] = "%s %s %d m" % [dr.kind["name"], dr.road.name, dr.u]
		_say(hit.is_empty() and _overlaps.is_empty() and _crashed.is_empty() and _wrong.is_empty(), "standing %s" % p[0], "%d went past, %d stand at the end, touched the player %s, crashed %s, %d overlaps%s%s" % [passed.size(), stopped, hit.values(), _crashed.values(), _overlaps.size(), _some(_overlaps), _some(_wrong)])
		if OS.get_cmdline_user_args().has("--tell"):
			print("    CLOSEST, tenths of a metre: ", _by)
	car.freeze = false


## The player stands in the middle of a lane, as somebody would who has stopped to look: [what, metre, lane]
const STOPS := [
	["in the tunnel, inner lane", 2420.0, "D"], ["in the tunnel, middle lane", 2420.0, "E"], ["in the tunnel, outer lane", 2420.0, "C"], ["at the Zaloška junction, left", 7495.0, "H"], ["at the Zaloška junction, right", 7495.0, "G"],
	["behind the Zaloška junction", 7540.0, "G"], ["in Kajuhova", 9300.0, "J"], ["in Šmartinska", 10800.0, "N"], ["before the station", 11440.0, "Q"], ["by the station", 11974.0, "Q"], ["in Tivolska", 12500.0, "Q"], ["in Tivolska further on", 12640.0, "Q"], ["in Celovška", 14600.0, "T"],
	# Between two lanes, metres right of the road's line instead of a lane.
	["between the lanes in the first tunnel", 400.0, 0.0], ["between the lanes in the Zaloška junction", 6100.0, 1.5], ["between the lanes in Kajuhova", 9200.0, 0.0], ["before the corner by the station", 11370.0, 3.0], ["between the lanes by the station", 11990.0, 1.5]]


## Everybody near a metre of a road, and what stands there.
func _who_waits(q: LaneTraffic.Road, u: float, tick: int) -> void:
	for d in traffic.drivers:
		var dr := d as LaneTraffic.LaneDriver
		if dr.active and dr.d >= 0.0 and dr.road.stream == q.stream and absf(dr.s - u) < 45.0:
			print("    %d s: %s %s %.1f m, %.2f right (%.2f to %.2f), %.1f m/s, limit %.1f, gap %.1f, stuck %.1f, waited %.1f, round %.1f at %.2f, still %s, asks %.2f, for %s, edges %s" % [tick / 120, dr.kind["name"], dr.lane.name, dr.s - u, dr.lat, dr.lo, dr.hi, dr.speed, dr.limit, dr.leader_gap, dr.stuck, dr.waited, dr.round_until - u, dr.swing, dr.leader_still, dr.asks, dr.to_lane.name if dr.to_lane != null else "-", traffic._edges(dr.road, dr.u)])
	for thing: LaneTraffic.Thing in traffic._things[q.stream]:
		print("    thing at %.1f, %.2f to %.2f, half %.1f, v %.1f, drives %s" % [thing.s - u, thing.lo, thing.hi, thing.half, thing.v, thing.drives])


## Whether those behind find a way round the player where there is one, and how long the queue gets.
func _queue() -> void:
	var car: Car = main.car
	var q := traffic.roads[0]
	var only: Array = range(STOPS.size())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--place="):
			var ends := a.get_slice("=", 1).split("-")
			only = range(int(ends[0]), int(ends[ends.size() - 1]) + 1)
	var sounded := 0
	var minutes := 0.0
	traffic.horns.clear()
	for k: int in only:
		if k >= STOPS.size():
			continue
		var before_it := traffic.honks
		var u: float = STOPS[k][1]
		_clear()
		var at := traffic._place(q, u, STOPS[k][2] if STOPS[k][2] is float else traffic._lane(q, STOPS[k][2], u).at(u))
		main.track_world.streamer.prime(at)
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP), at + Vector3.UP * 0.1))
		car.freeze = true
		traffic.reset()
		var passed := {}
		var before := {}
		var since := {}
		var longest := 0.0
		var who := ""
		var queue: PackedStringArray = []
		var worst := 0
		# Two whole cycles of the lights, so that whatever second it begins at it sees as much green.
		var seconds := 160 if traffic._lights == null else ceili(traffic._lights.cycle * 2.0)
		for tick in 120 * seconds:
			await get_tree().physics_frame
			if tick % 4 != 0:
				continue
			_watch()
			var waiting := 0
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				if not dr.active or dr.d < 0.0 or dr.dir < 0 or not dr.car.visible:
					before.erase(dr)
					since.erase(dr)
					continue
				var on := dr.s > u + 6.0
				if on and before.get(dr, on) == false and dr.s < u + 40.0:
					passed[[dr, tick]] = true
				before[dr] = on
				if on or dr.s < u - 200.0 or dr.speed > 3.0 and not since.has(dr):
					since.erase(dr)
					continue
				if not since.has(dr):
					since[dr] = tick
				waiting += 1
				var time: float = (tick - since[dr]) / 120.0
				if time > longest:
					longest = time
					who = "%s in %s" % [dr.kind["name"], dr.lane.name]
			worst = maxi(worst, waiting)
			if tick % 3600 == 3596:
				queue.append(str(waiting))
				if OS.get_cmdline_user_args().has("--tell"):
					_who_waits(q, u, tick)
					var places: PackedStringArray = []
					for d in traffic.drivers:
						var dr := d as LaneTraffic.LaneDriver
						if dr.dir > 0 and dr.active:
							places.append("%d:%.0f" % [dr.s - u, dr.speed] if dr.d >= 0.0 else "-")
					print("    OUR WAY, metres before the player and speed, - for one not on the road: ", " ".join(places))
		sounded += traffic.honks - before_it
		minutes += seconds / 60.0
		_say(_overlaps.is_empty() and _crashed.is_empty() and _wrong.is_empty() and passed.size() > 5 and longest < (90.0 if traffic._lights == null else 150.0), "standing %s" % STOPS[k][0], "%d went past in %d s, waiting every 30 s: %s, at most %d, the longest %.0f s (%s), crashed %s, %d overlaps%s" % [passed.size(), seconds, " ".join(queue), worst, longest, who, _crashed.values(), _overlaps.size(), _some(_overlaps) + (", the wrong way" + _some(_wrong) if not _wrong.is_empty() else "")])
		if OS.get_cmdline_user_args().has("--tell"):
			print("    CLOSEST, tenths of a metre: ", _by)
	car.freeze = false
	_say(sounded > 0 and sounded < minutes * 15.0, "those behind a standing player use their horns now and then", "%d in %.0f minutes, %s" % [sounded, minutes, traffic.horns])


## The player stands where a road that leaves can be looked along, and at the finish: does anybody vanish before its eyes?
func _ends() -> void:
	var car: Car = main.car
	for case: Array in [["at the finish", 15770.0], ["before the finish", 15560.0], ["at the corner into Kajuhova", 8690.0], ["where Kajuhova is left", 10050.0], ["at the corner into Celovška", 13160.0], ["at the corner by the station", 11380.0], ["where the motorway parts", 5780.0]]:
		_clear()
		var q := traffic.roads[0]
		var u: float = case[1]
		main.track_world.streamer.prime(q.points[int(u)])
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP), q.points[int(u)] + q.right[int(u)] * _kerb(u) + Vector3.UP * 0.1))
		car.freeze = true
		traffic.reset()
		var last := {}
		var seen: PackedStringArray = []
		var nearest := INF
		var gone := 0
		var through := 0
		var wall := traffic._place(q, 15895.0, 0.0) if t.id == "ljubljana" else Vector3.INF
		for tick in 120 * 120:
			await get_tree().physics_frame
			if tick < 360 or tick % 4 != 0:
				continue
			var cam := main.get_viewport().get_camera_3d() as Camera3D
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				var here := dr.car.global_position
				if last.has(dr) and (not dr.car.visible or here.distance_to(last[dr]) > 6.0):
					gone += 1
					var was: Vector3 = last[dr]
					var away := was.distance_to(car.global_position)
					if cam != null and cam.is_position_in_frustum(was) and away < 900.0:
						nearest = minf(nearest, away)
						seen.append("%.0f m" % away)
				if last.has(dr) and dr.dir > 0 and here.distance_to(wall) < 14.0 and (here - wall).dot(q.along[15890]) > 0.0 and (last[dr] - wall).dot(q.along[15890]) <= 0.0:
					through += 1
				if dr.active and dr.d >= 0.0 and dr.car.visible:
					last[dr] = here
				else:
					last.erase(dr)
		_say(through == 0 and nearest > 500.0, "nobody vanishes in view %s" % case[0], "%d gone in all, %d of them in view: %s; %d drove through the wall at the end" % [gone, seen.size(), " ".join(seen), through])
	car.freeze = false


## Somebody stands at the very end of a lane with the player right behind: does it get over into the lane beside it?
func _merge() -> void:
	var car: Car = main.car
	for q in traffic.roads:
		for lane in q.lanes:
			if lane.over_by == INF:
				continue
			_clear()
			var u := maxf(lane.over_by - 22.0, lane.from + 2.0)
			var at := traffic._place(q, u, lane.at(u))
			main.track_world.streamer.prime(at)
			car.freeze = false
			car.reset_to(Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP), at + Vector3.UP * 0.1))
			car.freeze = true
			traffic.reset()
			var dr: LaneTraffic.LaneDriver = null
			var over := -1.0
			for tick in 120 * 90:
				await get_tree().physics_frame
				if tick % 4 == 0 and tick > 240:
					_watch()
				if tick == 239:
					for d in traffic.drivers:
						var o := d as LaneTraffic.LaneDriver
						if dr == null and o.active and o.d >= 0.0 and o.road == q and absf(o.s - u) > 150.0 and not o.car.crashed:
							dr = o
					if dr != null:
						dr.lane = lane
						dr.u = lane.over_by - dr.half - 0.5
						dr.speed = 0.0
						dr.off = 0.0
						dr.lat = lane.at(dr.u)
						dr.to_lane = null
						dr.round_until = -1.0
						traffic._note(dr)
				if dr != null and over < 0.0 and dr.lane != lane and absf(dr.off) < 1.0:
					over = tick / 120.0 - 2.0
			_say(dr != null and over >= 0.0 and over < 60.0 and _crashed.is_empty(), "end of lane %s of %s, %.0f m" % [lane.name, q.name, lane.to], "over into the next after %.0f s, crashed %s, %d overlaps%s" % [over, _crashed.values(), _overlaps.size(), _some(_overlaps)])
	car.freeze = false


## One turns back into its lane from a standstill with another standing close beside its tail, which swings out at that.
func _tail() -> void:
	var car: Car = main.car
	var q := traffic.roads[0]
	var from := traffic._lane(q, "G", 6073.8)
	var to := traffic._lane(q, "H", 6074.4)
	for space: float in [0.3, 0.5, 0.64, 0.9]:
		_clear()
		var at := traffic._place(q, 6020.0, from.at(6020.0))
		main.track_world.streamer.prime(at)
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[6020], Vector3.UP), at + Vector3.UP * 0.1))
		car.freeze = true
		traffic.amount = 2
		traffic.reset()
		var turns: LaneTraffic.LaneDriver = null
		var stands: LaneTraffic.LaneDriver = null
		var over := -1.0
		for tick in 120 * 90:
			await get_tree().physics_frame
			traffic._join()
			if tick == 239:
				for d in traffic.drivers:
					var o := d as LaneTraffic.LaneDriver
					if not o.active or o.d < 0.0 or o.road != q or o.car.crashed or o.half > LaneTraffic.LONG or absf(o.u - 6074.0) < 60.0:
						continue
					if turns == null and o.half > 2.2:
						turns = o
					elif stands == null:
						stands = o
				if turns == null or stands == null:
					break
				turns.lane = to
				turns.u = 6074.4
				turns.lat = from.at(6073.8) - (turns.wide + stands.wide) * 0.5 - space
				turns.off = turns.lat - to.at(turns.u)
				turns.pulls = true
				turns.slide = 0.0
			if tick < 239:
				continue
			if tick == 239:
				turns.speed = 0.0
				turns.to_lane = null
				turns.round_until = -1.0
				traffic._note(turns)
			if over < 0.0:
				stands.lane = from
				stands.u = 6073.8
				stands.off = 0.0
				stands.lat = from.at(stands.u)
				stands.speed = 0.0
				stands.slide = 0.0
				stands.to_lane = null
				stands.round_until = -1.0
				traffic._note(stands)
				if tick > 250:
					_watch()
				if absf(turns.off) < 0.3:
					over = (tick - 239) / 120.0
					break
		_say(turns != null and stands != null and over > 0.0 and _overlaps.is_empty(), "turning out with another %.2f m beside it" % space, "in its lane after %.1f s, %d overlaps%s" % [over, _overlaps.size(), _some(_overlaps)])
	car.freeze = false


## What the traffic lights promise: no two whose ways meet have green together, over the whole cycle, and every light along
## the drive shows every colour. Then the drive itself at each setting, slowly enough to see each light through a cycle
## (`--setting=2`: only that one; `--from=9000 --to=11000`: only that far): who passes a light on red, who stops where one
## must not, how long the longest stand is, whether a line at a red light leaves the player a way past it.
func _lights() -> void:
	var things := StreetThings.instance
	if (things == null or things.signals.is_empty()) and OS.get_cmdline_user_args().has("--no-things"):
		print("  [--] there are traffic lights: not looked at, they are left out with --no-things")
		return
	if things == null or things.signals.is_empty():
		_say(false, "there are traffic lights", "none")
		return
	var both: PackedStringArray = []
	var second := 0.0
	while second < things.cycle:
		for pair: Array in things.meets[0]:
			if things.colour_at(things.signals, pair[0], second) in ["green", "amber"] and things.colour_at(things.signals, pair[1], second) in ["green", "amber"]:
				both.append("lights %d and %d at %.1f s" % [pair[0], pair[1], second])
		for pair: Array in things.meets[1]:
			if things.colour_at(things.walks, pair[0], second) == "green" and things.colour_at(things.signals, pair[1], second) in ["green", "amber"]:
				both.append("crossing %d and light %d at %.1f s" % [pair[0], pair[1], second])
		second += 0.1
	_say(both.is_empty() and things.meets[0].size() > 50 and things.meets[1].size() > 100, "nobody has green against somebody else's green or amber", "%d pairs of lights and %d of a crossing and a light over %.0f s, %d times together%s" % [things.meets[0].size(), things.meets[1].size(), things.cycle, both.size(), _some(both)])
	# Held at a second of the cycle, a junction stays there for the traffic as for the lamps.
	things.turn = Vector2(things.signals[7], things.signals[5] + 1.0)
	var held := things.colour_of(0)
	things.turn.y = things.signals[5] - 5.0
	_say(held == "green" and things.colour_of(0) == "red", "a junction can be held", "%s, %s" % [held, things.colour_of(0)])
	things.turn = Vector2(-1.0, 0.0)
	var only := -1
	var from := 5500.0
	var to := t.finish_dist
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--setting="):
			only = int(a.get_slice("=", 1))
		if a.begins_with("--from="):
			from = float(a.get_slice("=", 1))
		if a.begins_with("--to="):
			to = float(a.get_slice("=", 1))
	for setting in traffic.amounts.size():
		if only < 0 or setting == only:
			await _past_lights(things, setting, from, to)
	traffic.amount = traffic.amounts.size() - 1


func _past_lights(things: StreetThings, setting: int, from: float, to: float) -> void:
	const SPEED := 10.0
	var car: Car = main.car
	_clear()
	car.freeze = true
	traffic.amount = setting
	traffic.enabled = true
	var d := from
	car.global_position = t.frame_at(d, 0.0).origin
	traffic.reset()
	var lights := {}                # those along the drive: number -> metre
	for lane in traffic.roads[0].lanes:
		for stop: Array in lane.stops:
			if stop[0] > from + 450.0 and stop[0] < (to - 450.0 if to < t.finish_dist else to):
				lights[stop[1]] = stop[0]
	var colours := {}
	var before := {}
	var stood := {}
	var passed := 0
	var red: PackedStringArray = []
	var blocks := {}
	var late: PackedStringArray = []        # who drove through just as it turned red, on purpose
	var too_late := 0
	traffic.horns.clear()
	var turned := {}
	var nearing := {}               # what each did on its way to a light, for whoever passes it on red
	var longest := 0.0
	var who := ""
	var lines := 0
	var narrow := 0
	var where := {}
	var tick := 0
	# The last lights before the finish are not near for a whole cycle on the way: the player waits at the end until they have been.
	var wait := 0.0
	for k: int in lights:
		wait = maxf(wait, things.cycle + 1.0 - (450.0 + minf(450.0, to - float(lights[k]))) / SPEED)
	wait = wait if to >= t.finish_dist else 0.0
	while d < to or wait > 0.0:
		if d < to:
			d += SPEED / 120.0
		else:
			wait -= 1.0 / 120.0
		var xf := t.frame_at(d, 0.0)
		car.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 25.0)
		car.linear_velocity = -xf.basis.z * (SPEED if d < to else 0.0)
		await get_tree().physics_frame
		tick += 1
		if tick % 4 != 0:
			continue
		_watch()
		if tick % 60 == 0:
			for k: int in lights:
				if absf(float(lights[k]) - d) < 450.0:
					(colours.get_or_add(k, {}) as Dictionary)[things.colour_of(k)] = true
		for one in traffic.drivers:
			var dr := one as LaneTraffic.LaneDriver
			if not dr.active or dr.d < 0.0 or dr.car.crashed or not dr.car.visible:
				before.erase(dr)
				stood.erase(dr)
				continue
			stood[dr] = float(stood.get(dr, 0.0)) + 4.0 / 120.0 if dr.speed < 0.1 else 0.0
			if stood[dr] > longest:
				longest = stood[dr]
				who = "%s in %s %s %.0f m" % [dr.kind["name"], dr.road.name, dr.lane.name, dr.u]
			if stood[dr] > 4.0:
				for part: Array in dr.lane.clear:
					if dr.u + dr.half - 0.7 > float(part[0]) and dr.u - dr.half + 0.5 < float(part[1]):
						var spot := "%s %s %s %.0f m (%.0f to %.0f)" % [dr.kind["name"], dr.road.name, dr.lane.name, dr.u, part[0], part[1]]
						if not blocks.has(spot):
							print("    stands there: %s, gap %.1f, still %s, limit %.1f, red %s, wants %.1f, asks %.1f, for %s, changed lanes %.0f s ago, player at %.0f m" % [spot, dr.leader_gap, dr.leader_still, dr.limit, dr.red, dr.want, dr.asks, dr.to_lane.name if dr.to_lane != null else "-", (tick - int(turned.get(dr, [null, 0])[1])) / 120.0, d])
						blocks[spot] = snappedf(stood[dr], 0.1)
			var was: Array = before.get(dr, [])
			if not was.is_empty() and was[1] != dr.lane:
				turned[dr] = [dr.lane, tick]
			for stop: Array in dr.lane.stops:
				if not was.is_empty() and was[1] == dr.lane and was[0] <= stop[0] and dr.u + dr.half > stop[0] and dr.u + dr.half - was[0] < 4.0:
					passed += 1
					if was[2] == int(stop[1]) and things.colour_of(stop[1]) == "red":
						var since := fposmod(traffic._second(stop[1]) - things.signals[stop[1] * 8 + 5], things.cycle) - things.signals[stop[1] * 8 + 6] - StreetThings.AMBER
						late.append("%s %.0f m, %.1f s, %.0f m/s" % [dr.road.name, stop[0], since, dr.speed])
						too_late += int(since > 2.0)
					elif things.colour_of(stop[1]).begins_with("red"):
						print("    on red: ", dr.kind["name"], "\n      ", "\n      ".join(PackedStringArray(nearing.get(dr, []))))
						red.append("%s %s %s %.0f m, %.0f m/s, %.0f m from the player" % [dr.kind["name"], dr.road.name, dr.lane.name, stop[0], dr.speed, dr.car.global_position.distance_to(car.global_position)])
			before[dr] = [dr.u + dr.half, dr.lane, dr.late]
			for stop: Array in dr.lane.stops:
				var way: float = stop[0] - dr.u - dr.half
				if way > -5.0 and way < 70.0 and tick % 12 == 0:
					nearing[dr] = (nearing.get(dr, []) as Array).slice(-14) + ["%.0f m before %d %s at %.1f, limit %.1f, eases %.1f, light %d, red %s, %.0f s in lane, still %s round %.0f" % [way, stop[1], things.colour_of(stop[1]), dr.speed, dr.limit, dr.ease, dr.light, dr.red, (tick - int(turned.get(dr, [null, 0])[1])) / 120.0, dr.leader_still, dr.round_until]]
		# The way past a line that waits: at every metre of it a gap as wide as a car, on the player's side of the road.
		if tick % 120 == 0:
			for stop_at: Array in _double_stops():
				if stop_at[0] < d + 40.0 or stop_at[0] > d + 400.0 or things.colour_of(stop_at[1]) == "green":
					continue
				var cars: Array = []
				var last: float = stop_at[0]
				for one in traffic.drivers:
					var dr := one as LaneTraffic.LaneDriver
					if dr.active and dr.d >= 0.0 and dr.road.number == 0 and dr.speed < 0.5 and dr.u < stop_at[0] and dr.u > float(stop_at[0]) - 150.0:
						cars.append(dr)
						last = minf(last, dr.u - dr.half)
				if cars.is_empty():
					continue
				lines += 1
				var tight := false
				var u: float = stop_at[0]
				while u > last:
					var e := _own_side(u)
					var at := e.x
					var gap := 0.0
					cars.sort_custom(func(a: LaneTraffic.LaneDriver, b: LaneTraffic.LaneDriver) -> bool: return a.lat < b.lat)
					for dr: LaneTraffic.LaneDriver in cars:
						if absf(dr.u - u) < dr.half:
							gap = maxf(gap, dr.lat - dr.wide * 0.5 - at)
							at = maxf(at, dr.lat + dr.wide * 0.5)
					gap = maxf(gap, e.y - at)
					tight = tight or gap < 2.2
					u -= 2.0
				if tight:
					narrow += 1
					where[int(stop_at[0])] = int(where.get(int(stop_at[0]), 0)) + 1
	var dull: PackedStringArray = []
	for k: int in lights:
		if (colours.get(k, {}) as Dictionary).size() < 4:
			dull.append("%.0f m %s" % [lights[k], (colours.get(k, {}) as Dictionary).keys()])
	var what := "setting %d, %.0f to %.0f m" % [setting, from, to]
	_say(dull.is_empty() and lights.size() > 0, "every light of the drive shows all its colours near the player, " + what, "%d lights%s" % [lights.size(), _some(dull)])
	_say(red.is_empty() and passed > 10, "nobody passes a light on red, " + what, "%d passed a light, %d on red%s" % [passed, red.size(), _some(red)])
	_say(too_late == 0 and late.size() <= passed * 0.06, "hardly anybody drives through just as it turns red, " + what, "%d of %d%s" % [late.size(), passed, _some(late)])
	print("  horns: %s" % traffic.horns)
	_say(_overlaps.is_empty() and _crashed.is_empty() and _wrong.is_empty() and _nearest > 175.0, "nobody is inside another, crashes or appears close by, " + what, "%d overlaps%s; crashed %s; the wrong way %s; nearest put down %.0f m" % [_overlaps.size(), _some(_overlaps), _crashed.values(), _wrong.slice(0, 5), _nearest])
	_say(longest < 95.0, "nobody is stuck, " + what, "longest stand %.0f s (%s)" % [longest, who])
	# A light can turn red on somebody whose leader hesitated: one in a hundred may be caught like that (three where few pass), nobody for long.
	_say(blocks.size() <= maxi(passed / 100, 3) and (blocks.is_empty() or blocks.values().max() < 60.0), "hardly anybody stands in a junction, on a crossing or on tracks, " + what, "%d of %d%s" % [blocks.size(), passed, ": " + str(blocks).left(500) if not blocks.is_empty() else ""])
	# One such line in the whole drive, looked at once a second while it waits, is no fault.
	_say(lines == 0 or narrow <= maxf(lines * 0.1, 10.0), "a line at a red light leaves the player a way past, " + what, "%d looks at lines on two lanes or more, %d without a way %s" % [lines, narrow, where])
	print("  setting %d: %.1f cars within 400 m on average, at least %d" % [setting, _seen / _looks, _least_seen])
	car.freeze = false


## The lights of the drive where more than one of its lanes stops: [metre, light].
func _double_stops() -> Array:
	var out: Array = []
	for lane in traffic.roads[0].lanes:
		for stop: Array in lane.stops:
			if stop[2] == lane:
				out.append([stop[0], stop[1]])
	return out


## From where to where the road belongs to the player's direction at a metre, pockets for turning among it.
func _own_side(u: float) -> Vector2:
	var out := Vector2(INF, -INF)
	for lane in traffic.roads[0].lanes:
		if u > lane.from + 6.0 and u < lane.to + 6.0:
			out = Vector2(minf(out.x, lane.at(u) - lane.wide * 0.5), maxf(out.y, lane.at(u) + lane.wide * 0.5))
	var w := t.width_at(t.index_at(u)) * 0.5
	return Vector2(maxf(out.x, -w), w)


## Beside the lanes, so that nobody has to wait.
func _kerb(u: float) -> float:
	return t.width_at(t.index_at(u)) * 0.5 + 1.5


## Wrecks across the lanes: a queue behind them, and nobody drives into it.
func _wreck() -> void:
	var car: Car = main.car
	var def: CarDefinition = KnockableCar.named("saloon")["def"]
	var cases: Array = [["all lanes of the bypass", 4000.0, [-3.6, 0.6, 4.6]], ["one lane of the bypass", 4000.0, [4.2]], ["one lane of Celovška", 14000.0, [2.0]], ["the lane of Šmartinska", 10800.0, [1.5]]]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--place="):
			cases = cases.slice(int(a.get_slice("=", 1)), int(a.get_slice("=", 1)) + 1)
	for case: Array in cases:
		_clear()
		var q := traffic.roads[0]
		var u: float = case[1]
		main.track_world.streamer.prime(q.points[int(u)])
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[int(u) + 60], Vector3.UP), q.points[int(u) + 60] + q.right[int(u) + 60] * 20.0 + Vector3.UP * 5.0))
		car.freeze = true
		traffic.reset()
		var wrecks: Array[KnockableCar] = []
		for lat: float in case[2]:
			var b := KnockableCar.create(def, Color(0.3, 0.3, 0.3), false)
			main.add_child(b)
			b.global_transform = Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP).rotated(Vector3.UP, 0.7), traffic._place(q, u, lat))
			b.crashed = true
			wrecks.append(b)
		var hit := {}
		var passed := {}
		var queue := 0
		for tick in 120 * 120:
			await get_tree().physics_frame
			if tick % 4 != 0:
				continue
			_watch()
			var waiting := 0
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				if not dr.active or dr.d < 0.0 or dr.dir < 0 or not dr.car.visible:
					continue
				if dr.speed < 0.3 and dr.s < u:
					waiting += 1
				if dr.s > u + 8.0 and dr.s < u + 20.0 and dr.road == q:
					passed[dr] = true
				for b in wrecks:
					if Traffic._touch(dr.car.global_position, -dr.car.global_basis.z, dr.car.def.collision_size, b.global_transform, Vector3.ZERO, def.collision_size, -0.02):
						hit[dr] = "%s %d m, %.1f" % [dr.kind["name"], dr.u, dr.lat]
			queue = maxi(queue, waiting)
			if tick % 1200 == 0 and OS.get_cmdline_user_args().has("--tell"):
				for d in traffic.drivers:
					var dr := d as LaneTraffic.LaneDriver
					if dr.dir > 0 and dr.active and dr.d >= 0.0 and absf(dr.s - u) < 60.0:
						print("    %d s: %s %s %.1f m, %.2f right (%.2f to %.2f), %.1f m/s, limit %.1f, gap %.1f, stuck %.1f, waited %.1f, round %.1f at %.2f, still %s, edges %s" % [tick / 120, dr.kind["name"], dr.lane.name, dr.s, dr.lat, dr.lo, dr.hi, dr.speed, dr.limit, dr.leader_gap, dr.stuck, dr.waited, dr.round_until, dr.swing, dr.leader_still, traffic._edges(dr.road, dr.u)])
				for thing: LaneTraffic.Thing in traffic._things[0]:
					print("    thing at %.1f, %.2f to %.2f, half %.1f, v %.1f" % [thing.s, thing.lo, thing.hi, thing.half, thing.v])
		var whole := (case[2] as Array).size() > 1
		_say(hit.is_empty() and _overlaps.is_empty() and _crashed.is_empty() and (queue > 0 if whole else passed.size() > 0), "wrecks on %s" % case[0], "%d went past, at most %d waited, touched %s, crashed %s, %d overlaps%s" % [passed.size(), queue, hit.values(), _crashed.values(), _overlaps.size(), _some(_overlaps)])
		for b in wrecks:
			b.queue_free()
		await get_tree().physics_frame
	car.freeze = false


## Something stands in Zaloška where a raised strip parts the two directions: they pass it in the other lane of their own
## side, or wait, and nobody drives over the strip. Without a strip in the track's data one is made up for the test.
func _strip() -> void:
	var car: Car = main.car
	var q := traffic.roads[0]
	var other := traffic.roads[1]
	var had: Array = traffic._strip
	if had[0].is_empty():
		print("  the track has no strip yet: one from 6200 to 8600 m for the test, open for 40 m at each junction")
		traffic._keep_apart([[6200, 6580], [6690, 7010], [7100, 7440], [7520, 7870], [7950, 8300], [8380, 8600]])
	var def: CarDefinition = KnockableCar.named("saloon")["def"]
	var u: float = (traffic._strip[0][0][0] + traffic._strip[0][0][1]) * 0.5
	for part: Array in traffic._strip[0]:
		if part[0] < 7300.0 and part[1] > 7200.0:
			u = (part[0] + part[1]) * 0.5
	var o := traffic._opposite(u)
	for case: Array in [["one lane of ours", q, u, ["G"], true], ["the other lane of ours", q, u, ["H"], true], ["both lanes of ours", q, u, ["G", "H"], false], ["one lane of the opposite way", other, o, ["U", "V"], true]]:
		_clear()
		var road: LaneTraffic.Road = case[1]
		var at: float = case[2]
		main.track_world.streamer.prime(q.points[int(u)])
		car.freeze = false
		car.reset_to(Transform3D(Basis.looking_at(q.along[int(u)], Vector3.UP), q.points[int(u)] + q.right[int(u)] * 20.0 + Vector3.UP * 5.0))
		car.freeze = true
		traffic.reset()
		var wrecks: Array[KnockableCar] = []
		var lanes: Array = road.lanes.filter(func(l: LaneTraffic.Lane) -> bool: return l.usable and at > l.from and at < l.to and l.name in case[3])
		if not whole_lanes(case):
			lanes = lanes.slice(0, 1)
		for lane: LaneTraffic.Lane in lanes:
			var b := KnockableCar.create(def, Color(0.3, 0.3, 0.3), false)
			main.add_child(b)
			b.global_transform = Transform3D(Basis.looking_at(road.along[int(at)], Vector3.UP).rotated(Vector3.UP, 0.3), traffic._place(road, at, lane.at(at)))
			b.crashed = true
			wrecks.append(b)
		var over := {}
		var passed := {}
		var least := INF
		for tick in 120 * 150:
			await get_tree().physics_frame
			if tick % 4 != 0:
				continue
			_watch()
			for d in traffic.drivers:
				var dr := d as LaneTraffic.LaneDriver
				if not dr.active or dr.d < 0.0 or not dr.car.visible or dr.car.crashed or dr.road.number > 1:
					continue
				if traffic._strip_between(dr.road, dr.u, dr.u):
					var room := dr.lat - dr.wide * 0.5 - (traffic._edges(dr.road, dr.u).z + 0.3)
					least = minf(least, room)
					if room < -0.35:
						over[dr] = "%s %s %d m by %.2f m" % [dr.kind["name"], dr.road.name, dr.u, -room]
				if dr.road == road and dr.u > at + 8.0 and dr.u < at + 25.0:
					passed[dr] = true
		var open: bool = case[4]       # with both lanes shut whoever has waited may go round over the kerb, or nobody gets past
		_say(over.is_empty() and _overlaps.is_empty() and _crashed.is_empty() and lanes.size() > 0 and (passed.size() > 0 or not open), "nobody drives over the strip in Zaloška, something in %s" % case[0], "%d went past, over the strip %s, nearest to it %.2f m from the edge of the lane, crashed %s, %d overlaps%s" % [passed.size(), over.values(), least, _crashed.values(), _overlaps.size(), _some(_overlaps)])
		for b in wrecks:
			b.queue_free()
		await get_tree().physics_frame
	traffic._strip = had
	car.freeze = false


func whole_lanes(case: Array) -> bool:
	return not case[4]


func _map(path: String) -> void:
	var car: Car = main.car
	var out: Array = []
	for place: float in [700.0, 1420.0, 5760.0, 6080.0, 7530.0, 8700.0, 9850.0, 11370.0, 13180.0, 14600.0]:
		car.freeze = true
		var xf := t.frame_at(place - 110.0, 0.0)          # they start ahead of the player
		var there := t.points[t.index_at(place)]
		car.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 25.0)
		traffic._near_first = true
		traffic.reset()
		for look in 12:
			for tick in 120 * (2 if look == 0 else 1):
				await get_tree().physics_frame
			var cars: Array = []
			for q in traffic.drivers:
				var dr := q as LaneTraffic.LaneDriver
				if dr.active and dr.d >= 0.0 and dr.car.visible:
					var p := dr.car.global_position
					var f := -dr.car.global_basis.z
					cars.append([p.x, p.z, f.x, f.z, dr.half * 2.0, dr.wide, dr.dir, dr.speed])
			out.append({"at": place, "x": there.x, "z": there.z, "cars": cars})
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(out))


## Whether the ground is where the lanes have the wheels, every 10 m of every lane. Only when asked for (--part=ground).
func _ground() -> void:
	main.car.freeze = true
	traffic.enabled = false
	var space: PhysicsDirectSpaceState3D = main.car.get_world_3d().direct_space_state
	for q: LaneTraffic.Road in traffic.roads:
		var looks := 0
		var none := 0
		var off := 0
		var worst := 0.0
		var said: Array = []
		var blocked := 0
		var solid: Array = []
		var end := int(q.last()) - (20 if q == traffic.roads[0] else 0)      # the drive's last metres hold the wall that ends it
		for start in range(0, end, 80):
			var middle: Vector3 = q.points[mini(start + 40, q.points.size() - 1)]
			main.car.global_position = middle + Vector3.UP * 12.0         # the ground is there where the car is
			main.track_world.streamer.prime(middle)
			for wait in 5:
				await get_tree().physics_frame
			for u in range(start, mini(start + 80, end), 10):
				for lane in q.lanes:
					if not lane.usable or u < lane.from or u > lane.to:
						continue
					var at := traffic._place(q, u, lane.at(u))
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 3.0, Breakables.GROUND))
					looks += 1
					# And whether something stands in the lane: a wall, a kerb, a post.
					var ask := PhysicsShapeQueryParameters3D.new()
					var box := BoxShape3D.new()
					box.size = Vector3(1.7, 0.9, 10.0)
					ask.shape = box
					ask.transform = Transform3D(Basis.looking_at(q.along[u], Vector3.UP), at + Vector3.UP * 0.85)
					for there: Dictionary in space.intersect_shape(ask, 4):
						var what: Node = there["collider"]
						if what is Car or what is KnockableCar or what.is_in_group("tunnel_end"):
							continue
						blocked += 1
						var sight := "%s %d m %s" % [lane.name, u, what.get_path().get_concatenated_names().right(50)]
						if solid.size() < 25 and sight not in solid:
							solid.append(sight)
					if hit.is_empty():
						none += 1
						if none < 4:
							said.append("%s %d m none" % [lane.name, u])
						continue
					var high: float = hit["position"].y - at.y
					worst = maxf(worst, absf(high))
					if absf(high) > 0.3:
						off += 1
						if said.size() < 40 and off % 4 == 1:
							said.append("%s %d m %+.2f" % [lane.name, u, high])
		_say(blocked == 0, "nothing stands in the lanes of %s" % q.name, "%d %s" % [blocked, solid])
		_say(none == 0 and off == 0, "the ground under the lanes of %s" % q.name, "%d looks, %d without ground, %d more than 30 cm off, at most %.2f m %s" % [looks, none, off, worst, said])


## How far to the side of the lanes' middle something solid stands at the height of a guard rail. Only when asked for (--part=sides).
func _sides() -> void:
	main.car.freeze = true
	traffic.enabled = false
	var space: PhysicsDirectSpaceState3D = main.car.get_world_3d().direct_space_state
	# Parked cars are only drawn far from the player: those are looked up.
	for things in main.find_children("*", "StreetThings", true, false):
		for k in things.car_spots.size() / 11:
			var spot := Vector3(things.car_spots[k * 11], things.car_spots[k * 11 + 1], things.car_spots[k * 11 + 2])
			for q: LaneTraffic.Road in traffic.roads:
				var u := traffic._metre(q, spot, -1.0)
				if q.points[int(u)].distance_to(spot) > 12.0:
					continue
				for lane in q.lanes:
					if lane.usable and u > lane.from and u < lane.to and absf(traffic._lateral(q, u, spot) - lane.at(u)) < 2.0:
						print("  SIDE parked car in %s %s %.0f m, %.1f m from its middle" % [q.name, lane.name, u, absf(traffic._lateral(q, u, spot) - lane.at(u))])
	for q: LaneTraffic.Road in traffic.roads:
		var runs := {}
		for start in range(0, int(q.last()) - 20, 80):
			var middle: Vector3 = q.points[mini(start + 40, q.points.size() - 1)]
			main.car.global_position = middle + Vector3.UP * 12.0
			main.track_world.streamer.prime(middle)
			for wait in 5:
				await get_tree().physics_frame
			for u in range(start, mini(start + 80, int(q.last()) - 20), 3):
				for lane in q.lanes:
					if u < lane.from or u > lane.to:
						continue
					var at := traffic._place(q, u, lane.at(u))
					for side: float in [-1.0, 1.0]:
						var least := INF
						var what := ""
						for high: float in [0.35, 0.65, 1.0]:         # where the road leans, a level ray meets the asphalt: not counted
							var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * high, at + Vector3.UP * high + q.right[u] * side * 3.0))
							if not hit.is_empty() and (hit["normal"] as Vector3).y < 0.5 and not (hit["collider"] is Car or hit["collider"] is KnockableCar) and hit["position"].distance_to(at + Vector3.UP * high) < least:
								least = hit["position"].distance_to(at + Vector3.UP * high)
								what = String((hit["collider"] as Node).name)
						if least < 1.5:
							var key := "%s %s %s" % [lane.name, "left" if side < 0.0 else "right", what]
							var list: Array = runs.get_or_add(key, [])
							if not list.is_empty() and u - list[-1][1] < 12:
								list[-1][1] = u
								list[-1][2] = minf(list[-1][2], least)
							else:
								list.append([u, u, least])
		for key: String in runs:
			for run: Array in runs[key]:
				print("  SIDE %s: %s, %d to %d m, %.2f m" % [q.name, key, run[0], run[1], run[2]])


## Who is on the road within 300 m of the player at each setting, looked at twice a second over the whole drive at a
## racer's pace. Only when asked for (--part=count).
func _count() -> void:
	var car: Car = main.car
	for setting in traffic.amounts.size():
		car.freeze = true
		traffic.amount = setting
		traffic.reset()
		var kinds := {}
		var lost := {}
		var looks := 0
		var most := 0
		var on_road := 0
		var d := 130.0
		var tick := 0
		while d < t.finish_dist:
			d += 25.0 / 120.0
			var xf := t.frame_at(d, 0.0)
			car.global_transform = Transform3D(xf.basis, xf.origin + Vector3.UP * 25.0)
			car.linear_velocity = -xf.basis.z * 25.0
			await get_tree().physics_frame
			tick += 1
			if tick % 60 != 0 or d < 400.0:
				continue
			looks += 1
			var here := 0
			for one in traffic.drivers:
				if one.active and one.d >= 0.0 and one.car.visible:
					on_road += 1
					var away: float = one.car.global_position.distance_to(xf.origin)
					if not traffic._belongs(one, one.road, one.u) and (one.dir > 0 or away > 120.0) and not traffic._in_view(one.car.global_position):
						lost["%s at %s %d m" % [one.kind["name"], one.road.name, one.u]] = true
					if traffic._within.has(one.kind["name"]) and d < traffic._within[one.kind["name"]][0][0] - 950.0:
						lost["%s at %s %d m" % [one.kind["name"], one.road.name, one.u]] = true
					if one.car.global_position.distance_to(xf.origin) < 300.0:
						here += 1
						kinds[one.kind["name"]] = kinds.get(one.kind["name"], 0) + 1
			most = maxi(most, here)
		var said: PackedStringArray = []
		var all := 0
		for kind: String in kinds:
			all += kinds[kind]
			said.append("%s %.1f" % [kind, kinds[kind] / float(looks)])
		print("LANE TRAFFIC COUNT, setting %d: %.1f within 300 m, at most %d, %.1f on the road altogether; %s" % [setting, all / float(looks), most, on_road / float(looks), ", ".join(said)])
		if not traffic._within.is_empty():
			_say(lost.is_empty(), "those who keep to a part of the drive stay there", "%d %s" % [lost.size(), lost.keys().slice(0, 6)])
	car.freeze = false


## What a step of the traffic costs through the city, and which part of it. Only when asked for (--part=cost).
func _cost() -> void:
	var old := traffic
	old.enabled = false
	old.set_physics_process(false)
	var one: LaneTraffic = load("res://tests/lane_cost.gd").new() if OS.get_cmdline_user_args().has("--tell") else LaneTraffic.new()
	main.add_child(one)
	one.amount = 2
	one.setup(t, main.car, main.track_world.sky)
	one.set_physics_process(false)
	main.car.freeze = true
	var all := 0
	var steps := 0
	var took := PackedInt32Array()
	var here := 0                # of it what stays on the main core
	var worst: Array = []
	for part: Array in [[7300.0, 8400.0], [10600.0, 11700.0], [13400.0, 14400.0]]:
		one.reset()
		main.car.global_transform = t.frame_at(part[0], 1.0)
		for k in 4:         # all are put on the road in the first steps: not counted
			await get_tree().physics_frame
			one._feel()
			one._think(1.0 / 120.0)
			one._act()
		var u: float = part[0]
		while u < part[1]:
			u += 16.0 / 120.0
			main.car.global_transform = t.frame_at(u, 1.0)
			main.car.linear_velocity = -main.car.global_basis.z * 16.0
			await get_tree().physics_frame
			var had: Dictionary = one.get("spent").duplicate() if one.get("spent") != null else {}
			var from := Time.get_ticks_usec()
			one._feel()
			var then := Time.get_ticks_usec()
			one._think(1.0 / 120.0)
			var back := Time.get_ticks_usec()
			one._act()
			took.append(Time.get_ticks_usec() - from)
			here += took[-1] - (back - then)
			all += took[-1]
			steps += 1
			if one.get("spent") != null and took[-1] > 900:
				var line := {}
				for what: String in one.get("spent"):
					var more: int = one.get("spent")[what] - had.get(what, 0)
					if more > 20 or what in ["drives", "rolls"]:
						line[what.strip_edges()] = more
				line["live"] = one.drivers.filter(func(d: LaneTraffic.LaneDriver) -> bool: return d.car.live).size()
				line["round"] = one.drivers.filter(func(d: LaneTraffic.LaneDriver) -> bool: return d.round_until >= 0.0 or d.over).size()
				worst.append("%5d us at %.0f m, step %d: %s" % [took[-1], u, one._tick % 2, line])
	if not worst.is_empty():
		print("  %d steps over 0.9 ms" % worst.size())
		for k in range(0, worst.size(), maxi(worst.size() / 40, 1)):
			print("  ", worst[k])
	print("  of it on the main core: %.3f ms a step" % (here / 1000.0 / maxi(steps, 1)))
	took.sort()
	print("LANE TRAFFIC COST: %.3f ms a step, the middle one %.3f, one in a hundred over %.3f, %.3f at most, %d of %d over 1.5" % [all / 1000.0 / steps, took[steps / 2] / 1000.0, took[steps * 99 / 100] / 1000.0, took[-1] / 1000.0, Array(took).filter(func(us: int) -> bool: return us > 1500).size(), steps])
	if one.get("spent") != null:
		for what: String in one.get("spent"):
			print("  %s: %.4f %s" % [what, one.get("spent")[what] / float(steps) / (1.0 if what in ["drives", "rolls"] else 1000.0), "a step" if what in ["drives", "rolls"] else "ms a step"])


## A fingerprint of where every car is in every step, among real bodies, a wreck and people standing in the way. Run it with and
## without --one-core: the lines have to be the same. Only when asked for (--part=same).
func _same() -> void:
	var car: Car = main.car
	car.freeze = true
	traffic.amount = 2
	traffic.enabled = true
	traffic.reset()
	var print_of := 0
	var tick := 0
	for part: Array in [[900.0, 2100.0, 25.0], [7300.0, 8500.0, 12.0], [10600.0, 11700.0, 12.0], [13300.0, 14500.0, 9.0]]:
		var d: float = part[0]
		while d < part[1]:
			d += float(part[2]) / 120.0 if tick % 2400 > 1000 else 0.0         # stands now and then, in everybody's way
			var xf := t.frame_at(d, 0.4)
			car.global_transform = xf
			car.linear_velocity = -xf.basis.z * (float(part[2]) if tick % 2400 > 1000 else 0.0)
			await get_tree().physics_frame
			tick += 1
			var now := PackedVector3Array()
			for one in traffic.drivers:
				now.append(one.car.global_position)
				now.append(one.car.cruise)
				now.append(one.car.global_basis.z)
			print_of = hash([print_of, now])
			if tick % 1200 == 0:
				print("SAME %d s at %.0f m: %d" % [tick / 120, d, print_of])
	print("SAME other cores: %s, %d crashed on the way" % [LaneTraffic.other_cores, KnockableCar.all.filter(func(c: KnockableCar) -> bool: return c.crashed).size()])


func _run() -> void:
	t = main.track_world.track
	traffic = main.traffic
	traffic.amount = 2
	traffic._near_first = false      # with --traffic-near all start just ahead of the player, and nobody could come from behind and pass
	main.controls.scripted = true
	main.controls.handbrake = true
	var parts := PackedStringArray(["long", "fast", "stand", "wreck", "queue", "ends", "merge", "lights", "strip"])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			traffic._rng.seed = int(a.get_slice("=", 1))
			if StreetThings.instance != null:
				StreetThings.instance.clock = fposmod(int(a.get_slice("=", 1)) * 37.0, maxf(StreetThings.instance.cycle, 1.0))
		if a.begins_with("--map="):
			await _map(a.get_slice("=", 1))
			get_tree().quit()
			return
		if a.begins_with("--part="):
			parts = a.get_slice("=", 1).split(",")
	# The checks look at the drivers between two steps, when another core might still be at work on them. That it makes no
	# difference who does the work is what "same" is for.
	if "same" in parts:
		await _same()
	LaneTraffic.other_cores = false
	if "stand" in parts:
		await _stand()
	if "wreck" in parts:
		await _wreck()
	if "strip" in parts and t.id == "ljubljana":
		await _strip()
	if "queue" in parts:
		await _queue()
	if "fast" in parts:
		await _fast()
	if "long" in parts:
		await _long()
	if "ends" in parts:
		await _ends()
	if "merge" in parts:
		await _merge()
	if "merge" in parts and t.id == "ljubljana":
		await _tail()
	if "tail" in parts and "merge" not in parts:
		await _tail()
	if "count" in parts:
		await _count()
	if "lights" in parts:
		await _lights()
	if "cost" in parts:
		await _cost()
	if "sides" in parts:
		await _sides()
	if "ground" in parts:
		await _ground()
	print("LANE TRAFFIC TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
