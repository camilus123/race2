class_name RacingLine
extends RefCounted
## The way a racing driver takes along a track: wide into a bend, close to its inside, wide out again. And how fast a
## car can go along it, worked out from the car's own figures: the grip in the bends, the brakes before them.
## Everything is kept for every STEP metres of road. "Lateral" is metres to the right of the middle of the road.

const STEP := 2.0             # metres; half as much on a road of hairpins
const KEEP := 1.25              # metres between the middle of a car and the edge of the road
const FASTEST := 125.0          # m/s, where nothing else sets a limit
const AIR := 1.2

var track: TrackData
var stride := 1                 # points of the track for each place here
var count := 0
var at := PackedVector3Array()          # the middle of the road
var right := PackedVector3Array()       # level, to the right of it
var lat := PackedFloat32Array()         # the line
var lo := PackedFloat32Array()          # how far to the left and right a car may go
var hi := PackedFloat32Array()
var bend := PackedFloat32Array()        # 1/m, how the line turns, a right turn is positive
var bend_mid := PackedFloat32Array()    # and how the road itself does
var dip := PackedFloat32Array()         # 1/m, how it turns upwards: above 0 in a dip, below 0 over a crest
var climb := PackedFloat32Array()       # metres up for each metre on
var lean := PackedFloat32Array()        # sine of the bank, above 0 where the right side is lower


## Takes a second or two the first time and is kept after that. Safe to call from another thread.
static func plan(t: TrackData) -> RacingLine:
	var l := RacingLine.new()
	l.track = t
	l.stride = maxi(roundi((STEP * 0.5 if t.stacked else STEP) / t.spacing), 1)
	l._measure()
	l._find_room()
	var files: Array = []
	var lanes := l._lanes_file()
	if lanes != "":
		files.append(lanes)
	var place := t.kept("racing_line", files, [load("res://scripts/race/racing_line.gd")])
	var known: Variant = TrackData.load_kept(place)
	if known is PackedFloat32Array and (known as PackedFloat32Array).size() == l.count:
		l.lat = known
	else:
		l._find_line()
		TrackData.keep(place, l.lat)
	l._find_bends()
	return l


func step() -> float:
	return stride * track.spacing


func index(d: float) -> int:
	return clampi(int(d / step()), 0, count - 1)


## The nearest point of the track, from the one that it was a moment ago: far quicker than looking for it anew.
func follow(pos: Vector3, hint: int) -> int:
	if hint < 0:
		return track.nearest_index(pos)
	var best := hint
	var least := INF
	for i in range(maxi(hint - 5, 0), mini(hint + 5, track.points.size() - 1) + 1):
		var d := track.points[i].distance_squared_to(pos)
		if d < least:
			least = d
			best = i
	return best if least < 15.0 * 15.0 else track.nearest_index(pos, -1 if least > 60.0 * 60.0 else best)


## The lateral place of the line at a metre of the road.
func line_at(d: float) -> float:
	return _between(lat, d)


func _between(what: PackedFloat32Array, d: float) -> float:
	var f := clampf(d / step(), 0.0, count - 1.001)
	var i := int(f)
	return lerpf(what[i], what[i + 1], f - i)


## The lateral place a share of the way from the left edge (0) to the right one (1).
func across(d: float, share: float) -> float:
	return lerpf(_between(lo, d), _between(hi, d), share)


func point(d: float, lateral: float) -> Vector3:
	var f := clampf(d / step(), 0.0, count - 1.001)
	var i := int(f)
	return at[i].lerp(at[i + 1], f - i) + right[i].lerp(right[i + 1], f - i) * lateral


# ---------------------------------------------------------------- the road
func _measure() -> void:
	count = (track.count() - 1) / stride + 1
	at.resize(count)
	right.resize(count)
	climb.resize(count)
	lean.resize(count)
	dip.resize(count)
	for i in count:
		var t := track.tangent(i * stride)
		at[i] = track.points[i * stride]
		right[i] = Vector3(-t.z, 0.0, t.x).normalized()
		lean[i] = -sin(track.bank[i * stride])
	# Evened out over some 20 m: the height is only known to a few centimetres.
	var n := maxi(roundi(10.0 / step()), 1)
	for i in count:
		var a := maxi(i - n, 0)
		var b := mini(i + n, count - 1)
		climb[i] = (at[b].y - at[a].y) / maxf((b - a) * step(), 0.1)
	for i in count:
		var a := maxi(i - n, 0)
		var b := mini(i + n, count - 1)
		dip[i] = (climb[b] - climb[a]) / maxf((b - a) * step(), 0.1)


