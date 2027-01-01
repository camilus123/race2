class_name People
extends Node3D
## People on the pavements of a city: some walk, some ride a bike, some stand and talk, wait for a bus or sit on a bench.
## The track's "people" block names the file that says where there is room for them (build_people.py of that track) and how many
## there are. PeopleModels has what they look like; the shaders move them (shaders/people.gdshaderinc).
##
## All are there from the start and stay: nobody appears or goes while they can be seen. They wait at red lights, look out
## for cars where there are none, and get out of the way of a car that comes at them. Cars do not hit them.

const FAR := 420.0                 # metres up to which they are drawn
const LEVEL_TO: Array[float] = [13.0, 32.0, 75.0]      # metres to which each level of detail is drawn
const SHADOW_TO := 110.0
const SHADE_TO := 70.0
const MIRROR_TO := 60.0
const NEAR := 160.0                # up to here they move at least in every fourth frame, beyond it in every eighth
const JOIN := 2.5                  # metres before and after a corner over which they come together
const ACROSS := 1.3                # metres of free width that somebody who stands about leaves to the others
const CLOTHS: Array[Color] = [Color(0.012, 0.012, 0.016), Color(0.012, 0.012, 0.016), Color(0.02, 0.03, 0.08), Color(0.16, 0.015, 0.02), Color(0.02, 0.09, 0.06), Color(0.10, 0.10, 0.11), Color(0.30, 0.20, 0.03)]
const PAINTS: Array[Color] = [Color(0.02, 0.02, 0.025), Color(0.03, 0.08, 0.20), Color(0.25, 0.02, 0.02), Color(0.03, 0.12, 0.08), Color(0.45, 0.45, 0.42), Color(0.30, 0.34, 0.36), Color(0.05, 0.20, 0.24)]

enum { WALK, WAIT, STAND, SIT, RIDE }

class Way:
	var from := -1
	var to := -1
	var at := PackedVector3Array()       # the middle; y is not used
	var side := PackedVector2Array()     # to the right of the way
	var low := PackedFloat32Array()      # metres to the right from which, and to which, there is room
	var high := PackedFloat32Array()
	var ground_low := PackedFloat32Array()
	var ground_high := PackedFloat32Array()
	var cross := -2                      # the light for those on foot, -1: none, -2: no crossing
	var bike := false
	var long := 0.0
	var on: Array[Person] = []

class Person:
	var model: PeopleModels.Model
	var number := 0
	var body: MeshInstance3D
	var bike: MeshInstance3D
	var does := WALK
	var clip := ""
	var began := 0.0                     # where in the movement it was when TIME was 0
	var rate := 1.0
	var usual := 1.0                     # how briskly they walk against the recording
	var gait := "walk_a"
	var stance := "stand_a"
	var colour := Color.BLACK
	var umbrella := false
	var phone := false
	var place := Vector3.ZERO
	var facing := 0.0
	var speed := 0.0
	var way: Way
	var next: Way
	var back := false                    # goes from the end of its way to the beginning
	var next_back := false
	var u := 0.0                         # metres along, in the direction they go
	var lane := 0.5                      # where across the free width, 0 the left edge as they go and 1 the right one
	var aim := 0.5
	var sharp := false                   # the next way leads back nearly where they come from
	var join := Vector3.ZERO             # from the start of their way to where they came onto it
	var wait := 0.0
	var level := -1
	var seen := false                    # drawn at all just now
	var there := true                    # out in the street in this weather and at this hour
	var flee := 0.0
	var flee_to := Vector2.ZERO
	var open_air := false                # sits where it rains on them
	var owed := 0.0
	var skip := 0                        # frames until it is their turn again
	var shown := Transform3D()
	var shaded := false

var track: TrackData
var weather: Weather                     # main.gd hands it over
var sky: SkyEnv
var all: Array[Person] = []
var ways: Array[Way] = []
var _paths: Array[Way] = []
var _long_ways: Array[Array] = [[] as Array[Way], [] as Array[Way]]      # those on which people start: on foot, by bicycle
var _metres := [0.0, 0.0]
var _nodes := {}                         # number -> ways that meet there
var _seats: Array = []
var _stops: Array = []
var _info: Dictionary
var _rng := RandomNumberGenerator.new()
var _frame := 0
var _turn := 0
var _time := 0.0
var _middle := Vector3.ZERO
var _reach := 0.0
var _rain := false
var _snow := false
var _share := 1.0
var _first := true
var _cars: Array = []                    # [place, velocity] of those that move near here
var _looked := 0.0
var _danger := Vector3.ZERO
var _danger_goes := Vector3.ZERO
var _shade: MultiMesh                    # the dark under everybody's feet, which holds them to the ground
var jumped := 0                          # for the tests: how often somebody got out of a car's way
var crossed := [0, 0]                    # and how many went over with green, and without a light


