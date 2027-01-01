extends Node
## Is the CAT solid, does it stand on the ground, and does the switch bring it in and take it away?
##   godot --headless --path . --fixed-fps 120 -- --track=vrsic --cat-test
## The car is thrown at each leg, at the chest and at the tail end from all round and must not come out on the other side.
const RUN := 14.0
const SPEEDS := [12.0, 35.0]

var main: Node
var _car: Car
var _bad := 0


func _ready() -> void:
	_run.call_deferred()


func _say(ok: bool, what: String) -> void:
	_bad += int(not ok)
	print("  %s %s" % ["ok  " if ok else "FAIL", what])


func _run() -> void:
	_car = main.car
	main.controls.scripted = true
	var was := bool(Save.settings.get("cat", false))
	main._args.erase("cat")
	_say(Save.DEFAULTS["cat"] == true, "it is there for whoever has not switched it off")
	for on: bool in [true, false, true]:
		Save.settings["cat"] = on
		Cat.follow(main)
		await get_tree().process_frame
		await get_tree().process_frame
		_say((Cat.here != null) == on and main.world.get_node_or_null("Cat") != null == on, "the switch %s it" % ["takes away", "brings in"][int(on)])
	Save.settings["cat"] = was
	var cat := Cat.here
	var t: TrackData = main.track_world.track if main.track_world != null else null
	_stroll(cat, t)
	cat.stand(main, Cat.place_on(main))
	cat.stay = true
	for n in 10:
		await get_tree().physics_frame
	var place := cat.walk.place()
	if t != null:
		var deep := 0.0
		for k in 4:
			var p := cat.walk.paws[k]
			deep = maxf(deep, absf(p.y - t.near.height_at(p.x, p.z)))
		_say(deep < 0.06, "its paws are on the ground to %.0f cm" % (deep * 100.0))
		var i := t.nearest_index(place.origin)
		var off := Vector2(t.points[i].x - place.origin.x, t.points[i].z - place.origin.z).length() - t.width_at(i) * 0.5
		_say(off > 5.0, "it stands %.1f m beside the road" % off)
	var marks := {"left front leg": Cat.PAWS[1], "right front leg": Cat.PAWS[0], "right hind leg": Cat.PAWS[2], "left hind leg": Cat.PAWS[3]}
	var solid := 0
	var tried := 0
	for mark: String in marks:
		for turn in 8:
			for speed: float in SPEEDS:
				var to := place * ((marks[mark] as Vector3) * Cat.SCALE)
				var way := place.basis * Vector3.FORWARD.rotated(Vector3.UP, TAU * turn / 8.0)
				var from := to - way * RUN
				if t != null:
					from.y = t.near.height_at(from.x, from.z)
					if absf(from.y - to.y) > 1.2:
						continue
				tried += 1
				_car.reset_to(Transform3D(Basis.looking_at(way, Vector3.UP), from + Vector3.UP * 0.45))
				main.controls.throttle = 0.0
				for n in 24:
					_car.linear_velocity = Vector3(0.0, _car.linear_velocity.y, 0.0)
					await get_tree().physics_frame
				_car.linear_velocity = way * speed
				main.controls.throttle = 0.6
				var through := false
				var hit := 99.0
				for n in int(120.0 * (RUN / speed + 0.8)):
					await get_tree().physics_frame
					var d := _car.global_position - to
					hit = minf(hit, _car.linear_velocity.dot(way) / speed)
					# Past it, and still in line with it: it went through.
					if d.dot(way) > 1.0 and absf(d.dot(way.cross(Vector3.UP))) < 0.4 and d.y < 2.5:
						through = true
				if through and hit > 0.5:
					_say(false, "%s at %.0f km/h from %d degrees: drove through" % [mark, speed * 3.6, turn * 45])
				else:
					solid += 1
	_say(solid == tried and tried > 0, "it stopped or turned away the car %d of %d times" % [solid, tried])
	await _sitting(cat, t)
	await _in_its_way(cat, t)
	print("CAT TEST %d wrong" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)


