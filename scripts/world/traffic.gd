class_name Traffic
extends Node3D
## Other cars on the road: some coming the other way, some slower ones going the player's way.
## Their drivers look ahead: they queue behind each other, go round a crashed car or the player
## through whichever lane or shoulder is clear (indicating as they do), and stop if none is. After a
## crash a car sits with its hazard lights on, then straightens up and drives off if it still can.
## Each is a KnockableCar: scenery while it drives, a real rigid body when the player is close. A car
## is recycled to a spot further up the road once the player has left it behind.

signal honked(car: KnockableCar, how: int)      # how: 0 a tap, 1 as usual, 2 long

const LANE := 2.25              # metres from the centreline to the middle of a lane
const AMOUNTS := [[3, 1], [4, 2], [6, 3]]     # [oncoming, same way] for light, normal, busy
const PAINTS := [Color(0.75, 0.75, 0.73), Color(0.12, 0.2, 0.42), Color(0.5, 0.08, 0.07), Color(0.1, 0.1, 0.11),
	Color(0.85, 0.82, 0.7), Color(0.12, 0.3, 0.2), Color(0.55, 0.57, 0.6), Color(0.78, 0.62, 0.12), Color(0.16, 0.42, 0.5),
	Color(0.42, 0.24, 0.12), Color(0.9, 0.9, 0.88), Color(0.62, 0.3, 0.1)]


class Driver:
	var car: KnockableCar
	var kind: Dictionary        # which vehicle it is, from the list
	var dir := -1               # -1 comes towards the player's start, 1 goes the player's way
	var slot := 0
	var active := true
	var d := -1.0               # distance along the road
	var speed := 20.0
	var cruise := 20.0
	var lat := 0.0              # metres right of the centreline
	var slide := 0.0            # sideways speed
	var steer := 0.0
	var heading := Vector3.ZERO
	var basis := Basis.IDENTITY
	var gone := 0            # physics steps it still stays away
	var wrecked_for := 0.0
	var caution := 0.5          # 0..1: the cautious switch their lamps on at the first drops, others later
	var recover := 0.0          # seconds left of straightening up after a crash
	var askew := 0.0            # how far it still is from facing down the road, in radians
	var blown := 0.0            # metres the wind has pushed it off its line just now
	var honk_wait := 0.0        # seconds until it may sound its horn again


var track: TrackData
var target: Node3D              # the player's car
var sky: SkyEnv
var enabled := true: set = set_enabled
var amount := 1: set = set_amount
var drivers: Array[Driver] = []
var pace := 1.0                # the weather slows everyone down
var beams := true               # whether their headlights light the road
var wind: Wind                  # a gale pushes them about in their lane as it does the player

# What a narrow road changes, from the track's "traffic" scenery block; these are a two-lane road's.
var amounts: Array = AMOUNTS
var lane_share := 0.0           # the middle of a lane as a share of the road's width from the centreline; 0 = LANE
var body_room := 2.15           # metres between the middles of two cars that can pass each other
var cruise_oncoming := Vector2(16.0, 24.0)      # metres a second, slowest and fastest
var cruise_same := Vector2(12.0, 18.0)
var bend_grip := 0.0            # sideways pull drivers accept in a bend, m/s2; 0 = they keep their speed
var _slow: Array = []           # with bend_grip: for each direction the fastest speed at every point of the road

var _hint := -1
var honks := 0                 # horns sounded so far, for the tests
var _rng := RandomNumberGenerator.new()
var _near_first := OS.get_cmdline_user_args().has("--traffic-near")


func setup(track_data: TrackData, player: Node3D, sky_env: SkyEnv) -> void:
	track = track_data
	target = player
	KnockableCar.player = player
	sky = sky_env
	_rng.seed = 99
	if track.scenery("traffic", true) is Dictionary:
		_read(track.scenery("traffic", {}))
	var kinds := KnockableCar.variants(lane_share <= 0.0)
	if kinds.is_empty():
		return
	for dir: int in [-1, 1]:
		for k in int(amounts[amounts.size() - 1][0 if dir < 0 else 1]):
			var kind: Dictionary = kinds[_rng.randi() % kinds.size()]
			for arg in OS.get_cmdline_user_args():     # --traffic-style=van: all of one shape, for looking at it
				if arg.begins_with("--traffic-style="):
					for other: Dictionary in kinds:
						if arg.get_slice("=", 1) in [other["style"], other["name"]]:
							kind = other
			var dr := Driver.new()
			dr.car = KnockableCar.of_kind(kind, true, _rng.randi(), PAINTS)
			dr.kind = kind
			if lane_share > 0.0:
				# Clear of the road underneath, which twists and bulges in a hairpin.
				dr.car.raise_belly(0.18)
			dr.dir = dir
			dr.slot = k + 1
			dr.caution = fposmod(dr.slot * 0.618 + (0.5 if dir > 0 else 0.0), 1.0)
			dr.car.visual.limit_range(900.0)
			add_child(dr.car)
			drivers.append(dr)
	set_amount(amount)