static func open(t: TrackData) -> People:
	var about: Variant = t.info.get("people", null)
	if not about is Dictionary or OS.get_cmdline_user_args().has("--no-people"):
		return null
	PeopleModels.begin()
	var p := People.new()
	p.name = "People"
	p.track = t
	p._info = about
	return p


func build() -> void:
	PeopleModels.finish()
	process_priority = 5
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if PeopleModels.all.is_empty():
		return
	_rng.seed = 1130
	_read(JSON.parse_string(FileAccess.get_file_as_string(Data.resolve(track.folder.path_join(String(_info["file"]))))))
	_fill()
	_shade = MultiMesh.new()
	_shade.transform_format = MultiMesh.TRANSFORM_3D
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	quad.material = ShaderMaterial.new()
	(quad.material as ShaderMaterial).shader = load("res://shaders/people_shade.gdshader")
	_shade.mesh = quad
	_shade.instance_count = all.size()
	for p in all:
		p.shaded = true
		_unshade(p)
	var under := MultiMeshInstance3D.new()
	under.multimesh = _shade
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	under.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	under.custom_aabb = AABB(_middle - Vector3.ONE * (_reach + 50.0), Vector3.ONE * (_reach + 50.0) * 2.0)
	add_child(under)


func _read(doc: Dictionary) -> void:
	var box := AABB()
	for w: Dictionary in doc["ways"]:
		var q := Way.new()
		q.from = int(w["a"]); q.to = int(w["b"])
		q.low = PackedFloat32Array(w["lo"]); q.high = PackedFloat32Array(w["hi"])
		q.ground_low = PackedFloat32Array(w["yl"]); q.ground_high = PackedFloat32Array(w["yr"])
		q.cross = int(w.get("cross", -2))
		q.bike = bool(w.get("bike", false))
		var n := q.low.size()
		for i in n:
			q.at.append(Vector3(w["x"][i], 0.0, w["z"][i]))
		for i in n:
			var d := q.at[mini(i + 1, n - 1)] - q.at[maxi(i - 1, 0)]
			q.side.append(Vector2(-d.z, d.x).normalized())
			q.long += q.at[i].distance_to(q.at[i - 1]) if i > 0 else 0.0
		ways.append(q)
		for k: int in [q.from, q.to]:
			if not _nodes.has(k):
				_nodes[k] = []
			_nodes[k].append(q)
		box = AABB(q.at[0], Vector3.ZERO) if ways.size() == 1 else box.expand(q.at[0])
		box = box.expand(q.at[-1])
	_middle = box.get_center()
	_reach = box.size.length() * 0.5
	_seats = doc["seats"]
	_stops = doc["stops"]


func _fill() -> void:
	# The ways by their length, so that everybody starts somewhere else.
	var walk: Array = _long_ways[0]
	var ride: Array = _long_ways[1]
	var metres := _metres
	for q in ways:
		if q.cross == -2 and q.long > 2.0:
			(ride if q.bike else walk).append(q)
			metres[int(q.bike)] += q.long
	for k in int(_info.get("walking", 90)):
		_go(_new(WALK), walk, metres[0])
	for k in int(_info.get("riding", 12)):
		_go(_new(RIDE), ride, metres[1])
	_seats.shuffle()
	var taken := 0
	for s: Array in _seats:
		if taken >= int(_info.get("sitting", 26)):
			break
		taken += 1
		var p := _new(SIT)
		p.place = Vector3(s[0], s[1], s[2])
		p.facing = float(s[3]) + _rng.randf_range(-0.12, 0.12)
		p.open_air = int(s[4]) == 0
		p.stance = ["sit_a", "sit_b"][_rng.randi() % 2]
		_play(p, p.stance)
	var spots: Array = _stops.duplicate()
	for k in int(_info.get("waiting", 24)):
		if spots.is_empty():
			break
		var s: Array = spots.pop_at(_rng.randi() % spots.size())
		spots = spots.filter(func(o: Array) -> bool: return Vector2(o[0] - s[0], o[2] - s[2]).length() > 0.65)
		var p := _new(STAND)
		p.place = Vector3(s[0], s[1], s[2])
		p.facing = float(s[3]) + _rng.randf_range(-0.9, 0.9)
		p.wait = _rng.randf_range(5.0, 40.0)
		_stand(p)
	# Two who have met and talk, at the edge of a wide pavement.
	var tries := 0
	var pairs := int(_info.get("talking", 12)) / 2
	var met: Array[Vector3] = []
	while pairs > 0 and tries < 400:
		tries += 1
		var q: Way = walk[_rng.randi() % walk.size()]
		var i := _rng.randi() % q.at.size()
		if q.high[i] - q.low[i] < ACROSS + 1.1 or q.long < 8.0:
			continue
		var right := _rng.randf() < 0.5
		var middle := _spot(q, i, q.high[i] - 0.45 if right else q.low[i] + 0.45)
		if met.any(func(m: Vector3) -> bool: return m.distance_to(middle) < 25.0):
			continue
		met.append(middle)
		var along := Vector3(q.side[i].y, 0.0, -q.side[i].x).rotated(Vector3.UP, _rng.randf_range(-0.3, 0.3)) * 0.47
		for s in 2:
			var p := _new(STAND)
			p.place = middle + along * (1.0 if s == 0 else -1.0)
			p.facing = atan2(-along.x, -along.z) + (0.0 if s == 0 else PI) + _rng.randf_range(-0.15, 0.15)
			p.stance = ["talk_a", "talk_b"][s]
			p.wait = INF
			_play(p, p.stance)
		pairs -= 1


