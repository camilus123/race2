class_name RaceDriver
extends RefCounted
## A computer driver in a race. The car is an ordinary Car with the same engine, tyres and weight as the player's,
## and the driver has only what a player has: steering, throttle and brakes. It follows the racing line as fast as its
## nerve lets it, looks out for everybody else on the road, and goes round them where there is room.

const LOOK := 230.0             # metres ahead at which others are minded
const TURNS := 60.0             # times a second that a driver steers
const THINK := 6                # and how many of these lie between two looks at the road ahead
const SIDE := 0.45              # metres kept to somebody beside
const VERGE := 0.9              # metres further out than usual that it may go when there is no other way past
const PLACES: Array[float] = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]        # across the road, to choose from when the line is not free


## Something on the road that a driver has to mind.
class Other:
	var who: Node3D
	var d := 0.0                # metres along the road
	var lat := 0.0              # metres right of its middle
	var v := 0.0                # m/s along the road; below 0 it comes the other way
	var half_long := 2.2
	var half_wide := 0.9
	var driver: RaceDriver      # of one of the racers: then it is known where it is heading
	var away := 0.0             # that is, its want_away and want_share when everybody looked
	var share := 0.5


var name := ""
var car: Car
var controls: CarInput
var line: RacingLine
var pace: RacingLine.Pace
var nerve := 1.0                # speed as a share of what `pace` says: the driver's own, and how the race stands
var number := 0
var temper := 0.0               # how much more of the grip it dares to use than others of its skill
var grip := 1.0                 # what weather and snow leave of it just now

var d := 0.0                    # metres along the road
var lat := 0.0
var furthest := 0.0             # the most of the road covered so far
var speed := 0.0
var away := 0.0                 # 0 on the racing line .. 1 at its own place across the road
var share := 0.5                # that place
var want_away := 0.0
var want_share := 0.5
var limit := INF                # m/s, because of somebody ahead
var stop_at := INF              # metre of the road to stop at, after the finish
var finished := -1.0            # race time at the finish
var marks := PackedFloat32Array()       # race time at every MARK metres
var resets := 0
var passes := 0                 # for the tests
var worst_off := 0.0            # metres off its own way at most, for the tests
var reversing := 0.0            # seconds left of backing away from something it ran into

var _xf := Transform3D.IDENTITY  # the car as it was at the last look()
var _going := Vector3.ZERO
var _yaw := 0.0
var _ahead := 0.0
var _rpm := 0.0
var _gear := 1
var _steer := 0.0               # what it does with wheel and pedals, for act()
var _throttle := 0.0
var _brake := 0.0
var _handbrake := false
var _hint := -1
var _stuck := 0.0
var held := 0.0                 # seconds for which it has hardly got on because of others
var _clash := INF               # seconds until it would meet somebody head-on, on the way that was looked at last
var _waits := 0.0               # seconds it has been standing behind something
var _bold := 0.0                # seconds for which it still dares to go round over the edge of the road
var _lost := 0.0                # seconds off the road
var _tick := 0
var blown := 0.0                # m/s2 to the right, from the wind


func start(at: Transform3D, along: float) -> void:
	car.reset_to(at)
	car.visual.repair()
	d = along
	furthest = along
	_hint = -1
	away = 1.0
	want_away = 1.0
	stop_at = INF
	finished = -1.0
	marks = PackedFloat32Array()
	resets = 0
	passes = 0
	worst_off = 0.0
	_stuck = 0.0
	_lost = 0.0
	_waits = 0.0
	held = 0.0
	_bold = 0.0
	reversing = 0.0
	_tick = number
	sense()
	share = clampf(inverse_lerp(line.across(d, 0.0), line.across(d, 1.0), lat), 0.0, 1.0)
	want_share = share


## Metres a second to the side at which it moves over: the faster it goes, the more gently.
func _over() -> float:
	return clampf(130.0 / maxf(speed, 1.0), 2.0, 3.5)


## Finds out where on the road it is.
func sense() -> void:
	look()
	find()


## A turn at the wheel is look() (what the engine knows about the car), then find(), think() and steer(), which keep to
## the driver's own numbers and may run on another core, see Opponents, and at last act().
func look() -> void:
	_xf = car.global_transform
	_going = car.linear_velocity
	_yaw = car.angular_velocity.y
	_ahead = car.forward_speed
	_rpm = car.rpm
	_gear = car.gear


