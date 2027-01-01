class_name Opponents
extends Node3D
## The computer drivers of a race: who they are and what they drive, the starting grid, what each of them has to look
## out for on the road, how the race stands, and how it ended. Their cars are ordinary ones, see RaceDriver.

const MOST := 7
const MARK := 25.0              # metres between two places at which everybody's time is taken, for the gaps
const ROW := 7.5                # metres between two rows of the grid
const CLOSE := 0.045            # cars belong together if they need as long for the track, to this share
const SKILLS: Array[float] = [0.36, 0.48, 0.64, 0.86]      # of the grip there is: what easy, normal, hard and very hard drivers use
const MOST_SHARE := 0.95
const LOOK_AGAIN := 6           # physics steps in which all of the traffic is looked at once
const NAMES: Array[String] = ["Kerr", "Lindqvist", "Moretti", "Okafor", "Petrič", "Tanaka", "Varga", "Duarte", "Hollis", "Bergmann",
	"Novak", "Castell", "Ferrin", "Ilves", "Sørby", "Marchetti", "Quill", "Zoran", "Aldana", "Beaumont"]


## How somebody stands in the race.
class Standing:
	var name := ""
	var car_name := ""
	var paint := Color.WHITE
	var driver: RaceDriver      # null: the player
	var place := 0
	var at := 0.0               # metre of the road reached
	var time := -1.0            # at the finish; below zero: still driving
	var gap := NAN              # seconds behind the player, below zero ahead of them


## Has its turn when everybody else has had theirs.
class Last extends Node:
	var physics: Callable
	func _physics_process(_dt: float) -> void:
		physics.call()


static var other_cores := true  # off: everything one after the other, to compare

var player: Car
var weather: Weather
var snow: SnowBed
var sky: SkyEnv
var traffic: Traffic
var race: RaceSession
var line: RacingLine
var drivers: Array[RaceDriver] = []
var racing := false             # they are on the road
var together := true            # those far ahead of the player take it easier, those far behind hurry
var skill := 1
var beams := true
var player_marks := PackedFloat32Array()
var player_place := 0           # at the finish
var build_ms := 0.0             # the longest that one step of getting ready held up a picture, for the tests
var ready_ms := 0.0

var _track: TrackData
var _key := ""                  # what this field was put together for
var _models := {}               # car -> CarModel, kept so that a second one of a kind need not be read again
var _times := {}                # car -> seconds it needs for the track
var _others: Array[RaceDriver.Other] = []
var _me := RaceDriver.Other.new()
var _racers := {}               # driver -> Other
var _moving := {}               # car of the traffic -> Other
var _next := 0
var _search: Array[Search] = []
var _hints := {}
var _hint := -1
var _tick := 0
var _last := Last.new()
var _group := -1                # what the other cores are at in this step
var _goes := false
var _dt := 0.0
var _task := -1
var _busy := -1                 # work for getting the field ready that is still going on
var _asked_grip := -1.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	process_physics_priority = -20      # before the player's car, the traffic and the weather
	_last.process_physics_priority = 100      # and after them
	_last.physics = _finish_step
	add_child(_last)


func setup(track: TrackData, the_player: Car) -> void:
	_track = track
	player = the_player
	_me.who = player