func _new(does: int) -> Person:
	var p := Person.new()
	p.number = all.size()
	p.skip = p.number % 8
	p.does = does
	# Everybody in turn, so that two of the same never come right after each other.
	p.model = PeopleModels.all[(p.number * 7 + p.number / PeopleModels.all.size()) % PeopleModels.all.size()]
	p.usual = _rng.randf_range(0.93, 1.12)
	p.gait = ["walk_a", "walk_b", "walk_c", "walk_a", "walk_b", "walk_fast"][_rng.randi() % 6]
	p.stance = ["stand_a", "stand_b", "stand_c"][_rng.randi() % 3]
	p.umbrella = _rng.randf() < 0.72
	p.phone = _rng.randf() < 0.10
	p.colour = PAINTS[_rng.randi() % PAINTS.size()] if does == RIDE else CLOTHS[_rng.randi() % CLOTHS.size()]
	# With a mesh from the start, so that the graphics card gets its programs for them while the track loads.
	p.body = _shape(p.model.meshes)
	if does == RIDE:
		p.bike = _shape(PeopleModels.bikes)
	all.append(p)
	return p


func _shape(meshes: Array) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if not meshes.is_empty():
		m.mesh = meshes[-1]
	m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	m.visible = false
	add_child(m)
	return m


func _go(p: Person, from: Array, metres: float) -> void:
	var left := _rng.randf() * metres
	for q: Way in from:
		left -= q.long
		if left <= 0.0 or q == from[-1]:
			p.way = q
			p.u = clampf(-left, 0.0, q.long)
			break
	p.back = _rng.randf() < 0.5
	p.lane = _rng.randf_range(0.15, 0.95)
	p.aim = p.lane
	p.way.on.append(p)
	_choose(p)
	var t := _target(p, 0.0)
	p.place = t
	var a := _target(p, 0.8) - t
	p.facing = atan2(a.x, a.z)
	_play(p, "ride" if p.does == RIDE else p.gait)
	p.speed = _pace(p)


## A place on a way: the place of its number i and so many metres to the right of it, on the ground.
func _spot(q: Way, i: int, lat: float) -> Vector3:
	var wide := q.high[i] - q.low[i]
	var f := clampf((lat - q.low[i]) / wide, 0.0, 1.0) if wide > 0.01 else 0.5
	return Vector3(q.at[i].x + q.side[i].x * lat, lerpf(q.ground_low[i], q.ground_high[i], f), q.at[i].z + q.side[i].y * lat)


func _on_way(q: Way, back: bool, u: float, lane: float) -> Vector3:
	var n := q.at.size() - 1
	var f := clampf(u / q.long, 0.0, 1.0) * n
	if back:
		f = n - f
		lane = 1.0 - lane
	var i := mini(int(f), n - 1)
	return _spot(q, i, lerpf(q.low[i], q.high[i], lane)).lerp(_spot(q, i + 1, lerpf(q.low[i + 1], q.high[i + 1], lane)), f - i)


