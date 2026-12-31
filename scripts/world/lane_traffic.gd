class_name LaneTraffic
extends Traffic
## Traffic for a track that lists its lanes (lanes.json, see docs/TRACK_PIPELINE.md): several lanes in one direction,
## an opposite carriageway with a line of its own, roads that leave and join. Every car drives in a lane of one of
## these roads and is known by three numbers: the road, the metre along it in its own direction, and the metres
## right of the road's line. The player's direction with its side roads is one stream, the opposite way with its
## own the other; in a stream one count of metres runs through all of its roads.

const AHEAD := 950.0            # metres before the player up to which there are cars
const BEHIND := 400.0
const ENTER := Vector2(820.0, 930.0)        # where new ones come in ahead of the player
const ENTER_BEHIND := Vector2(330.0, 390.0)
const JOINT := 200.0            # metres from where a side road parts over which its cars still count for those behind
const BRAKE := 4.5              # m/s2 a driver plans with
const HARD := 9.0               # and the most the brakes do
const REACT := 0.6              # seconds
const FULL := 45.0              # metres from the player within which every step is worked out in full
const HALF := 120.0             # within which every second one is, further out every fourth
const FAR := 300.0              # and beyond which they are moved only every other step
const REMOTE := 500.0           # and beyond which everything happens only every eighth step, moving every fourth
const GAP := 2.5                # metres between bumpers at a standstill
const STAND_OFF := 8.5          # and to a thing that does not drive
const MARGIN := 0.3             # metres to the side that count as being in the way
const BESIDE := 0.45            # metres kept to a thing somebody drives round
const LIGHTS_FROM := 430.0      # metres from the player within which the lights of a junction are minded; nearer than StreetThings.HELD


class Lane:
	var name := ""
	var from := 0.0
	var to := 0.0
	var first := 0.0            # metre of the first entry of `lat`
	var step := 5.0
	var lat := PackedFloat32Array()
	var wide := 3.5
	var next: Array = []        # [road, lane, metre] where it goes on as a lane of another road
	var crosses: Array = []     # [which crossing, metre, whether it is the first of its two lanes]
	var stops: Array = []       # [metre, which of _junctions, whether across the player's way]: traffic lights minded there
	var usable := true          # not a bus lane or a pocket for turning
	var over_by := INF          # where it ends: the last metre at which one can still move over to another lane

	func at(u: float) -> float:
		var f := clampf((u - first) / step, 0.0, lat.size() - 1.001)
		var i := int(f)
		return lerpf(lat[i], lat[i + 1], f - i)


class Road:
	var name := ""
	var number := 0
	var stream := 0             # 0 with the player's way, 1 with the opposite one
	var shift := 0.0            # metre along the stream = metre along this road + shift
	var side := 0.0             # metres right along the stream's road = the same here + side, near the joint
	var joint := -1.0           # metre along the stream where it leaves or joins
	var leaves := false
	var clear := 8.0            # metres beyond the joint after which cars on the two no longer touch
	var points := PackedVector3Array()          # one each metre
	var along := PackedVector3Array()
	var right := PackedVector3Array()
	var bend := PackedFloat32Array()            # 1/m, a right turn is positive
	var bank := PackedFloat32Array()
	var fastest := PackedFloat32Array()         # m/s
	var lanes: Array[Lane] = []
	var covered: Array = []

	func last() -> float:
		return points.size() - 1.0


class LaneDriver:
	extends Traffic.Driver
	var road: Road
	var lane: Lane
	var u := 0.0
	var off := 0.0              # metres right of the middle of its lane
	var want_off := 0.0
	var to_lane: Lane           # the one it is indicating for
	var wait := 0.0             # seconds until it moves over
	var must := false           # its lane ends
	var held := 0.0             # seconds it has stood there without getting over
	var red := false            # a traffic light holds it up
	var pulls := false          # moving over from a standstill: as sharply as past something that stands
	var verge := false          # drives round something beside the lanes, over a kerb or the grass
	var think := 0.0            # seconds until it next looks at the other lanes
	var waited := 0.0           # the same, since it last got away
	var asks := INF             # metres right of the stream's road of the strip it waits to be let into
	var short := false          # stops before a crossing because what stands behind that leaves no room
	var stands := 0.0           # seconds it has not moved
	var stuck := 0.0            # seconds behind something that does not move
	var round_until := -1.0     # metre along the stream where the thing it drives round lies behind it
	var over := false           # doing so on the side of those who come the other way
	var swing := 0.0            # lateral place it drives round it at
	var keen := 1.0             # how fast it drives, as a share of what is usual
	var mark := 0               # which of the crossings it has a right to: a bit each
	var lorry := false
	var most := 100.0           # m/s, the fastest its kind goes
	var limit := INF
	var leader_v := 0.0
	var leader_gap := INF
	var leader_still := false
	# In the stream's own count, for the others:
	var s := 0.0
	var lo := 0.0               # left and right side of the strip it takes up, now and where it is going
	var hi := 0.0
	var half := 2.2             # half its length
	var wide := 1.7
	var fine := true            # so close that turning wheels and a shove of the wind can be seen
	var lit := -1               # how its lamps were last set
	var near := true            # close enough to the player for every step to be worked out in full
	var lift := 0.0             # metres the ground lies above the height the lanes' file has
	var lift_to := 0.0
	var rolled := 0.0           # metres its wheels have still to turn for
	var owed := 0               # steps it has still to move
	var due := 0.0              # seconds since that was last done
	var want := 0.0             # the speed it had then in mind
	var braking := false


## A junction whose traffic lights let those across over when some wait and the player is not about to come.
class Junction:
	var share := 0.0            # its lights' share of the cycle, by which they are known
	var at := Vector3.ZERO      # the light the player's way has
	var u := 0.0                # and its metre along the drive
	var second := 10.0          # of the cycle; it rests at StreetThings.HELD.y, where the player's way has green
	var rest := 60.0            # seconds since it last came to rest
	var idle := 0.0             # seconds nobody has come from across


## Something in the way that no driver here steers: the player, a wreck.
class Thing:
	var who: Node3D
	var road: Road
	var on: Array = []          # all the roads it stands on, the same list for each of them
	var u := 0.0
	var s := 0.0
	var lo := 0.0
	var hi := 0.0
	var half := 2.2
	var v := 0.0                # along the road
	var needs := 0.0            # metres it has still to go on this side
	var drives := false         # somebody from the opposite way who is going round something on this side


var roads: Array[Road] = []
var paces := 0                  # for tests: respawns so far
var _beside := PackedFloat32Array()
var _every := 50.0
var _shared: Array = [[], []]   # stretches where the opposite lanes lie on the same surface, for each stream
var _crossings: Array = []      # [road, lane name, metre, road, lane name, metre, how long they are too close]
var _junctions: Array[Junction] = []
var _lights_read := false
var _tended := -1               # the junction near the player
var _shows := [0, 0]            # what its lights show the player's way and those across: 0 green, 1 amber, 2 red
var _stood := 0.0               # seconds the player has not moved
var _order: Array = []          # all drivers as they were last in order: then little is left to sort
var _streams: Array = [[], []]
var _things: Array = [[], []]
var _hints := {}
var _was_at := -1.0
var _queue := 0                 # how many of the player's way stand behind the player
var _tick := 0
var _still := OS.get_cmdline_user_args().has("--traffic-still")


## The traffic that suits a track.
static func suited(t: TrackData) -> Traffic:
	var own: Variant = t.scenery("traffic", true)
	return LaneTraffic.new() if own is Dictionary and (own as Dictionary).has("lanes") else Traffic.new()


func setup(track_data: TrackData, player: Node3D, sky_env: SkyEnv) -> void:
	track = track_data
	target = player
	KnockableCar.player = player
	sky = sky_env
	_rng.seed = 99
	var own: Dictionary = track.scenery("traffic", {})
	amounts = own.get("amounts", [[5, 4], [8, 7], [13, 10]])
	bend_grip = own.get("bend_grip", 2.6)
	_read_lanes(Data.load_json(track.folder.path_join(String(own["lanes"]))))
	if StreetThings.instance != null and not StreetThings.instance.signals.is_empty():
		_read_lights(StreetThings.instance)
	var kinds := KnockableCar.variants(true)
	if kinds.is_empty() or roads.size() < 2:
		return
	for dir: int in [-1, 1]:
		for k in int(amounts[amounts.size() - 1][0 if dir < 0 else 1]):
			var kind: Dictionary = kinds[_rng.randi() % kinds.size()]
			for arg in OS.get_cmdline_user_args():
				if arg.begins_with("--traffic-style="):
					for other: Dictionary in kinds:
						if arg.get_slice("=", 1) in [other["style"], other["name"]]:
							kind = other
			var dr := LaneDriver.new()
			dr.car = KnockableCar.of_kind(kind, true, _rng.randi(), PAINTS)
			dr.kind = kind
			dr.dir = dir
			dr.slot = k + 1
			dr.caution = fposmod(dr.slot * 0.618 + (0.5 if dir > 0 else 0.0), 1.0)
			dr.car.raise_belly(0.22)          # the ground under the other roads is coarser than their line
			dr.half = dr.car.def.collision_size.z * 0.5
			dr.wide = dr.car.def.collision_size.x
			dr.lorry = dr.car.def.mass > 3000.0
			dr.most = 24.0 if dr.lorry else 60.0
			dr.car.visual.limit_range(900.0)
			add_child(dr.car)
			drivers.append(dr)
	set_amount(amount)


# ---------------------------------------------------------------- the roads