# ---------------------------------------------------------------- getting ready
## Puts a field of so many together, over several pictures. The same is kept until something else is asked for.
func prepare(cars: Array[Dictionary], own: CarDefinition, own_paint: Color, how_many: int) -> void:
	var t0 := Time.get_ticks_msec()
	var key := "%s %s %d" % [_track.id, own.id, how_many]
	if key == _key:
		return
	_key = ""
	send_home()
	_drop()
	var defs := {}
	for info in cars:
		defs[info["id"]] = own if info["id"] == own.id else CarDefinition.load_car(info["id"])
	await _elsewhere(_plan.bind(defs))
	_rng.seed = hash(key)
	var suited := _suited(own.id)
	var picked: Array[String] = []
	while picked.size() < how_many:
		for id in suited:
			if picked.size() < how_many:
				picked.append(id)
	var names := NAMES.duplicate()
	var used := {own.id: [own_paint]}
	for k in picked.size():
		var id := picked[k]
		var path := Data.resolve("cars/%s/body.glb" % id)
		if not _models.has(id):
			if not CarModel.is_known(path):
				var read: Array = [null]
				await _elsewhere(func() -> void: read[0] = CarModel.from_file(path))
				CarModel.know(path, read[0])
			_models[id] = CarModel.read(path)
		await get_tree().process_frame
		var t1 := Time.get_ticks_usec()
		var def: CarDefinition = defs[id]
		var look := CarVisual.new()
		look.modelled = true
		look.build(def)
		look.single_beam()
		var paint := _paint_for(def, used.get_or_add(id, []))
		used[id].append(paint)
		look.set_paint(paint)
		Mirror.tag(look)
		var dr := RaceDriver.new()
		dr.number = k
		dr.name = names.pop_at(_rng.randi() % names.size())
		dr.line = line
		dr.controls = CarInput.new()
		dr.controls.scripted = true
		dr.car = Car.new()
		dr.car.setup(def, dr.controls, look)
		dr.temper = _rng.randf_range(-0.03, 0.03)
		drivers.append(dr)
		build_ms = maxf(build_ms, (Time.get_ticks_usec() - t1) / 1000.0)
	_key = key
	_asked_grip = -1.0
	ready_ms = Time.get_ticks_msec() - t0


## Waits for work on another processor core without stopping the picture.
func _elsewhere(work: Callable) -> void:
	_busy = WorkerThreadPool.add_task(work, true, "the field")
	while not WorkerThreadPool.is_task_completed(_busy):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(_busy)
	_busy = -1


func _plan(defs: Dictionary) -> void:
	if line == null:
		line = RacingLine.plan(_track)
	for id: String in defs:
		if not _times.has(id):
			var clock := line.pace(defs[id], 1.0, 0.7).clock
			_times[id] = clock[line.index(_track.finish_dist)] - clock[line.index(_track.start_dist)]


## Cars about as quick on this track as the player's, that one among them, the most alike first.
func _suited(own: String) -> Array[String]:
	var out: Array[String] = []
	for id: String in _times:
		if absf(_times[id] / _times[own] - 1.0) <= CLOSE:
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool: return absf(_times[a] - _times[own]) < absf(_times[b] - _times[own]))
	return out


## A colour of that car that nobody else with one has, as long as there are any.
func _paint_for(def: CarDefinition, taken: Array) -> Color:
	var all: Array[Color] = def.colours.duplicate()
	for hex: String in GameMenu.SWATCHES:
		all.append(Color(hex))
	var first := _rng.randi() % maxi(def.colours.size(), 1)
	for k in all.size():
		var c := all[(first + k) % all.size()]
		if not taken.any(func(t: Color) -> bool: return Vector3(t.r - c.r, t.g - c.g, t.b - c.b).length() < 0.22):
			return c
	return all[_rng.randi() % all.size()]


func _drop() -> void:
	for dr in drivers:
		dr.controls.free()
		dr.car.free()
	drivers.clear()
	_models.clear()


# ---------------------------------------------------------------- start and end
## Where somebody starts, 0 being the first. Two and two, one row behind the other.
func grid(place: int) -> Transform3D:
	var at := grid_metre(place)
	var xf := _track.frame_at(at, 0.35)
	return xf.translated(xf.basis.x * line.across(at, 0.12 if place % 2 == 0 else 0.88))


func grid_metre(place: int) -> float:
	return maxf(_track.start_dist - 6.0 - (place / 2) * ROW - (place % 2) * ROW * 0.5, 6.0)


## All of them on the grid, the player last.
func line_up() -> void:
	_wait_for_others()
	racing = true
	player_place = 0
	player_marks = PackedFloat32Array()
	_moving.clear()
	_search.clear()
	_hint = -1
	_tick = 0
	_wait_for_pace()
	_new_pace(false)
	var order := range(drivers.size())
	_rng.seed = hash(_key) + 1
	for k in range(order.size() - 1, 0, -1):
		var j := _rng.randi() % (k + 1)
		var was: int = order[k]
		order[k] = order[j]
		order[j] = was
	Car.rivals.clear()
	for k in drivers.size():
		var dr := drivers[k]
		var car := dr.car
		if car.get_parent() == null:
			add_child(car)
		car.set_physics_process(false)      # its steps are done here
		Car.rivals.append(car)
		dr.controls.locked = true
		_hold(dr)
		dr.start(grid(order[k]), grid_metre(order[k]))
		car.visual.set_snow(minf(CarVisual.most_snow(), 0.45 * CarVisual.snow_lies))