## Where they will be so many metres on. Two ways seldom meet with the same width in the same place, so over the last and the
## first metres everybody is led to the middle between the two.
func _target(p: Person, ahead: float) -> Vector3:
	var u := p.u + ahead
	if u > p.way.long and p.next != null:
		u = minf(u - p.way.long, p.next.long)
		return _on_way(p.next, p.next_back, u, p.lane) - _between(p) * (1.0 - smoothstep(0.0, JOIN, u))
	var at := _on_way(p.way, p.back, u, p.lane) + p.join * (1.0 - smoothstep(0.0, JOIN, u))
	if p.next != null and p.way.long - u < JOIN:
		at += _between(p) * (1.0 - smoothstep(0.0, JOIN, p.way.long - u))
	return at


## Half of what lies between the end of their way and the start of the next.
func _between(p: Person) -> Vector3:
	var d := (_on_way(p.next, p.next_back, 0.0, p.lane) - _on_way(p.way, p.back, p.way.long, p.lane)) * 0.5
	return Vector3(d.x, 0.0, d.z)


## Which way they take at the end of the one they are on.
func _choose(p: Person) -> void:
	var node := p.way.from if p.back else p.way.to
	var out := _end_way(p.way, p.back)
	var best := -1.0
	p.next = null
	for q: Way in _nodes.get(node, []):
		for back: bool in [false, true]:
			if (q.to if back else q.from) != node or q == p.way:
				continue
			var turn := out.dot(_start_way(q, back))
			var liking := _rng.randf_range(0.2, 1.0) * (1.25 + turn) * (0.25 if q.bike else 1.0 if q.cross == -2 else 0.9)
			if q.bike != p.way.bike:
				continue
			if p.does == RIDE:
				liking = 2.0 + turn + _rng.randf() * 0.5 if turn > 0.2 else 0.01
			if _dead_end(q, back):
				liking *= 0.05
			if liking > best:
				best = liking
				p.next = q
				p.next_back = back
	if p.next == null:                        # nowhere to go but back
		p.next = p.way
		p.next_back = not p.back
	p.sharp = p.next == p.way or p.next.cross == -2 and out.dot(_start_way(p.next, p.next_back)) < -0.5


func _dead_end(q: Way, back: bool) -> bool:
	return q.long < 12.0 and (_nodes[q.from if back else q.to] as Array).size() < 2


func _start_way(q: Way, back: bool) -> Vector2:
	var n := q.at.size() - 1
	var d := q.at[n - mini(3, n)] - q.at[n] if back else q.at[mini(3, n)] - q.at[0]
	return Vector2(d.x, d.z).normalized()


func _end_way(q: Way, back: bool) -> Vector2:
	return -_start_way(q, not back)


func _pace(p: Person) -> float:
	if p.does == RIDE:
		return 3.4 + 1.5 * fmod(p.usual * 37.0, 1.0)
	return float(p.model.clips[_walk_clip(p)][3]) * p.usual


func _walk_clip(p: Person) -> String:
	if _rain:
		return "walk_shelter" if p.umbrella else "walk_fast"
	return "walk_text" if p.phone else p.gait


func _stand_clip(p: Person) -> String:
	if _rain and p.umbrella:
		return "shelter"
	return "text" if p.phone else p.stance


func _stand(p: Person) -> void:
	_play(p, _stand_clip(p))


## Goes over to another movement.
func _play(p: Person, clip: String, rate := -1.0) -> void:
	if rate < 0.0:
		rate = p.usual if clip.begins_with("walk") else 1.0
	if p.clip == clip and is_equal_approx(p.rate, rate):
		return
	var old: Array = p.model.clips.get(p.clip, [])
	var new: Array = p.model.clips[clip]
	var before := 0
	var was := p.began
	if p.clip == clip:
		p.began = fposmod(p.began + _time * float(new[2]) * (p.rate - rate), float(new[1]))
	else:
		var f := _rng.randf() if old.is_empty() else 0.0
		if not old.is_empty():
			# The shader plays both at the new pace for the moment of the change.
			was = fposmod(p.began + _time * float(old[2]) * (p.rate - rate), float(old[1]))
			before = int(old[0]) + 1
			if clip.begins_with("walk") and p.clip.begins_with("walk"):        # in step
				f = fposmod((p.began + _time * float(old[2]) * p.rate) / float(old[1]), 1.0)
			elif not clip.begins_with("walk"):
				f = _rng.randf()
		p.began = fposmod((f * float(new[1])) - _time * float(new[2]) * rate, float(new[1]))
	p.clip = clip
	p.rate = rate
	var state := Vector4(1 + int(new[0]) + 64 * before, p.began, was, _time if before > 0 else -10.0)
	var look := Vector4(p.colour.r, p.colour.g, p.colour.b, rate)
	for m: MeshInstance3D in [p.body, p.bike]:
		if m != null:
			m.set_instance_shader_parameter("state", state)
			m.set_instance_shader_parameter("own_look", look)