func find() -> void:
	var t := line.track
	var pos := _xf.origin
	_hint = line.follow(pos, _hint)
	d = t.distance_at(pos, _hint)
	var along := t.tangent(_hint)
	lat = (pos - t.points[_hint]).dot(Vector3(-along.z, 0.0, along.x).normalized())
	speed = _going.dot(along)
	if absf(lat) < t.width_at(_hint) * 0.5 + 6.0:
		furthest = maxf(furthest, d) if d < furthest + 60.0 else furthest       # not by dropping onto another leg of the road


func place_index() -> int:
	return maxi(_hint, 0)


## Where across the road it means to be at a metre further on.
func place_at(along: float, how_far := -1.0, which := INF) -> float:
	var a := away if how_far < 0.0 else how_far
	var own := line.line_at(along)
	return own if a <= 0.0 else lerpf(own, line.across(along, share if which == INF else which), smoothstep(0.0, 1.0, a))


# ---------------------------------------------------------------- the others
## Chooses between the racing line and places beside it: the one on which it gets on fastest without running into
## anybody. `others` are all there are, itself included.
func think(others: Array[Other]) -> void:
	_tick += 1
	if _tick % THINK != 0:
		return
	var near: Array[Other] = []
	for o in others:
		if o.who == car:
			continue
		var gap := o.d - d
		if gap > -14.0 and gap < (LOOK if o.v < 0.0 else 30.0 + speed * 3.0):
			near.append(o)
	if near.is_empty():
		want_away = 0.0
		limit = INF
		_waits = 0.0
		return
	var free := _pace_ahead(0.0)
	var first := _worth(near, 0.0, 0.5)
	var best := minf(minf(first, free), _clash)
	var head_on := _clash < INF
	var best_away := 0.0
	var best_share := want_share
	if want_away == 0.0:
		best += 0.8                 # it does not dither
	var chosen := first
	if first < free + 2.0 or head_on:
		var beside := _pace_ahead(1.0)
		var places := PLACES
		if _bold > 0.0:
			var more := VERGE / maxf(line.across(d, 1.0) - line.across(d, 0.0), 1.0)
			places = places + ([-more, 1.0 + more] as Array[float])
		for p in places:
			var gets := _worth(near, 1.0, p)
			var good := minf(minf(gets, beside), _clash) - 0.5 - 0.25 * absf(line.across(d + speed, p) - line.line_at(d + speed))
			if want_away == 1.0 and p == want_share:
				good += 0.8
			if good > best:
				best = good
				best_away = 1.0
				best_share = p
				chosen = gets
	want_away = best_away
	want_share = best_share
	if want_away == 1.0 and away < 0.05:
		share = want_share
	limit = chosen
	_wait_or_back_off(near)


## Nose to tail with something that does not move there is no room to swing out: then it backs off a little, if
## nobody stands behind it, and has another look.
func _wait_or_back_off(near: Array[Other]) -> void:
	const EVERY := THINK / TURNS
	_bold = maxf(_bold - EVERY, 0.0)
	if absf(speed) < 3.0 and stop_at == INF:
		held += EVERY
	elif speed > 6.0:
		held = 0.0
	if absf(speed) > 1.0 or limit > 3.0 or reversing > 0.0 or stop_at < INF:
		_waits = 0.0
		return
	_waits += EVERY
	if _waits < 1.5 + number * 0.15:
		return
	_bold = 8.0
	var close := false
	for o in near:
		var gap := absf(o.d - d) - o.half_long - car.def.collision_size.z * 0.5
		if absf(o.lat - lat) > o.half_wide + car.def.collision_size.x * 0.5 + 0.2:
			continue
		if o.d < d and gap < 3.5:
			return
		if o.d > d and gap < 4.5 and o.v < 1.0:
			close = true
	if close:
		reversing = 1.6
		_waits = 0.0


## How fast it might be over the next second and a half if nobody were there.
func _pace_ahead(how_far: float) -> float:
	var v := pace.on_line if how_far <= 0.0 else pace.aside
	var a := line.index(d)
	var b := line.index(d + maxf(speed, 5.0) * 1.5)
	var out := v[a]
	for i in range(a, b + 1, 3):
		out = minf(out, v[i])
	return minf(out * nerve, speed + 12.0)