func _read(own: Dictionary) -> void:
	amounts = own.get("amounts", amounts)
	lane_share = own.get("lane_share", lane_share)
	body_room = own.get("body_room", body_room)
	var o: Array = own.get("oncoming_speed", [cruise_oncoming.x, cruise_oncoming.y])
	cruise_oncoming = Vector2(o[0], o[1])
	var s: Array = own.get("same_way_speed", [cruise_same.x, cruise_same.y])
	cruise_same = Vector2(s[0], s[1])
	bend_grip = own.get("bend_grip", bend_grip)
	if bend_grip <= 0.0:
		return
	# As fast as each bend allows, braking for it in time.
	const BRAKING := 1.8
	var n := track.count()
	var most := PackedFloat32Array()
	most.resize(n)
	for i in n:
		most[i] = clampf(sqrt(bend_grip / maxf(track.curvature[i], 0.0005)), 3.5, 40.0)
	for dir: int in [-1, 1]:
		var v := most.duplicate()
		var i := 0 if dir < 0 else n - 1
		for k in n - 1:
			var j := i - dir
			v[j] = minf(v[j], sqrt(v[i] * v[i] + 2.0 * BRAKING * track.spacing))
			i = j
		_slow.append(v)


## Metres from the centreline to the middle of a lane at a point of the road.
func lane_at(i: int) -> float:
	return LANE if lane_share <= 0.0 else track.width_at(i) * lane_share


func set_enabled(on: bool) -> void:
	enabled = on
	set_amount(amount)


func set_amount(value: int) -> void:
	amount = clampi(value, 0, amounts.size() - 1)
	for dr in drivers:
		dr.active = enabled and dr.slot <= int(amounts[amount][0 if dr.dir < 0 else 1])
		dr.car.process_mode = Node.PROCESS_MODE_INHERIT if dr.active else Node.PROCESS_MODE_DISABLED
		if not dr.active or not enabled:
			_park(dr.car)
			dr.d = -1.0


## Sends every car back up the road, for the start of a run.
func reset() -> void:
	_hint = -1
	for dr in drivers:
		dr.d = -1.0
	KnockableCar.reset_all()


## Clears the place the player is about to be put down on. On a narrow road a car driving past reaches over the
## middle of it, and two cars in one place are thrown apart by the physics engine, over onto their side.
func make_room(at: Transform3D, size: Vector3) -> void:
	var body := _outline(at, size + Vector3(0.2, 0.0, 0.6))
	for car in KnockableCar.all:
		var there := car.global_transform
		if not car.visible or there.origin.distance_to(at.origin) > 25.0 or absf(there.origin.y - at.origin.y) > 3.0:
			continue
		# A moving one cannot stop at once: the metre and the second in front of it count too.
		var on := 1.0 + car.cruise.length() * 0.8 if not car.crashed else 0.0
		var its := _outline(there.translated_local(Vector3(0.0, 0.0, -on * 0.5)), car.def.collision_size + Vector3(0.0, 0.0, on))
		if Geometry2D.intersect_polygons(body, its).is_empty():
			continue
		var driven := false
		for dr in drivers:
			if dr.car == car:
				# Gone for a few steps, with nothing to touch, before it starts again further on. Moved there
				# in one step it would sweep up whatever it touches here.
				dr.d = -1.0
				dr.gone = 4
				driven = true
		if driven:
			_park(car)
		else:
			car.restore(car.home)


## A body seen from above.
static func _outline(at: Transform3D, size: Vector3) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		var p := at * Vector3(k.x * size.x, 0.0, k.y * size.z)
		out.append(Vector2(p.x, p.z))
	return out


static func _racer_near(at: Vector3, within: float) -> bool:
	for racer in Car.rivals:
		if racer.global_position.distance_squared_to(at) < within * within:
			return true
	return false