## The pedals and wheels turn as fast as the bike goes.
func _pedal(p: Person, speed: float) -> void:
	if speed < 0.15:
		_play(p, "ride_wait", 0.0)
		# The bike itself knows one movement only.
		var r: Array = p.model.clips["ride"]
		p.bike.set_instance_shader_parameter("state", Vector4(1 + int(r[0]), p.began, 0.0, -10.0))
	else:
		_play(p, "ride", snappedf(speed, 0.25))


func _process(dt: float) -> void:
	if all.is_empty() or dt <= 0.0:
		return
	var eye := get_viewport().get_camera_3d()
	if eye == null:
		return
	var from := eye.global_position
	var far := Vector2(from.x - _middle.x, from.z - _middle.z).length() > _reach + FAR
	visible = not far
	if far:
		return
	var t0 := Perf.begin()
	_frame += 1
	_time = WindClock.now()
	_looked -= dt
	if _looked <= 0.0:
		_looked = 0.25
		_look_about(from, eye)
	var me := KnockableCar.player
	if me is Car:
		_danger = (me as Car).global_position
		_danger_goes = (me as Car).linear_velocity
	var looks := -eye.global_basis.z
	for p in all:
		p.owed += dt
		p.skip -= 1
		if p.skip > 0 or not p.there:
			continue
		# Near and in front in every frame, the others the less often the less one sees of it.
		var to := p.place - from
		var d := to.length()
		if d > 12.0 and to.dot(looks) < -2.0:
			p.skip = 6
		elif p.does == SIT or p.does == STAND and p.flee <= 0.0:
			p.skip = 4 if d < 60.0 else 8
		else:
			p.skip = 1 if d < 40.0 else 2 if d < 80.0 else 4 if d < NEAR else 8
		if p.does != SIT:
			_step(p, minf(p.owed, 0.3), d)
		p.owed = 0.0
		_show(p, d)
	Perf.end("people", t0)


func _show(p: Person, d: float) -> void:
	var seen := d < FAR
	if seen != p.seen:
		p.seen = seen
		p.body.visible = seen
		if p.bike != null:
			p.bike.visible = seen
	if not seen:
		_unshade(p)
		return
	var level := p.level
	if level < 0 or d > (LEVEL_TO[level] if level < 3 else INF) * 1.06 or level > 0 and d < LEVEL_TO[level - 1] * 0.94:
		level = 0
		while level < 3 and d > LEVEL_TO[level]:
			level += 1
	if level != p.level:
		p.level = level
		for m: MeshInstance3D in [p.body, p.bike]:
			if m == null:
				continue
			if not PeopleModels.bikes.is_empty():
				m.mesh = p.model.meshes[level] if m == p.body else PeopleModels.bikes[mini(level, 1)]
	var shade := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if d < SHADOW_TO else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if p.body.cast_shadow != shade:
		p.body.cast_shadow = shade
		if p.bike != null:
			p.bike.cast_shadow = shade
	var mirrored := d < MIRROR_TO
	if mirrored != (p.body.layers & Mirror.MIRROR_LAYER != 0):
		p.body.layers = (p.body.layers | Mirror.MIRROR_LAYER) if mirrored else (p.body.layers & ~Mirror.MIRROR_LAYER)
		if p.bike != null:
			p.bike.layers = p.body.layers
	var at := Transform3D(Basis(Vector3.UP, p.facing), p.place)
	if at != p.shown:
		p.shown = at
		p.body.transform = at
		if p.bike != null:
			p.bike.transform = at
		p.shaded = false
	if d >= SHADE_TO:
		_unshade(p)
	elif not p.shaded:
		p.shaded = true
		var ahead := 0.36 if p.does == SIT else 0.0
		var b := at.basis.scaled_local(Vector3(0.34, 1.0, 1.75) if p.bike != null else Vector3(0.62, 1.0, 0.74))
		_shade.set_instance_transform(p.number, Transform3D(b, p.place + Vector3(sin(p.facing) * ahead, 0.012, cos(p.facing) * ahead)))


func _unshade(p: Person) -> void:
	if p.shaded:
		p.shaded = false
		_shade.set_instance_transform(p.number, Transform3D(Basis.from_scale(Vector3.ZERO), _middle))


