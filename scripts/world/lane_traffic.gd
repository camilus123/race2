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
const EASY := 2.0               # m/s2 at which a driver brakes for a red light seen in time
const FIRM := 4.0               # and the most for one that turns amber: whoever would need more drives through
const SHARE: Array[float] = [1.1, 0.5, 1.1, 1.3]         # of the turns that fall due in a step, how many are taken in each of four
const LATE := Vector2(0.1, 1.6)     # seconds after the light has turned red in which one in a hurry still crosses the line
const DOZES_ONE_IN := 9         # and so many of those first in line do not see at once that it is green
const HEARD := 130.0            # metres from the player within which somebody uses the horn
const LONG := 3.6               # half the length from which on a vehicle is laid over its two axles in a bend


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
	var stops: Array = []       # [metre, number of the traffic light, lane left free for the player or null, metres before it where a pocket begins]
	var clear: Array = []       # [from, to]: junctions, crossings and tracks, where nobody may come to a stand
	var usable := true          # not a bus lane or a pocket for turning
	var over_by := INF          # where it ends: the last metre at which one can still move over to another lane

	func at(u: float) -> float:
		var f := clampf((u - first) / step, 0.0, lat.size() - 1.001)
		var i := int(f)
		return lerpf(lat[i], lat[i + 1], f - i)


class Road:
	var name := ""
	var number := 0
	var tight: Array = []       # [from, to, lane, lane, metres between their middles]: too close for a bus beside another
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
	var listed: Array = []                      # the same by their number in the file, with null for one left out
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
	var begs := 0               # which it waits for in the middle of a junction
	var red := false            # a traffic light holds it up
	var sits := Vector3.ZERO    # long ones: how far off its lane its middle is, for both axles to be on it
	var own := 0.0              # how far its axles follow the line it drives round something at, 1, and not its lane, 0
	var no_way: Array[float] = []       # long ones: the places across it has looked at and could not get past at
	var nose := 0.0             # long ones on the inside of a bend: how many metres of its road more than half its length
	var tail := 0.0             # it takes before and behind its middle, for there the lane is much shorter than that
	var gently := INF           # where across it stood close beside another one as it set off: gently until it is away from it
	var hopes := Vector3.INF    # long ones: it waits for a gap in those who come, and this is where they stop to let it through
	var past := {}              # long ones: what it found its way past, and where that stood then
	var leans := 0.0            # long ones: metres aside a metre it points, which comes after it has begun to go there
	var ease := 0.0             # m/s2 it has chosen to brake with for that
	var light := -1             # and for which light
	var late := -1              # the light it drives through although that is just turning red
	var dozes := 0.0            # seconds it takes longer to see that it is green
	var behind := Behind.NOTHING        # what it is held up by
	var patient := false        # a light close ahead is not green: whoever stands there waits for it too
	var sets_off := 0.0         # seconds since it could drive on, before it does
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
	# Only where there are very many, see _move_many():
	var since := 99             # steps since its last turn
	var turns := 2              # and after how many it is due
	var place := 0              # in its stream's order
	var far := false            # beyond FAR
	var on := 0.0               # metres it goes on in a step until its next turn
	var glide := Vector3.ZERO   # and where that takes it
	var till := -1.0            # the metre from which it needs a turn at once: its lane ends
	var body := false           # was a real body in the step before
	var tried := 0              # places tried for it so far
	var braking := false
	# What another core may know of the car itself, see _feel(), and what it wants of it, see _act():
	var at := Vector3.ZERO      # where it is, and how it stands there
	var faces := Basis.IDENTITY
	var going := Vector3.ZERO
	var real := false           # a real body for the moment: physics moves it
	var wreck := false
	var shown := false
	var apart := true           # to be looked at anew: something else than its driver has moved it
	var put := Put.NOT
	var runs := Vector3.ZERO    # the velocity and the rate of turn it is given
	var turning := Vector3.ZERO
	var spin := 0.0             # radians its wheels have turned
	var lamps := -1             # to be set to this, 1: on; below zero: as they are
	var blinks := 0             # -1 left, 1 right
	var ground_at := Vector3.INF          # how high the ground is there, it would like to know
	var across := Vector3.RIGHT # and how hard the wind pushes this way
	var shove := 0.0            # which was so much the last time
	var seeks := false          # a way round what stands before it,
	var seeks_over: Lane        # or past that into this lane


enum Behind {NOTHING, RACER, WRECK, DOZER}
enum Put {NOT, MOVED, POSED, PUSHED}


## Something in the way that no driver here steers: the player, a wreck.
class Thing:
	var who: Node3D
	var xf := Transform3D.IDENTITY
	var road: Road
	var on: Array = []          # all the roads it stands on, the same list for each of them
	var u := 0.0
	var s := 0.0
	var lo := 0.0
	var hi := 0.0
	var half := 2.2
	var size := Vector3.ZERO
	var middle := Vector3.ZERO
	var v := 0.0                # along the road
	var needs := 0.0            # metres it has still to go on this side
	var racer := false          # the player or another racer
	var drives := false         # somebody from the opposite way who is going round something on this side


var roads: Array[Road] = []
var paces := 0                  # for tests: respawns so far
var _beside := PackedFloat32Array()
var _every := 50.0
var _strip: Array = [[], []]    # stretches with a raised strip between the two directions, for each stream
var _shared: Array = [[], []]   # stretches where the opposite lanes lie on the same surface, for each stream
var _crossings: Array = []      # [road, lane name, metre, road, lane name, metre, how long they are too close]
var _lights: StreetThings       # whose traffic lights are minded
var _within := {}               # kinds that keep to a part of the drive: name -> for each stream the metres they may be on
var _me: Array = [0.0, 0.0]      # the player's metre along the drive and along the opposite way
var _my_speed := 0.0
var _fill := false              # it has just been put somewhere else
var _rate := 0.0                # how many have their turn in a step on average
var _may := 0.0                 # how many drivers may still have their turn, see _move_many()
var _order: Array = []          # all drivers as they were last in order: then little is left to sort
var _streams: Array = [[], []]
var _things: Array = [[], []]
var _hoping: Array = []      # the buses that wait for those who come to let them through
var _hints := {}
var _was_at := -1.0
var _all: Array = []            # who drives at the moment
var _queue := 0                 # how many of the player's way stand behind the player
var _tick := 0
var _still := OS.get_cmdline_user_args().has("--traffic-still")

# A step is three parts, as in Car: _feel() looks up everything that belongs to the engine or to somebody else, _think()
# works out what everybody does and touches nothing but what is kept here, _act() carries it out. The middle part, by far the
# longest, is done on another core while the rest of the game goes on, and is put to use at the start of the next step. So
# it comes out the same however long it takes, and the same as when it is all done on one core.
static var other_cores := not OS.get_cmdline_user_args().has("--one-core")
var _task := -1
var _ready_to_act := false
var _anew := true               # somebody else has had a hand in it: look at every car
var _later: Array[Callable] = []          # what is to be done to the cars, in this order
var _seekers: Array = []
var _here := Vector3.ZERO       # the player
var _moving := Vector3.ZERO
var _bodies: Array = []         # the player, the other racers, the wrecks: [who, where, definition, velocity]
var _racers: Array = []         # the other racers: [where, velocity]
var _planes: Array[Plane] = []  # of what the camera sees
var _clock := Vector3.ZERO      # of the traffic lights: a junction that is held, at which second, and that of the others
var _dark := false
var _murk := 0.0
var _beams := true
var _pace := 1.0
var _blows := false
var lates := 0                  # for tests: how many drove through at the last moment
var horns := {}                 # and why horns were sounded: how often
var _quiet := 0.0               # seconds until the next one may sound
var think_ms := 0.0             # what the last step took the other core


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
	var within: Dictionary = own.get("within", {})
	for name: String in within:
		var part: Array = within[name]
		_within[name] = [[float(part[0]), float(part[1])], [_opposite(part[1]), _opposite(part[0])]]
	var kinds := KnockableCar.variants(true)
	var busy: Array = []         # who comes on top of that at the highest setting
	for one: Array in own.get("busiest", []):
		for k in int(one[1]):
			busy.append(KnockableCar.named(one[0]))
	if kinds.is_empty() or roads.size() < 2:
		return
	for dir: int in [-1, 1]:
		for k in int(amounts[amounts.size() - 1][0 if dir < 0 else 1]):
			var kind: Dictionary = kinds[_rng.randi() % kinds.size()]
			if not busy.is_empty() and amounts.size() > 1 and k >= int(amounts[amounts.size() - 2][0 if dir < 0 else 1]):
				kind = busy[(k * 7 + (3 if dir > 0 else 0)) % busy.size()]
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
			if not busy.is_empty() and amounts.size() > 1 and k >= int(amounts[amounts.size() - 2][0 if dir < 0 else 1]):
				dr.car.visual.near_beams()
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
			q.listed.append(lane if lane.lat.size() > 1 else null)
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
	_keep_apart(doc.get("strip", []))
	for q in roads:
		_find_tight(q)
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
	_join()
	super.reset()
	_anew = true
	_seekers.clear()
	# Off the road at once: they are put down anew only after the next step, and the player may by then stand where one was.
	for dr: LaneDriver in drivers:
		dr.seeks = false
		_put_away(dr)
	for what in _later:
		what.call()
	_later.clear()
	_was_at = -1.0
	_all = []
	_hints.clear()


## Metres before the player, negative behind it, whichever way the car drives.
func _before(dr: LaneDriver, me: Array) -> float:
	return dr.s - me[0] if dr.dir > 0 else me[1] - dr.s


## Whether somebody who keeps to a part of the drive could come now: ahead of the player, and if it comes towards the
## player, then only while the player is on that part too, so that they meet there.
func _may_come(dr: LaneDriver, me: Array) -> bool:
	if not _within.has(dr.kind["name"]):
		return true
	var part: Array = _within[dr.kind["name"]][0]
	return me[0] < part[1] and me[0] + (ENTER.y if dr.dir > 0 else 0.0) > part[0]


## Whether a place on a road belongs to the part of the drive a kind keeps to. A road that parts or joins counts with
## the place where it does.
func _belongs(dr: LaneDriver, q: Road, u: float) -> bool:
	if not _within.has(dr.kind["name"]):
		return true
	var part: Array = _within[dr.kind["name"]][q.stream]
	var s := u + q.shift
	if q.number > 1:
		var meets: float = q.shift + (q.lanes[0].first if q.leaves else q.lanes[0].to)
		if meets < part[0] or meets > part[1]:
			return false
	return s >= part[0] and s <= part[1]