func send_home() -> void:
	_wait_for_others()
	racing = false
	Car.rivals.clear()
	for dr in drivers:
		if dr.car.get_parent() != null:
			remove_child(dr.car)


func _hold(dr: RaceDriver) -> void:
	dr.controls.steer = 0.0
	dr.controls.throttle = 0.0
	dr.controls.brake = 0.0
	dr.controls.handbrake = true


func _exit_tree() -> void:
	Car.rivals.clear()
	_wait_for_others()
	_wait_for_pace()
	if _busy >= 0:             # the game is closed, or the track changed, in the middle of it
		WorkerThreadPool.wait_for_task_completion(_busy)
		_busy = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for dr in drivers:
			if is_instance_valid(dr.controls):
				dr.controls.free()
			if is_instance_valid(dr.car) and dr.car.get_parent() == null:
				dr.car.free()


# ---------------------------------------------------------------- how fast each may go
func _grip() -> float:
	return player.surface_grip * (snow.on_average(20.0).z if snow != null else 1.0)


## Works out anew how fast everybody can go, for the grip there is now; aside: on another core, while they drive on.
func _new_pace(aside: bool) -> void:
	var grip := _grip()
	_asked_grip = grip
	var made: Array[RacingLine.Pace] = []
	made.resize(drivers.size())
	var work := func(k: int) -> void:
		var dr := drivers[k]
		made[k] = line.pace(dr.car.def, grip, minf(SKILLS[skill] * (1.0 + dr.temper), MOST_SHARE))
	if not aside:
		var group := WorkerThreadPool.add_group_task(work, drivers.size(), -1, true)
		WorkerThreadPool.wait_for_group_task_completion(group)
		for k in drivers.size():
			drivers[k].pace = made[k]
		return
	_made = made
	_task = WorkerThreadPool.add_task(func() -> void:
		for k in made.size():
			work.call(k), false, "how fast the field can go")


var _made: Array[RacingLine.Pace] = []


func _wait_for_pace() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _mind_grip() -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			_wait_for_pace()
			for k in drivers.size():
				drivers[k].pace = _made[k]
	elif absf(_grip() - _asked_grip) > 0.03:
		_new_pace(true)


# ---------------------------------------------------------------- every step
func _physics_process(dt: float) -> void:
	if not racing:
		return
	var t0 := Perf.begin()
	_step(dt)
	Perf.end("the other racers", t0)


func _step(dt: float) -> void:
	_tick += 1
	var grip := _grip()
	var goes := race.state == RaceSession.State.RACING or race.state == RaceSession.State.FINISHED
	if goes and race.state == RaceSession.State.FINISHED:
		_after += dt
	else:
		_after = 0.0
	if _tick % 30 == 0:
		_mind_grip()
	_look_at_player()
	# Half of the drivers have their turn in this step, the others in the next: sixty times a second is enough for each.
	_goes = goes
	_dt = dt
	for dr in drivers:
		var car := dr.car
		if dr.blown != 0.0:
			car.apply_force(car.global_transform.basis.x * dr.blown * car.mass, -car.global_transform.basis.z * weather.wind.push_ahead)
		if not _has_turn(dr):
			continue
		car.surface_grip = player.surface_grip
		car.surface_slide = player.surface_slide
		if snow != null:
			car.even_snow = snow.on_average(car.forward_speed)
		dr.grip = grip
		dr.blown = 0.0
		if weather != null and weather.wind.strength > 0.0 and Tunnels.depth_at(car.global_position) <= 0.0:
			dr.blown = weather.wind.side_push(car.global_position, car.global_transform.basis.x, Weather.side_area(car.def), car.mass, car.linear_velocity.length())
		dr.look()
	if goes:
		_look_around(dt)
	for dr in drivers:
		dr.car.feel()
	# The rest of the work is done on other cores while the traffic, the weather and the player's car have their turn here.
	# Everybody works with what was looked up above and writes down only their own, so it comes out the same however long it takes.
	if other_cores and not drivers.is_empty():
		_group = WorkerThreadPool.add_group_task(_work, drivers.size() + 1, drivers.size() + 1, true, "the other racers")
	else:
		for k in drivers.size() + 1:
			_work(k)