func _read_lanes(doc: Dictionary) -> void:
	var step := float(doc.get("step", 5.0))
	for r: Dictionary in doc.get("roads", []):
		var q := Road.new()
		q.number = roads.size()
		q.name = r["name"]
		q.covered = r.get("covered", [])
		if q.number == 0:
			_our_line(q)
		else:
			_line(q, r, step)
		for l: Dictionary in r["lanes"]:
			var lane := Lane.new()
			lane.name = l["name"]
			lane.from = l["from"]
			lane.to = minf(l["to"], q.last())
			lane.first = l["from"]
			lane.step = step
			lane.lat = PackedFloat32Array(l["lat"])
			lane.wide = l["wide"]
			lane.next = l.get("next", [])
			lane.usable = l["kind"] == "on"
			if lane.lat.size() > 1:
				q.lanes.append(lane)
		_speeds(q, r.get("limit", []))
		roads.append(q)
	if roads.size() < 2:
		push_error("Track '%s': its lanes need the drive itself and the opposite way" % track.id)
		return
	roads[1].stream = 1
	# How the side roads' metres carry on those of the stream they belong to.
	for q in roads:
		for lane in q.lanes:
			if lane.next.is_empty():
				continue
			var other: Road = roads[int(lane.next[0])]
			var there := _lane(other, lane.next[1], lane.next[2])
			var side_road := other if q.number < 2 else q
			side_road.leaves = q.number < 2
			side_road.stream = q.number if q.number < 2 else other.number
			side_road.joint = lane.to if q.number < 2 else float(lane.next[2])
			side_road.shift = lane.to - float(lane.next[2]) if q.number < 2 else float(lane.next[2]) - lane.to
			if there != null:
				side_road.side = (lane.at(lane.to) - there.at(lane.next[2])) * (1.0 if q.number < 2 else -1.0)
	for q in roads:
		if q.number >= 2 and q.joint >= 0.0:
			q.clear = _apart(q, roads[q.stream])
	var beside: Dictionary = doc.get("beside", {})
	_every = beside.get("every", 50.0)
	_beside = PackedFloat32Array(beside.get("opposite", []))
	var last := -100.0           # where the stretch before ended: in a junction between two there is no island in the middle
	for p: Dictionary in (doc.get("paint", {}) as Dictionary).get("ours", []):
		var from := float(p["from"])
		if not (p["toward"] as Array).is_empty():
			var before: Array = _shared[0]
			if not before.is_empty() and from - float(before[-1][1]) < 60.0:
				before[-1][1] = float(p["to"])
			else:
				before.append([last + 5.0 if from - last < 60.0 else from, float(p["to"])])
		elif not _shared[0].is_empty() and _shared[0][-1][1] == last and from - last < 60.0:
			_shared[0][-1][1] = maxf(from - 5.0, last)
		last = float(p["to"])
	for part: Array in _shared[0]:
		_shared[1].append([_opposite(part[1]), _opposite(part[0])])
	for c: Array in doc.get("crossings", []):
		_crossings.append([roads[int(c[0])], c[1], float(c[2]), roads[int(c[3])], c[4], float(c[5]), float(c[6]) if c.size() > 6 else 0.0])
	# Each lane knows those on it, and those just after it on the lane it goes on as.
	for k in _crossings.size():
		var c: Array = _crossings[k]
		for first: bool in [true, false]:
			var q: Road = c[0 if first else 3]
			var u: float = c[2 if first else 5]
			for lane in q.lanes:
				if lane.name == c[1 if first else 4] and u >= lane.from - 1.0 and u <= lane.to + 1.0:
					lane.crosses.append([k, u, first])
			for other in roads:
				for lane in other.lanes:
					if not lane.next.is_empty() and roads[int(lane.next[0])] == q and lane.next[1] == c[1 if first else 4]:
						lane.crosses.append([k, u + lane.to - float(lane.next[2]), first])
	for q in roads:
		for lane in q.lanes:
			lane.crosses.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	for q in roads:
		for lane in q.lanes:
			if lane.usable and lane.next.is_empty() and lane.to < q.last() - 60.0:
				lane.over_by = _last_way_over(q, lane)


## Where a lane ends: the last metre from which there is a lane beside it that goes on, with some road left to swing over.
func _last_way_over(q: Road, lane: Lane) -> float:
	var u := lane.to
	while u > lane.from:
		for other in q.lanes:
			if other == lane or not other.usable or u < other.from + 8.0 or u > other.to - (45.0 if other.next.is_empty() else 95.0):
				continue
			var aside := absf(other.at(u) - lane.at(u))
			if aside < 1.5 or aside > 5.2 or (other.next.is_empty() and other.to < lane.to + 60.0):
				continue
			if [lane, other].any(func(l: Lane) -> bool: return l.crosses.any(func(c: Array) -> bool: return u > float(c[1]) - 24.0 and u < float(c[1]) + 12.0 + float(_crossings[c[0]][6]))):
				continue
			return minf(u, lane.to - 14.0)
		u -= 2.0
	return lane.to


## How far beyond the joint a side road's lanes and those the stream goes on in still run into each other.
func _apart(q: Road, main: Road) -> float:
	var clear := 8.0
	var way := 1.0 if q.leaves else -1.0
	for far in range(2, 60, 2):
		var s := q.joint + way * far
		for lane in q.lanes:
			var u := s - q.shift
			if not lane.usable or u < lane.from or u > lane.to:
				continue
			var here := _place(q, u, lane.at(u))
			for other in main.lanes:
				if not other.usable:
					continue
				for off in range(-3, 4):
					var m := s + off
					if m >= other.from and m <= other.to and _place(main, m, other.at(m)).distance_squared_to(here) < 2.7 * 2.7:
						clear = far + 9.0
	return clear


func _our_line(q: Road) -> void:
	var n := int((track.count() - 1) * track.spacing) + 1
	q.points.resize(n)
	q.bank.resize(n)
	for i in n:
		var f := i / track.spacing
		var k := mini(int(f), track.count() - 2)
		q.points[i] = track.points[k].lerp(track.points[k + 1], f - k)
		q.bank[i] = lerpf(track.bank[k], track.bank[k + 1], f - k)
	_directions(q)


func _line(q: Road, r: Dictionary, step: float) -> void:
	var x: Array = r["x"]
	var y: Array = r["y"]
	var z: Array = r["z"]
	var knots := PackedVector3Array()
	for i in x.size():
		knots.append(Vector3(x[i], y[i], z[i]))
	var n := int((knots.size() - 1) * step) + 1
	q.points.resize(n)
	q.bank.resize(n)
	for i in n:
		var f := i / step
		var k := mini(int(f), knots.size() - 2)
		q.points[i] = knots[k].cubic_interpolate(knots[k + 1], knots[maxi(k - 1, 0)], knots[mini(k + 2, knots.size() - 1)], f - k)
	_directions(q)


func _directions(q: Road) -> void:
	var n := q.points.size()
	q.along.resize(n)
	q.right.resize(n)
	q.bend.resize(n)
	for i in n:
		var t := (q.points[mini(i + 1, n - 1)] - q.points[maxi(i - 1, 0)]).normalized()
		q.along[i] = t
		q.right[i] = Vector3(-t.z, 0.0, t.x).normalized()
	for i in n:
		var a := maxi(i - 5, 0)
		var b := mini(i + 5, n - 1)
		q.bend[i] = q.along[a].dot(q.right[b]) * -1.0 / maxf(b - a, 1.0)


## How fast people drive at every metre: what is allowed, what the bends let them, braking for either in time.
func _speeds(q: Road, limits: Array) -> void:
	var n := q.points.size()
	q.fastest.resize(n)
	var k := 0
	var allowed := 14.0
	for i in n:
		while k < limits.size() and float(limits[k][0]) <= i:
			allowed = float(limits[k][1]) / 3.6
			k += 1
		q.fastest[i] = clampf(minf(allowed, sqrt(bend_grip / maxf(absf(q.bend[i]), 0.0005))), 3.5, 40.0)
	for i in range(n - 2, -1, -1):
		q.fastest[i] = minf(q.fastest[i], sqrt(q.fastest[i + 1] * q.fastest[i + 1] + 2.0 * 1.6))


## The lane of a name at a metre, or the nearest one of that name.
func _lane(q: Road, called: String, u: float) -> Lane:
	var best: Lane = null
	var least := INF
	for l in q.lanes:
		if l.name == called:
			var out := maxf(maxf(l.from - u, u - l.to), 0.0)
			if out < least:
				least = out
				best = l
	return best


## The metre along the opposite way beside a metre of ours, and the other way round.
func _opposite(d: float) -> float:
	if _beside.size() < 2:
		return 0.0
	var f := clampf(d / _every, 0.0, _beside.size() - 1.001)
	var i := int(f)
	return lerpf(_beside[i], _beside[i + 1], f - i)


func _ours(o: float) -> float:
	var a := 0
	var b := _beside.size() - 1
	while b - a > 1:
		var m := (a + b) >> 1
		if _beside[m] >= o:
			a = m
		else:
			b = m
	return (a + clampf((_beside[a] - o) / maxf(_beside[a] - _beside[b], 0.01), 0.0, 1.0)) * _every


func _place(q: Road, u: float, lat: float) -> Vector3:
	var i := clampi(int(u), 0, q.points.size() - 2)
	var f := u - i
	return q.points[i].lerp(q.points[i + 1], f) + q.right[i].lerp(q.right[i + 1], f) * lat + Vector3.UP * (lat * tan(lerpf(q.bank[i], q.bank[i + 1], f)))