## Looks for a free place for a driver and puts it there. fill: anywhere around the player, for the start of a run.
## A few places at a time where there are many (some): dr.tried counts them.
func _enter(dr: LaneDriver, me: Array, my_speed: float, fill: bool, some := false) -> bool:
	var stream := 0 if dr.dir > 0 else 1
	for one in (2 if some and not fill else 8):
		var attempt := dr.tried
		dr.tried = (dr.tried + 1) & 7
		var before: float
		if _near_first:
			before = (25.0 + 45.0 * dr.slot) * (1.0 if dr.dir < 0 else 0.8) + attempt * 17.0
		elif fill:
			before = _rng.randf_range(-BEHIND * 0.9, ENTER.y)
			if before > -150.0 and before < 200.0:
				continue
		elif dr.dir < 0 or _queue > maxi(5, drivers.size() / 6):           # where they stand in line already nobody else comes from behind
			before = _rng.randf_range(ENTER.x, ENTER.y)
		else:
			# Ahead if the player catches them up there, from behind if they catch up the player.
			var on := _usual(stream, me[0] + ENTER.x)
			var back := _usual(stream, me[0] - ENTER_BEHIND.x)
			var ahead := maxf(my_speed - on, 0.0) + 0.5
			var behind := maxf(back - my_speed, 0.0) + 0.5
			before = _rng.randf_range(ENTER.x, ENTER.y) if _rng.randf() * (ahead + behind) < ahead else -_rng.randf_range(ENTER_BEHIND.x, ENTER_BEHIND.y + (0.0 if _lights == null or attempt < 3 else 30.0))
		var s: float = me[0] + before if dr.dir > 0 else me[1] - before
		# The lanes there, those of the roads that join or leave among them.
		var found: Array = []
		for q in roads:
			if q.stream != stream or (before < 0.0 and dr.dir > 0 and q.leaves and _lights != null):       # who has turned off already never gets to the player
				continue
			var u := s - q.shift
			for lane in q.lanes:
				if lane.usable and _belongs(dr, q, u) and u > lane.from + 5.0 and u < lane.to - 5.0 and (not lane.next.is_empty() or lane.to - u > 300.0):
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
		if not _near_first and at.distance_to(_here) < (180.0 if fill else 300.0):
			continue
		if _racers.any(func(racer: Array) -> bool: return (racer[0] as Vector3).distance_squared_to(at) < (60.0 * 60.0 if fill else 130.0 * 130.0)):
			continue
		var speed := minf(road.fastest[int(u)] * _pace, dr.most)
		var free := true
		for stop: Array in lane.stops:        # no faster than it could stop at a light
			var way: float = float(stop[0]) - u - dr.half
			if way > -dr.half * 2.0 - 4.0 and way < 12.0:
				free = false
			elif way > 0.0:
				speed = minf(speed, sqrt(2.0 * EASY * (way - 8.0)))
		for part: Array in lane.clear:
			if u > float(part[0]) - 12.0 and u < float(part[1]) + 12.0:
				free = false
		if not free:
			continue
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
		dr.begs = 0
		dr.ease = 0.0
		dr.sits = Vector3.ZERO
		dr.own = 0.0
		dr.leans = 0.0
		dr.nose = 0.0
		dr.tail = 0.0
		dr.gently = INF
		dr.hopes = Vector3.INF
		dr.past.clear()
		dr.no_way.clear()
		dr.patient = false
		dr.sets_off = 9.0
		dr.late = -1
		dr.dozes = 0.0
		dr.think = _rng.randf()
		dr.keen = _rng.randf_range(0.88, 1.12)
		dr.limit = INF
		dr.cruise = speed * dr.keen
		dr.owed = 0
		dr.since = 99
		dr.turns = 2
		dr.on = 0.0
		dr.body = false
		dr.tried = 0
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
		dr.at = at
		dr.faces = Basis.looking_at(road.along[int(u)], Vector3.UP)
		dr.real = false
		dr.wreck = false
		dr.seeks = false
		dr.seeks_over = null
		dr.shove = 0.0
		_later.append(_dress.bind(dr.car, KnockableCar.paint_for(dr.kind, _rng.randi(), PAINTS), Transform3D(dr.faces, at)))
		paces += 1
		return true
	return false


static func _dress(car: KnockableCar, paint: Color, at: Transform3D) -> void:
	car.visual.set_paint(paint)
	car.visual.repair()
	car.restore(at)


## Takes a car off the road.
func _put_away(dr: LaneDriver) -> void:
	_later.append(_park.bind(dr.car))
	dr.shown = false
	dr.real = false
	dr.wreck = false
	dr.put = Put.NOT
	dr.at = Vector3(0, -500, 0)


func _usual(stream: int, s: float) -> float:
	var q := roads[stream]
	return q.fastest[clampi(int(s), 0, q.points.size() - 1)] * _pace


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
	if dr.half > LONG:           # in a bend it takes more of the road than it is wide, and its nose goes ahead of it
		half_wide += minf(absf(dr.slide) / maxf(dr.speed, 1.0), 0.5) * dr.half * 0.3
		half_wide = maxf(half_wide, dr.wide * 0.5 + absf(dr.leans) * dr.half)          # it may stand at an angle
		half_wide += minf(absf(dr.road.bend[clampi(int(dr.u), 0, dr.road.bend.size() - 1)]) * dr.half * dr.half * 0.4, 0.8)
		dr.nose = _more_road(dr, 1.0)
		dr.tail = _more_road(dr, -1.0)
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

func _add_thing(who: Node3D, xf: Transform3D, def: CarDefinition, velocity: Vector3, needs := 0.0) -> void:
	var drives := needs > 0.0
	var pos := xf.origin
	var fore := -xf.basis.z
	var on: Array = []
	var size := def.collision_size if def != null else Vector3(1.8, 1.4, 4.4)
	var middle := def.collision_center if def != null else Vector3.ZERO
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
		thing.racer = who is Car
		thing.xf = xf
		thing.road = q
		thing.on = on
		on.append(q)
		thing.u = u
		thing.s = u + q.shift
		thing.size = size
		thing.middle = middle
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


## Stops for a bus that comes the other way and waits to get round something, if easing off is enough for that.
func _let_through(dr: LaneDriver) -> void:
	for o: LaneDriver in _hoping:
		if o.road.stream == dr.road.stream or o.hopes == Vector3.INF or dr.round_until >= 0.0 or dr.hopes != Vector3.INF:
			continue
		var way := o.hopes - dr.at
		var gap := way.length() - dr.half
		if gap > 90.0 or absf(way.y) > 4.0 or way.dot(-dr.faces.z) < 0.0 or gap < dr.speed * dr.speed / 6.0:
			continue
		dr.limit = minf(dr.limit, _safe(gap, 0.0, 2.0))


## How many metres of its road more than half its length a long one takes up before (1) or behind (-1) its middle.
func _more_road(dr: LaneDriver, way: float) -> float:
	var bend := dr.road.bend
	var last := bend.size() - 1
	var i := int(dr.u)
	if absf(bend[clampi(i, 0, last)]) < 0.01 and absf(bend[clampi(i + int(way * 4.0), 0, last)]) < 0.01 and absf(bend[clampi(i + int(way * 9.0), 0, last)]) < 0.01:
		return 0.0
	var to := dr.u
	for k in int(dr.half):
		to += way / clampf(1.0 - bend[clampi(int(to), 0, last)] * dr.lat, 0.3, 1.0)
	return maxf(absf(to - dr.u) - int(dr.half), 0.0)


## Looks along the road for who is in front in the strip from lo to hi.
func _look(dr: LaneDriver, order: Array, place: int, look: float) -> void:
	dr.limit = INF
	dr.leader_gap = INF
	dr.leader_v = 0.0
	dr.leader_still = false
	dr.behind = Behind.NOTHING
	var middle := (dr.lo + dr.hi) * 0.5
	for k in range(place + 1, order.size()):
		var o: LaneDriver = order[k]
		var gap := o.s - dr.s - o.half - dr.half
		if gap > look:
			break
		gap -= o.tail + dr.nose
		if not _together(dr.road, dr.s, o.road, o.s):
			continue
		var on := _drift(dr, o.road, o.u)
		if o.round_until >= 0.0:
			# It keeps to its strip past what it drives round: what counts is where this one will be by then.
			var then := _drift(dr, o.road, o.u + o.speed * 3.0)
			if absf(dr.lat + dr.road.side + then - (o.lo + o.hi) * 0.5) < absf(dr.lat + dr.road.side + on - (o.lo + o.hi) * 0.5):
				on = then
		var apart := o.hi + MARGIN * 0.5 < dr.lo + on or o.lo - MARGIN * 0.5 > dr.hi + on
		if apart and (dr.half > LONG or o.half > LONG) and not dr.road.tight.is_empty() and o.road == dr.road and o.lane != dr.lane and _too_tight(dr, o):
			apart = false             # one after the other there
		if apart:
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
			dr.leader_still = o.wreck
			dr.behind = Behind.WRECK if o.wreck else Behind.DOZER if o.dozes > 0.0 and o.speed < 0.3 and o.sets_off > 1.5 else Behind.NOTHING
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
			if dr.half > LONG or not dr.past.is_empty():
				# The whole of its way past this was looked at before it set off, see _long_way(): while that
				# still stands there it is not in the way, though it may be in the strip where the long one stands now.
				if dr.past.has(thing.who) and (dr.past[thing.who] as Vector3).distance_squared_to(thing.xf.origin) < 0.04:
					continue
			if dr.half > LONG:
				reach = dr.wide * 0.5 + 0.1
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
			if thing.racer and v < -8.0 and gap < 60.0 and dr.honk_wait <= 0.0:
				_honk(dr, "comes at it", 2, 7.0)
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
			dr.behind = Behind.RACER if thing.racer else Behind.NOTHING if thing.drives else Behind.WRECK


## How much further right than now a driver's lane lies at a metre of its road: lanes run together where they part or end.
func _drift(dr: LaneDriver, road: Road, u: float) -> float:
	return dr.lane.at(u) - dr.lane.at(dr.u) if road == dr.road and u <= dr.lane.to and u >= dr.lane.from else 0.0