func _lanes_file() -> String:
	var own: Variant = track.scenery("traffic", true)
	return String((own as Dictionary).get("lanes", "")) if own is Dictionary else ""


## How far to each side one may drive: over the whole road, or where the track lists its lanes, over those in our direction.
func _find_room() -> void:
	lo.resize(count)
	hi.resize(count)
	for i in count:
		var half := maxf(track.width_at(i * stride) * 0.5 - KEEP, 0.1)
		lo[i] = -half
		hi[i] = half
	var file := _lanes_file()
	if file != "":
		var doc := Data.load_json(track.folder.path_join(file))
		var roads: Array = doc.get("roads", [])
		if not roads.is_empty():
			_keep_to_lanes(roads[0]["lanes"], float(doc.get("step", 5.0)))
	# Room comes and goes gradually, or the line would have a kink where a lane ends.
	var slope := 0.05 * step()
	for i in range(1, count):
		lo[i] = maxf(lo[i], lo[i - 1] - slope)
		hi[i] = minf(hi[i], hi[i - 1] + slope)
	for i in range(count - 2, -1, -1):
		lo[i] = maxf(lo[i], lo[i + 1] - slope)
		hi[i] = minf(hi[i], hi[i + 1] + slope)
	for i in count:
		if lo[i] > hi[i]:
			lo[i] = (lo[i] + hi[i]) * 0.5
			hi[i] = lo[i]


func _keep_to_lanes(lanes: Array, every: float) -> void:
	for i in count:
		var u := i * step()
		var left := INF
		var most := -INF
		for l: Dictionary in lanes:
			if l["kind"] != "on" or u < float(l["from"]) or u > float(l["to"]):
				continue
			var its: Array = l["lat"]
			var f := clampf((u - float(l["from"])) / every, 0.0, its.size() - 1.001)
			var k := int(f)
			var mid := lerpf(its[k], its[mini(k + 1, its.size() - 1)], f - k)
			left = minf(left, mid - float(l["wide"]) * 0.5)
			most = maxf(most, mid + float(l["wide"]) * 0.5)
		if most - left > 2.2:
			lo[i] = minf(left + 1.05, (left + most) * 0.5)
			hi[i] = maxf(most - 1.05, (left + most) * 0.5)


# ---------------------------------------------------------------- the line
## The way that bends least: each place is moved sideways to where the line through its neighbours turns the least,
## first with places far apart, so that long bends are seen as a whole, then nearer and nearer. What counts is the
## real bend, not how far the places are from each other: in a hairpin it is otherwise drawn to the inside, where
## the way is shortest and no car can turn that sharply.
func _find_line() -> void:
	lat.resize(count)
	for i in count:
		lat[i] = clampf(0.0, lo[i], hi[i])
	# On a road of hairpins the furthest apart must still be near enough to see a hairpin as a bend.
	var top := maxi(roundi((4.0 if track.stacked else 24.0) / step()), 1)
	var first := top
	var levels: Array[int] = []
	while first >= 1:
		levels.append(first)
		first /= 2
	for apart in levels:
		var n := (count - 1) / apart + 1
		var sweeps := 120 if apart == top and track.stacked else (40 if apart > 1 else 16)
		# In pieces, on all processor cores at once; the second time round the seams lie elsewhere.
		for shift: int in [0, PIECE / 2, 0]:
			var pieces := (n + PIECE - 1) / PIECE + 1
			var found: Array[PackedFloat32Array] = []
			found.resize(pieces)
			var work := func(k: int) -> void:
				found[k] = _straighten(apart, maxi(k * PIECE - shift, 2), mini((k + 1) * PIECE - shift, n - 2), sweeps)
			if OS.get_thread_caller_id() == OS.get_main_thread_id():
				WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(work, pieces, -1, true))
			else:
				for k in pieces:
					work.call(k)
			for k in pieces:
				var from := maxi(k * PIECE - shift, 2)
				for q in found[k].size():
					lat[(from + q) * apart] = found[k][q]
		for k in n - 1:
			var a := k * apart
			for q in range(1, apart):
				lat[a + q] = clampf(lerpf(lat[a], lat[a + apart], float(q) / apart), lo[a + q], hi[a + q])
		for i in range((n - 1) * apart + 1, count):
			lat[i] = clampf(lat[(n - 1) * apart], lo[i], hi[i])