## Hours of walking, worked out in one go: does all of it stay on free ground and off the road, do the paws that carry it
## stay where they are, and do the legs reach them?
func _stroll(cat: Cat, t: TrackData) -> void:
	var f := FileAccess.open("res://data/cat/cat.bin", FileAccess.READ)
	var head: Dictionary = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	var joints := PackedVector3Array()
	for j: Array in head["joints"]:
		joints.append(Vector3(j[0], j[1], j[2]))
	var bones: Array[Transform3D] = []
	bones.resize(Cat.BONES)
	var w := cat.walk
	var put := w.at
	if t != null:
		var pl := Cat.place_on(main)
		var fr := t.frame_at(float(pl["at"]))
		var o := fr.origin + fr.basis.x * float(pl["side"])
		put = Vector2(o.x, o.z)
	w.rest = 0.0
	print("  places to go: %d, moved %.1f m from where it was put" % [w._spots.size(), w.at.distance_to(put)])
	w.may = true
	var was: Array[Vector3] = w.paws.duplicate()
	var out := 0
	var slid := 0.0
	var near := 99.0
	var longest := 0.0
	var fewest := 4
	var still := 0.0
	var moved := 0.0
	var bent := 0.0
	var times: PackedInt32Array = []
	var worst := ""
	var deep := 0.0
	const DT := 1.0 / 60.0
	for n in 60 * 60 * 40:
		var air: Array = w.air.duplicate()
		var t0 := Time.get_ticks_usec()
		w.step(DT, false)
		times.append(Time.get_ticks_usec() - t0)
		var down := 0
		for k in 4:
			if air[k] < 0.0 and w.air[k] < 0.0:
				slid = maxf(slid, was[k].distance_to(w.paws[k]))
			down += int(w.air[k] < 0.0)
			was[k] = w.paws[k]
		fewest = mini(fewest, down)
		moved += w.speed * DT
		still += DT if w.speed == 0.0 else 0.0
		if n % 6 == 0:
			if not w.fits(w.at, w.yaw):
				out += 1
			if t != null:
				var i := t.nearest_index(Vector3(w.at.x, w.high, w.at.y))
				for z: float in CatWalk.LONG:
					var p := w.at - CatWalk.ahead(w.yaw) * z
					near = minf(near, Vector2(t.points[i].x - p.x, t.points[i].z - p.y).length() - t.width_at(i) * 0.5)
				for k in 4:
					deep = maxf(deep, t.near.height_at(w.paws[k].x, w.paws[k].z) - w.paws[k].y)
			for k in 18:
				bones[k] = Transform3D(Basis(Vector3.RIGHT, w.slope * 0.9), Vector3(0, -1.15 * w.going, 0)) 
			if w.down > 0.0:
				continue               # the trunk of a sitting one is not worked out here
			w.bend(bones, joints)
			for k in range(18, 34):
				var long := absf((bones[k].basis * Vector3.UP).length() - 1.0)
				if long > longest:
					longest = long
					worst = "bone %d, speed %.2f, turning %.2f, slope %.2f, in the air %s" % [k, w.speed, w.spin, w.slope, w.air]
			for k in 4:          # how far each part of a leg is turned against the one above it
				for j in 3:
					bent = maxf(bent, bones[18 + k * 4 + j].basis.orthonormalized().get_rotation_quaternion().angle_to(bones[19 + k * 4 + j].basis.orthonormalized().get_rotation_quaternion()))
	times.sort()
	print("  walked %.0f m on %d strolls in 40 minutes, stood for %.0f %%; working a frame out takes %.2f ms, one in a thousand %.2f ms" % [moved, w.strolls, still / 24.0, times[times.size() / 2] / 1000.0, times[times.size() * 999 / 1000] / 1000.0])
	_say(w.strolls > 20, "it sets off again and again")
	_say(out == 0, "nose to tail it stays on free ground (%d moments not)" % out)
	_say(near > 3.0, "it never comes nearer to the road than %.1f m" % near)
	_say(slid < 0.001, "a paw that carries stays put to %.1f mm" % (slid * 1000.0))
	_say(fewest >= 2, "at least %d paws are on the ground" % fewest)
	_say(deep < 0.02, "no paw goes into the ground (%.0f cm)" % (deep * 100.0))
	print("  most stretched: " + worst)
	_say(longest < 0.15, "the legs reach: stretched by %.0f %% at most, joints turn by up to %.0f degrees" % [longest * 100.0, rad_to_deg(bent)])