## Out of sight and out of the way, under the world.
func _park(car: KnockableCar) -> void:
	car.visible = false
	car.restore(Transform3D(Basis.IDENTITY, Vector3(0, -500, 0)))
	(car.get_child(1) as CollisionShape3D).disabled = true


## Where a point is in road terms: [distance along the road, metres right of the centreline, index].
func _road_coords(pos: Vector3, hint: int) -> Array:
	var i := track.nearest_index(pos, hint)
	var t := track.tangent(i)
	var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
	var off := pos - track.points[i]
	return [i * track.spacing + off.dot(t), off.dot(right), i]


const OUT_OF_SIGHT := 190.0     # metres through the air, on a road whose legs lie above each other


## Whether a car the player has left behind may be used again further on.
func _left_behind(dr: Driver, me: float) -> bool:
	if dr.d < 0.0 or dr.d > me + 2600.0:
		return true
	if dr.d >= me - 160.0:
		return false
	return not track.stacked or dr.d < me - 900.0 or dr.car.global_position.distance_to(target.global_position) > OUT_OF_SIGHT


# ---------------------------------------------------------------- the way past something, on a narrow road
const SIDE_ROOM := 0.35         # metres a driver keeps from what stands in the road
const STOP_SHORT := 2.2         # and how far before it the car stops


## Two bodies as they lie on the ground: whether they come closer to each other than `room`.
static func _touch(at: Vector3, nose: Vector3, size: Vector3, other: Transform3D, middle: Vector3, other_size: Vector3, room: float) -> bool:
	if absf(at.y - other.origin.y) > 2.0:
		return false
	var o := other * middle
	var off := Vector2(o.x - at.x, o.z - at.z)
	var f := Vector2(nose.x, nose.z).normalized()
	var g := Vector2(other.basis.z.x, other.basis.z.z).normalized()
	for n: Vector2 in [f, f.orthogonal(), g, g.orthogonal()]:
		var reach := absf(f.dot(n)) * size.z + absf(f.orthogonal().dot(n)) * size.x + absf(g.dot(n)) * other_size.z + absf(g.orthogonal().dot(n)) * other_size.x
		if absf(off.dot(n)) > reach * 0.5 + room:
			return false
	return true


## How far a car can drive along the road, moving over to `to` metres right of the centreline as it goes,
## before it would touch something that stands there. In a hairpin the distance along the road and the
## place across it say little about that, because the two cars stand at an angle and swing their corners out.
func _clear_way(dr: Driver, d: float, lat: float, to: float, far: float, standing: Array) -> float:
	# How quickly it comes over depends on its speed, so both the slow way over and the quick one must be free.
	return minf(_clear_path(dr, d, lat, to, far, standing, 0.12), _clear_path(dr, d, lat, to, far, standing, 0.18) if absf(to - lat) > 0.1 else INF)


## The same for one path, which moves over by `rate` metres for each metre driven.
func _clear_path(dr: Driver, d: float, lat: float, to: float, far: float, standing: Array, rate: float) -> float:
	const STEP := 0.7
	var size := dr.car.def.collision_size
	var s := float(dr.dir)
	var room := SIDE_ROOM
	var x := 0.0
	while x < far:
		var f := (d + s * x) / track.spacing
		var i := clampi(int(f), 1, track.count() - 3)
		var t := track.tangent(i).lerp(track.tangent(i + 1), clampf(f - i, 0.0, 1.0)).normalized()
		var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		var over := clampf(to - lat, -rate * maxf(x - 1.0, 0.0), rate * maxf(x - 1.0, 0.0))
		var at := track.points[i].lerp(track.points[i + 1], clampf(f - i, 0.0, 1.0)) + right * (lat + over + (0.0 if dr.car.live else dr.blown))
		var nose := t * s + right * (rate * signf(to - lat) if absf(over) < absf(to - lat) - 0.05 and x > 1.0 else 0.0)
		for q: Array in standing:
			if _touch(at, nose, size, q[0], q[1], q[2], room):
				if x > 0.0:
					return x
				room = 0.15         # it is this close already, so a little less has to do
				if _touch(at, nose, size, q[0], q[1], q[2], room):
					return 0.0
		x += STEP
	return INF