const PIECE := 128


## The lateral places from one to another, `apart` places between them, after so many rounds.
func _straighten(apart: int, from: int, to: int, sweeps: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if to <= from:
		return out
	var n := to - from + 4           # two on either side stay as they are
	var x := PackedFloat32Array()
	var z := PackedFloat32Array()
	var side := PackedFloat32Array()
	x.resize(n)
	z.resize(n)
	side.resize(n)
	for k in n:
		var i := (from - 2 + k) * apart
		side[k] = lat[i]
		x[k] = at[i].x + right[i].x * lat[i]
		z[k] = at[i].z + right[i].z * lat[i]
	const D := 0.05
	for turn in sweeps:
		for k in range(2, n - 2):
			var i := (from - 2 + k) * apart
			var rx := right[i].x
			var rz := right[i].z
			var now := _turning(x, z, k, 0.0, 0.0)
			var plus := _turning(x, z, k, rx * D, rz * D)
			var minus := _turning(x, z, k, -rx * D, -rz * D)
			var curve := plus - 2.0 * now + minus
			var move := 0.0
			if curve > 1e-12:
				move = clampf(-0.5 * D * (plus - minus) / curve * 1.5, -0.6, 0.6)
			elif plus != minus:
				move = -0.2 * signf(plus - minus)
			var to_side := clampf(side[k] + move, lo[i], hi[i])
			x[k] += rx * (to_side - side[k])
			z[k] += rz * (to_side - side[k])
			side[k] = to_side
	return side.slice(2, n - 2)


## How much the line turns at a place and at the ones before and after it, if that place were moved a little.
static func _turning(x: PackedFloat32Array, z: PackedFloat32Array, k: int, mx: float, mz: float) -> float:
	var px := x[k] + mx
	var pz := z[k] + mz
	var ax := x[k - 1] - x[k - 2]
	var az := z[k - 1] - z[k - 2]
	var bx := px - x[k - 1]
	var bz := pz - z[k - 1]
	var cx := x[k + 1] - px
	var cz := z[k + 1] - pz
	var dx := x[k + 2] - x[k + 1]
	var dz := z[k + 2] - z[k + 1]
	var la := sqrt(ax * ax + az * az) + 0.001
	var lb := sqrt(bx * bx + bz * bz) + 0.001
	var lc := sqrt(cx * cx + cz * cz) + 0.001
	var ld := sqrt(dx * dx + dz * dz) + 0.001
	# The square of the angle at each of the three, over the length it is spread on.
	var u := atan2(ax * bz - az * bx, ax * bx + az * bz)
	var v := atan2(bx * cz - bz * cx, bx * cx + bz * cz)
	var w := atan2(cx * dz - cz * dx, cx * dx + cz * dz)
	return u * u / (la + lb) + v * v / (lb + lc) + w * w / (lc + ld)


func _find_bends() -> void:
	bend = _bends_of(lat)
	var middle := PackedFloat32Array()
	middle.resize(count)
	bend_mid = _bends_of(middle)


func _bends_of(where: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(count)
	var n := maxi(roundi((3.0 if track.stacked else 6.0) / step()), 1)
	for i in count:
		var a := maxi(i - n, 0)
		var b := mini(i + n, count - 1)
		var p := at[a] + right[a] * where[a]
		var q := at[i] + right[i] * where[i]
		var r := at[b] + right[b] * where[b]
		var u := Vector2(q.x - p.x, q.z - p.z)
		var v := Vector2(r.x - q.x, r.z - q.z)
		out[i] = u.angle_to(v) / maxf((u.length() + v.length()) * 0.5, 0.1)
	return out


# ---------------------------------------------------------------- how fast
## How fast a car may be at every place to get round what is to come, and how long the whole drive would take it.
class Pace:
	var on_line := PackedFloat32Array()     # m/s, along the line
	var aside := PackedFloat32Array()       # and beside it, going round as the road itself does
	var clock := PackedFloat32Array()       # seconds from the first place to each
	var grip := 1.0             # what it was worked out for
	var share := 1.0


## grip: what the weather leaves of it. share: how much of that the driver dares to use.
func pace(def: CarDefinition, grip: float, share: float) -> Pace:
	var out := Pace.new()
	out.grip = grip
	out.share = share
	out.on_line = _slow_for(def, grip, share, bend)
	out.aside = _slow_for(def, grip, share, bend_mid)
	out.clock = _run(def, grip, share, out.on_line)
	return out


func _slow_for(def: CarDefinition, grip: float, share: float, turns: PackedFloat32Array) -> PackedFloat32Array:
	const G := 9.81
	var mu := minf(def.grip_front, def.grip_rear) * grip * share
	var down := 0.5 * AIR * def.downforce_cla / def.mass
	var brakes := def.brake_force / def.mass * (1.0 - def.brake_wet * (1.0 - grip)) * 0.9
	var drag := 0.5 * AIR * def.drag_cda / def.mass
	# Some cars lose more of their hold in a bend than others when they brake, or only shut the throttle, in it.
	var slips := maxf(def.combined_slip, def.combined_slip_front)
	var trust := clampf(1.0 - 0.5 * (slips - 0.7), 0.7, 1.0)
	var downhill := 1.0 - def.overrun_slip * 0.6 - 0.10 * clampf((slips - 0.7) / 0.3, 0.0, 1.0)
	var v := PackedFloat32Array()
	v.resize(count)
	for i in count:
		var k := absf(turns[i])
		var helps := G * lean[i] * signf(turns[i])
		# In a hairpin the front wheels are turned so far that they push as much as they steer.
		var holds := mu * lerpf(1.0, 0.82, clampf((k - 0.03) / 0.07, 0.0, 1.0))
		holds *= lerpf(1.0, downhill, clampf(-climb[i] / 0.05, 0.0, 1.0))
		var need := k - holds * (minf(dip[i], 0.004) + down)      # over a crest the wheels press less, at speed the wings press more
		v[i] = minf(sqrt(maxf(holds * G + helps, 1.0) / need), FASTEST) if need > 1e-5 else FASTEST
	# At the end of the road it has to have stopped.
	for i in range(index((count - 1) * step() - 12.0), count):
		v[i] = 1.0
	var far := step()
	for i in range(count - 2, -1, -1):
		var next := v[i + 1]
		if v[i] <= next:
			continue
		var load := maxf(G + next * next * (dip[i] + down), 2.0)
		var side := minf(absf(turns[i]) * next * next / (mu * load), 0.98)
		var slows := minf(brakes, mu * load * 0.92 * trust) * sqrt(1.0 - side * side) + G * climb[i] + drag * next * next
		v[i] = minf(v[i], sqrt(next * next + 2.0 * far * maxf(slows, 0.6)))
	return v


## The same drive with the engine it has: seconds to each place, from a standstill at the first.
func _run(def: CarDefinition, grip: float, share: float, most: PackedFloat32Array) -> PackedFloat32Array:
	const G := 9.81
	var pulls := PackedFloat32Array()       # m/s2 for each m/s of speed, in the best gear
	pulls.resize(int(FASTEST) + 2)
	for s in pulls.size():
		for gear in range(1, def.gear_ratios.size() + 1):
			var ratio := def.ratio(gear)
			var rpm := maxf(s / (TAU * def.drive_radius) * 60.0 * ratio, 0.0 if def.electric else def.launch_rpm)
			if rpm > def.redline_rpm:
				continue
			var extra := def.inertia * pow(ratio / def.drive_radius, 2.0)
			pulls[s] = maxf(pulls[s], def.torque_at(rpm) * ratio * def.efficiency / def.drive_radius / (def.mass + extra))
	var mu := minf(def.grip_front, def.grip_rear) * grip * share
	var driven := lerpf(0.55, 1.0, 1.0 - absf(def.front_drive_share - 0.5) * 2.0)      # of the weight, on the wheels that pull
	var drag := 0.5 * AIR * def.drag_cda / def.mass
	var clock := PackedFloat32Array()
	clock.resize(count)
	var v := 1.0
	for i in count - 1:
		v = minf(v, most[i])
		var side := minf(absf(bend[i]) * v * v / (mu * G), 0.98)
		var a := minf(pulls[int(v)], mu * G * driven * sqrt(1.0 - side * side)) - drag * v * v - G * climb[i] - def.rolling_resistance * G
		var next := minf(sqrt(maxf(v * v + 2.0 * a * step(), 1.0)), most[i + 1])
		clock[i + 1] = clock[i] + step() * 2.0 / (v + next)
		v = next
	return clock