## It sits down, and the car is thrown at its rump.
func _sitting(cat: Cat, t: TrackData) -> void:
	_car.reset_to(Transform3D(Basis.IDENTITY, cat.walk.place() * Vector3(0, 1, 60)))
	cat.stand(main, Cat.place_on(main))
	cat.walk.sits = true
	cat.walk.rest = 1e9
	for n in 120 * 9:
		_car.linear_velocity = Vector3.ZERO
		await get_tree().physics_frame
	_say(cat.walk.down == 1.0, "it sits")
	var place := cat.walk.place()
	var to := place * Vector3(0, 0, 1.2)
	var solid := 0
	var tried := 0
	for turn in 8:
		for speed: float in SPEEDS:
			var way := place.basis * Vector3.FORWARD.rotated(Vector3.UP, TAU * turn / 8.0)
			var from := to - way * RUN
			if t != null:
				from.y = t.near.height_at(from.x, from.z)
				if absf(from.y - to.y) > 1.2:
					continue
			tried += 1
			_car.reset_to(Transform3D(Basis.looking_at(way, Vector3.UP), from + Vector3.UP * 0.45))
			for n in 24:
				_car.linear_velocity = Vector3(0.0, _car.linear_velocity.y, 0.0)
				await get_tree().physics_frame
			_car.linear_velocity = way * speed
			var through := false
			for n in int(120.0 * (RUN / speed + 0.8)):
				await get_tree().physics_frame
				var d := _car.global_position - to
				if d.dot(way) > 1.0 and absf(d.dot(way.cross(Vector3.UP))) < 0.4 and d.y < 1.5:
					through = true
			solid += int(not through)
	_say(solid == tried and tried > 0, "sitting, it stopped or turned away the car %d of %d times" % [solid, tried])


## The car stands in its way: it must stop, look, and not push it.
func _in_its_way(cat: Cat, _t: TrackData) -> void:
	_car.reset_to(Transform3D(Basis.IDENTITY, cat.walk.place() * Vector3(0, 1, 60)))
	cat.stand(main, Cat.place_on(main))
	cat.stay = false
	cat.walk.rest = 0.0
	main.controls.throttle = 0.0
	var n := 0
	while cat.walk.speed < 0.9 and n < 120 * 60:
		_car.linear_velocity = Vector3.ZERO
		await get_tree().physics_frame
		n += 1
	_say(cat.walk.speed >= 0.9, "it walks in the game too (after %.0f s)" % (n / 120.0))
	var from := cat.walk.at
	var ahead := cat.walk.place() * Vector3(0, 0, -10.0)
	ahead.y = cat.walk.land.call(ahead.x, ahead.z) + 0.5
	_car.reset_to(Transform3D(cat.walk.place().basis, ahead))
	var was := Vector3.ZERO
	for k in 120 * 15:
		if k < 90:
			_car.linear_velocity = Vector3(0, _car.linear_velocity.y, 0)
		if k == 90:
			was = _car.global_position
		main.controls.handbrake = true
		await get_tree().physics_frame
	main.controls.handbrake = false
	_say(cat.walk.speed == 0.0 and was.distance_to(_car.global_position) < 1.0, "a car 10 m before it: it stops after %.1f m, and the car has moved by %.2f m" % [from.distance_to(cat.walk.at), was.distance_to(_car.global_position)])