## Four times a second: the weather, the hour, and the cars that drive near.
func _look_about(from: Vector3, eye: Camera3D) -> void:
	var rain := weather != null and weather.rain > (0.10 if _rain else 0.18)
	var snow := weather != null and maxf(weather.snow_lies, weather.snowing) > 0.15
	var share := 1.0
	if sky != null:
		share = lerpf(0.45, 1.0, smoothstep(0.1, 0.5, sky.daylight()))
	if rain or snow:
		share *= 0.75
	_rain = rain
	_snow = snow
	_share = share
	for p in all:
		if not _first and (p.number + _frame) % 4 != 0:
			continue
		if rain and p.does == STAND and p.wait < INF and p.umbrella and p.clip != "shelter" or not rain and p.clip == "shelter":
			_stand(p)
		if p.does == WALK and p.clip.begins_with("walk") and p.clip != _walk_clip(p) and p.flee <= 0.0:
			_play(p, _walk_clip(p))
		# Who comes out, and how dressed, changes only where nobody sees it.
		if not _first and p.there and p.place.distance_to(from) < FAR and eye.is_position_in_frustum(p.place + Vector3.UP):
			continue
		if not _first and p.place.distance_to(from) < 30.0:
			continue
		var out := fmod(p.number * 0.618034, 1.0) < share * (0.3 if p.does == RIDE and (rain or snow) else 1.0)
		if (rain or snow) and (p.open_air or p.does == STAND and p.wait == INF and rain):
			out = false
		if out and not p.there and not _first and p.place.distance_to(from) < FAR and eye.is_position_in_frustum(p.place + Vector3.UP):
			continue
		if out != p.there:
			p.there = out
			if not out:
				p.seen = false
				p.body.visible = false
				_unshade(p)
				if p.bike != null:
					p.bike.visible = false
		if out and snow and not p.model.warm:
			var k := PeopleModels.all.find(p.model)
			while not PeopleModels.all[k].warm:
				k = (k + 5) % PeopleModels.all.size()
			p.model = PeopleModels.all[k]
			p.level = -1
			var clip := p.clip
			p.clip = ""
			_play(p, clip, p.rate)
	_first = false
	_cars.clear()
	for c: KnockableCar in KnockableCar.all:
		var v := c.linear_velocity if c.live else c.cruise
		if v.length_squared() > 1.0 and c.global_position.distance_squared_to(from) < 250.0 * 250.0:
			_cars.append([c.global_position, v])


func _step(p: Person, dt: float, d: float) -> void:
	if p.does == RIDE or p.does == WALK or p.does == WAIT:
		if d < 60.0 and _mind_the_car(p, dt):
			return
	elif p.flee > 0.0 or d < 60.0:
		if _mind_the_car(p, dt):
			return
	match p.does:
		STAND:
			p.wait -= dt
			if p.wait <= 0.0:                     # shifts about a little
				p.wait = _rng.randf_range(12.0, 50.0)
				if _rng.randf() < 0.5:
					p.phone = not p.phone
				p.stance = ["stand_a", "stand_b", "stand_c"][_rng.randi() % 3]
				_stand(p)
		WAIT:
			p.speed = 0.0
			p.wait -= dt
			if p.wait <= 0.0:
				p.wait = 0.3
				if _may_cross(p, p.next):
					crossed[0 if p.next.cross >= 0 else 1] += 1
					p.does = RIDE if p.bike != null else WALK
					if p.does == WALK:
						_play(p, _walk_clip(p))
		WALK, RIDE:
			_move(p, dt)


func _wait(p: Person) -> void:
	p.does = WAIT
	p.wait = 0.3 + _rng.randf() * 0.6
	p.speed = 0.0
	if p.bike != null:
		_pedal(p, 0.0)
	else:
		_stand(p)