## The speed at which it can go on at a place across the road, with these others about.
func _worth(near: Array[Other], how_far: float, which: float) -> float:
	var most := 200.0
	_clash = INF
	var brakes := 6.0 * pace.grip
	var mine := car.def.collision_size
	var going := maxf(speed, 3.0)
	var over := _over() * 0.85
	for o in near:
		var gap := o.d - d
		var long := o.half_long + mine.z * 0.5
		var wide := o.half_wide + mine.x * 0.5 + minf(SIDE, 0.15 + speed * 0.03)
		if absf(gap) < long + 0.5:
			# Side by side: it does not steer into the other, nor into where that one is going.
			var there := place_at(d + going * 0.7, how_far, which)
			var side := signf(lat - o.lat)
			if gap > 0.0 and absf(lat - o.lat) < o.half_wide + mine.x * 0.5 - 0.15:
				most = minf(most, maxf(o.v - 1.0, 0.0))        # right behind it, not beside it
				continue
			if (there - o.lat) * side < wide - 0.1:
				most = minf(most, maxf(o.v - 3.0, 2.0) if gap > 0.0 or side == 0.0 else maxf(speed - 1.0, 3.0))
			continue
		if gap < 0.0:
			# Just behind, and faster: no swerving across its nose.
			if o.v > speed + 1.0 and -gap - long < (o.v - speed) * 1.2:
				if absf(place_at(d + going, how_far, which) - o.lat) < wide and absf(lat - o.lat) >= wide - 0.2:
					most = minf(most, maxf(speed - 2.0, 3.0))
			continue
		var room := gap - long
		var closing := going - o.v
		# When it would be beside the other, and where the two are by then.
		var soon := room / maxf(closing, 0.5)
		var past := (gap + long) / maxf(closing, 0.5)
		var hits := false
		for when: float in [soon, past]:
			if when > 6.0:
				when = 6.0
			var where := d + going * when
			var there := place_at(where, how_far, which)
			there = move_toward(lat, there, 0.3 + over * when)
			var its := o.lat
			if o.driver != null:
				its = place_at(o.d + maxf(o.v, 0.0) * when, o.away, o.share)
				its = move_toward(o.lat, its, 0.3 + over * when)
			if absf(there - its) < wide:
				hits = true
		if not hits:
			continue
		if o.v < -1.0:
			# It comes the other way: the road there has to be left to it in good time, however slow that is.
			if soon < 5.0:
				_clash = minf(_clash, soon * 0.5)
			if soon < 3.6:
				most = minf(most, sqrt(maxf(2.0 * brakes * (room * 0.45 - 4.0), 0.0)))
		else:
			var keep := 1.6 + maxf(o.v, 0.0) * 0.10
			if o.driver == null and o.v < 0.5:
				keep = 5.0                   # room enough to swing out round it
			var rest := room - keep
			most = minf(most, sqrt(o.v * o.v + 2.0 * brakes * rest) if rest > 0.0 else maxf(o.v - 2.0 + rest, 0.0))
	return most


# ---------------------------------------------------------------- steering and pedals
func drive(dt: float) -> void:
	steer(dt)
	act()


func act() -> void:
	controls.steer = _steer
	controls.throttle = _throttle
	controls.brake = _brake
	controls.handbrake = _handbrake