## The road's surface `lat` metres right of the centreline, at a place given in points of the track.
func _surface(f: float, lat: float) -> Vector3:
	var i := clampi(int(f), 1, track.count() - 3)
	var part := clampf(f - i, 0.0, 1.0)
	var t := track.tangent(i).lerp(track.tangent(i + 1), part)
	var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
	return track.points[i].lerp(track.points[i + 1], part) + right * lat + Vector3.UP * (lat * tan(lerpf(track.bank[i], track.bank[i + 1], part)))


func _respawn(dr: Driver, me: float) -> void:
	var count := float(amounts[amount][0 if dr.dir < 0 else 1])
	if dr.dir < 0:
		# Well out of sight ahead and spaced from the others.
		dr.d = me + 320.0 + 1680.0 / count * dr.slot + _rng.randf_range(0.0, 260.0)
		dr.cruise = _rng.randf_range(cruise_oncoming.x, cruise_oncoming.y)
	else:
		dr.d = me + 420.0 + 1500.0 / count * (dr.slot - 1) + _rng.randf_range(0.0, 300.0)
		dr.cruise = _rng.randf_range(cruise_same.x, cruise_same.y)     # slow enough to be caught and passed
	if _near_first:
		dr.d = me + (20.0 + 45.0 * dr.slot) * (1.0 if dr.dir < 0 else 0.8)   # --traffic-near: for tests and screenshots
	else:
		# Not on top of another car; and where the road ahead may lie just across the slope, not where the player would
		# see it appear.
		for k in 12:
			var free := not track.stacked or track.points[track.index_at(dr.d)].distance_to(target.global_position) > OUT_OF_SIGHT
			for racer in Car.rivals:
				if racer.global_position.distance_to(track.points[track.index_at(dr.d)]) < 120.0:
					free = false
			for other in drivers:
				if other != dr and other.active and other.d >= 0.0 and absf(other.d - dr.d) < 30.0 and (track.stacked or other.dir == dr.dir):
					free = false
			if free:
				break
			dr.d += 70.0
	if OS.get_cmdline_user_args().has("--traffic-still"):
		dr.cruise = 0.0      # standing still, for looking at them
	dr.speed = dr.cruise
	dr.lat = dr.dir * lane_at(track.index_at(dr.d))
	dr.slide = 0.0
	dr.steer = 0.0
	dr.recover = 0.0
	dr.wrecked_for = 0.0
	dr.heading = Vector3.ZERO
	dr.car.visual.set_paint(KnockableCar.paint_for(dr.kind, _rng.randi(), PAINTS))
	dr.car.visual.repair()
	dr.car.restore(dr.car.global_transform)