## The nearest metre of a road to a place, looked for around `hint`, or everywhere with -1.
func _metre(q: Road, pos: Vector3, hint: float) -> float:
	var last := q.points.size() - 1
	if hint < 0.0:
		var near := 0
		var least := INF
		for i in range(0, last + 1, 16):
			var d := _off(q, i, pos)
			if d < least:
				least = d
				near = i
		return _metre(q, pos, near)
	# Along the road from there as long as that brings it closer: mostly a step or two.
	var best := clampi(int(hint), 0, last)
	var least := _off(q, best, pos)
	for way: int in [1, -1]:
		var from := best
		while best + way >= 0 and best + way <= last and absi(best + way - from) < 30:
			var d := _off(q, best + way, pos)
			if d >= least:
				break
			least = d
			best += way
		if best != from:
			break
	return clampf(best + (pos - q.points[best]).dot(q.along[best]), 0.0, q.last())


func _off(q: Road, i: int, pos: Vector3) -> float:
	var p := q.points[i] - pos
	return p.x * p.x + p.z * p.z + p.y * p.y * 4.0


func _lateral(q: Road, u: float, pos: Vector3) -> float:
	var i := clampi(roundi(u), 0, q.points.size() - 1)
	return (pos - q.points[i]).dot(q.right[i])


# ---------------------------------------------------------------- coming and going

func reset() -> void:
	super.reset()
	_was_at = -1.0
	_hints.clear()


## Metres before the player, negative behind it, whichever way the car drives.
func _before(dr: LaneDriver, me: Array) -> float:
	return dr.s - me[0] if dr.dir > 0 else me[1] - dr.s


## Looks for a free place for a driver and puts it there. fill: anywhere around the player, for the start of a run.
func _enter(dr: LaneDriver, me: Array, my_speed: float, fill: bool) -> bool:
	var stream := 0 if dr.dir > 0 else 1
	for attempt in 8:
		var before: float
		if _near_first:
			before = (25.0 + 45.0 * dr.slot) * (1.0 if dr.dir < 0 else 0.8) + attempt * 17.0
		elif fill:
			before = _rng.randf_range(-BEHIND * 0.9, ENTER.y)
			if before > -150.0 and before < 200.0:
				continue
		elif dr.dir < 0 or _queue > 5:           # where they stand in line already nobody else comes from behind
			before = _rng.randf_range(ENTER.x, ENTER.y)
		else:
			# Ahead if the player catches them up there, from behind if they catch up the player.
			var on := _usual(stream, me[0] + ENTER.x)
			var back := _usual(stream, me[0] - ENTER_BEHIND.x)
			var ahead := maxf(my_speed - on, 0.0) + 0.5
			var behind := maxf(back - my_speed, 0.0) + 0.5
			before = _rng.randf_range(ENTER.x, ENTER.y) if _rng.randf() * (ahead + behind) < ahead else -_rng.randf_range(ENTER_BEHIND.x, ENTER_BEHIND.y)
		var s: float = me[0] + before if dr.dir > 0 else me[1] - before
		# The lanes there, those of the roads that join or leave among them.
		var found: Array = []
		for q in roads:
			if q.stream != stream:
				continue
			var u := s - q.shift
			for lane in q.lanes:
				if lane.usable and u > lane.from + 5.0 and u < lane.to - 5.0 and (not lane.next.is_empty() or lane.to - u > 300.0):
					found.append([q, lane, u])
		if found.is_empty():
			continue
		if dr.lorry and found.size() > 1:           # they keep to the right
			found.sort_custom(func(a: Array, b: Array) -> bool: return (a[1] as Lane).at(a[2]) > (b[1] as Lane).at(b[2]))
			found.resize(maxi(found.size() / 2, 1))
		var pick: Array = found[_rng.randi() % found.size()]
		var road: Road = pick[0]
		var lane: Lane = pick[1]
		var u: float = pick[2]
		var lat := lane.at(u)
		var at := _place(road, u, lat)
		if not _near_first and at.distance_to(target.global_position) < (180.0 if fill else 300.0):
			continue
		if Car.rivals.any(func(racer: Car) -> bool: return racer.global_position.distance_squared_to(at) < (60.0 * 60.0 if fill else 130.0 * 130.0)):
			continue
		var speed := minf(road.fastest[int(u)] * pace, dr.most)
		var free := true
		for other in drivers:
			var o := other as LaneDriver
			if o != dr and o.active and o.d >= 0.0 and o.dir == dr.dir and absf(o.s - s) < (12.0 if _near_first else 14.0 + speed * 1.2 + maxf(absf(o.speed - speed), 0.0) * 3.0) and absf((o.lo + o.hi) * 0.5 - lat - road.side) < 3.4:
				free = false
		for thing: Thing in _things[stream]:
			if absf(thing.s - s) < 30.0:
				free = false
		for c: Array in _crossings:
			if (c[0] == road and absf(float(c[2]) - u) < 40.0) or (c[3] == road and absf(float(c[5]) - u) < 40.0):
				free = false
		if not free:
			continue
		dr.road = road
		dr.lane = lane
		dr.u = u
		dr.off = 0.0
		dr.want_off = 0.0
		dr.to_lane = null
		dr.must = false
		dr.pulls = false
		dr.held = 0.0
		dr.verge = false
		dr.stuck = 0.0
		dr.round_until = -1.0
		dr.over = false
		dr.waited = 0.0
		dr.asks = INF
		dr.stands = 0.0
		dr.mark = 0
		dr.think = _rng.randf()
		dr.keen = _rng.randf_range(0.88, 1.12)
		dr.limit = INF
		dr.cruise = speed * dr.keen
		dr.owed = 0
		if _still:
			dr.keen = 0.0
			dr.cruise = 0.0
		dr.speed = dr.cruise
		dr.lat = lat
		dr.slide = 0.0
		dr.steer = 0.0
		dr.recover = 0.0
		dr.wrecked_for = 0.0
		dr.blown = 0.0
		dr.lit = -1
		dr.heading = Vector3.ZERO
		_note(dr)
		dr.car.visual.set_paint(KnockableCar.paint_for(dr.kind, _rng.randi(), PAINTS))
		dr.car.visual.repair()
		dr.car.restore(Transform3D(Basis.looking_at(road.along[int(u)], Vector3.UP), at))
		paces += 1
		return true
	return false


func _usual(stream: int, s: float) -> float:
	var q := roads[stream]
	return q.fastest[clampi(int(s), 0, q.points.size() - 1)] * pace


## Works out what the others need to know of a driver from its road, metre and place across.
func _note(dr: LaneDriver, whole := true) -> void:
	dr.s = dr.u + dr.road.shift
	if dr.dir > 0:
		dr.d = maxf(dr.s, 0.0)
	elif whole:
		dr.d = _ours(dr.s)
	var a := dr.lat + dr.blown + dr.road.side
	var b := a
	if dr.round_until < 0.0:
		b = dr.lane.at(dr.u) + dr.road.side
	else:
		b = dr.swing + dr.road.side
	var half_wide := dr.wide * 0.5 + minf(absf(dr.slide) / maxf(dr.speed, 1.0), 0.5) * dr.half * 0.7 + (0.25 if dr.round_until >= 0.0 else 0.0)        # more of it at an angle
	dr.lo = minf(a, b) - half_wide
	dr.hi = maxf(a, b) + half_wide


## Whether two places of the same stream belong to each other, where side roads part or join.
func _together(a: Road, sa: float, b: Road, sb: float) -> bool:
	if a == b:
		return true
	if a.number >= 2 and b.number >= 2:
		return false
	var q := a if a.number >= 2 else b
	var its := sa if a.number >= 2 else sb
	var main := sb if a.number >= 2 else sa
	if q.leaves:
		return its < q.joint + JOINT and main < q.joint + q.clear
	return its > q.joint - JOINT and main > q.joint - q.clear


# ---------------------------------------------------------------- what stands in the way

func _add_thing(who: Node3D, size: Vector3, velocity: Vector3, needs := 0.0) -> void:
	var drives := needs > 0.0
	var pos := who.global_position
	var fore := -who.global_basis.z
	var on: Array = []
	for q in roads:
		if drives and q.number != 1 - _side_of(who):
			continue
		var key := who.get_instance_id() * 64 + q.number
		var hint: float = _hints.get(key, -1.0)
		# A road that was far away is looked at again only now and then.
		if hint <= -2.0:
			_hints[key] = hint + 1.0 if hint < -2.0 else -1.0
			continue
		var u := _metre(q, pos, hint)
		var off := pos - q.points[int(u)]
		if off.length_squared() > 30.0 * 30.0:
			if hint >= 0.0:
				u = _metre(q, pos, -1.0)
				off = pos - q.points[int(u)]
			if off.length_squared() > 30.0 * 30.0:
				_hints[key] = -40.0 - q.number
				continue
		_hints[key] = u
		if absf(off.y) > 3.0:
			continue
		var i := int(u)
		var lat := off.dot(q.right[i])
		var t := Vector2(q.along[i].x, q.along[i].z).normalized()
		var f := Vector2(fore.x, fore.z).normalized()
		var c := absf(t.dot(f))
		var n := absf(t.cross(f))
		if absf(lat) > 14.0:
			continue
		var thing := Thing.new()
		thing.who = who
		thing.road = q
		thing.on = on
		on.append(q)
		thing.u = u
		thing.s = u + q.shift
		thing.half = (c * size.z + n * size.x) * 0.5
		var w := (c * size.x + n * size.z) * 0.5
		thing.lo = lat + q.side - w
		thing.hi = lat + q.side + w
		thing.v = velocity.dot(q.along[i])
		thing.drives = drives
		thing.needs = needs
		_things[q.stream].append(thing)


## Whether a thing is seen from another road of the stream though it stands on the driver's own too: that one counts,
## for beyond the joint the metres to the side are not the same on the two.
static func _twice(dr: LaneDriver, thing: Thing) -> bool:
	return thing.road != dr.road and dr.road in thing.on