## Whether a driver can move over to a strip without getting in anybody's way.
func _free(dr: LaneDriver, order: Array, lo: float, hi: float, hurry: float, past_things := false, away := 0.0) -> bool:
	var all_lo := lo
	var all_hi := hi
	for o: LaneDriver in order:
		if away != 0.0:
			var waits := o.speed < 0.1 and o.waited > 2.0 and o.round_until < 0.0
			lo = all_lo + (0.35 if waits and away < 0.0 else 0.0)
			hi = all_hi - (0.35 if waits and away > 0.0 else 0.0)
		var on := 0.0
		if o != dr and absf(dr.s - o.s) < 160.0:
			if o.s < dr.s:
				on = _drift(o, dr.road, dr.u)
			elif not past_things:       # the lanes may swing aside together before it gets there
				on = -_drift(dr, o.road, o.u)
		if o == dr or o.hi + on + MARGIN * 0.5 < lo or o.lo + on - MARGIN * 0.5 > hi:
			if o == dr or o.to_lane == null:
				continue
			var there := o.to_lane.at(o.u) + o.road.side + (on if o.s > dr.s else 0.0)
			if there + o.wide * 0.5 < lo or there - o.wide * 0.5 > hi:
				continue
		if absf(o.s - dr.s) > 160.0 or not _together(dr.road, dr.s, o.road, o.s):
			continue
		# Both stand before the same thing and want the same strip: the one in front drives away from the other, and goes.
		if past_things and o.speed < 0.1 and dr.speed < 0.1 and o.waited > 2.0 and dr.s - o.s > o.half + dr.half + 0.3:
			continue
		# Who comes up behind on the road this one has left, and does not leave it too.
		if o.road != dr.road and dr.road.leaves and dr.s > dr.road.joint + dr.road.clear and (o.lane.next.is_empty() or int(o.lane.next[0]) != dr.road.number):
			continue
		if not _room(dr, o.s - dr.s, o.half, o.speed, hurry):
			return false
	if past_things:
		return true
	for thing: Thing in _things[dr.road.stream]:
		if thing.who == dr.car or _twice(dr, thing) or not _together(dr.road, dr.s, thing.road, thing.s):
			continue
		var on := -_drift(dr, thing.road, thing.u) if absf(thing.s - dr.s) < 160.0 else 0.0
		if thing.hi + on + MARGIN < lo or thing.lo + on - MARGIN > hi:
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
	elif dr.speed > 0.5 and _takes_the_way(dr, order):
		hurry = 0.7
		for side: float in [1.0, -1.0]:
			var lane := _neighbour(dr, side)
			if choice == null and lane != null and _left_of_lane(dr, lane) > 250.0:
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
			if lane == null or (not dr.leader_still and _left_free(lane, dr.u)) or _left_of_lane(dr, lane) < 350.0 + dr.speed * 5.0 and not dr.leader_still:
				continue
			var middle := lane.at(dr.u) + dr.road.side
			# It has to be better there: nobody slow, and nothing that stands.
			var worth := true
			for o: LaneDriver in order:
				if o != dr and o.s > dr.s and o.s - dr.s < 40.0 + dr.speed * 2.0 and absf((o.lo + o.hi) * 0.5 - _drift(dr, o.road, o.u) - middle) < 1.8 and o.speed < want * 0.9 and _together(dr.road, dr.s, o.road, o.s):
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
	for part: Array in lane.clear:        # nor into a junction or onto a crossing, where it might have to stop
		if dr.u + dr.half + 5.0 + (0.0 if dr.must else dr.speed * 2.0) > float(part[0]) and dr.u - dr.half - 1.0 < float(part[1]):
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
	elif dr.must and dr.held >= 4.0 and dr.speed < 0.1 and dr.round_until < 0.0 and _free(dr, order, middle - dr.wide * 0.5, middle + dr.wide * 0.5, 0.25, true):
		_seek(dr, lane)


## At the very end of its lane, and only something that stands beside it keeps it from moving over: on straight past that,
## and then into the other lane, if its whole way there is free. Or it and all behind it would stand there for good.
func _past_and_over(dr: LaneDriver, lane: Lane) -> void:
	var row: Array = []
	var end := -INF
	for thing: Thing in _things[dr.road.stream]:
		if thing.who != dr.car and not thing.drives and not _twice(dr, thing) and absf(thing.v) < 1.0 and absf(thing.s - dr.s) < thing.half + dr.half + 12.0 and _together(dr.road, dr.s, thing.road, thing.s):
			row.append(thing)
			if thing.s - thing.half < dr.s + dr.half:
				end = maxf(end, thing.s + thing.half)
	if end == -INF:
		return
	var until := maxf(end + dr.half + 1.5, dr.s + 0.5)
	if dr.lat + dr.wide * 0.5 > _edges(dr.road, until - dr.road.shift).y + 0.3:
		return
	var old := dr.lane
	dr.lane = lane
	if _long_way(dr, row, dr.lat, until) == INF:
		dr.lane = old
		return
	dr.off = dr.lat - lane.at(dr.u)
	dr.swing = dr.lat
	dr.round_until = until
	dr.over = false
	dr.stuck = 0.0
	dr.to_lane = null
	dr.pulls = true
	dr.held = 0.0
	dr.think = 2.5
	dr.past.clear()
	for thing: Thing in row:
		if is_instance_valid(thing.who):
			dr.past[thing.who] = thing.xf.origin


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
	# And so does a bus that comes the other way: it takes some of this side too.
	var theirs := edge.z + (minf(bent * 15.0, 0.9) if bent > 0.004 and _bus_comes(dr) else 0.0)
	var spots: Array = [dr.lane.at(dr.u), dr.lane.at(end - dr.road.shift)]
	for thing: Thing in row:
		spots.append(thing.lo - side - need)
		spots.append(thing.hi - side + need)
	if dr.half > LONG:           # its nose and its middle swing out in a bend: a little further off may do
		for lat: float in spots.slice(2):
			spots.append_array([lat - 0.4, lat + 0.4, lat - 0.8, lat + 0.8, lat - 1.2, lat + 1.2])
	# Over to the other side only if no strip is in the way, neither there nor on the way back.
	var apart := _strip_between(dr.road, dr.u - dr.half, end - dr.road.shift + dr.half + 25.0)
	var best := INF
	var wish := INF
	var asks := INF
	var swing := 0.0
	var crosses := false
	var beside := false
	var looked := 0
	var more_to_see := false
	var gently := false
	var comes := false           # only for those who come it can not go
	for lat: float in spots:
		var out := maxf(edge.x - lat + dr.wide * 0.5, lat + dr.wide * 0.5 - edge.y)
		if out > more:
			continue
		if row.any(func(t: Thing) -> bool: return t.lo - side - need + 0.02 < lat and t.hi - side + need - 0.02 > lat):
			continue
		var over := lat - dr.wide * 0.5 < theirs          # on the side of those who come the other way
		if over and apart:
			continue
		var cost := absf(lat - dr.lat) + (4.0 if over else 0.0) + (3.0 if out > 0.0 else 0.0)
		if cost >= best:
			continue
		# Two that stand close beside each other and want past on either side of a thing would keep each other standing:
		# going away from one who waits too it may do without room to spare there, but then gently, for its tail swings out.
		var lo := minf(lat, dr.lat) + side - dr.wide * 0.5 - 0.35
		var hi := maxf(lat, dr.lat) + side + dr.wide * 0.5 + 0.35
		var gentle := false
		var free := _free(dr, order, lo, hi, 0.3, true)
		if not free and dr.half <= LONG and dr.speed < 0.1 and absf(lat - dr.lat) > 0.2:
			free = _free(dr, order, lo, hi, 0.3, true, signf(dr.lat - lat))
			gentle = free
		if not free:
			if not over and cost < wish:
				wish = cost
				asks = lat + side
			continue
		if over and not _nobody_comes(dr, end - dr.road.shift):
			comes = true
			continue
		if out > 0.0 and not _nobody_beside(dr, lat, near - dr.road.shift, end - dr.road.shift):
			continue
		if dr.half > LONG:
			if dr.no_way.any(func(other: float) -> bool: return absf(other - lat) < 0.05):
				continue
			if looked == 1:              # that takes a while: the others at its next look
				more_to_see = true
				continue
			looked += 1
		if out > -0.6 and not _open_ground(dr, lat, end - dr.road.shift):       # a rail or a wall may stand right at the edge
			if dr.half > LONG:
				dr.no_way.append(lat)
			continue
		if _across_there(dr, order, lat, end - dr.road.shift):
			continue
		if dr.half > LONG:
			var into := _long_way(dr, row, lat, end + dr.half + 1.5)
			if into == INF or into > 0.0 and not over and (apart or not _nobody_comes(dr, end - dr.road.shift)):
				dr.no_way.append(lat)
				comes = comes or into < INF and not apart
				continue
			over = over or into > 0.0         # its nose does, though its middle stays on this side
		best = cost
		gently = gentle
		beside = out > 0.0
		swing = lat
		crosses = over
	if not more_to_see or best < INF:
		dr.no_way.clear()
	else:
		dr.stuck = maxf(dr.stuck, 1.3)         # and that soon
	dr.asks = asks if best == INF and dr.waited > 4.0 else INF
	# A bus finds no gap for minutes where many come: after a while they let it through. Not for ever, if it still can not.
	if best < INF or dr.waited > 40.0:
		dr.hopes = Vector3.INF
	elif dr.half > LONG and comes and dr.waited > 8.0:
		dr.hopes = _place(dr.road, clampf(end - dr.road.shift + dr.half * 2.0 + 22.0, 0.0, dr.road.last()), 0.0)
	if best < INF:
		dr.over = crosses
		dr.gently = dr.lat if gently else INF
		dr.verge = beside
		dr.swing = swing
		dr.round_until = end + dr.half + 1.5
		dr.stuck = 0.0
		dr.past.clear()
		if dr.half > LONG:
			for thing: Thing in row:
				if is_instance_valid(thing.who):
					dr.past[thing.who] = thing.xf.origin


## Looking for a way asks the engine what stands beside the road, so it waits for _act().
func _seek(dr: LaneDriver, over: Lane = null) -> void:
	if not dr.seeks:
		_seekers.append(dr)
	dr.seeks = true
	dr.seeks_over = over


func _find_ways() -> void:
	for dr: LaneDriver in _seekers:
		if not dr.seeks:
			continue                # it has gone in the meantime
		var order: Array = _streams[dr.road.stream]
		if dr.d >= 0.0 and not dr.wreck and not dr.wreck:
			if dr.seeks_over == null:
				_go_round(dr, order)
			elif dr.seeks_over in dr.road.lanes:
				_past_and_over(dr, dr.seeks_over)
			if dr.round_until >= 0.0:
				dr.turns = 2
		dr.seeks = false
		dr.seeks_over = null
	_seekers.clear()