func _move(p: Person, dt: float) -> void:
	var rides := p.does == RIDE
	var left := p.way.long - p.u
	# At a kerb: is it their turn?
	if p.next.cross != -2 and (p.way.cross == -2 or p.next.cross != p.way.cross) and left < (1.3 + p.speed * 0.35 if rides else 0.55) and not _may_cross(p, p.next):
		_wait(p)
		return
	var want := _pace(p)
	var wide := p.way.high[0] - p.way.low[0]
	# Those in front on the same way: past them on the freer side, or behind them.
	for o in p.way.on:
		if o == p or o.back != p.back:
			if o != p and o.back != p.back and not rides:
				var gap := p.way.long - o.u - p.u
				if gap > 0.0 and gap < 4.0 and absf(1.0 - o.lane - p.lane) < 0.35:
					p.aim = clampf(p.aim + 0.25, 0.3, 1.0)         # keep to the right of who comes towards you
			continue
		var gap := o.u - p.u
		if not rides and o.does == WAIT:
			# Who waits to cross: behind them if it is the same crossing, past them if not.
			var d := Vector2(o.place.x - p.place.x, o.place.z - p.place.z)
			if gap > -0.3 and gap < 2.5:
				if o.next != p.next:
					if absf(o.lane - p.lane) * wide < 0.6:
						p.aim = clampf(o.lane + (0.7 if o.lane < 0.5 else -0.7) / maxf(wide, 0.7), 0.0, 1.0)
				elif d.length() < 0.75 and d.dot(Vector2(sin(p.facing), cos(p.facing))) > 0.0:
					_wait(p)
					return
				elif absf(o.lane - p.lane) * wide < 0.6 and wide > 1.2:       # beside them, where there is room
					p.aim = clampf(o.lane + (0.75 if o.lane < p.lane else -0.75) / wide, 0.0, 1.0)
			continue
		if rides and o.does == WAIT and o.next == p.next and gap > 0.0 and gap < 2.3:
			_wait(p)
			return
		if gap > 0.0 and gap < (3.5 if rides else 2.2) and absf(o.lane - p.lane) * wide < 0.6:
			if rides or wide < 1.2:
				want = minf(want, o.speed * (0.95 if gap > 0.9 else 0.7))
			elif o.speed < p.speed:
				p.aim = clampf(o.lane + (0.5 if o.lane < 0.5 else -0.5), 0.05, 0.95)
				if gap < 0.7:
					want = minf(want, o.speed * 0.7)
	p.lane = move_toward(p.lane, p.aim, dt * 0.22)
	if rides:
		if p.next.cross != -2 and left < 12.0 and p.way.cross == -2 and not _may_cross(p, p.next):
			want = minf(want, maxf(left * 0.45, 1.0))
		var ahead := _target(p, 4.0) - p.place
		var bend := absf(angle_difference(p.facing, atan2(ahead.x, ahead.z)))
		want *= clampf(1.25 - bend * 0.9, 0.35, 1.0)
		p.speed = move_toward(p.speed, want, dt * 1.6)
		_pedal(p, maxf(p.speed, 0.2))
	else:
		# Behind somebody slow the steps get slower too; behind somebody who stands, they stand.
		var full := _pace(p)
		if want < full * 0.3:
			p.speed = 0.0
			_stand(p)
			return
		p.speed = want
		_play(p, _walk_clip(p), p.usual * snappedf(want / full, 0.1))
	var to := _target(p, 1.6 if rides else 0.9)
	var go := Vector2(to.x - p.place.x, to.z - p.place.z)
	var off := angle_difference(p.facing, atan2(go.x, go.y))
	p.facing += clampf(off, -dt * (1.9 if rides else 2.6), dt * (1.9 if rides else 2.6)) * clampf(absf(off) * 6.0, 0.1, 1.0)
	var on := p.speed * dt
	if not rides and absf(off) > 1.2:          # turns about on the spot first
		on *= 0.35
	p.place.x += sin(p.facing) * on
	p.place.z += cos(p.facing) * on
	# How far along they are follows from where they really got to.
	var here := _target(p, 0.0)
	var along := _target(p, 0.3) - here
	var ahead_of := Vector2(p.place.x - here.x, p.place.z - here.z).dot(Vector2(along.x, along.z).normalized())
	p.u = maxf(p.u + clampf(ahead_of, -0.1, on * 1.5), 0.0)
	p.place.y = move_toward(p.place.y, _on_way(p.way, p.back, p.u, p.lane).y, dt * (0.6 + p.speed))
	if p.sharp and p.way.long - p.u < (2.0 if rides else 1.1):
		# Right about: they turn where they are, or they would circle round the corner for ever.
		if p.next == p.way and _elsewhere(p):
			return
		p.way.on.erase(p)
		p.u = p.way.long - p.u if p.next == p.way else 0.0
		p.way = p.next
		p.back = p.next_back
		var start := _on_way(p.way, p.back, 0.0, p.lane)
		p.join = Vector3.ZERO if p.u > 0.0 else Vector3(p.place.x - start.x, 0.0, p.place.z - start.z)
		if p.u > 0.0:
			p.lane = 1.0 - p.lane
			p.aim = _rng.randf_range(0.5, 0.95)
		p.way.on.append(p)
		_choose(p)
	elif p.u >= p.way.long:
		p.join = -_between(p)
		p.u = minf(p.u - p.way.long, p.next.long)
		p.way.on.erase(p)
		p.way = p.next
		p.back = p.next_back
		p.way.on.append(p)
		_choose(p)
		if not rides and _rng.randf() < 0.3:
			p.aim = _rng.randf_range(0.2, 0.95)