func _look_around(dt: float) -> void:
	_look_at_traffic(dt)
	_others.clear()
	_others.append(_me)
	for dr in drivers:
		var known: RaceDriver.Other = _racers.get(dr)
		if known != null and known.who == dr.car and not _has_turn(dr):
			known.d += known.v * dt
			_others.append(known)
		else:
			_others.append(_look_at_racer(dr))
	for o: RaceDriver.Other in _moving.values():
		_others.append(o)


## One driver's turn at the wheel, if it is due, and the tyres, springs and engine of their car. The last one: the traffic.
func _work(k: int) -> void:
	if k == drivers.size():
		if _goes:
			_find_traffic()
		return
	var dr := drivers[k]
	dr.car.sums(_dt)
	if _goes and _has_turn(dr):
		dr.find()
		dr.think(_others)
		dr.steer(_dt * 2.0)


func _has_turn(dr: RaceDriver) -> bool:
	return (_tick + dr.number) % 2 == 0


func _wait_for_others() -> void:
	if _group >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_group)
		_group = -1


## The end of the step: what the other cores have worked out is put to use.
func _finish_step() -> void:
	if not racing:
		return
	var t0 := Perf.begin()
	_wait_for_others()
	Perf.end("waiting for the other racers", t0)
	t0 = Perf.begin()
	for dr in drivers:
		dr.car.act()
	if _goes:
		_note_traffic()
		_judge()
	Perf.end("the other racers", t0)


func _judge() -> void:
	var t := _track
	var now := race.time + _after
	_mark(player_marks, _me.d if race.state == RaceSession.State.RACING else 0.0, now)
	for dr in drivers:
		if _tick % 60 == dr.number * 7:
			dr.nerve = _nerve(dr)
			_help(dr)
		if not _has_turn(dr):
			continue
		dr.act()
		if dr.finished < 0.0:
			_mark(dr.marks, dr.furthest, now)
			if dr.furthest >= t.finish_dist:
				dr.finished = now - clampf((dr.d - t.finish_dist) / maxf(dr.speed, 1.0), 0.0, 0.05)
				dr.stop_at = (t.count() - 1) * t.spacing - 14.0 - 9.0 * _finishers()
		if dr.lost(_dt * 2.0):
			_put_back(dr)


var _after := 0.0               # seconds since the player finished


func _finishers() -> int:
	var n := -1
	for dr in drivers:
		n += 1 if dr.finished >= 0.0 else 0
	return maxi(n, 0)


func _mark(marks: PackedFloat32Array, at: float, now: float) -> void:
	while at >= _track.start_dist + marks.size() * MARK and marks.size() * MARK <= _track.length:
		marks.append(now)


## Those far ahead of the player ease off a little, those far behind try harder: with nothing but their driving.
func _nerve(dr: RaceDriver) -> float:
	if not together or race.state != RaceSession.State.RACING:
		return 1.0
	var ahead := dr.d - race.dist
	if ahead > 60.0:
		return lerpf(1.0, 0.94, clampf((ahead - 60.0) / 400.0, 0.0, 1.0))
	if ahead < -60.0:
		var most := sqrt(MOST_SHARE / maxf(dr.pace.share, 0.1))
		return minf(lerpf(1.0, 1.05, clampf((-ahead - 60.0) / 400.0, 0.0, 1.0)), most)
	return 1.0


# ---------------------------------------------------------------- who is where
func _look_at_player() -> void:
	var pos := player.global_position
	_hint = line.follow(pos, _hint)
	_fill(_me, pos, _hint, player.linear_velocity, player.global_transform.basis, player.def.collision_size)