## The stream a driver's car belongs to.
func _side_of(who: Node3D) -> int:
	for dr in drivers:
		if dr.car == who:
			return 0 if dr.dir > 0 else 1
	return 0


## The speed from which a driver can still stop behind something that itself brakes, `gap` metres before it.
static func _safe(gap: float, v: float, brake := BRAKE) -> float:
	if gap <= 0.0:
		return maxf(v - 2.0, 0.0)
	return maxf(sqrt(brake * brake * REACT * REACT + v * v + 2.0 * brake * gap) - brake * REACT, 0.0)


## Looks along the road for who is in front in the strip from lo to hi.
func _look(dr: LaneDriver, order: Array, place: int, look: float) -> void:
	dr.limit = INF
	dr.leader_gap = INF
	dr.leader_v = 0.0
	dr.leader_still = false
	var middle := (dr.lo + dr.hi) * 0.5
	for k in range(place + 1, order.size()):
		var o: LaneDriver = order[k]
		var gap := o.s - dr.s - o.half - dr.half
		if gap > look:
			break
		if not _together(dr.road, dr.s, o.road, o.s):
			continue
		var on := _drift(dr, o.road, o.u)
		if o.round_until >= 0.0:
			# It keeps to its strip past what it drives round: what counts is where this one will be by then.
			var then := _drift(dr, o.road, o.u + o.speed * 3.0)
			if absf(dr.lat + dr.road.side + then - (o.lo + o.hi) * 0.5) < absf(dr.lat + dr.road.side + on - (o.lo + o.hi) * 0.5):
				on = then
		if o.hi + MARGIN * 0.5 < dr.lo + on or o.lo - MARGIN * 0.5 > dr.hi + on:
			# Somebody whose lane ends wants in: let them, if that takes no more than easing off.
			if o.must and o.to_lane != null and gap > 8.0 and gap < 45.0:
				var there := o.to_lane.at(o.u) + o.road.side
				if absf(there - (dr.lo + dr.hi) * 0.5) < 1.5:
					dr.limit = minf(dr.limit, maxf(_safe(gap - GAP, o.speed, 2.0), 2.0))
			# Past something that stands they take turns: whoever has waited longer goes first.
			elif o.asks < INF and gap > 4.0 and gap < 40.0 and o.waited > dr.waited + 1.0 and absf(o.asks - middle) < (o.wide + dr.wide) * 0.5 + 0.3:
				dr.limit = minf(dr.limit, _safe(gap - 4.0, 0.0, 2.5))
			continue
		var v := _safe(gap - GAP, o.speed)
		if v < dr.limit:
			dr.limit = v
			dr.leader_v = o.speed
			dr.leader_gap = gap
			dr.leader_still = o.car.crashed
	for thing: Thing in _things[dr.road.stream]:
		if thing.who == dr.car or _twice(dr, thing):
			continue
		var gap := thing.s - dr.s - thing.half - dr.half
		if gap < -(thing.half + dr.half) or gap > look or not _together(dr.road, dr.s, thing.road, thing.s):
			continue
		if dr.round_until >= 0.0:
			# Going round it: what counts is the strip it drives in, and it goes gently.
			# At an angle to the road its corners reach further out.
			var reach := dr.wide * 0.5 + 0.15 + minf(absf(dr.slide) / maxf(dr.speed, 1.0), 0.5) * dr.half * 0.8
			if thing.hi < dr.lat + dr.road.side - reach or thing.lo > dr.lat + dr.road.side + reach:
				continue
		else:
			var on := _drift(dr, thing.road, thing.u)
			if thing.hi + MARGIN < dr.lo + on or thing.lo - MARGIN > dr.hi + on:
				continue
		var v := thing.v
		if v < 0.0:
			if not thing.drives:
				gap += v * 1.2      # it comes closer by itself
			if thing.who is Car and v < -8.0 and gap < 60.0 and dr.honk_wait <= 0.0:
				dr.honk_wait = 7.0
				honks += 1
				honked.emit(dr.car)
			v = 0.0
		# Far enough back to steer round it; close by once that is what it does.
		var short := GAP
		if dr.round_until >= 0.0:
			short = 1.8
		elif thing.drives:
			short = 5.0 + thing.needs       # room for it to get back to its side
		elif v < 1.0:
			# The further it would have to move over, the more road that takes.
			short = clampf(3.5 + 2.3 * maxf(dr.hi - thing.lo, thing.hi - dr.lo), STAND_OFF, 16.0)
		var most := _safe(gap - short, v)
		if most < dr.limit:
			dr.limit = most
			dr.leader_v = v
			dr.leader_gap = maxf(gap, 0.0)
			dr.leader_still = v < 1.0 and not thing.drives


## How much further right than now a driver's lane lies at a metre of its road: lanes run together where they part or end.
func _drift(dr: LaneDriver, road: Road, u: float) -> float:
	return dr.lane.at(u) - dr.lane.at(dr.u) if road == dr.road and u <= dr.lane.to and u >= dr.lane.from else 0.0


## Whether a driver can move over to a strip without getting in anybody's way.
func _free(dr: LaneDriver, order: Array, lo: float, hi: float, hurry: float, past_things := false) -> bool:
	for o: LaneDriver in order:
		var on := _drift(o, dr.road, dr.u) if o != dr and o.s < dr.s and dr.s - o.s < 160.0 else 0.0
		if o == dr or o.hi + on + MARGIN * 0.5 < lo or o.lo + on - MARGIN * 0.5 > hi:
			if o == dr or o.to_lane == null:
				continue
			var there := o.to_lane.at(o.u) + o.road.side
			if there + o.wide * 0.5 < lo or there - o.wide * 0.5 > hi:
				continue
		if absf(o.s - dr.s) > 160.0 or not _together(dr.road, dr.s, o.road, o.s):
			continue
		# Who comes up behind on the road this one has left, and does not leave it too.
		if o.road != dr.road and dr.road.leaves and dr.s > dr.road.joint + dr.road.clear and (o.lane.next.is_empty() or int(o.lane.next[0]) != dr.road.number):
			continue
		if not _room(dr, o.s - dr.s, o.half, o.speed, hurry):
			return false
	if past_things:
		return true
	for thing: Thing in _things[dr.road.stream]:
		if thing.who == dr.car or _twice(dr, thing) or thing.hi + MARGIN < lo or thing.lo - MARGIN > hi or not _together(dr.road, dr.s, thing.road, thing.s):
			continue
		if not _room(dr, thing.s - dr.s, thing.half, thing.v, 1.0):
			return false
		# The player may come much faster than anybody else, and moving over takes a few seconds.
		if thing.who is Car and thing.s < dr.s and dr.s - thing.s < (thing.v - dr.speed) * 5.0:
			return false
	return true


func _room(dr: LaneDriver, before: float, half: float, v: float, hurry: float) -> bool:
	var gap := absf(before) - half - dr.half
	if gap < 2.0:
		return false
	if before > 0.0:
		return gap > (3.0 + 0.4 * dr.speed) * hurry + maxf(dr.speed - v, 0.0) * 1.8
	return gap > (3.0 + 0.4 * maxf(v, 0.0)) * hurry + maxf(v - dr.speed, 0.0) * 3.0


# ---------------------------------------------------------------- changing lanes

func _left_of_lane(dr: LaneDriver, lane: Lane) -> float:
	return INF if not lane.next.is_empty() else lane.to - dr.u


## The next lane to one side that can be driven in, or null.
func _neighbour(dr: LaneDriver, side: float) -> Lane:
	var here := dr.lane.at(dr.u)
	var best: Lane = null
	var least := 5.2
	for lane in dr.road.lanes:
		if lane == dr.lane or not lane.usable or dr.u < lane.from + 8.0 or dr.u > lane.to - (40.0 if lane.next.is_empty() else 80.0 + dr.speed * 6.0):
			continue
		var off := (lane.at(dr.u) - here) * side
		if off > 1.5 and off < least:
			least = off
			best = lane
	return best


func _consider(dr: LaneDriver, order: Array, want: float) -> void:
	var left := _left_of_lane(dr, dr.lane)
	dr.must = dr.lane.over_by - dr.u < maxf(320.0, dr.speed * 14.0)
	# Not across the tip where its lane parts from the others, nor in a crossing it has been given the way over.
	if dr.to_lane != null or _at_crossing(dr, dr.lane) or (not dr.lane.next.is_empty() and dr.lane.to - dr.u < 80.0 + dr.speed * 6.0):
		return
	var choice: Lane = null
	var hurry := 1.0
	if dr.must:
		hurry = 0.55
		var least := INF
		for side: float in [-1.0, 1.0]:
			var lane := _neighbour(dr, side)
			if lane == null:
				continue
			var on := _left_of_lane(dr, lane)
			if on > left + 60.0:
				var cost := (0.0 if on > 700.0 else 1.0) + (0.0 if _free(dr, order, lane.at(dr.u) + dr.road.side - dr.wide * 0.5, lane.at(dr.u) + dr.road.side + dr.wide * 0.5, hurry) else 0.5)
				if cost < least:
					least = cost
					choice = lane
	elif dr.speed > 3.0 or dr.leader_still:
		var slow := dr.leader_gap < 25.0 + dr.speed * 2.0 and dr.leader_v < want * 0.85 and (not dr.lorry or dr.leader_still)
		var sides: Array = []
		if slow:
			sides = [-1.0, 1.0]
		elif want > 20.0 and _rng.randf() < 0.06:
			sides = [1.0]           # back to the right on the motorway
		elif _rng.randf() < 0.012:
			sides = [-1.0 if _rng.randf() < 0.5 and not dr.lorry else 1.0]
		for side: float in sides:
			var lane := _neighbour(dr, side)
			if lane == null or _left_of_lane(dr, lane) < 350.0 + dr.speed * 5.0 and not dr.leader_still:
				continue
			var middle := lane.at(dr.u) + dr.road.side
			# It has to be better there: nobody slow, and nothing that stands.
			var worth := true
			for o: LaneDriver in order:
				if o != dr and o.s > dr.s and o.s - dr.s < 40.0 + dr.speed * 2.0 and absf((o.lo + o.hi) * 0.5 - middle) < 1.8 and o.speed < want * 0.9 and _together(dr.road, dr.s, o.road, o.s):
					worth = false
			for thing: Thing in _things[dr.road.stream]:
				if thing.s > dr.s and thing.s - dr.s < 40.0 + dr.speed * 4.0 and thing.v < want * 0.9 and thing.lo - MARGIN < middle + dr.wide * 0.5 and thing.hi + MARGIN > middle - dr.wide * 0.5:
					worth = false
			if worth and _free(dr, order, middle - dr.wide * 0.5, middle + dr.wide * 0.5, 1.0):
				choice = lane
				break
	if choice != null:
		dr.to_lane = choice
		dr.wait = 0.9