## How far a long one gets over to the side of those who come the other way, past what stands there at a place across,
## out of its lane and back into it; INF if it would touch what stands there. Laid over its axles as it will be,
## for its nose swings out, and in a bend its corners are nowhere near where the metres to the side say.
func _long_way(dr: LaneDriver, row: Array, to: float, until: float) -> float:
	const STEP := 1.2
	var road := dr.road
	var size := dr.car.def.collision_size
	var u := dr.u
	var lat := dr.lat
	var own := dr.own
	var leans := dr.leans
	var into := -INF
	var count := 0
	var ask := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x + 0.3, 1.1, size.z)
	ask.shape = box
	ask.collision_mask = 1
	while u + road.shift < until + dr.half * 2.0 + 4.0 and u < road.last() - 1.0:
		var out := u + road.shift < until
		var want := to if out else dr.lane.at(u)
		if not out and absf(want - lat) < 0.15:         # from here on it drives as it always does
			break
		var next := lat + clampf((want - lat) * 1.8, -1.0, 1.0) * 0.25 * STEP          # as it steers in _drive()
		leans = _turns_in(dr.car.def, leans, (next - lat) / STEP, STEP)
		var pose := _laid(dr, road, dr.lane, u, next - dr.lane.at(u), leans, own)
		for thing: Thing in row:
			if absf(thing.s - u - road.shift) < dr.half + thing.half + 4.0 and Traffic._touch(pose[0], pose[1], size, thing.xf, thing.middle, thing.size, 0.35):
				return INF
		count += 1
		if count % 4 == 1:            # nor a post or a rail beside the road
			ask.transform = Transform3D(Basis.looking_at(pose[1], Vector3.UP), pose[0] + Vector3.UP * 0.95)
			for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(ask, 8):
				if not hit["collider"] is Car and not hit["collider"] is KnockableCar:
					return INF
		var bent := absf(road.bend[clampi(int(u), 0, road.bend.size() - 1)]) * size.z * size.z * 0.25
		if next - size.x * 0.5 - absf(leans) * dr.half - bent < _edges(road, u).z + 0.8:         # near them at all
			for on: float in [size.z * 0.5, -size.z * 0.5]:
				var corner: Vector3 = pose[0] + pose[1] * on - (pose[1] as Vector3).cross(Vector3.UP).normalized() * size.x * 0.5
				into = maxf(into, _among_oncoming(road, u + on, corner))
		lat = next
		own = move_toward(own, 1.0 if out else 0.0, STEP / 4.0)
		u += STEP / clampf(1.0 - road.bend[clampi(int(u), 0, road.bend.size() - 1)] * lat, 0.3, 3.0)
	return into


## How far a place is inside the strip where those drive who come the other way on the same surface, a bus among them.
func _among_oncoming(road: Road, u: float, at: Vector3) -> float:
	if road.number > 1:
		return -INF
	var q := roads[1 - road.number]
	var m := _metre(q, at, _opposite(u))
	if not _shared[q.number].any(func(part: Array) -> bool: return m > part[0] and m < part[1]):
		return -INF
	var inner := INF
	for lane in q.lanes:
		if lane.usable and m > lane.from and m < lane.to:
			inner = minf(inner, lane.at(m))
	return _lateral(q, m, at) - (inner - 1.4)


## Whether a long one comes the other way and is not far off.
func _bus_comes(dr: LaneDriver) -> bool:
	var here := dr.at
	for o: LaneDriver in _streams[1 - dr.road.stream]:
		if o.half > LONG and o.at.distance_squared_to(here) < 110.0 * 110.0 and (here - o.at).dot(-o.faces.z) > -o.half - dr.half:
			return true
	return false


## Whether something stands beside a driver on its way back to its lane.
func _beside_it(dr: LaneDriver) -> bool:
	var home := dr.lane.at(dr.u)
	var lo := minf(home, dr.lat) + dr.road.side - dr.wide * 0.5
	var hi := maxf(home, dr.lat) + dr.road.side + dr.wide * 0.5
	for thing: Thing in _things[dr.road.stream]:
		if thing.who != dr.car and not thing.drives and not _twice(dr, thing) and absf(thing.s - dr.s) < thing.half + dr.half + 0.5 and thing.hi > lo and thing.lo < hi and _together(dr.road, dr.s, thing.road, thing.s):
			return true
	return false


## Whether somebody of a road that crosses or joins stands where a driver would swing out: nobody looks along the lanes for those.
func _across_there(dr: LaneDriver, order: Array, lat: float, end: float) -> bool:
	var here := dr.at
	var ahead := dr.road.along[clampi(int(dr.u), 0, dr.road.along.size() - 1)]
	var right := dr.road.right[clampi(int(dr.u), 0, dr.road.right.size() - 1)]
	for o: LaneDriver in order:
		if o == dr or o.road == dr.road or o.speed > 3.0 or o.at.distance_squared_to(here) > 45.0 * 45.0:
			continue
		var from := o.at - here
		var points := -o.faces.z
		for part: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var at := from + points * o.half * part
			var on := at.dot(ahead)
			var aside := at.dot(right) + dr.lat
			var tail := dr.half * 0.35 if on < dr.half else 0.0        # turning out, its back swings the other way
			if on > -dr.half and on < end - dr.u + dr.half + 2.0 and aside > minf(lat, dr.lat) - (dr.wide + o.wide) * 0.5 - 0.3 - tail and aside < maxf(lat, dr.lat) + (dr.wide + o.wide) * 0.5 + 0.3 + tail:
				return true
	return false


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
		if o.at.distance_to(spots[2]) > reach + 20.0:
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
	box.size = Vector3(dr.wide + 0.5, 1.1, 3.2)
	ask.shape = box
	ask.collision_mask = 1
	var u := dr.u + 3.0
	while u < end + dr.half * 2.0 + 4.5:          # as far as its nose comes before it turns in again
		var at := clampf(u, 0.0, dr.road.last())
		var pos := _place(dr.road, at, lat)
		for aside: float in [-0.45, 0.45]:
			var foot := pos + dr.road.right[int(at)] * dr.wide * aside
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 1.5, foot + Vector3.DOWN * 1.5, Breakables.GROUND))
			if hit.is_empty() or absf(hit["position"].y - foot.y) > 0.4:
				return false
		ask.transform = Transform3D(Basis.looking_at(dr.road.along[int(at)], Vector3.UP), pos + Vector3.UP * 0.85)
		for hit: Dictionary in space.intersect_shape(ask, 8):
			var what: CollisionObject3D = hit["collider"]
			if what != dr.car and not (what is Car) and not (what is KnockableCar):        # rails belong to the ground: the box begins above what one can drive over
				return false
		u += 3.0
	return true


## Left and right end of what one may drive on at a metre, and where the side for the own direction begins.
## Where two lanes of a road come so close to each other that a long vehicle does not fit beside another.
func _find_tight(q: Road) -> void:
	for i in q.lanes.size():
		for k in i:
			var a: Lane = q.lanes[i]
			var b: Lane = q.lanes[k]
			if not a.usable or not b.usable:
				continue
			var part: Array = []
			var u := maxf(a.from, b.from)
			while u <= minf(a.to, b.to):
				var between := absf(a.at(u) - b.at(u))
				# In a sharp corner a bus reaches over into the lane beside it.
				var turn := q.bend[clampi(int(u), 0, q.bend.size() - 1)]
				between -= minf(18.0 * absf(turn) / maxf(1.0 - turn * (a.at(u) if turn * a.at(u) > turn * b.at(u) else b.at(u)), 0.2), 2.0)
				if between < 3.0:
					if part.is_empty():
						part = [u - 5.0, u + 5.0, a, b, between]
						q.tight.append(part)
					part[1] = u + 5.0
					part[4] = minf(part[4], between)
				else:
					part = []
				u += 5.0


## Whether a driver may not be beside another one in the next metres, as their lanes come too close there.
func _too_tight(dr: LaneDriver, o: LaneDriver) -> bool:
	for part: Array in dr.road.tight:
		if (part[2] == dr.lane and part[3] == o.lane or part[2] == o.lane and part[3] == dr.lane) and (dr.wide + o.wide) * 0.5 + 0.4 > part[4]:
			if dr.u - dr.half < part[1] and dr.u + dr.half + 6.0 + dr.speed * 3.0 > part[0] and o.u - o.half - o.tail < part[1]:
				return true
	return false


## Where a raised strip stands between the two directions, [from, to] in metres of the drive: nobody drives over it.
func _keep_apart(strip: Array) -> void:
	_strip = [[], []]
	for part: Array in strip:
		_strip[0].append([float(part[0]), float(part[1])])
		_strip[1].push_front([_opposite(part[1]), _opposite(part[0])])


## Whether the strip stands anywhere between two metres of a road.
func _strip_between(q: Road, from: float, to: float) -> bool:
	if q.number > 1:
		return false
	for part: Array in _strip[q.number]:
		if to > float(part[0]) and from < float(part[1]):
			return true
	return false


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


## Whether those who come the other way drive on the same surface here, and not beyond a wall or a strip of grass.
func _both_ways(dr: LaneDriver) -> bool:
	return dr.road.number < 2 and _shared[dr.road.number].any(func(part: Array) -> bool: return dr.u > part[0] and dr.u < part[1])


func _nobody_comes(dr: LaneDriver, end: float) -> bool:
	var here := dr.at
	var there := _place(dr.road, clampf(end, 0.0, dr.road.last()), 0.0)
	var needs := end + dr.half + 10.5 + (7.0 if dr.half > LONG else 0.0) - dr.u            # metres until it is back on its side
	for o: LaneDriver in _streams[1 - dr.road.stream]:
		var p := o.at
		var reach := 24.0 + o.speed * lerpf(7.0, 3.5, clampf(dr.waited / 8.0, 0.0, 1.0))        # in the end they have to let it through
		# Two who stand for the same thing would wait for each other for ever: whoever has waited longer goes first.
		if o.speed < 0.1 and o.stands > 1.5 and o.waited < dr.waited - 1.0 and minf(p.distance_to(here), p.distance_to(there)) > 9.0 + o.half + dr.half:
			continue
		# And they must be able to stop before the place where it gets back, which is further on for a lorry.
		reach = maxf(reach, (needs + o.half + dr.half + 6.0) * clampf(o.speed / 3.0, 0.6, 1.0) + o.speed * 1.2 + o.speed * o.speed / 7.0)
		# Gone is only who has driven past the one that waits, not just past what stands in its way.
		if (p.distance_to(here) < reach or p.distance_to(there) < reach) and (p - here).dot(-o.faces.z) < o.half + dr.half + 3.0:
			return false
	# Nor somebody else already going round it from there, nor the player.
	var fore := (there - here).normalized()
	if _moving.dot(fore) < -3.0 and _here.distance_to(there) < 200.0:
		return false
	for racer: Array in _racers:
		if (racer[1] as Vector3).dot(fore) < -3.0 and (racer[0] as Vector3).distance_to(there) < 200.0:
			return false
	return true


# ---------------------------------------------------------------- crossings

## Before a place where two streams cross only one of them goes at a time, whoever is there first.
## Two that lie close behind each other are taken together, or it would stand in the first waiting for the second.
func _mind_crossings(dr: LaneDriver, all: Array) -> void:
	var kept := 0
	var begs := 0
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
		if has and way > 1.0 and dr.speed < 1.0 and not _past_light(dr):
			has = false                     # held up before it: somebody else may go
		var inside := _lights != null and _past_light(dr)
		if has and not inside and way > 3.0 + dr.speed * dr.speed / 6.0 and all.any(func(o: LaneDriver) -> bool: return o != dr and o.begs & bits):
			has = false                     # somebody stands in the middle of the junction for it
		if not has:
			has = true
			for o: LaneDriver in all:
				if o != dr and not inside and o.begs & bits:
					has = false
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
			if inside and dr.speed < 3.0:
				begs |= bits
	dr.mark = kept
	dr.begs = begs