func _look_at_racer(dr: RaceDriver) -> RaceDriver.Other:
	var o: RaceDriver.Other = _racers.get(dr)
	if o == null or o.who != dr.car:
		o = RaceDriver.Other.new()
		o.who = dr.car
		o.driver = dr
		_racers[dr] = o
	o.away = dr.want_away
	o.share = dr.want_share
	_fill(o, dr.car.global_position, dr.place_index(), dr.car.linear_velocity, dr.car.global_transform.basis, dr.car.def.collision_size)
	return o


func _fill(o: RaceDriver.Other, pos: Vector3, i: int, v: Vector3, basis: Basis, size: Vector3) -> void:
	var along := _track.tangent(i)
	var off := pos - _track.points[i]
	var right := Vector3(-along.z, 0.0, along.x).normalized()
	o.d = i * _track.spacing + off.dot(along)
	o.lat = off.dot(right)
	o.v = v.dot(along)
	var straight := absf(basis.z.dot(along))
	var across := sqrt(maxf(1.0 - straight * straight, 0.0))
	o.half_long = (straight * size.z + across * size.x) * 0.5
	o.half_wide = (straight * size.x + across * size.z) * 0.5


## A car of the traffic that is being looked for on the road: what is known of it before, and what comes out.
class Search:
	var car: KnockableCar
	var there := false          # it moves or has crashed
	var pos: Vector3
	var v: Vector3
	var basis: Basis
	var size: Vector3
	var hint := -1
	var other: RaceDriver.Other          # null: not on this road


## Everything of the traffic that moves or has crashed, a part of it in every step; in between it goes on as it was.
## Finding the place on the road takes long for those that drive on other streets, so it is left to another core.
func _look_at_traffic(dt: float) -> void:
	for o: RaceDriver.Other in _moving.values():
		o.d += o.v * dt
	_search.clear()
	var all := KnockableCar.all
	if all.is_empty():
		return
	for k in ceili(all.size() / float(LOOK_AGAIN)):
		_next = (_next + 1) % all.size()
		var car := all[_next]
		var q := Search.new()
		q.car = car
		_search.append(q)
		if not car.visible or (car.cruise == Vector3.ZERO and not car.crashed):
			continue
		q.hint = _hints.get(car, -1)
		if q.hint < -1:              # on some other road: looked for again only now and then
			_hints[car] = q.hint + 1
			_search.pop_back()
			continue
		q.there = true
		q.pos = car.global_position
		q.v = _speed_of(car)
		q.basis = car.global_transform.basis
		q.size = car.def.collision_size


## On another core.
func _find_traffic() -> void:
	for q in _search:
		if not q.there:
			continue
		var i := _track.nearest_index(q.pos, q.hint)
		if _track.points[i].distance_squared_to(q.pos) > 30.0 * 30.0:
			i = _track.nearest_index(q.pos)
		q.hint = i
		if absf(_track.points[i].y - q.pos.y) > 4.0 or _track.points[i].distance_squared_to(q.pos) > 30.0 * 30.0:
			q.hint = -12
			continue
		q.other = RaceDriver.Other.new()
		q.other.who = q.car
		_fill(q.other, q.pos, i, q.v, q.basis, q.size)


func _note_traffic() -> void:
	for q in _search:
		if q.there:
			_hints[q.car] = q.hint
		if q.other != null:
			_moving[q.car] = q.other
		else:
			_moving.erase(q.car)


## A crashed car that is only being shoved along counts as standing: otherwise they would follow it, and shove on.
static func _speed_of(car: KnockableCar) -> Vector3:
	var v := car.linear_velocity if car.live else car.cruise
	return Vector3.ZERO if car.crashed and v.length_squared() < 16.0 else v


## A car of the traffic that stands in the way of a racer for good is towed away: soon if the player does not see it,
## later if it would vanish before the player's eyes.
func _help(dr: RaceDriver) -> void:
	if dr.held < 4.0:
		return
	var to := dr.car.global_position - player.global_position
	var seen := to.length() < 25.0 or (to.length() < 220.0 and to.dot(-player.global_transform.basis.z) > 0.0)
	if dr.held > (12.0 if seen else 4.0):
		_clear_road(dr.d - 3.0, dr.d + 25.0)