## Moves over once it has indicated for a moment and there is room.
func _move_over(dr: LaneDriver, order: Array, dt: float) -> void:
	dr.wait -= dt
	if dr.wait > 0.0:
		return
	var lane := dr.to_lane
	if _at_crossing(dr, dr.lane) or _at_crossing(dr, lane) or dr.u > lane.to - (30.0 if lane.next.is_empty() else 40.0 + dr.speed * 3.0) or (not dr.lane.next.is_empty() and dr.lane.to - dr.u < 40.0 + dr.speed * 3.0) or (not dr.must and (dr.wait < -2.0 or dr.speed < 0.5)):
		dr.to_lane = null
		return
	var middle := lane.at(dr.u) + dr.road.side
	var patience := clampf(-dr.wait / 6.0, 0.0, 1.0)
	if _free(dr, order, middle - dr.wide * 0.5, middle + dr.wide * 0.5, lerpf(0.6, 0.25, patience) if dr.must else 0.9):
		dr.lane = lane
		dr.off = dr.lat - lane.at(dr.u)
		dr.to_lane = null
		dr.pulls = dr.speed < 3.0
		dr.held = 0.0
		dr.think = 2.5


## Looks for a way round something that stands in the road, past it on whichever side there is room, over on the
## oncoming lane too where the road is shared and nobody comes.
func _go_round(dr: LaneDriver, order: Array) -> void:
	var stream := dr.road.stream
	var near := INF
	for thing: Thing in _things[stream]:
		var on := _drift(dr, thing.road, thing.u)
		if absf(thing.v) < 1.0 and not thing.drives and not _twice(dr, thing) and thing.s > dr.s and thing.s - dr.s < (55.0 if dr.short else 36.0) and _together(dr.road, dr.s, thing.road, thing.s) and thing.hi + MARGIN > dr.lo + on and thing.lo - MARGIN < dr.hi + on:
			near = minf(near, thing.s - thing.half)
	if near == INF:
		return
	# The whole row of things that stand there close behind each other.
	var row: Array = []
	var end := near
	for again in 4:
		for thing: Thing in _things[stream]:
			if thing not in row and not thing.drives and not _twice(dr, thing) and thing.who != dr.car and _together(dr.road, dr.s, thing.road, thing.s) and thing.s + thing.half > dr.s and thing.s - thing.half < end + 9.0:
				row.append(thing)
				end = maxf(end, thing.s + thing.half)
	var side := dr.road.side
	var edge := _edges(dr.road, dr.u)
	for at: float in [near - side * 0.0 - dr.road.shift, end - dr.road.shift]:
		var e := _edges(dr.road, clampf(at, 0.0, dr.road.last()))
		edge = Vector4(maxf(edge.x, e.x), minf(edge.y, e.y), maxf(edge.z, e.z), 0.0)
	# Whoever has waited for a while makes do with less room, and then drives over the kerb where nothing stands there.
	var more := 0.0 if dr.waited < 6.0 else 1.6 if dr.waited < 14.0 else 3.4
	# In a bend a long car reaches further out than its middle.
	var bent := 0.0
	for u in range(int(near - dr.road.shift) - 4, int(end - dr.road.shift) + 5, 2):
		bent = maxf(bent, absf(dr.road.bend[clampi(u, 0, dr.road.bend.size() - 1)]))
	var need := dr.wide * 0.5 + (BESIDE if dr.waited < 14.0 else 0.35) + minf(bent * dr.half * dr.half * 0.5, 0.5)
	var spots: Array = [dr.lane.at(dr.u), dr.lane.at(end - dr.road.shift)]
	for thing: Thing in row:
		spots.append(thing.lo - side - need)
		spots.append(thing.hi - side + need)
	var best := INF
	var wish := INF
	var asks := INF
	var swing := 0.0
	var crosses := false
	var beside := false
	for lat: float in spots:
		var out := maxf(edge.x - lat + dr.wide * 0.5, lat + dr.wide * 0.5 - edge.y)
		if out > more:
			continue
		if row.any(func(t: Thing) -> bool: return t.lo - side - need + 0.02 < lat and t.hi - side + need - 0.02 > lat):
			continue
		var over := lat - dr.wide * 0.5 < edge.z          # on the side of those who come the other way
		var cost := absf(lat - dr.lat) + (4.0 if over else 0.0) + (3.0 if out > 0.0 else 0.0)
		if cost >= best:
			continue
		if not _free(dr, order, minf(lat, dr.lat) + side - dr.wide * 0.5 - 0.35, maxf(lat, dr.lat) + side + dr.wide * 0.5 + 0.35, 0.3, true):
			if not over and cost < wish:
				wish = cost
				asks = lat + side
			continue
		if over and not _nobody_comes(dr, end - dr.road.shift):
			continue
		if out > 0.0 and not (_nobody_beside(dr, lat, near - dr.road.shift, end - dr.road.shift) and _open_ground(dr, lat, end - dr.road.shift)):
			continue
		best = cost
		beside = out > 0.0
		swing = lat
		crosses = over
	dr.asks = asks if best == INF and dr.waited > 4.0 else INF
	if best < INF:
		dr.over = crosses
		dr.verge = beside
		dr.swing = swing
		dr.round_until = end + dr.half + 1.5
		dr.stuck = 0.0


## Where another road parts or joins, its cars do not look out for those who come over from this one: whether none is
## there or gets there before the place is left again.
func _nobody_beside(dr: LaneDriver, lat: float, near: float, end: float) -> bool:
	var spots := PackedVector3Array()
	for u: float in [near - 6.0, near, (near + end) * 0.5, end, end + 5.0]:
		spots.append(_place(dr.road, clampf(u, 0.0, dr.road.last()), lat))
	for o: LaneDriver in _streams[dr.road.stream]:
		if o == dr or o.road == dr.road:
			continue
		var reach := 8.0 + o.half + o.speed * 9.0
		if o.car.global_position.distance_to(spots[2]) > reach + 20.0:
			continue
		var way := -o.half - 3.0
		while way < reach:
			var at := _place(o.road, clampf(o.u + way, 0.0, o.road.last()), o.lane.at(o.u + way))
			for spot in spots:
				if at.distance_squared_to(spot) < 3.4 * 3.4:
					return false
			way += 3.0
	return true


## Whether a car can drive beside the lanes there: level ground with nothing on it.
func _open_ground(dr: LaneDriver, lat: float, end: float) -> bool:
	var space := get_world_3d().direct_space_state
	var ask := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(dr.wide + 0.2, 0.9, 3.2)
	ask.shape = box
	ask.collision_mask = 1
	var u := dr.u + 3.0
	while u < end + dr.half + 3.0:
		var at := clampf(u, 0.0, dr.road.last())
		var pos := _place(dr.road, at, lat)
		for aside: float in [-0.45, 0.45]:
			var foot := pos + dr.road.right[int(at)] * dr.wide * aside
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 1.5, foot + Vector3.DOWN * 1.5, Breakables.GROUND))
			if hit.is_empty() or absf(hit["position"].y - foot.y) > 0.4:
				return false
		ask.transform = Transform3D(Basis.looking_at(dr.road.along[int(at)], Vector3.UP), pos + Vector3.UP * 0.95)
		for hit: Dictionary in space.intersect_shape(ask, 8):
			var what: CollisionObject3D = hit["collider"]
			if what != dr.car and not (what is Car) and not (what is KnockableCar) and what.collision_layer & Breakables.GROUND == 0:
				return false
		u += 3.0
	return true


## Left and right end of what one may drive on at a metre, and where the side for the own direction begins.
func _edges(q: Road, u: float) -> Vector4:
	var lo := INF
	var hi := -INF
	for lane in q.lanes:
		if u >= lane.from - 20.0 and u <= lane.to + 20.0:
			var m := lane.at(u)
			lo = minf(lo, m - lane.wide * 0.5)
			hi = maxf(hi, m + lane.wide * 0.5)
	var own := lo - 0.3
	lo = own
	hi += 0.5
	if q.number < 2:
		for part: Array in _shared[q.number]:
			if u > float(part[0]) + 5.0 and u < float(part[1]) - 5.0:
				lo -= 3.2
				break
	if q.number == 0:
		var w := track.width_at(track.index_at(u)) * 0.5 - 0.2
		lo = maxf(lo, -w)
		hi = w if hi > w - 3.5 else hi            # the strip at the edge too, where the road is wider than its lanes
	return Vector4(lo, hi, own, 0.0)