## Whether a lane crosses another where a driver is or soon will be: no place to change lanes.
func _at_crossing(dr: LaneDriver, lane: Lane) -> bool:
	for c: Array in lane.crosses:
		var way: float = float(c[1]) - dr.u
		if way < 15.0 + dr.half + dr.speed * 3.0 and way > -dr.half - 5.0 - float(_crossings[c[0]][6]):
			return true
	return false


## Whether a driver is in a junction already: it leaves that before others get their green.
func _past_light(dr: LaneDriver) -> bool:
	for part: Array in dr.lane.clear:
		if dr.u + dr.half > float(part[0]) + 1.0 and dr.u - dr.half < float(part[1]):
			return true
	return false


func _is_first(dr: LaneDriver, k: int) -> bool:
	for c: Array in dr.lane.crosses:
		if c[0] == k:
			return c[2]
	return false


# ---------------------------------------------------------------- traffic lights

## Takes over where the lanes stop at the lights and what they have to keep clear, for each lane and for the one that
## leads into it.
func _read_lights(things: StreetThings) -> void:
	_lights = things
	for what: Array in [things.stops, things.kept_clear]:
		for row: Array in what:
			var q := roads[int(row[0])]
			var lane: Lane = q.listed[int(row[1])]
			if lane == null:
				continue
			_put_mark(lane, row, 0.0, what == things.stops)
			for other in roads:
				for before in other.lanes:
					if not before.next.is_empty() and roads[int(before.next[0])] == q and _lane(q, before.next[1], before.next[2]) == lane and float(row[2]) > float(before.next[2]):
						_put_mark(before, row, before.to - float(before.next[2]), what == things.stops)
	for q in roads:
		for lane in q.lanes:
			for list: Array in [lane.stops, lane.clear]:
				list.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	# Where the drive has two lanes or more, a line at a red light leaves the player a way past it: one lane stays free, or
	# as much of it as leads to the pocket for those who turn.
	var q := roads[0]
	for lane in q.lanes:
		for stop: Array in lane.stops:
			var beside := q.lanes.filter(func(l: Lane) -> bool: return l.usable and l.stops.any(func(o: Array) -> bool: return o[1] == stop[1]))
			if beside.size() < 2:
				continue
			var u := float(stop[0])
			beside.sort_custom(func(a: Lane, b: Lane) -> bool: return a.at(u) < b.at(u))
			stop[2] = beside[0]
			for pocket in q.lanes:
				if not pocket.usable and u > pocket.from + 20.0 and u < pocket.to + 12.0:
					var right := pocket.at(pocket.to) > (beside[0] as Lane).at(pocket.to)
					if u - pocket.from > float(stop[3]):
						stop[2] = beside[-1 if right else 0]
						stop[3] = u - pocket.from


func _put_mark(lane: Lane, row: Array, shift: float, stops: bool) -> void:
	if stops:
		lane.stops.append([float(row[2]) + shift, int(row[3]), null, 0.0])
	else:
		lane.clear.append([float(row[2]) + shift, float(row[3]) + shift])


## The second of its cycle at which a traffic light is in this step.
func _second(k: int) -> float:
	return _clock.y if _lights.signals[k * 8 + 7] == _clock.x else _clock.z


## StreetThings.stays_green(), for this step.
func _stays_green(k: int) -> float:
	return maxf(_lights.signals[k * 8 + 6] - fposmod(_second(k) - _lights.signals[k * 8 + 5], _lights.cycle), 0.0)


## Stops before a light that is not green, unless it is too late for that: gently if it was seen in time.
func _mind_lights(dr: LaneDriver) -> void:
	dr.red = false
	dr.patient = false
	if _lights == null:
		return
	for stop: Array in dr.lane.stops:
		var way: float = float(stop[0]) - dr.u - dr.half - 0.6
		if way < -1.2:
			if dr.late == int(stop[1]):
				_slipped_through(dr)
			continue
		if way > 30.0 + dr.speed * 6.0:
			break
		var shows := _lights.colour_at(_lights.signals, stop[1], _second(stop[1]))
		if shows == "green":
			continue
		dr.patient = way < 60.0
		if way < 0.0 and dr.speed > 1.5:
			continue                    # past the line already
		if dr.late == int(stop[1]):
			# It gives up if it is held up, as long as it can still stop before the line.
			if way < dr.speed * dr.speed / (2.0 * HARD) + 0.5 or (dr.speed > 5.0 and _goes_before(dr, way, 15.0) and _after_red(stop[1], way, dr.speed) < LATE.y + 0.2):
				continue
			dr.late = -1                # held up: it is too late after all
		elif shows == "amber" and dr.ease == 0.0 and _in_a_hurry(dr, stop[1], way):
			dr.late = stop[1]
			continue
		if dr.light != int(stop[1]):
			dr.light = stop[1]
			dr.ease = 0.0
		if shows == "amber" and dr.ease == 0.0 and dr.speed * dr.speed > 2.0 * FIRM * way and way < dr.speed * 2.8:
			continue
		if dr.ease == 0.0:
			dr.ease = clampf(dr.speed * dr.speed / (2.0 * maxf(way, 0.2)), EASY, HARD)
		dr.red = true
		dr.limit = minf(dr.limit, sqrt(2.0 * dr.ease * maxf(way, 0.0)))
		return
	dr.ease = 0.0


## Who comes to a light that has just turned amber, would reach it just after it has turned red and has nobody before it
## drives on all the same. Nobody with a lorry or a bus does.
func _in_a_hurry(dr: LaneDriver, light: int, way: float) -> bool:
	if dr.lorry or dr.half > LONG or dr.speed < 8.0 or not _goes_before(dr, way, 25.0) or dr.round_until >= 0.0 or dr.to_lane != null or dr.recover > 0.0:
		return false
	var after := _after_red(light, way, dr.speed)
	return after > LATE.x and after < LATE.y


## How many seconds after a light that is amber or has just been so has turned red somebody gets to its line.
func _after_red(light: int, way: float, speed: float) -> float:
	var since := fposmod(_second(light) - _lights.signals[light * 8 + 5], _lights.cycle) - _lights.signals[light * 8 + 6]       # it is amber
	return way / speed + since - StreetThings.AMBER


## Whoever is before it is over the line of a light already and drives on, or is so many metres past that.
func _goes_before(dr: LaneDriver, way: float, past: float) -> bool:
	return dr.leader_gap > way + (1.0 if dr.leader_v > 8.0 and not dr.leader_still else past)


## It is over the line: somebody who stands there and sees it lets it know.
func _slipped_through(dr: LaneDriver) -> void:
	dr.late = -1
	lates += 1
	if dr.at.distance_squared_to(_here) > HEARD * HEARD:
		return
	for o: LaneDriver in _all:
		if o != dr and not o.wreck and o.speed < 0.5 and o.road != dr.road and o.at.distance_squared_to(dr.at) < 35.0 * 35.0 and (dr.at - o.at).dot(-o.faces.z) > 0.0:
			_honk(o, "drove through on red", 1, 6.0)
			return


## Sounds its horn, if the player can hear it and nobody else has only just done so. how: see Traffic.honked.
func _honk(dr: LaneDriver, why: String, how: int, wait: float) -> void:
	if dr.honk_wait > 0.0 or dr.at.distance_squared_to(_here) > HEARD * HEARD or (_quiet > 0.0 and how < 2):
		return
	dr.honk_wait = wait
	_quiet = 1.2
	honks += 1
	horns[why] = int(horns.get(why, 0)) + 1
	_later.append(honked.emit.bind(dr.car, how))


## Who is held up for no good reason, or has to brake hard for a racer, says so with the horn.
func _complain(dr: LaneDriver) -> void:
	if dr.behind == Behind.NOTHING or dr.honk_wait > 0.0 or dr.round_until >= 0.0 or dr.recover > 0.0:
		return
	if dr.behind == Behind.RACER and dr.speed > 5.0 and dr.leader_gap < dr.speed * 0.9 and dr.limit < dr.speed - 3.0:
		_honk(dr, "has to brake hard", 1, 6.0)
	elif dr.behind == Behind.DOZER:
		if dr.leader_gap < 6.0 and dr.speed < 0.3:
			_honk(dr, "nobody sets off", 0, 8.0)
	elif dr.leader_gap < 20.0 and dr.waited > (2.0 + 2.5 * dr.caution if dr.behind == Behind.RACER else 6.0 + 8.0 * dr.caution):
		var long := dr.waited > 8.0
		_honk(dr, "a racer stands there" if dr.behind == Behind.RACER else "a wreck stands there", 2 if long and dr.caution < 0.4 else 1 if long or dr.caution < 0.5 else 0, 4.0 + 7.0 * dr.caution + (0.0 if dr.behind == Behind.RACER else 8.0))


## How far a driver has to look to see whether there is room behind the junction it comes to.
func _far_side(dr: LaneDriver) -> float:
	for part: Array in dr.lane.clear:
		var way: float = float(part[0]) - dr.u - dr.half
		if way > -0.5:
			return float(part[1]) - dr.u + dr.half + 12.0 if way < 12.0 + dr.speed * 3.0 else 0.0
	return 0.0


## Nobody drives into a junction, onto a crossing or a railway track that it could not leave again.
func _keep_clear(dr: LaneDriver, order: Array, place: int) -> void:
	if dr.leader_still or dr.round_until >= 0.0:
		return                          # what stands there will not go on: past it as far as there is a way
	for part: Array in dr.lane.clear:
		var way: float = float(part[0]) - dr.u - dr.half - 0.4
		if way < -0.6:
			continue
		if way > 12.0 + dr.speed * 3.0:
			return
		var needs := float(part[1]) + dr.half * 2.0 + 1.0
		var full := dr.leader_gap < INF and dr.leader_v < 5.0 and dr.u + dr.half + dr.leader_gap - GAP + dr.leader_v * 2.5 < needs
		if not full and _lights != null:
			# Up to the next light, unless that stays green long enough: is there room behind those who will wait there?
			for stop: Array in dr.lane.stops:
				var room := float(stop[0]) - float(part[1])
				if room < 0.0:
					continue
				if room > 150.0:
					break
				var others := 0
				for k in range(place + 1, order.size()):
					var o: LaneDriver = order[k]
					if o.road == dr.road and o.u > stop[0]:
						break
					if o.lane == dr.lane:
						room -= o.half * 2.0 + GAP
						others += 1
				full = room < dr.half * 2.0 + 1.0 and _stays_green(stop[1]) < (float(stop[0]) - dr.u) / maxf(dr.speed, 7.0) + others * 2.0 + 4.5
				break
		if not full and _lights != null:
			# Nor if those who give way further on stand back to here.
			for c: Array in dr.lane.crosses:
				var room := float(c[1]) - 4.0 - float(part[1])
				if room < 0.0:
					continue
				if room < 80.0:
					for k in range(place + 1, order.size()):
						var o: LaneDriver = order[k]
						if o.road == dr.road and o.u > float(c[1]):
							break
						if o.lane == dr.lane:
							room -= o.half * 2.0 + GAP
					full = room < dr.half * 2.0 + 1.0
				break
		if full and way > dr.speed * dr.speed / (2.0 * HARD):
			# As hard as it takes, for the place it will be at by its next look: worked out for here it would come to the speed it has.
			dr.limit = minf(dr.limit, sqrt(2.0 * maxf(EASY, dr.speed * dr.speed / (2.0 * maxf(way, 0.2))) * maxf(way - dr.speed * 0.15, 0.0)) if way > 0.3 else 0.0)
		return