func _clear_road(from: float, to: float) -> void:
	if traffic == null:
		return
	for o: RaceDriver.Other in _moving.values():
		if o.d > from and o.d < to and absf(o.v) < 1.5 and is_instance_valid(o.who):
			traffic.make_room(o.who.global_transform, Vector3(1.5, 1.0, 3.0))


## Back onto the road where it left it, or a little before, where nobody is in the way or about to be.
func _put_back(dr: RaceDriver) -> void:
	var at := clampf(dr.furthest, 8.0, _track.finish_dist + 20.0)
	for k in 25:
		var free := true
		for o in _others:
			if o.who == dr.car:
				continue
			var gap := o.d - at
			var closing := maxf(o.v, 0.0) if gap < 0.0 else maxf(-o.v, 0.0)
			if absf(gap) < 12.0 + closing * 3.0 and absf(o.lat) < 9.0:
				free = false
				break
		if free:
			break
		at -= 8.0
		if at < 8.0 or k == 24:
			return              # nowhere yet: it asks again in the next step
	_clear_road(at, dr.furthest + 25.0)
	var xf := _track.frame_at(at, 0.35)
	dr.put_back(xf.translated(xf.basis.x * line.line_at(at)))


## A place for the player to be put down on the road that no racer is on or about to be.
func clear_of_racers(at: float) -> float:
	for k in 12:
		var free := true
		for dr in drivers:
			if absf(dr.d - at) < 7.0:
				free = false
		if free or at < 20.0:
			break
		at -= 7.0
	return at


# ---------------------------------------------------------------- how it stands
## Everybody in the order of the race.
func standings(player_name: String) -> Array[Standing]:
	var out: Array[Standing] = []
	var me := Standing.new()
	me.name = player_name
	me.car_name = player.def.display_name
	me.paint = player.visual.paint_material.albedo_color
	# The race counts from the start line; on the grid behind it the car itself tells.
	me.at = _me.d if race.dist <= _track.start_dist + 1.0 else race.dist
	me.time = race.time if race.state == RaceSession.State.FINISHED else -1.0
	me.gap = 0.0
	out.append(me)
	var now := race.time + _after
	for dr in drivers:
		var s := Standing.new()
		s.name = dr.name
		s.car_name = dr.car.def.display_name
		s.paint = dr.car.visual.paint_material.albedo_color
		s.driver = dr
		s.at = dr.furthest
		s.time = dr.finished
		if s.time >= 0.0 and me.time >= 0.0:
			s.gap = s.time - me.time
		else:
			# By the last mark that both have passed.
			var last := mini(dr.marks.size(), player_marks.size()) - 1
			if last >= 0:
				s.gap = dr.marks[last] - player_marks[last]
		out.append(s)
	out.sort_custom(func(a: Standing, b: Standing) -> bool:
		if a.time >= 0.0 or b.time >= 0.0:
			return a.time >= 0.0 and (b.time < 0.0 or a.time < b.time)
		return a.at > b.at)
	for k in out.size():
		out[k].place = k + 1
	return out


func all_in() -> bool:
	return drivers.all(func(dr: RaceDriver) -> bool: return dr.finished >= 0.0)


# ---------------------------------------------------------------- what they look like
func _process(dt: float) -> void:
	if not racing:
		return
	var cam := get_viewport().get_camera_3d()
	var here := cam.global_position if cam != null else player.global_position
	for dr in drivers:
		var car := dr.car
		var away := car.global_position.distance_squared_to(here)
		car.visual.beams_allowed = beams and away < 400.0 * 400.0
		car.visual.set_lights((sky != null and sky.lamps_needed()) or Tunnels.depth_at(car.global_position) > 0.0)
		car.visual.set_braking(dr.controls.brake > 0.1 and not dr.controls.locked)
		if away < 300.0 * 300.0:
			car.visual.gather_snow(dt, Tunnels.depth_at(car.global_position))


## The lights go out: off they go.
func release() -> void:
	for dr in drivers:
		dr.controls.locked = false