func _nobody_comes(dr: LaneDriver, end: float) -> bool:
	var here := dr.car.global_position
	var there := _place(dr.road, clampf(end, 0.0, dr.road.last()), 0.0)
	var needs := end + dr.half + 10.5 - dr.u            # metres until it is back on its side
	for o: LaneDriver in _streams[1 - dr.road.stream]:
		var p := o.car.global_position
		var reach := 24.0 + o.speed * lerpf(7.0, 3.5, clampf(dr.waited / 8.0, 0.0, 1.0))        # in the end they have to let it through
		# Two who stand for the same thing would wait for each other for ever: whoever has waited longer goes first.
		if o.speed < 0.1 and o.stands > 1.5 and o.waited < dr.waited - 1.0 and minf(p.distance_to(here), p.distance_to(there)) > 9.0 + o.half + dr.half:
			continue
		# And they must be able to stop before the place where it gets back, which is further on for a lorry.
		reach = maxf(reach, (needs + o.half + dr.half + 6.0) * clampf(o.speed / 3.0, 0.6, 1.0) + o.speed * 1.2 + o.speed * o.speed / 7.0)
		# Gone is only who has driven past the one that waits, not just past what stands in its way.
		if (p.distance_to(here) < reach or p.distance_to(there) < reach) and (p - here).dot(-o.car.global_basis.z) < o.half + dr.half + 3.0:
			return false
	# Nor somebody else already going round it from there, nor the player.
	var fore := (there - here).normalized()
	if target is RigidBody3D and (target as RigidBody3D).linear_velocity.dot(fore) < -3.0 and target.global_position.distance_to(there) < 200.0:
		return false
	for racer in Car.rivals:
		if racer.linear_velocity.dot(fore) < -3.0 and racer.global_position.distance_to(there) < 200.0:
			return false
	return true


# ---------------------------------------------------------------- crossings

## Before a place where two streams cross only one of them goes at a time, whoever is there first.
## Two that lie close behind each other are taken together, or it would stand in the first waiting for the second.
func _mind_crossings(dr: LaneDriver, all: Array) -> void:
	var kept := 0
	dr.short = false
	var crosses := dr.lane.crosses          # in order along the lane
	var k := 0
	while k < crosses.size():
		var bits := 0
		var way := INF                      # to the first of them it has not left behind
		var last := -INF
		var from := k
		while k < crosses.size() and (k == from or float(crosses[k][1]) - float(crosses[k - 1][1]) < 15.0):
			var there: float = float(crosses[k][1]) - dr.u - dr.half - 3.5
			if there > -(dr.half * 2.0 + 7.0 + float(_crossings[crosses[k][0]][6])):
				bits |= 1 << int(crosses[k][0])
				way = minf(way, there)
				last = there
			k += 1
		if bits == 0 or way > 25.0 + dr.speed * 4.0 or (dr.red and way > 0.0):
			continue
		var has := dr.mark & bits == bits
		if has and way > 1.0 and dr.speed < 1.0:
			has = false                     # held up before it: somebody else may go
		if not has:
			has = true
			for o: LaneDriver in all:
				if o != dr and o.mark & bits:
					for n in range(from, k):
						if o.mark & bits & (1 << int(crosses[n][0])) and _is_first(o, crosses[n][0]) != bool(crosses[n][2]):
							has = false
			# Not into it if the queue behind it leaves no room.
			if has and dr.leader_gap < last + 10.0 + dr.half * 2.0 and dr.leader_v < 2.0 and not (dr.leader_still and dr.round_until >= 0.0):
				has = false
				dr.short = dr.leader_still
			if way <= -2.5:
				has = true                  # it stands in it already: the others have to know
		if has:
			kept |= bits
		else:
			dr.limit = minf(dr.limit, _safe(way, 0.0))
	dr.mark = kept


## Whether a lane crosses another where a driver is or soon will be: no place to change lanes.
func _at_crossing(dr: LaneDriver, lane: Lane) -> bool:
	for c: Array in lane.crosses:
		var way: float = float(c[1]) - dr.u
		if way < 15.0 + dr.half + dr.speed * 3.0 and way > -dr.half - 5.0 - float(_crossings[c[0]][6]):
			return true
	return false


func _is_first(dr: LaneDriver, k: int) -> bool:
	for c: Array in dr.lane.crosses:
		if c[0] == k:
			return c[2]
	return false


# ---------------------------------------------------------------- traffic lights

## Finds the junctions where a stream crosses the player's way at a light. Everywhere else the lights that the traffic
## meets have green while the player is near, see StreetThings.
func _read_lights(things: StreetThings) -> void:
	_lights_read = true
	# Only the junctions with a crossing in them are looked at closely: a town has hundreds of lights.
	var near := {}
	for c: Array in _crossings:
		var at := _place(c[0], c[2], 0.0)
		for k in things.signals.size() / 8:
			if things.signals[k * 8 + 6] > 0.5 and Vector2(things.signals[k * 8] - at.x, things.signals[k * 8 + 2] - at.z).length_squared() < 60.0 * 60.0:
				near[things.signals[k * 8 + 5]] = true
	var met: Array = []          # [road, metre, light]
	for k in things.signals.size() / 8:
		var o := k * 8
		if not near.has(things.signals[o + 5]):
			continue
		var at := Vector3(things.signals[o], things.signals[o + 1], things.signals[o + 2])
		for q in roads:
			var u := _metre(q, at, -1.0)
			var off := at - q.points[int(u)]
			var along := q.along[int(u)]
			if Vector2(off.x, off.z).length() > 14.0 or absf(off.y) > 5.0 or along.x * things.signals[o + 3] + along.z * things.signals[o + 4] < 0.8:
				continue
			var lat := _lateral(q, u, at)
			if q.lanes.any(func(l: Lane) -> bool: return u > l.from - 15.0 and u < l.to + 15.0 and absf(l.at(u) - lat) < 6.0):
				met.append([q, u, k])
	var crossed := func(q: Road, u: float) -> bool:
		return _crossings.any(func(c: Array) -> bool: return (c[0] == q and c[2] > u and c[2] < u + 40.0) or (c[3] == q and c[5] > u and c[5] < u + 40.0))
	for across: bool in [true, false]:
		for m: Array in met:
			var o := int(m[2]) * 8
			var q: Road = m[0]
			if (things.signals[o + 6] > 0.5) != across or (across and not crossed.call(q, m[1])):
				continue
			var share := things.signals[o + 5] / things.cycle
			var which := -1
			for n in _junctions.size():
				if absf(_junctions[n].share - share) < 0.001:
					which = n
			if which < 0:
				if not across:
					continue
				var j := Junction.new()
				j.share = share
				which = _junctions.size()
				_junctions.append(j)
			if not across and q.number == 0:
				_junctions[which].u = m[1]
				_junctions[which].at = q.points[int(m[1])]
			for r in roads:
				for lane in r.lanes:
					if r == q and m[1] > lane.from - 1.0 and m[1] < lane.to + 1.0:
						lane.stops.append([m[1], which, across])
					elif not lane.next.is_empty() and roads[int(lane.next[0])] == q and _lane(q, lane.next[1], m[1]) == _lane(q, lane.next[1], lane.next[2]):
						lane.stops.append([float(m[1]) + lane.to - float(lane.next[2]), which, across])


## Lets those across over: once some wait there, and only while the player has gone by, stands, or is still far off.
func _tend_lights(things: StreetThings, me: float, my_speed: float, dt: float) -> void:
	_stood = _stood + dt if absf(my_speed) < 0.5 else 0.0
	var near := -1
	for n in _junctions.size():
		if _junctions[n].at.distance_squared_to(target.global_position) < LIGHTS_FROM * LIGHTS_FROM:
			near = n
	if near != _tended and _tended >= 0:
		_junctions[_tended].second = StreetThings.HELD.y
		_junctions[_tended].rest = 60.0
		things.turn = Vector2(-1.0, 0.0)
	_tended = near
	if near < 0:
		return
	var j := _junctions[near]
	var ahead := j.u - me
	var may := _stood > 3.0 or ahead < -6.0 or ahead > maxf(150.0, my_speed * 16.0)
	var waits := false
	for d in drivers:
		var dr := d as LaneDriver
		if dr.active and dr.d >= 0.0 and not dr.car.crashed:
			for stop: Array in dr.lane.stops:
				if stop[1] == near and stop[2] and float(stop[0]) - dr.u > 0.0 and float(stop[0]) - dr.u < 60.0:
					waits = true
	j.idle = 0.0 if waits else j.idle + dt
	var turns := StreetThings.SECOND           # when those across get their green
	if j.second == StreetThings.HELD.y:
		j.rest += dt
		if waits and may and j.rest > 15.0:
			j.second = StreetThings.GREEN[0]
	else:
		j.second += dt
		var over: float = turns + StreetThings.GREEN[1]
		if j.second > turns and j.second < over and (not may or (j.second > turns + 6.0 and j.idle > 4.0) or j.second > turns + 20.0):
			j.second = over
		elif j.second >= things.cycle:
			j.second = StreetThings.HELD.y
			j.rest = 0.0
	things.turn = Vector2(j.share, j.second)
	for side in 2:
		_shows[side] = {"green": 0, "amber": 1}.get(things.colour_at(j.second, side == 1), 2)


## Stops before a light that is not green, unless it is too late for that.
func _mind_lights(dr: LaneDriver) -> void:
	dr.red = false
	if _tended < 0:
		return
	for stop: Array in dr.lane.stops:
		var shows: int = _shows[1 if stop[2] else 0]
		if stop[1] != _tended or shows == 0:
			continue
		var way: float = float(stop[0]) - dr.u - dr.half - 1.0
		if way < -1.5 or way > 25.0 + dr.speed * 5.0 or (shows == 1 and way < dr.speed * dr.speed / 7.0):
			continue
		dr.red = true
		dr.limit = minf(dr.limit, _safe(way, 0.0, 3.0))