## Whether a driver of the player's way would stand at the next light in the lane that is left free there.
func _takes_the_way(dr: LaneDriver, order: Array) -> bool:
	if dr.dir < 0 or dr.road.number != 0 or _lights == null:
		return false
	for stop: Array in dr.lane.stops:
		var way: float = float(stop[0]) - dr.u - dr.half
		if way < 1.0:
			continue
		if way > 190.0 or stop[2] != dr.lane:
			return false
		var place := float(stop[0])
		for o: LaneDriver in order:
			if o.lane == dr.lane and o.u > dr.u and o.u < stop[0] and o.speed < 3.0:
				place = minf(place, o.u - o.half - GAP)
		if float(stop[0]) - place + dr.half * 2.0 < float(stop[3]) - 14.0:
			return false                # there it stands beside the pocket
		return place < float(stop[0]) - 1.0 or _lights.colour_at(_lights.signals, stop[1], _clock.z + way / maxf(dr.speed, 6.0)) != "green"
	return false


## Whether a lane is the one to be left free at a light close ahead.
func _left_free(lane: Lane, u: float) -> bool:
	return lane.stops.any(func(stop: Array) -> bool: return stop[2] == lane and stop[0] > u and stop[0] < u + 190.0)


# ---------------------------------------------------------------- driving

func _physics_process(dt: float) -> void:
	_join()
	if not enabled or target == null or track == null or drivers.is_empty():
		return
	var t0 := Perf.begin()
	_feel()
	Perf.end("traffic", t0)
	_ready_to_act = true
	if other_cores:
		_task = WorkerThreadPool.add_task(_think.bind(dt), true, "traffic")
	else:
		t0 = Perf.begin()
		_think(dt)
		Perf.end("traffic's thinking", t0)


## What was worked out since the last step is carried out. Whoever wants to change anything here from outside calls this first.
func _join() -> void:
	_wait_for_it()
	if not _ready_to_act:
		return
	_ready_to_act = false
	var t0 := Perf.begin()
	_act()
	Perf.end("traffic", t0)


func _wait_for_it() -> void:
	if _task >= 0:
		var t0 := Perf.begin()
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		Perf.end("waiting for the traffic", t0)


func _exit_tree() -> void:
	_wait_for_it()


func set_amount(value: int) -> void:
	_join()
	super(value)
	_anew = true


func make_room(at: Transform3D, size: Vector3) -> void:
	_join()
	super(at, size)
	_anew = true


## Everything a step needs to know of what is not kept here.
func _feel() -> void:
	if _lights == null and StreetThings.instance != null and not StreetThings.instance.signals.is_empty():
		_read_lights(StreetThings.instance)
	if _lights != null:
		_clock = Vector3(_lights.turn.x, _lights.turn.y, _lights.clock)
	_dark = sky != null and sky.sun_elevation < 4.0
	_murk = maxf(sky.murk, sky.snowing) if sky != null else 0.0
	_beams = beams
	_pace = pace
	_blows = wind != null
	_here = target.global_position
	_moving = (target as RigidBody3D).linear_velocity if target is RigidBody3D else Vector3.ZERO
	var cam := get_viewport().get_camera_3d()
	_planes = cam.get_frustum() if cam != null else ([] as Array[Plane])
	_bodies = [[target, target.global_transform, target.get("def") as CarDefinition, _moving]]
	_racers = []
	for racer in Car.rivals:
		_bodies.append([racer, racer.global_transform, racer.def, racer.linear_velocity])
		_racers.append([racer.global_position, racer.linear_velocity])
	for other in KnockableCar.all:
		if other.crashed and other.visible:
			var xf := other.global_transform
			if xf.origin.y > -100.0 and xf.origin.distance_squared_to(_here) < 1000.0 * 1000.0:
				_bodies.append([other, xf, other.def, other.linear_velocity])
	for d in drivers:
		var dr := d as LaneDriver
		if not dr.active:
			continue
		var car := dr.car
		dr.real = car.live
		dr.wreck = car.crashed
		if dr.real or dr.wreck or dr.apart or _anew:
			var xf := car.global_transform
			dr.at = xf.origin
			dr.faces = xf.basis
			dr.going = car.linear_velocity
			dr.shown = car.visible
			dr.apart = dr.real or dr.wreck          # and once more when it no longer is
	_anew = false


## On another core.
func _think(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_step(dt)
	think_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _act() -> void:
	for what in _later:
		what.call()
	_later.clear()
	for d in drivers:
		var dr := d as LaneDriver
		if dr.put == Put.NOT:
			continue
		var put := dr.put
		dr.put = Put.NOT
		var car := dr.car
		if car.crashed or not dr.active:
			continue                # hit in the meantime
		if put == Put.MOVED:
			if not car.live:
				car.global_position = dr.at
			continue
		car.cruise = dr.runs
		var visual := car.visual
		if dr.fine:
			visual.wheel_nodes[0].rotation.y = dr.steer
			visual.wheel_nodes[1].rotation.y = dr.steer
			for w in visual.wheel_spinners:
				w.rotate_x(-dr.spin)
			if wind != null:
				dr.shove = wind.side_push(dr.at, dr.across, Weather.side_area(car.def), car.def.mass, dr.speed)
		if dr.lamps >= 0:
			visual.beams_allowed = beams
			visual.set_lights(dr.lamps == 1)
			dr.lamps = -1
		visual.set_braking(dr.braking)
		visual.set_blink(dr.blinks < 0, dr.blinks > 0)
		if dr.ground_at != Vector3.INF:
			var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(dr.ground_at + Vector3.UP * 1.2, dr.ground_at + Vector3.DOWN * 1.2, Breakables.GROUND))
			var off: float = hit["position"].y - dr.ground_at.y if not hit.is_empty() else 0.0
			dr.lift_to = off if absf(off) < 0.5 else 0.0
			dr.ground_at = Vector3.INF
		if put == Put.PUSHED:
			car.turn = dr.turning
			continue
		if car.live:
			continue                # since a moment ago: physics has it
		var first := not car.visible
		if first:
			car.visible = true
			(car.get_child(1) as CollisionShape3D).disabled = false
		car.global_transform = Transform3D(dr.faces, dr.at)
		if first:
			car.reset_physics_interpolation()
	_find_ways()


func _step(dt: float) -> void:
	_tick += 1
	_quiet -= dt
	var dark := _dark
	var many := amount > 1 and drivers.size() > 40      # then the work is spread over the steps
	var phase := _tick & 3
	if not many or _all.is_empty():
		_find_player()
		_find_things()
		_line_up(dt, many)
	elif phase == 1 and not _fill:
		_line_up(dt * 4.0, true)
	elif phase & 1 == 0:
		_find_player()
		_find_things()
		if _fill:
			_line_up(dt, true)
	if many:
		_move_many(dt, dark, phase)
	else:
		_move(dt, dark)


## Where the player is along the drive, and whether it has been put somewhere else.
func _find_player() -> void:
	_hint = track.nearest_index(_here, _hint)
	if track.points[_hint].distance_squared_to(_here) > 60.0 * 60.0:
		_hint = track.nearest_index(_here)
	var ours := _hint * track.spacing
	_me = [ours, _opposite(ours)]
	_fill = _was_at < 0.0 or absf(ours - _was_at) > 100.0
	_was_at = ours


## What stands or drives in the way that is not one of the drivers here.
func _find_things() -> void:
	_my_speed = _moving.dot(track.tangent(_hint))
	_things = [[], []]
	_hoping.clear()
	for b: Array in _bodies:
		_add_thing(b[0], b[1], b[2], b[3])
	for d in drivers:
		var dr := d as LaneDriver
		if dr.active and dr.hopes != Vector3.INF and not dr.wreck:
			_hoping.append(dr)
		if dr.active and dr.d >= 0.0 and dr.over and not dr.wreck:
			_add_thing(dr.car, Transform3D(dr.faces, dr.at), dr.car.def, -dr.faces.z * dr.speed, maxf(dr.round_until + 9.0 - dr.s, 3.0) + (7.0 if dr.half > LONG else 0.0) if dr.round_until >= 0.0 else (12.0 if dr.half > LONG else 7.0))
			# And those who come see where it is going to, not only where it is: what is left for it is their right.
			if dr.round_until >= 0.0 and dr.swing < dr.lat:
				for thing: Thing in _things[1 - dr.road.stream]:
					if thing.who == dr.car:
						thing.hi += dr.lat - dr.swing + (0.5 if dr.half > LONG else 0.0)


## Who drives, in order along each stream: some go, others come. dt: seconds since that was last looked at.
func _line_up(dt: float, many: bool) -> void:
	var me := _me
	var my_speed := _my_speed
	var fill := _fill
	var all: Array = []
	var standing := 0
	_rate = 0.0
	var tries := 0               # to find a place, this step
	_streams = [[], []]
	if _order.size() != drivers.size():
		_order = drivers.duplicate()
	for k in _order.size():
		var dr: LaneDriver = _order[k]
		if not dr.active:
			continue
		if dr.gone > 0:
			dr.gone -= 4 if many else 1
			continue
		if dr.wreck:
			_wrecked(dr, dt)
			continue
		if dr.d >= 0.0:
			var before := _before(dr, me)
			if (before > AHEAD + 60.0 or before < -BEHIND - 30.0 or (dr.dir < 0 and before < -BEHIND * 0.75)) and dr.at.distance_squared_to(_here) > 250.0 * 250.0:
				dr.d = -1.0
				_put_away(dr)
			elif not _belongs(dr, dr.road, dr.u) and dr.at.distance_squared_to(_here) > 120.0 * 120.0 and not _in_view(dr.at):
				dr.d = -1.0         # a city bus that has left the city
				_put_away(dr)
			elif dr.stands > 1.0:
				if dr.dir > 0 and before < 0.0:
					standing += 2 if many else 1
				# A line that does not move is thinned out from its end, where the player does not see it.
				if dr.stands > (40.0 if _lights == null else 100.0) and dr.at.distance_squared_to(_here) > 60.0 * 60.0 and not _in_view(dr.at):
					dr.d = -1.0
					_put_away(dr)
		if dr.d < 0.0 and not _may_come(dr, me):
			if dr.shown:
				_put_away(dr)
			dr.gone = 60
			continue
		if dr.d < 0.0:
			tries += 1
			if tries > (1 if many else 2) and not fill or not _enter(dr, me, my_speed, fill, many):
				if dr.shown:
					_put_away(dr)
				dr.gone = 20 + dr.slot * (1 if amount < 2 else 3) if dr.tried == 0 else 4
				continue
		if dr.real and not many:
			_read_back(dr)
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
		if many:
			for k in order.size():
				var dr: LaneDriver = order[k]
				dr.place = k
				_rate += 1.0 / dr.turns
	_queue = standing
	_order = _streams[0] + _streams[1]
	if _order.size() < drivers.size():
		var driving := {}
		for dr in all:
			driving[dr] = true
		for dr in drivers:
			if not driving.has(dr):
				_order.append(dr)
	_all = all