func _physics_process(dt: float) -> void:
	if not enabled or target == null or track == null or drivers.is_empty():
		return
	_hint = track.nearest_index(target.global_position, _hint)
	if track.points[_hint].distance_squared_to(target.global_position) > 60.0 * 60.0:
		_hint = track.nearest_index(target.global_position)   # the player was moved: search the whole road
	var me := _hint * track.spacing
	var end := (track.points.size() - 1) * track.spacing
	var dark := sky != null and sky.sun_elevation < 4.0
	var by_car := {}
	for dr in drivers:
		by_car[dr.car] = dr

	# Everything a driver has to look out for:
	# [distance along the road, sideways position, who, direction (0 = not driving), speed along the road].
	var hazards: Array = []
	var mine := _road_coords(target.global_position, _hint)
	var my_speed := 0.0
	if target is RigidBody3D:
		my_speed = (target as RigidBody3D).linear_velocity.dot(track.tangent(_hint))
	hazards.append([mine[0], mine[1], target, 0, my_speed])
	for racer in Car.rivals:
		var there := _road_coords(racer.global_position, int(racer.get_meta("road_i", -1)))
		racer.set_meta("road_i", there[2])
		if absf(there[1]) < 7.0:
			hazards.append([there[0], there[1], racer, 0, racer.linear_velocity.dot(track.tangent(there[2]))])
	for other in KnockableCar.all:
		if not other.visible or other.global_position.y < -100.0:
			continue
		var dr: Driver = by_car.get(other)
		if dr == null and not other.crashed:
			continue    # parked where it belongs, off the road
		if dr != null and not other.crashed:
			# However far away: out there too the faster one would drive into the slower one, and stay in it.
			hazards.append([dr.d, dr.lat, other, dr.dir, dr.dir * dr.speed])
			continue
		if other.global_position.distance_squared_to(target.global_position) > 700.0 * 700.0:
			continue
		var rc := _road_coords(other.global_position, int(other.get_meta("road_i", -1)))
		other.set_meta("road_i", rc[2])
		if absf(rc[1]) < 7.0:
			hazards.append([rc[0], rc[1], other, 0, 0.0])

	# On a narrow road also exactly where everything stands that does not move: [place, middle, size, who].
	var standing: Array = []
	if lane_share > 0.0:
		for h: Array in hazards:
			if int(h[3]) == 0 and absf(float(h[4])) < 2.5 and h[2] is Node3D:
				var def: CarDefinition = h[2].get("def")
				if def != null:
					standing.append([(h[2] as Node3D).global_transform, def.collision_center if h[2] is Car else Vector3.ZERO, def.collision_size, h[2]])

	for dr in drivers:
		if not dr.active:
			continue
		if dr.gone > 0:
			dr.gone -= 1
			continue
		var car := dr.car
		var s := float(dr.dir)
		if car.crashed:
			# It sits where the crash put it with its hazard lights on. If it is still on its wheels
			# and on the road, the driver gets going again after a while; otherwise it stays until
			# the player has driven on.
			dr.wrecked_for += dt
			var away := car.global_position.distance_to(target.global_position)
			var rc := _road_coords(car.global_position, int(dr.d / track.spacing))
			var drivable: bool = car.global_transform.basis.y.y > 0.85 and absf(rc[1]) < 6.5 and car.linear_velocity.length() < 0.5
			if dr.wrecked_for > 7.0 and drivable and away > 9.0:
				dr.d = rc[0]
				dr.lat = rc[1]
				dr.speed = 0.0
				dr.slide = 0.0
				dr.recover = 4.0
				dr.askew = PI
				dr.wrecked_for = 0.0
				dr.basis = car.global_transform.basis.orthonormalized()
				dr.heading = Vector3.ZERO
				car.restore(car.global_transform)
			elif away > 130.0 and (dr.wrecked_for > 6.0 or not _racer_near(car.global_position, 40.0)):
				dr.d = -1.0
				car.crashed = false
			else:
				continue
		if _left_behind(dr, me):
			if car.visible and not Car.rivals.is_empty():
				# Another racer may be right beside it: gone first, see make_room().
				_park(car)
				dr.d = -1.0
				dr.gone = 4
				continue
			_respawn(dr, me)
		var d := dr.d
		var speed := dr.speed
		var lat := dr.lat
		if car.live:
			# A real body for the moment: read back where physics has put it.
			var rc := _road_coords(car.global_position, int(d / track.spacing))
			d = rc[0]
			lat = rc[1]

		# Look ahead. Pick the first of its own lane, the other lane and the shoulder that is clear;
		# if none is, stop short of the blockage.
		var at_i := clampi(int(d / track.spacing), 0, track.count() - 1)
		var home := s * lane_at(at_i)
		var tries: Array = [home, -home * 0.85, home + s * 2.3]
		var aside := INF              # how far to its own side it may go
		if lane_share > 0.0:
			# Half on the shoulder, clear of what stands beside it, or all the way over to go round something.
			for ahead: float in [-14.0, -9.0, -4.0, 0.0, 4.0, 9.0, 14.0, 19.0, 24.0]:      # their row runs on past the bend
				var there := clampi(at_i + int(s * ahead / track.spacing), 0, track.count() - 1)
				aside = minf(aside, track.width_at(there) * 0.5 - 0.25)      # the road may get narrower
				if Walls.inside_of(track, there) == s:      # boundary stones stand on this side
					aside = minf(aside, track.edges_at(there, s).x - 1.25)
			aside = maxf(aside, absf(home))
			tries = [home, s * aside, -home]
		var across := lane_share > 0.0 and lat * s < 0.0      # on the other side, going round something
		var look := 30.0 + speed * 3.5
		var by_me: Array = []        # what stands close enough to work out the way past it
		for q: Array in standing:
			if q[3] != car and (q[0] as Transform3D).origin.distance_to(car.global_position) < 45.0:
				by_me.append(q)
		var want_lat := home
		var limit := INF             # the fastest it may go because of what is in front
		var found := false
		for h: Array in hazards:
			# Anything directly in front is something to slow for: a car going the same way down
			# to its speed, anything else to a stop.
			var ahead: float = (float(h[0]) - d) * s
			if lane_share > 0.0 and h[2] != car:
				if by_me.any(func(q: Array) -> bool: return q[3] == h[2]):
					continue
				if int(h[3]) == dr.dir and ahead > 0.0 and ahead < 9.0:
					limit = minf(limit, maxf(float(h[4]) * s - 1.0, 0.0))     # bunched up, whichever lane it is in
				if int(h[3]) == -dr.dir and not across and ahead > 0.0 and ahead < look and float(h[1]) * s > 0.0:
					# Someone is coming round something on this side: wait far enough back for them to finish.
					limit = minf(limit, sqrt(maxf(2.0 * 4.0 * (ahead - 17.0), 0.0)))
			if lane_share <= 0.0 and h[2] != car and int(h[3]) == dr.dir and ahead > 0.0 and ahead < 6.0 and absf(float(h[1]) - lat) < body_room:
				limit = minf(limit, maxf(float(h[4]) * s - 1.0, 0.0))         # too close behind: let the gap grow again
			if h[2] != car and ahead > 3.0 and ahead < look and absf(float(h[1]) - lat) < body_room - 0.15:
				limit = minf(limit, maxf(float(h[4]) * s, 0.0) + sqrt(maxf(2.0 * 5.0 * (ahead - 7.0), 0.0)))
		var stands := lane_share <= 0.0         # whether what is in its lane stands still
		for choice: float in tries:
			var blocked: bool = not stands and choice == float(tries[2])      # nobody crosses over for a car that is moving
			for h: Array in hazards:
				if h[2] == car or int(h[3]) == dr.dir or (not by_me.is_empty() and by_me.any(func(q: Array) -> bool: return q[3] == h[2])):
					continue    # drivers going the same way keep moving: queue behind, do not go round
				var ahead: float = (float(h[0]) - d) * s
				var reach := look
				if int(h[3]) != 0:
					reach = 14.0 if across else look * 2.2      # coming towards it: closes fast; once across, they wait
				elif h[2] is Car:
					if speed - float(h[4]) * s < 1.0:
						continue            # the player is pulling away
					reach = look * 2.2
				if ahead < -5.0 or ahead > reach:
					continue
				if absf(float(h[1]) - choice) < body_room:
					blocked = true
					stands = stands or int(h[3]) == 0
					# The player coming at it in its own lane: it leans on the horn.
					if h[2] is Car and choice == home and dr.dir < 0 and dr.honk_wait <= 0.0 and ahead < 70.0 and float(h[4]) * s < -8.0:
						dr.honk_wait = 7.0
						honks += 1
						honked.emit(car, 1)
			if not blocked and not by_me.is_empty():
				blocked = _clear_way(dr, d, lat, choice, 42.0, by_me) < INF
				stands = stands or blocked
			if not blocked:
				want_lat = choice
				found = true
				break
		if not found and not by_me.is_empty():
			var way := _clear_way(dr, d, lat, lat, 42.0, by_me)
			limit = minf(limit, sqrt(maxf(2.0 * 4.0 * (way - STOP_SHORT), 0.0)) if way < INF else 3.0)
		dr.honk_wait -= dt
		var want_speed := dr.cruise * pace
		if not found:
			# It waits where it is, but not nearer the middle than its own lane: one that had come from a
			# narrower stretch stood where others had to pass. Those already across stay across.
			want_lat = s * minf(maxf(lat * s, absf(home)) if lat * s > 0.0 else lat * s, aside)
		if absf(want_lat - lat) > 0.3 or want_lat != home:
			want_speed *= 0.6           # ease off while going round something
		if not _slow.is_empty():
			want_speed = minf(want_speed, (_slow[0 if dr.dir < 0 else 1] as PackedFloat32Array)[at_i])
		if dr.recover > 0.0:
			dr.recover -= dt
			want_speed = minf(want_speed, 3.5 if dr.askew < 0.35 else 0.7)   # barely moving until it faces the right way
		want_speed = minf(want_speed, limit)
		speed = move_toward(speed, want_speed, (8.0 if want_speed < speed else 2.5) * dt)
		# Sideways speed comes from pointing the car across the road, so it is limited by how fast
		# the car is going, builds up and dies away gradually, and is zero at a standstill.
		var want_slide := clampf((want_lat - lat) * 0.9, -1.0, 1.0) * minf(1.9, speed * 0.16)
		dr.slide = move_toward(dr.slide, want_slide, 2.2 * dt)
		lat += dr.slide * dt
		d += s * speed * dt
		dr.d = d
		dr.speed = speed
		dr.lat = lat

		var on_road := d > 30.0 and d < end - 30.0
		if not on_road:
			if car.visible:
				_park(car)
			continue
		var f := d / track.spacing
		var i := clampi(int(f), 1, track.points.size() - 3)
		var frac := clampf(f - i, 0.0, 1.0)
		var t := track.tangent(i).lerp(track.tangent(i + 1), frac).normalized()
		var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		car.cruise = t * s * maxf(speed, 0.05) + right * dr.slide
		# The nose points where the car is going, so it turns into a lane change front first.
		var heading := (t * s * maxf(speed, 2.0) + right * dr.slide).normalized()
		var bank := lerpf(track.bank[i], track.bank[i + 1], frac)
		var basis := Basis.looking_at(heading, Vector3.UP).rotated(t, -bank)
		var level := 0.0              # how far the road under the car lies above where the centreline puts it
		if lane_share > 0.0:
			# In a hairpin the inner lane climbs much more steeply than the middle of the road, so the car
			# takes its pitch from the road under its own two axles, or its nose would run into the asphalt.
			var front := _surface(f + s * 1.35 / track.spacing, lat)
			var back := _surface(f - s * 1.35 / track.spacing, lat)
			var under := front - back
			var climb := under.y / maxf(Vector2(under.x, under.z).length(), 0.5)
			var nose := Vector3(heading.x, 0, heading.z).normalized() + Vector3.UP * climb
			basis = Basis.looking_at(nose, Vector3.UP).rotated(nose.normalized(), -bank * s)
			level = maxf((front.y + back.y) * 0.5 - _surface(f, lat).y, 0.0)
			car.cruise.y = climb * maxf(speed, 0.05)
		if dr.recover > 0.0:
			# Turning back to face down the road after a crash.
			dr.basis = dr.basis.slerp(basis, 1.0 - exp(-1.6 * dt)).orthonormalized()
			dr.askew = dr.basis.z.angle_to(basis.z)
			basis = dr.basis
			heading = -basis.z
		# Front wheels turn with the car (shown a little larger than life so that it can be seen).
		var flat := Vector3(heading.x, 0, heading.z).normalized()
		if dr.heading != Vector3.ZERO:
			var yaw_rate := dr.heading.signed_angle_to(flat, Vector3.UP) / dt
			var wheelbase := car.def.rear_z - car.def.front_z
			var want_steer := clampf(atan(wheelbase * yaw_rate / maxf(speed, 2.5)) * 2.5, -0.6, 0.6)
			dr.steer = lerpf(dr.steer, want_steer, 1.0 - exp(-8.0 * dt))
			car.visual.wheel_nodes[0].rotation.y = dr.steer
			car.visual.wheel_nodes[1].rotation.y = dr.steer
		dr.heading = flat
		car.visual.beams_allowed = beams
		car.visual.set_lights(dark or (sky != null and maxf(sky.murk, sky.snowing) > 0.02 + 0.12 * (1.0 - dr.caution)))
		car.visual.set_braking(want_speed < speed - 0.5)
		var going := (want_lat - lat) * s      # to the car's own right when positive
		car.visual.set_blink(going < -0.4, going > 0.4)
		var spin := speed * dt / car.def.wheel_radius
		for w in car.visual.wheel_spinners:
			w.rotate_x(-spin)
		var p := track.points[i].lerp(track.points[i + 1], frac)
		if wind != null:
			# Held against the gust by the driver, a little late: up to about half a metre off line.
			var shove := wind.side_push(car.global_position, right, Weather.side_area(car.def), car.def.mass, speed)
			if not by_me.is_empty():
				shove *= 0.25           # both hands on the wheel while squeezing past something
			dr.blown = lerpf(dr.blown, shove * 0.42, 1.0 - exp(-1.4 * dt))
		var pos := p + right * (lat + dr.blown) + Vector3.UP * (lat * tan(bank) + level)
		if car.live:
			# Physics is moving it and it holds the velocity set here, which also keeps it just
			# clear of the road surface.
			car.cruise.y += (pos.y + 0.04 - car.global_position.y) * 6.0
			var now := car.global_transform.basis
			var err := (now.z.cross(basis.z) + now.x.cross(basis.x) + now.y.cross(basis.y)) * 0.5
			car.turn = err * 8.0
			continue
		var first := not car.visible
		car.visible = true
		(car.get_child(1) as CollisionShape3D).disabled = false
		car.global_transform = Transform3D(basis, pos)
		if first:
			car.reset_physics_interpolation()