# ---------------------------------------------------------------- driving

func _physics_process(dt: float) -> void:
	var t0 := Perf.begin()
	_step(dt)
	Perf.end("traffic", t0)


func _step(dt: float) -> void:
	if not enabled or target == null or track == null or drivers.is_empty():
		return
	_tick += 1
	var things := StreetThings.instance
	if not _lights_read and things != null and not things.signals.is_empty():
		_read_lights(things)
	_hint = track.nearest_index(target.global_position, _hint)
	if track.points[_hint].distance_squared_to(target.global_position) > 60.0 * 60.0:
		_hint = track.nearest_index(target.global_position)
	var ours := _hint * track.spacing
	var me: Array = [ours, _opposite(ours)]
	var fill := _was_at < 0.0 or absf(ours - _was_at) > 100.0
	_was_at = ours
	var velocity := (target as RigidBody3D).linear_velocity if target is RigidBody3D else Vector3.ZERO
	var my_speed := velocity.dot(track.tangent(_hint))
	var dark := sky != null and sky.sun_elevation < 4.0

	_things = [[], []]
	var def: Variant = target.get("def")
	_add_thing(target, (def as CarDefinition).collision_size if def is CarDefinition else Vector3(1.8, 1.4, 4.4), velocity)
	for racer in Car.rivals:
		_add_thing(racer, racer.def.collision_size, racer.linear_velocity)
	for other in KnockableCar.all:
		if other.visible and other.crashed and other.global_position.y > -100.0 and other.global_position.distance_squared_to(target.global_position) < 1000.0 * 1000.0:
			_add_thing(other, other.def.collision_size, other.linear_velocity)
	for d in drivers:
		var dr := d as LaneDriver
		if dr.active and dr.d >= 0.0 and dr.over and not dr.car.crashed:
			_add_thing(dr.car, dr.car.def.collision_size, -dr.car.global_basis.z * dr.speed, maxf(dr.round_until + 9.0 - dr.s, 3.0) if dr.round_until >= 0.0 else 7.0)

	if _tick % 12 == 0 and not _junctions.is_empty() and things != null:
		_tend_lights(things, me[0], velocity.length(), dt * 12.0)
	# Who drives, in order along each stream.
	var all: Array = []
	var standing := 0
	_streams = [[], []]
	if _order.size() != drivers.size():
		_order = drivers.duplicate()
	for k in _order.size():
		var dr: LaneDriver = _order[k]
		if not dr.active:
			continue
		if dr.gone > 0:
			dr.gone -= 1
			continue
		if dr.car.crashed:
			_wrecked(dr, dt)
			continue
		if dr.d >= 0.0:
			var before := _before(dr, me)
			if (before > AHEAD + 60.0 or before < -BEHIND - 30.0 or (dr.dir < 0 and before < -BEHIND * 0.75)) and dr.car.global_position.distance_squared_to(target.global_position) > 250.0 * 250.0:
				dr.d = -1.0
				_park(dr.car)
			elif dr.stands > 1.0:
				if dr.dir > 0 and before < 0.0:
					standing += 1
				# A line that does not move is thinned out from its end, where the player does not see it.
				if dr.stands > 40.0 and dr.car.global_position.distance_squared_to(target.global_position) > 60.0 * 60.0 and not _in_view(dr.car.global_position):
					dr.d = -1.0
					_park(dr.car)
		if dr.d < 0.0:
			if not _enter(dr, me, my_speed, fill):
				if dr.car.visible:
					_park(dr.car)
				dr.gone = 20 + dr.slot
				continue
		if dr.car.live:
			# A real body for the moment: read back where physics has put it.
			dr.u = _metre(dr.road, dr.car.global_position, dr.u)
			dr.lat = _lateral(dr.road, dr.u, dr.car.global_position)
			dr.off = dr.lat - dr.lane.at(dr.u)
			_note(dr)
		all.append(dr)
		_streams[dr.road.stream].append(dr)
	for order: Array in _streams:
		for k in range(1, order.size()):
			var dr: LaneDriver = order[k]
			var at := k - 1
			while at >= 0 and (order[at] as LaneDriver).s > dr.s:
				order[at + 1] = order[at]
				at -= 1
			order[at + 1] = dr
	_queue = standing
	_order = _streams[0] + _streams[1]
	for dr in drivers:
		if not all.has(dr):
			_order.append(dr)
	# Those further off think and turn only every second or fourth step; in between they go on as they were.
	for order: Array in _streams:
		for place in order.size():
			var dr: LaneDriver = order[place]
			var away := dr.car.global_position.distance_squared_to(target.global_position)
			dr.near = dr.car.live or away < FULL * FULL
			dr.due += dt
			dr.owed += 1
			dr.fine = away < HALF * HALF
			var remote := away > REMOTE * REMOTE
			if dr.near or (_tick + dr.slot) % (2 if dr.fine else (8 if remote else 4)) == 0 or not dr.car.visible or dr.round_until >= 0.0 or dr.over:
				if dr.owed > 1:
					_roll(dr, dt * (dr.owed - 1))
				dr.owed = 0
				_drive(dr, order, place, all, dr.due)
				if dr.d >= 0.0:
					_pose_car(dr, dark, dr.due)
				dr.due = 0.0
			elif away < FAR * FAR or (_tick + dr.slot) % (4 if remote else 2) == 0:
				_roll(dr, dt * dr.owed)
				dr.owed = 0


## A step of a car that is far away: on along its lane, nothing else.
func _roll(dr: LaneDriver, dt: float) -> void:
	dr.speed = move_toward(dr.speed, dr.want, (HARD if dr.want < dr.speed else (1.3 if dr.lorry else 2.3)) * dt)
	dr.off += dr.slide * dt
	dr.rolled += dr.speed * dt
	var road := dr.road
	var i := clampi(int(dr.u), 0, road.points.size() - 2)
	dr.u = minf(dr.u + dr.speed * dt / clampf(1.0 - road.bend[i] * dr.lat, 0.3, 3.0), minf(dr.lane.to, road.last()) - 0.01)
	dr.lat = dr.lane.at(dr.u) + dr.off
	_note(dr, false)
	dr.lift = move_toward(dr.lift, dr.lift_to, dt)
	dr.car.global_position = _place(road, dr.u, dr.lat + dr.blown) + Vector3.UP * dr.lift


## A car that has been hit sits there with its hazard lights on. If it still stands on its wheels on the road, it
## gets going again after a while; otherwise it stays until the player has driven on.
func _wrecked(dr: LaneDriver, dt: float) -> void:
	var car := dr.car
	dr.wrecked_for += dt
	dr.mark = 0
	var away := car.global_position.distance_to(target.global_position)
	if dr.wrecked_for > 7.0 and away > 9.0 and car.global_transform.basis.y.y > 0.85 and car.linear_velocity.length() < 0.5:
		var u := _metre(dr.road, car.global_position, dr.u)
		if absf(u - dr.u) > 13.0:
			u = _metre(dr.road, car.global_position, -1.0)
		var lat := _lateral(dr.road, u, car.global_position)
		var best: Lane = null
		var least := 4.0
		for lane in dr.road.lanes:
			if lane.usable and u > lane.from and u < lane.to - 5.0 and absf(lane.at(u) - lat) < least:
				least = absf(lane.at(u) - lat)
				best = lane
		if best != null and absf(car.global_position.y - _place(dr.road, u, lat).y) < 1.5:
			dr.u = u
			dr.lane = best
			dr.lat = lat
			dr.off = lat - best.at(u)
			dr.to_lane = null
			dr.round_until = -1.0
			dr.speed = 0.0
			dr.slide = 0.0
			dr.recover = 4.0
			dr.askew = PI
			dr.wrecked_for = 0.0
			dr.lit = -1
			dr.basis = car.global_transform.basis.orthonormalized()
			dr.heading = Vector3.ZERO
			car.restore(car.global_transform)
			_note(dr)
			return
	if away > 300.0:
		dr.d = -1.0
		dr.wrecked_for = 0.0
		_park(car)