func steer(dt: float) -> void:
	var def := car.def
	var v := maxf(_ahead, 0.0)
	# Moving over happens at so many metres a second, and gently at first and at last.
	away = move_toward(away, want_away, dt * minf(_over() * 0.67 / maxf(absf(line.across(d, share) - line.line_at(d)), 1.0), 0.9))
	share = move_toward(share, want_share, dt * _over() * 0.8 / maxf(line.across(d, 1.0) - line.across(d, 0.0), 1.0))

	# --- the wheel: towards a point ahead on its way
	var ahead := 3.2 + v * 0.40
	var k := 0.0
	var i0 := line.index(d)
	for i in range(maxi(i0 - 1, 0), mini(line.index(d + ahead) + 1, line.count)):
		k = maxf(k, absf(line.bend[i] if away < 0.5 else line.bend_mid[i]))
	ahead = clampf(minf(ahead, sqrt(8.0 * 0.45 / maxf(k, 0.0002))), 3.4, 60.0)
	var target := line.point(d + ahead, place_at(d + ahead))
	var local := _xf.affine_inverse() * target
	var alpha := atan2(local.x, -local.z)
	var wheelbase := def.rear_z - def.front_z
	var wheel := atan(2.0 * wheelbase * sin(alpha) / maxf(Vector2(local.x, local.z).length(), 1.0))
	var off := lat - place_at(d)
	if v > 5.0:
		worst_off = maxf(worst_off, absf(off))
	# Into a slide: the wheels point where the car is going.
	var sliding := atan2(_going.dot(_xf.basis.x), maxf(v, 3.0)) if v > 5.0 else 0.0
	if absf(sliding) > 0.07:
		wheel += (sliding - 0.07 * signf(sliding)) * 0.9
	var most := deg_to_rad(lerpf(def.steer_max_deg, def.steer_min_deg, pow(clampf(v / def.steer_speed_ref, 0.0, 1.0), 0.6)))
	_steer = clampf(wheel / most, -1.0, 1.0)
	_handbrake = false

	# --- how fast
	var on := line.index(d + v * 0.10)
	var may := lerpf(pace.on_line[on], minf(pace.on_line[on], pace.aside[on]), clampf(away, 0.0, 1.0)) * nerve
	may *= sqrt(clampf(grip / maxf(pace.grip, 0.1), 0.3, 1.0))
	if absf(off) > 1.0:
		may = minf(may, maxf(may * (1.0 - 0.08 * (absf(off) - 1.0)), 7.0))        # wide of its way: gently back
	may = minf(may, limit)
	if stop_at < INF:
		may = minf(may, sqrt(maxf(2.0 * 3.5 * (stop_at - d), 0.0)))
	if reversing > 0.0:
		reversing -= dt
		_throttle = 0.0
		_brake = 0.7
		# Straight along the road again, not round towards where it wants to go: it would end up across the road.
		var askew := (-_xf.basis.z).signed_angle_to(line.track.tangent(_hint), Vector3.UP)
		_steer = clampf(askew * 2.0, -1.0, 1.0)
		return
	var over := v - may
	_brake = clampf((over - 0.4) * 0.30, 0.0, 1.0)
	_throttle = clampf(-over * 0.55 + 0.25, 0.0, 1.0) if over < 0.4 else 0.0
	if stop_at < INF and may < 1.0 and v < 1.5:
		_throttle = 0.0
		_brake = 0.0
		_handbrake = true
		return
	if over > 0.0 and over < 1.5 and def.overrun_slip > 0.0 and _brake < 0.4 and absf(_yaw) * v > 3.0:
		_throttle = 0.14         # shut in a bend, the tail of such a car comes round
	# No more throttle than the driven tyres can take on top of the bend.
	var full := def.torque_at(maxf(_rpm, 1.0)) * absf(def.ratio(_gear)) * def.efficiency / def.drive_radius
	if full > 1.0 and _throttle > 0.0:
		var mu := def.grip_rear * grip
		var load := def.mass * 9.81 * (0.58 if def.front_drive_share < 0.2 else (0.55 if def.front_drive_share > 0.8 else 1.0))
		if def.front_drive_share > 0.8:
			mu = def.grip_front * grip
		var side := clampf(absf(_yaw) * v / (mu * 9.81), 0.0, 0.97)
		var takes := mu * load * sqrt(1.0 - side * side) * 0.95
		_throttle = minf(_throttle, clampf(takes / full, 0.08, 1.0))
	if absf(sliding) > 0.14:
		_throttle *= clampf(1.0 - (absf(sliding) - 0.14) * 5.0, 0.0, 1.0)


# ---------------------------------------------------------------- trouble
## Whether it has got into a state it does not get out of by itself: on its roof, off the road, or stuck.
func lost(dt: float) -> bool:
	if stop_at < INF and (speed < 1.0 or finished >= 0.0):
		return false
	var road := line.track
	var pos := car.global_position
	var edge := road.width_at(_hint) * 0.5
	if pos.y < road.points[_hint].y - 5.0 or car.global_transform.basis.y.y < 0.3:
		_lost += dt * 2.0
	elif absf(d - furthest) > 80.0:
		_lost += dt * 2.0         # on another leg of the road, or going the wrong way
	elif absf(lat) > edge + 2.0:
		_lost += dt
	else:
		_lost = 0.0
	if absf(car.forward_speed) < 1.0 and reversing <= 0.0:
		_stuck += dt * (1.0 if limit > 3.0 else 0.4)       # waiting for somebody is not being stuck, for a while
	elif absf(car.forward_speed) > 3.0:
		_stuck = 0.0
	if _stuck > 1.8 and _stuck < 1.8 + dt * 1.5 and limit > 3.0:
		reversing = 1.4
		_stuck += dt * 2.0
	return _lost > 3.0 or _stuck > 5.0


func put_back(at: Transform3D) -> void:
	resets += 1
	car.reset_to(at)
	car.visual.repair()
	_stuck = 0.0
	_lost = 0.0
	reversing = 0.0
	_hint = -1
	sense()