## A real body for the moment: where has physics put it?
func _read_back(dr: LaneDriver) -> void:
	var at := dr.at - dr.sits      # a long one's middle is beside its lane in a bend, and is put there anew
	dr.u = _metre(dr.road, at, dr.u)
	dr.lat = _lateral(dr.road, dr.u, at)
	dr.off = dr.lat - dr.lane.at(dr.u)
	_note(dr)


## Everybody drives on. Those further off think and turn only every second or fourth step; in between they go on as
## they were.
func _move(dt: float, dark: bool) -> void:
	var here := _here
	for order: Array in _streams:
		for place in order.size():
			var dr: LaneDriver = order[place]
			var away := dr.at.distance_squared_to(here)
			dr.near = dr.real or away < FULL * FULL
			dr.due += dt
			dr.owed += 1
			dr.fine = away < HALF * HALF
			var remote := away > REMOTE * REMOTE
			var turns := 1 if dr.near else (2 if dr.fine else (8 if remote else 4))
			if _long_in_bend(dr):
				turns = mini(turns, 2)
			if dr.real or (_tick + dr.slot) % turns == 0 or not dr.shown or dr.round_until >= 0.0 or dr.over:
				if dr.owed > 1:
					_roll(dr, dt * (dr.owed - 1))
				dr.owed = 0
				_drive(dr, order, place, _all, dr.due)
				if dr.d >= 0.0:
					_pose_car(dr, dark, dr.due)
				dr.due = 0.0
			elif away < FAR * FAR or (_tick + dr.slot) % (4 if remote else 2) == 0:
				_roll(dr, dt * dr.owed)
				dr.owed = 0


## A long one is turned as it goes in a sharp bend.
func _long_in_bend(dr: LaneDriver) -> bool:
	if dr.half <= LONG or dr.speed <= 0.1:
		return false
	var bend := dr.road.bend
	for on: float in [-dr.half * 0.6, 0.0, dr.half * 0.6]:        # its axles are in the bend before and after its middle
		if absf(bend[clampi(int(dr.u + on), 0, bend.size() - 1)]) > 0.02:
			return true
	return false


## The same where there are very many. Each has its turn, to think and be turned, after a number of steps that depends on
## how far away it is, and only so many have it in one step: those who are latest first. In between they glide on, and
## are put on their line again at their next turn. phase: which of the four steps this is, for the work of lining up is done in one
## of them and that of finding what stands in the way in two others.
func _move_many(dt: float, dark: bool, phase: int) -> void:
	var due: Array = []
	for dr: LaneDriver in _all:
		dr.since += 1
		if dr.since >= dr.turns or dr.u >= dr.till:
			due.append(dr)
		elif dr.real:
			dr.body = true
		elif dr.on > 0.0 or dr.body:
			_glide(dr)
	_may = minf(_may + _rate * SHARE[phase], _rate * 2.0 + 1.0)
	if due.size() > 1 and due.size() > _may:
		due.sort_custom(func(a: LaneDriver, b: LaneDriver) -> bool: return a.since * b.turns > b.since * a.turns)
	var here := _here
	for dr: LaneDriver in due:
		if dr.d < 0.0 or dr.wreck or not dr.active:
			continue
		if _may < 0.5 and dr.since < dr.turns * 2 and dr.since < 90 and dr.u < dr.till:
			if not dr.real and dr.on > 0.0:
				_glide(dr)
			continue
		_may -= 1.0
		var steps := dr.since if dr.since < 90 else 1
		dr.since = 0
		if dr.real or dr.body:        # a real body for the moment, or until now, moved by the engine's physics
			_read_back(dr)
			dr.body = dr.real
		elif steps > 1:
			dr.off += dr.slide * dt * (steps - 1)
			dr.lat = dr.lane.at(dr.u) + dr.off
		if steps > 1:
			dr.speed = move_toward(dr.speed, dr.want, (HARD if dr.want < dr.speed else (1.3 if dr.lorry else 2.3)) * dt * (steps - 1))
			dr.rolled += dr.speed * dt * (steps - 1)
			dr.lift = move_toward(dr.lift, dr.lift_to, dt * (steps - 1))
		var away := dr.at.distance_squared_to(here)
		dr.near = dr.real or away < FULL * FULL
		dr.fine = away < HALF * HALF
		dr.far = away > FAR * FAR
		_drive(dr, _streams[dr.road.stream], dr.place, _all, dt * steps)
		if dr.d < 0.0:
			continue
		_pose_car(dr, dark, dt * steps)
		dr.turns = 2 if away < 20.0 * 20.0 or dr.real or dr.round_until >= 0.0 or dr.over else (4 if dr.near else (6 if dr.fine else (16 if away > REMOTE * REMOTE else 10)))
		if _long_in_bend(dr):
			dr.turns = 2
		elif dr.speed < 0.1 and not dr.real:
			dr.turns = maxi(dr.turns * 2, 8)
		var bend := dr.road.bend
		var i := clampi(int(dr.u), 0, bend.size() - 1)
		if dr.turns > 4 and dr.speed > 0.1 and maxf(absf(bend[i]), absf(bend[mini(i + 1 + int(dr.speed * 0.13), bend.size() - 1)])) > 0.02:
			dr.turns = 4            # and turned as it goes in a sharp bend
		dr.on = dr.speed * dt / clampf(1.0 - bend[i] * dr.lat, 0.3, 3.0) if dr.speed > 0.01 else 0.0
		dr.till = minf(dr.lane.to, dr.road.last()) - dr.on - 0.02
		# Towards where it will be by its next turn, so that it does not have to be put right then.
		var there := dr.u + dr.on * dr.turns
		if dr.half > LONG and there < dr.till and not dr.real and dr.recover <= 0.0:
			var laid := _laid(dr, dr.road, dr.lane, there, dr.off + dr.slide * dt * dr.turns + dr.blown, dr.leans, dr.own)
			dr.glide = (laid[0] + Vector3.UP * dr.lift - dr.at) / dr.turns
		elif dr.turns > 2 and there < dr.till:
			dr.glide = (_place(dr.road, there, dr.lane.at(there) + dr.off + dr.slide * dt * dr.turns) - _place(dr.road, dr.u, dr.lat)) / dr.turns
		else:
			dr.glide = dr.runs * dt


## A step between two turns: straight on as it was going. Far away it is moved every other step.
func _glide(dr: LaneDriver) -> void:
	if dr.body:
		dr.body = false
		_read_back(dr)          # goes on from where physics left it
		return
	dr.u += dr.on
	dr.s += dr.on
	if not dr.far:
		dr.at += dr.glide
		dr.put = maxi(dr.put, Put.MOVED) as Put
	elif dr.since & 1 == 0:
		dr.at += dr.glide * 2.0
		dr.put = maxi(dr.put, Put.MOVED) as Put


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
	dr.at = _place(road, dr.u, dr.lat + dr.blown) + Vector3.UP * dr.lift + dr.sits
	dr.put = maxi(dr.put, Put.MOVED) as Put


## A car that has been hit sits there with its hazard lights on. If it still stands on its wheels on the road, it
## gets going again after a while; otherwise it stays until the player has driven on.
func _wrecked(dr: LaneDriver, dt: float) -> void:
	var car := dr.car
	dr.wrecked_for += dt
	dr.mark = 0
	dr.begs = 0
	var away := dr.at.distance_to(_here)
	if dr.wrecked_for > 7.0 and away > 9.0 and dr.faces.y.y > 0.85 and dr.going.length() < 0.5:
		var u := _metre(dr.road, dr.at, dr.u)
		if absf(u - dr.u) > 13.0:
			u = _metre(dr.road, dr.at, -1.0)
		var lat := _lateral(dr.road, u, dr.at)
		var best: Lane = null
		var least := 4.0
		for lane in dr.road.lanes:
			if lane.usable and u > lane.from and u < lane.to - 5.0 and absf(lane.at(u) - lat) < least and not (lat < _edges(dr.road, u).z and _strip_between(dr.road, u - 10.0, u + 10.0)):
				least = absf(lane.at(u) - lat)
				best = lane
		if best != null and absf(dr.at.y - _place(dr.road, u, lat).y) < 1.5:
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
			dr.basis = dr.faces.orthonormalized()
			dr.heading = Vector3.ZERO
			_later.append(func() -> void: car.restore(car.global_transform))
			dr.real = false
			dr.wreck = false
			dr.apart = true
			_note(dr)
			return
	if away > 300.0:
		dr.d = -1.0
		dr.wrecked_for = 0.0
		_put_away(dr)