## `since`: seconds since the last time, for the clocks; the car itself moves by one step.
func _drive(dr: LaneDriver, order: Array, place: int, all: Array, since: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	var road := dr.road
	var i := clampi(int(dr.u), 0, road.points.size() - 2)
	var want := minf(road.fastest[i] * dr.keen, dr.most) * pace
	_look(dr, order, place, 25.0 + dr.speed * 5.0)
	_mind_lights(dr)
	_mind_crossings(dr, all)
	dr.honk_wait -= since
	# A lane that ends: slower towards its end, and no further than that.
	var left := _left_of_lane(dr, dr.lane)
	var runs_out := dr.lane.to > road.last() - 60.0          # not the lane but the road as we know it
	if left < 400.0 and (not runs_out or dr.car.global_position.distance_squared_to(target.global_position) < 200.0 * 200.0):
		dr.limit = minf(dr.limit, maxf(_safe(left - dr.half - 4.0, 0.0, 2.5), 0.0))
	# Whoever has not got over by then waits where there is still road enough to swing into the other lane.
	var way := dr.lane.over_by - dr.u
	if way > -3.0 and way < 400.0 and dr.held < 4.0:
		dr.limit = minf(dr.limit, _safe(way, 0.0, 2.5))
		if way < 3.0 and dr.speed < 0.1:
			dr.held += since                # somebody beside it all the time: then on past them, to the very end
	dr.think -= since
	if dr.think <= 0.0:
		dr.think = 0.25 + dr.caution * 0.1
		if dr.recover <= 0.0 and dr.round_until < 0.0:
			_consider(dr, order, want)
	if dr.to_lane != null:
		_move_over(dr, order, since)
	# Something stands in the way and there is no other lane.
	dr.waited = dr.waited + since if dr.leader_still and dr.speed < 2.0 else 0.0
	dr.stands = dr.stands + since if dr.speed < 0.1 else 0.0
	if dr.waited == 0.0:
		dr.asks = INF
	if dr.round_until < 0.0:
		dr.over = dr.over and absf(dr.off) > 0.6        # still on its way back
		dr.verge = dr.verge and absf(dr.off) > 0.6
		dr.stuck = dr.stuck + since if dr.leader_still and dr.leader_gap < (45.0 if dr.short else 22.0) and dr.speed < 2.0 and dr.recover <= 0.0 else minf(dr.stuck, 0.0)
		if dr.stuck > 1.5:
			dr.stuck = 0.8 + dr.caution * 0.4
			dr.to_lane = null
			_go_round(dr, order)
	elif dr.s > dr.round_until or dr.s < dr.round_until - 120.0:
		var home := dr.lane.at(dr.u)
		if dr.s > dr.round_until and not dr.over and not _free(dr, order, minf(home, dr.lat) + road.side - dr.wide * 0.5 - 0.2, maxf(home, dr.lat) + road.side + dr.wide * 0.5 + 0.2, 0.4, true):
			dr.round_until += 2.0           # somebody is beside it there: a little further on
		else:
			dr.round_until = -1.0
	if dr.round_until < 0.0:
		dr.off = dr.lat - dr.lane.at(dr.u)
	if dr.round_until >= 0.0:
		# Somebody else was quicker: leave it to them, and try again.
		dr.stuck = dr.stuck + since if dr.speed < 0.1 else 0.0
		if dr.stuck > 2.5:
			dr.stuck = -2.0 * dr.caution
			dr.round_until = -1.0
			dr.off = dr.lat - dr.lane.at(dr.u)
	if dr.round_until >= 0.0:
		want = minf(want, 4.5)
		dr.want_off = dr.swing - dr.lane.at(dr.u)
		if absf(dr.want_off - dr.off) > 0.3:
			want = minf(want, 2.5)
	else:
		dr.want_off = 0.0
		if dr.over or dr.verge:
			want = minf(want, 4.5)
		if dr.pulls:
			dr.pulls = absf(dr.off) > 0.8
			want = minf(want, 5.0)
	if dr.recover > 0.0:
		dr.recover -= since
		want = minf(want, 3.5 if dr.askew < 0.35 else 0.7)
	want = minf(want, dr.limit)
	dr.want = want
	var brake := want < dr.speed - 0.5
	dr.speed = move_toward(dr.speed, want, (HARD if want < dr.speed else (1.3 if dr.lorry else 2.3)) * dt)
	if brake != dr.braking:
		dr.braking = brake
		dr.car.visual.set_braking(brake)
	# Sideways as fast as the car can point across the road.
	var aside := dr.want_off - dr.off
	var tight := dr.round_until >= 0.0 or dr.over or dr.verge or dr.pulls
	var want_slide := clampf(aside * (1.8 if tight else 0.9), -1.0, 1.0) * minf(1.7, dr.speed * (0.5 if tight else 0.16))
	dr.slide = move_toward(dr.slide, want_slide, 2.2 * since)
	dr.off += dr.slide * dt
	var scale := clampf(1.0 - road.bend[i] * dr.lat, 0.3, 3.0)
	dr.u += dr.speed * dt / scale
	if dr.u >= dr.lane.to and not dr.lane.next.is_empty():
		var other: Road = roads[int(dr.lane.next[0])]
		var on := _lane(other, dr.lane.next[1], dr.lane.next[2])
		if on != null:
			# From the place it is at, so that nothing shows where the two lines do not meet to the centimetre.
			var here := _place(road, dr.u, dr.lane.at(dr.u) + dr.off)
			dr.u = maxf(_metre(other, here, float(dr.lane.next[2]) + dr.u - dr.lane.to), on.from)
			dr.road = other
			dr.lane = on
			dr.off = _lateral(other, dr.u, here) - on.at(dr.u)
			dr.to_lane = null
			dr.round_until = -1.0
	var end := minf(dr.lane.to, dr.road.last()) - 1.0
	if dr.u > end and dr.lane.next.is_empty():
		dr.u = end
		dr.speed = 0.0
	# The end of a road: it is gone once nobody is near, and as long as the player could see that, only at the very end.
	if dr.lane.next.is_empty() and dr.lane.to > dr.road.last() - 60.0 and dr.u > dr.road.last() - 60.0:
		var away := dr.car.global_position.distance_to(target.global_position)
		if away > 150.0 and (away > 550.0 or dr.u > end - 12.0 or not _in_view(dr.car.global_position)):
			dr.d = -1.0
			_park(dr.car)
			dr.gone = 30
			return
	dr.lat = dr.lane.at(dr.u) + dr.off
	_note(dr)


func _in_view(at: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.is_position_in_frustum(at)


func _pose_car(dr: LaneDriver, dark: bool, dt: float) -> void:
	var car := dr.car
	var road := dr.road
	var speed := dr.speed
	var i := clampi(int(dr.u), 0, road.points.size() - 2)
	var f := dr.u - i
	var t := road.along[i].lerp(road.along[i + 1], f).normalized()
	var right := road.right[i].lerp(road.right[i + 1], f)
	var bank := lerpf(road.bank[i], road.bank[i + 1], f)
	# Its lane may itself lead across the road's line.
	var drift := (dr.lane.at(dr.u + 2.0) - dr.lane.at(dr.u - 2.0)) * 0.25 * speed if dr.round_until < 0.0 else 0.0
	car.cruise = t * maxf(speed, 0.001) + right * (dr.slide + drift)
	var heading := (t * maxf(speed, 2.0) + right * (dr.slide + drift)).normalized()
	var basis := Basis.looking_at(heading, Vector3.UP).rotated(t, -bank)
	if dr.recover > 0.0:
		dr.basis = dr.basis.slerp(basis, 1.0 - exp(-1.6 * dt)).orthonormalized()
		dr.askew = dr.basis.z.angle_to(basis.z)
		basis = dr.basis
		heading = -basis.z
	var visual := car.visual
	var flat := Vector3(heading.x, 0, heading.z).normalized()
	if dr.heading != Vector3.ZERO:
		var yaw_rate := dr.heading.signed_angle_to(flat, Vector3.UP) / dt
		var want_steer := clampf(atan((car.def.rear_z - car.def.front_z) * yaw_rate / maxf(speed, 2.5)) * 2.5, -0.6, 0.6)
		dr.steer = lerpf(dr.steer, want_steer, 1.0 - exp(-8.0 * dt))
		if dr.fine:
			visual.wheel_nodes[0].rotation.y = dr.steer
			visual.wheel_nodes[1].rotation.y = dr.steer
	dr.heading = flat
	var inside := false
	for part: Array in road.covered:
		if dr.u > float(part[0]) - 15.0 and dr.u < float(part[1]) + 10.0:
			inside = true
	var lit := (1 if dark or inside or (sky != null and maxf(sky.murk, sky.snowing) > 0.02 + 0.12 * (1.0 - dr.caution)) else 0) + (2 if beams else 0)
	if lit != dr.lit or (_tick + dr.slot) % 64 < 2:          # now and then anyway: how bright they are changes with the weather
		dr.lit = lit
		visual.beams_allowed = beams
		visual.set_lights(lit & 1 == 1)
	var going := dr.want_off - dr.off
	if dr.to_lane != null:
		going = dr.to_lane.at(dr.u) - dr.lat
	visual.set_blink(going < -0.6, going > 0.6)
	var spin := (speed / Engine.physics_ticks_per_second + dr.rolled) / car.def.wheel_radius
	dr.rolled = 0.0
	if dr.fine:
		for w in visual.wheel_spinners:
			w.rotate_x(-spin)
	if wind != null and dr.fine:
		var shove := 0.0 if inside else wind.side_push(car.global_position, right, Weather.side_area(car.def), car.def.mass, speed)
		if dr.round_until >= 0.0:
			shove *= 0.25
		dr.blown = lerpf(dr.blown, clampf(shove * 0.42, -0.35, 0.35), 1.0 - exp(-1.4 * dt))
	var lat := dr.lat + dr.blown
	var pos := road.points[i].lerp(road.points[i + 1], f) + right * lat + Vector3.UP * (lat * tan(bank))
	# Beside our own road the heights are good to a hand or two: near the player the car stands on the ground there is.
	if (road.number > 0 or dr.verge) and (_tick + dr.slot) % 8 < 2 and car.global_position.distance_squared_to(target.global_position) < 200.0 * 200.0:
		var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.2, pos + Vector3.DOWN * 1.2, Breakables.GROUND))
		var off: float = hit["position"].y - pos.y if not hit.is_empty() else 0.0
		dr.lift_to = off if absf(off) < 0.5 else 0.0
	elif road.number == 0:
		dr.lift_to = 0.0
	dr.lift = move_toward(dr.lift, dr.lift_to, 1.0 / Engine.physics_ticks_per_second)
	pos.y += dr.lift
	if car.live:
		car.cruise.y += (pos.y + 0.04 - car.global_position.y) * 6.0
		var now := car.global_transform.basis
		car.turn = (now.z.cross(basis.z) + now.x.cross(basis.x) + now.y.cross(basis.y)) * 4.0
		return
	var first := not car.visible
	car.visible = true
	(car.get_child(1) as CollisionShape3D).disabled = false
	car.global_transform = Transform3D(basis, pos)
	if first:
		car.reset_physics_interpolation()