## The ways end somewhere. Who gets there unseen goes on from another place, where nobody looks either.
func _elsewhere(p: Person) -> bool:
	if _in_sight(p.place):
		return false
	var old := p.way
	p.way.on.erase(p)
	for tries in 6:
		_go(p, _long_ways[int(p.does == RIDE)], _metres[int(p.does == RIDE)])
		if not _in_sight(p.place):
			p.join = Vector3.ZERO
			return true
		p.way.on.erase(p)
	p.way = old
	p.back = p.next_back
	p.u = 0.0
	p.join = Vector3.ZERO
	p.way.on.append(p)
	_choose(p)
	p.place = _target(p, 0.0)
	return true


func _in_sight(at: Vector3) -> bool:
	var eye := get_viewport().get_camera_3d()
	var d := eye.global_position.distance_to(at)
	return d < 40.0 or d < FAR and eye.is_position_in_frustum(at + Vector3.UP)


func _may_cross(p: Person, q: Way) -> bool:
	var things := StreetThings.instance
	var pace := maxf(_pace(p), 1.0) if p.does == RIDE or p.bike != null else 1.25 * p.usual
	var need := q.long / pace
	if q.cross >= 0 and things != null and q.cross * 8 + 7 < things.walks.size():
		var w := things.walks
		var second := things.turn.y if w[q.cross * 8 + 7] == things.turn.x else things.clock
		var green := w[q.cross * 8 + 6]
		var since := fposmod(second - w[q.cross * 8 + 5], things.cycle)
		if since > green or since < 0.4:
			return false
		return green - since > minf(need * 0.75, green * 0.6)
	var middle := q.at[q.at.size() / 2]
	for c: Array in _cars:
		var to: Vector3 = middle - c[0]
		to.y = 0.0
		var v: Vector3 = c[1]
		var along := to.dot(v.normalized())
		if along > -3.0 and along < v.length() * (need + 1.5) and (to - v.normalized() * along).length() < q.long * 0.5 + 1.5:
			return false
	if _danger_goes.length() > 1.5:
		var to := middle - _danger
		var along := to.dot(_danger_goes.normalized())
		if along > -3.0 and along < _danger_goes.length() * (need + 2.0) and (to - _danger_goes.normalized() * along).length() < q.long * 0.5 + 3.0:
			return false
	return true


## Gets out of the way of the player's car. True while they do nothing else.
func _mind_the_car(p: Person, dt: float) -> bool:
	var to := Vector2(p.place.x - _danger.x, p.place.z - _danger.z)
	var v := Vector2(_danger_goes.x, _danger_goes.z)
	var fast := v.length()
	if absf(p.place.y - _danger.y) < 3.0 and fast > 1.0:
		var way := v / fast
		var along := to.dot(way)
		var off := to.dot(Vector2(-way.y, way.x))
		if along > -2.5 and along < 3.0 + fast * 1.3 and absf(off) < 1.75:
			if p.flee <= 0.0:
				jumped += 1
			p.flee = 0.45
			p.flee_to = Vector2(-way.y, way.x) * (1.0 if off >= 0.0 else -1.0)
			# However late it is, the car never goes through them.
			if along < 2.9 and absf(off) < 1.3:
				p.place.x += p.flee_to.x * (1.3 - absf(off))
				p.place.z += p.flee_to.y * (1.3 - absf(off))
	if p.flee <= 0.0:
		return false
	p.flee -= dt
	var run := 3.3
	p.place.x += p.flee_to.x * run * dt
	p.place.z += p.flee_to.y * run * dt
	p.facing += clampf(angle_difference(p.facing, atan2(p.flee_to.x, p.flee_to.y)), -dt * 9.0, dt * 9.0)
	if p.bike == null:
		_play(p, "walk_fast", 2.0)
	if p.flee <= 0.0:
		p.speed = 0.0
		if p.does == STAND or p.does == SIT:
			p.facing = atan2(-p.flee_to.x, -p.flee_to.y)          # looks after it
			_stand(p)
			p.does = STAND
			p.wait = 20.0
		elif p.does == WAIT:
			_stand(p)
			p.wait = 1.5
		elif p.bike == null:
			_play(p, _walk_clip(p))
		return false
	return true
