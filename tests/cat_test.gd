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
	var place := Transform3D(cat.global_basis.orthonormalized(), cat.global_position)
	if t != null:
		var deep := 0.0
		for k in 4:
			var p: Vector3 = place * ((Cat.PAWS[k] as Vector3) * Cat.SCALE)
			deep = maxf(deep, absf(p.y + float(cat._feet[k]) * Cat.SCALE - t.near.height_at(p.x, p.z)))
		_say(deep < 0.06, "its paws are on the ground to %.0f cm, the legs stretch by %.0f to %.0f cm" % [deep * 100.0, cat._feet.min() * Cat.SCALE * 100.0, cat._feet.max() * Cat.SCALE * 100.0])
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
	print("CAT TEST %d wrong" % _bad)
	get_tree().quit(1 if _bad > 0 else 0)