## `since`: seconds since the last time, for the clocks; the car itself moves by one step.
func _drive(dr: LaneDriver, order: Array, place: int, all: Array, since: float) -> void:
	var dt := 1.0 / Engine.physics_ticks_per_second
	var road := dr.road
	var i := clampi(int(dr.u), 0, road.points.size() - 2)
	var want := minf(road.fastest[i] * dr.keen, dr.most) * _pace
	_look(dr, order, place, maxf(25.0 + dr.speed * 5.0, _far_side(dr)))
	if not _hoping.is_empty():
		_let_through(dr)
	_mind_lights(dr)
	_keep_clear(dr, order, place)
	_mind_crossings(dr, all)
	dr.honk_wait -= since
	# A lane that ends: slower towards its end, and no further than that.
	var left := _left_of_lane(dr, dr.lane)
	var runs_out := dr.lane.to > road.last() - 60.0          # not the lane but the road as we know it
	if left < 400.0 and (not runs_out or dr.at.distance_squared_to(_here) < 200.0 * 200.0):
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
	dr.waited = dr.waited + since if dr.leader_still and dr.speed < 2.0 and not dr.patient else 0.0
	dr.stands = dr.stands + since if dr.speed < 0.1 else 0.0
	_complain(dr)
	if dr.waited == 0.0:
		dr.hopes = Vector3.INF
		dr.asks = INF
	if dr.round_until < 0.0:
		dr.over = dr.over and absf(dr.off) > 0.6        # still on its way back
		dr.verge = dr.verge and absf(dr.off) > 0.6
		dr.stuck = dr.stuck + since if dr.leader_still and dr.leader_gap < (45.0 if dr.short else 22.0) and dr.speed < 2.0 and dr.recover <= 0.0 and not dr.patient else minf(dr.stuck, 0.0)
		if dr.stuck > 1.5:
			dr.stuck = 0.8 + dr.caution * 0.4
			dr.to_lane = null
			_seek(dr)
	elif dr.s > dr.round_until or dr.s < dr.round_until - 120.0:
		var home := dr.lane.at(dr.u)
		if dr.s > dr.round_until and (_beside_it(dr) or (not dr.over or not _both_ways(dr) or _nobody_comes(dr, dr.u + 12.0)) and not _free(dr, order, minf(home, dr.lat) + road.side - dr.wide * 0.5 - 0.2, maxf(home, dr.lat) + road.side + dr.wide * 0.5 + 0.2, 0.4, true)):
			dr.round_until += 2.0           # somebody is beside it there: a little further on
		else:
			dr.round_until = -1.0
	if dr.round_until < 0.0:
		dr.off = dr.lat - dr.lane.at(dr.u)
	if dr.round_until >= 0.0:
		# Somebody else was quicker: leave it to them, and try again.
		dr.stuck = dr.stuck + since if dr.speed < 0.1 else 0.0
		if dr.stuck > 2.5 and not _beside_it(dr):          # beside it already it only waits for a light or those before it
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
	# From a standstill each needs a moment to see that it goes on.
	if dr.red and dr.speed < 0.3 and dr.dozes == 0.0 and dr.leader_gap > 20.0 and hash(dr.slot * 353 + dr.dir * 17 + _tick / 4800) % DOZES_ONE_IN == 0:
		dr.dozes = 2.2 + 1.5 * dr.caution
	elif dr.speed > 1.0:
		dr.dozes = 0.0
	if dr.speed > 0.3 or want < 0.15:
		dr.sets_off = 0.0 if dr.speed < 0.3 else 9.0
	else:
		dr.sets_off += since
		if dr.sets_off < 0.4 + 0.8 * dr.caution + dr.dozes and dr.round_until < 0.0 and _lights != null:
			want = 0.0
	dr.want = want
	var brake := want < dr.speed - 0.5
	dr.speed = move_toward(dr.speed, want, (HARD if want < dr.speed else (1.3 if dr.lorry else 2.3)) * dt)
	dr.braking = brake
	# Sideways as fast as the car can point across the road.
	var aside := dr.want_off - dr.off
	var tight := dr.round_until >= 0.0 or dr.over or dr.verge or dr.pulls
	var want_slide := clampf(aside * (1.8 if tight else 0.9), -1.0, 1.0) * minf(1.7, dr.speed * ((0.25 if dr.half > LONG else 0.12 if absf(dr.lat - dr.gently) < 0.5 else 0.5) if tight else 0.16))
	if tight and dr.half <= LONG and absf(want_slide) > 0.05:
		var most := _tail_room(dr, order, place, signf(want_slide)) * maxf(dr.speed, 2.0)
		want_slide = clampf(want_slide, -most, most)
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
		var away := dr.at.distance_to(_here)
		if away > 150.0 and (away > 550.0 or dr.u > end - 12.0 or not _in_view(dr.at)):
			dr.d = -1.0
			_put_away(dr)
			dr.gone = 30
			return
	dr.lat = dr.lane.at(dr.u) + dr.off
	_note(dr)


## How steeply a driver can turn out to one side (-1 left, 1 right) before its tail, which swings the other way, comes
## up against somebody who stands or drives beside it there.
func _tail_room(dr: LaneDriver, order: Array, place: int, way: float) -> float:
	var most := 1.0
	for k in range(maxi(place - 6, 0), mini(place + 7, order.size())):
		var o: LaneDriver = order[k]
		if o == dr or o.s + o.half < dr.s - dr.half - 0.5 or o.s - o.half > dr.s or not _together(dr.road, dr.s, o.road, o.s):
			continue
		var aside := (dr.lat + dr.road.side - o.lat - o.road.side) * way
		if aside > 0.0:
			most = minf(most, maxf(aside - (dr.wide + o.wide) * 0.5 - 0.12, 0.05) / dr.half)
	return most


## Where a long one is with both axles on its way: [its middle, where its nose points]. off: metres right of its lane,
## leans: how many more a metre further on, own: see LaneDriver.
func _laid(dr: LaneDriver, road: Road, lane: Lane, u: float, off: float, leans: float, own: float) -> Array:
	var def := dr.car.def
	var front := _on_lane(road, lane, u, -def.front_z, off, leans, own)
	var back := _on_lane(road, lane, u, -def.rear_z, off, leans, own)
	var nose := (front - back).normalized()
	return [back + nose * def.rear_z, nose]


## How far across a long one points after some metres more: about a wheelbase later than it goes that way, or its tail
## would be thrown to the other side as it sets off.
static func _turns_in(def: CarDefinition, leans: float, to: float, metres: float) -> float:
	return lerpf(leans, to, clampf(metres / (def.rear_z - def.front_z), 0.0, 1.0))


## The place on its way so many metres before a driver, on the next road where its lane goes on there.
## Metres of the lane: on the inside of a sharp corner it is much shorter than the line of its road.
func _on_lane(road: Road, lane: Lane, u: float, on: float, off: float, leans: float, own: float) -> Vector3:
	var here := lane.at(u)
	var bend := road.bend
	var last := bend.size() - 1
	var lat := here
	var to := u + on
	if absf(bend[clampi(int(u), 0, last)]) > 0.004 or absf(bend[clampi(int(to), 0, last)]) > 0.004:
		to = u
		var left := absf(on)
		while left > 0.0:
			var part := minf(left, 0.5)
			to += signf(on) * part / clampf(1.0 - bend[clampi(int(to), 0, last)] * (lerpf(lane.at(to), here, own) + off), 0.2, 3.0)
			left -= part
	off += leans * on
	if to > lane.to and not lane.next.is_empty():
		var other: Road = roads[int(lane.next[0])]
		var there := _lane(other, lane.next[1], lane.next[2])
		if there != null:
			to = float(lane.next[2]) + to - lane.to
			return _place(other, clampf(to, 0.0, other.last()), there.at(to) + off)
	return _place(road, clampf(to, 0.0, road.last()), lerpf(lane.at(to), here, own) + off)


func _in_view(at: Vector3) -> bool:
	return not _planes.is_empty() and not _planes.any(func(p: Plane) -> bool: return p.is_point_over(at))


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
	var leads := (dr.lane.at(dr.u + 2.0) - dr.lane.at(dr.u - 2.0)) * 0.25 if dr.round_until < 0.0 else 0.0
	dr.runs = t * maxf(speed, 0.001) + right * (dr.slide + leads * speed)
	var heading := (t * maxf(speed, 2.0) + right * (dr.slide + leads * maxf(speed, 2.0))).normalized()       # also while it stands
	var basis := Basis.looking_at(heading, Vector3.UP).rotated(t, -bank)
	if dr.recover > 0.0:
		dr.basis = dr.basis.slerp(basis, 1.0 - exp(-1.6 * dt)).orthonormalized()
		dr.askew = dr.basis.z.angle_to(basis.z)
		basis = dr.basis
		heading = -basis.z
	var flat := Vector3(heading.x, 0, heading.z).normalized()
	if dr.heading != Vector3.ZERO:
		var yaw_rate := dr.heading.signed_angle_to(flat, Vector3.UP) / dt
		var want_steer := clampf(atan((car.def.rear_z - car.def.front_z) * yaw_rate / maxf(speed, 2.5)) * 2.5, -0.6, 0.6)
		dr.steer = lerpf(dr.steer, want_steer, 1.0 - exp(-8.0 * dt))
	dr.heading = flat
	var inside := false
	for part: Array in road.covered:
		if dr.u > float(part[0]) - 15.0 and dr.u < float(part[1]) + 10.0:
			inside = true
	var lit := (1 if dark or inside or _murk > 0.02 + 0.12 * (1.0 - dr.caution) else 0) + (2 if _beams else 0)
	if lit != dr.lit or (_tick + dr.slot) % 64 < 2:          # now and then anyway: how bright they are changes with the weather
		dr.lit = lit
		dr.lamps = lit & 1
	var going := dr.want_off - dr.off
	if dr.to_lane != null:
		going = dr.to_lane.at(dr.u) - dr.lat
	dr.blinks = -1 if going < -0.6 else 1 if going > 0.6 else 0
	dr.spin = (speed / Engine.physics_ticks_per_second + dr.rolled) / car.def.wheel_radius
	dr.rolled = 0.0
	dr.across = right
	if _blows and dr.fine:
		var shove := 0.0 if inside else dr.shove
		if dr.round_until >= 0.0:
			shove *= 0.25
		dr.blown = lerpf(dr.blown, clampf(shove * 0.42, -0.35, 0.35), 1.0 - exp(-1.4 * dt))
	var lat := dr.lat + dr.blown
	var pos := road.points[i].lerp(road.points[i + 1], f) + right * lat + Vector3.UP * (lat * tan(bank))
	# Beside our own road the heights are good to a hand or two: near the player the car stands on the ground there is.
	if (road.number > 0 or dr.verge) and (_tick + dr.slot) % 8 < 2 and dr.at.distance_squared_to(_here) < 200.0 * 200.0:
		dr.ground_at = pos
	elif road.number == 0:
		dr.lift_to = 0.0
	dr.lift = move_toward(dr.lift, dr.lift_to, 1.0 / Engine.physics_ticks_per_second)
	pos.y += dr.lift
	dr.sits = Vector3.ZERO
	if dr.half > LONG and dr.recover <= 0.0:
		# Both axles on the lane: laid along it at its middle alone, a bus would swing its nose over the kerb.
		dr.own = move_toward(dr.own, 1.0 if dr.round_until >= 0.0 else 0.0, dt * maxf(speed, 0.0) / 4.0)
		dr.leans = _turns_in(car.def, dr.leans, dr.slide / maxf(speed, 1.0), speed * dt)
		var laid := _laid(dr, road, dr.lane, dr.u, dr.off + dr.blown, dr.leans, dr.own)
		var nose: Vector3 = laid[1]
		var there: Vector3 = laid[0] + Vector3.UP * dr.lift
		dr.sits = there - pos
		pos = there
		basis = Basis.looking_at(nose, Vector3.UP).rotated(nose, -bank)
		dr.runs = nose * maxf(speed, 0.001) + right * dr.slide
		if dr.real:             # a body goes where it is pushed: back to where its axles would be on the lane
			var short := there - dr.at
			dr.runs += (Vector3(short.x, 0.0, short.z) * 3.0).limit_length(minf(speed, 1.0))
	if dr.real:
		dr.runs.y += (pos.y + 0.04 - dr.at.y) * 6.0
		var now := dr.faces
		dr.turning = (now.z.cross(basis.z) + now.x.cross(basis.x) + now.y.cross(basis.y)) * 4.0
		dr.put = Put.PUSHED
		return
	dr.shown = true
	dr.at = pos
	dr.faces = basis
	dr.put = Put.POSED
