extends Node
## Parks the car in the oncoming lane and checks that the traffic goes round it instead of
## driving into it, then blocks the whole road and checks that the traffic stops. Also that both lanes
## are clear of walls, rails, trees and signs all the way, and that cars can meet on every metre of the road:
##   godot --headless --path . --fixed-fps 120 -- --traffic-test --traffic-near

var main: Node
var _failures := 0


## The straightest place within 700 m of a distance, on a winding road; the distance itself elsewhere.
func _even(t: TrackData, d: float) -> float:
	if not t.stacked:
		return d
	var best := d
	var least := INF
	for at in range(int(d) - 700, int(d) + 700, 10):
		var turn := 0.0
		for i in range(t.index_at(at - 40.0), t.index_at(at + 120.0)):
			turn += t.curvature[i]
			if t.is_bridge(i):
				turn += 1.0
		if turn < least:
			least = turn
			best = at
	return best


## Puts the player beside the road, out of the way. On a mountainside it is held there.
func _wait_beside(t: TrackData, d: float, off: float) -> void:
	var car: Car = main.car
	var xf := t.frame_at(d, 0.0)
	main.track_world.streamer.prime(xf.origin)
	car.reset_to(Transform3D(xf.basis, xf.origin + xf.basis.x * off + Vector3.UP * 0.5))
	car.freeze = t.stacked


## Where a car stands that drives in a lane, as Traffic puts it.
static func _pose(t: TrackData, i: int, dir: float, lat: float) -> Transform3D:
	var along := t.tangent(i)
	var right := Vector3(along.x, 0, along.z).normalized().cross(Vector3.UP)
	return Transform3D(Basis.looking_at(along * dir, Vector3.UP).rotated(along, -t.bank[i]), t.points[i] + right * lat + Vector3.UP * (lat * tan(t.bank[i])))


## Whether two car bodies overlap, seen from above.
static func _overlap(a: Transform3D, b: Transform3D, size: Vector3) -> bool:
	if absf(a.origin.y - b.origin.y) > 1.5:
		return false
	var off := Vector2(b.origin.x - a.origin.x, b.origin.z - a.origin.z)
	for axis: Vector3 in [a.basis.x, a.basis.z, b.basis.x, b.basis.z]:
		var n := Vector2(axis.x, axis.z).normalized()
		var reach := 0.0
		for q: Transform3D in [a, b]:
			reach += absf(Vector2(q.basis.x.x, q.basis.x.z).dot(n)) * size.x * 0.5 + absf(Vector2(q.basis.z.x, q.basis.z.z).dot(n)) * size.z * 0.5
		if absf(off.dot(n)) > reach:
			return false
	return true


func _whole_road(t: TrackData, traffic: Traffic) -> void:
	var space: PhysicsDirectSpaceState3D = main.car.get_world_3d().direct_space_state
	var size := Vector3.ZERO
	for kind: Dictionary in KnockableCar.variants(traffic.lane_share <= 0.0):
		size = size.max((kind["def"] as CarDefinition).collision_size)
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 0.9, size.z)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 1
	q.exclude = [main.car.get_rid()]
	var struck := {}
	var tight: Array = []
	var beside := 0          # the same look a little further out, which has to find what stands there
	for i in range(t.index_at(40.0), t.index_at((t.count() - 1) * t.spacing - 40.0)):
		if i % t.steps(300.0) == 0 or i == t.index_at(40.0):
			main.track_world.streamer.prime(t.points[i])
			await get_tree().physics_frame
			await get_tree().physics_frame
		var lane := traffic.lane_at(i)
		var one := _pose(t, i, 1.0, lane)
		var two := _pose(t, i, -1.0, -lane)
		if _overlap(one, two, size):
			tight.append(i * t.spacing)
		for xf: Transform3D in [one, two]:
			q.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * 0.85)
			for hit: Dictionary in space.intersect_shape(q, 8):
				var who: Object = hit["collider"]
				if who is StaticBody3D and (who as StaticBody3D).collision_layer & Breakables.GROUND == 0:
					struck["%d m %s" % [i * t.spacing, "own lane" if xf == one else "other lane"]] = str((who as Node).get_path()).right(40)
		for side: float in [-1.0, 1.0]:
			var out := _pose(t, i, side, side * (t.width_at(i) * 0.5 + t.shoulder + t.verge - 0.5))
			q.transform = Transform3D(out.basis, out.origin + out.basis.y * 0.85)
			for hit: Dictionary in space.intersect_shape(q, 8):
				if hit["collider"] is StaticBody3D and (hit["collider"] as StaticBody3D).collision_layer & Breakables.GROUND == 0:
					beside += 1
					break
	_say(beside > 10, "a look just beside the road does find rails, walls or trees", "at %d places" % beside)
	_say(struck.is_empty(), "both lanes are clear of walls, rails, trees and houses all the way", "%d places%s" % [struck.size(), "" if struck.is_empty() else ": " + str(struck).left(400)])
	_say(tight.is_empty(), "two cars can meet on every metre of the road", "bodies %.2f m wide touch at %d places %s" % [size.x, tight.size(), str(tight).left(200)])


## Cars that drive by themselves for a while where the road is at its most twisting.
func _meetings(t: TrackData, traffic: Traffic) -> void:
	var most := 0.0
	var at := 2600.0
	for d in range(1500, int(t.length) - 1500, 100):
		var turn := 0.0
		for i in range(t.index_at(d - 150.0), t.index_at(d + 150.0)):
			turn += t.curvature[i]
		if turn > most:
			most = turn
			at = d
	_wait_beside(t, at, 9.0)
	traffic.reset()
	var met := {}
	var touching := {}
	var crashed := false
	var least := INF
	for tick in 120 * 60:
		await get_tree().physics_frame
		for a in traffic.drivers:
			crashed = crashed or (a.active and a.car.crashed)
			for b in traffic.drivers:
				if a.dir > 0 or b == a or not a.active or not b.active or not a.car.visible or not b.car.visible:
					continue
				if absf(a.d - b.d) < 30.0 and b.dir > 0:
					met[[a.slot, b.slot, int(a.d / 200.0)]] = true
				if absf(a.d - b.d) < 8.0:
					least = minf(least, a.car.global_position.distance_to(b.car.global_position))
					if _overlap(a.car.global_transform, b.car.global_transform, a.car.def.collision_size.max(b.car.def.collision_size)):
						touching[int(a.d)] = true
	_say(met.size() > 0 and touching.is_empty() and not crashed, "cars meeting where the road twists most, at %.0f m" % at, "%d meetings in 60 s, middles %.1f m apart at least, bodies overlap at %s, crash=%s" % [met.size(), least, touching.keys(), crashed])


## The player goes 15 km along the road, held in the air beside it: cars are left behind and come back further on all the
## time, and none may ever be inside another.
func _long_way(t: TrackData, traffic: Traffic) -> void:
	const SPEED := 32.0
	var car: Car = main.car
	var from := 700.0
	var to := minf(from + 15000.0, t.length - 700.0)
	car.freeze = true
	var place := func(d: float) -> Transform3D:
		var xf := t.frame_at(d, 0.0)
		return Transform3D(xf.basis, xf.origin + xf.basis.x * 20.0 + Vector3.UP * 25.0)
	car.global_transform = place.call(from)
	traffic.reset()
	var near_first := traffic._near_first
	traffic._near_first = false
	var together := {}          # pair -> for how many steps in a row
	var reports: PackedStringArray = []
	var back := 0               # how often a car was put back on the road
	var was := {}
	for tick in int((to - from) / SPEED * 120.0):
		car.global_transform = place.call(from + SPEED * tick / 120.0)
		await get_tree().physics_frame
		var out: Array = traffic.drivers.filter(func(dr: Traffic.Driver) -> bool: return dr.active and dr.car.visible)
		for dr: Traffic.Driver in out:
			if absf(dr.d - float(was.get(dr, dr.d))) > 50.0:
				back += 1
			was[dr] = dr.d
		for i in out.size():
			for j in i:
				var a: Traffic.Driver = out[i]
				var b: Traffic.Driver = out[j]
				var pair := [a, b]
				if absf(a.d - b.d) < 12.0 and Traffic._touch(a.car.global_position, -a.car.global_basis.z, a.car.def.collision_size, b.car.global_transform, Vector3.ZERO, b.car.def.collision_size, -0.02):
					if not together.has(pair):
						reports.append("%s and %s going %s at %d m" % [a.kind["name"], b.kind["name"], "the same way" if a.dir == b.dir else "opposite ways", a.d])
					together[pair] = true
				else:
					together.erase(pair)
	traffic._near_first = near_first
	car.freeze = false
	_say(back > 10 and reports.is_empty(), "no car is ever inside another on a long drive", "%.1f km, %d times put back on the road, %d times one in another%s" % [(to - from) / 1000.0, back, reports.size(), "" if reports.is_empty() else ": " + "; ".join(reports.slice(0, 6))])


## The player stands in every hairpin, in its middle and at one of its ends, in either lane. Whoever comes,
## from either side, goes round where there is room and stops short where there is not, but touches nobody.
## `--hairpin=5176,1301` tries only those places and nothing else, `--hairpin=all` only the hairpins.
func _hairpins(t: TrackData, traffic: Traffic) -> void:
	var only := PackedFloat64Array()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hairpin=") and not a.ends_with("=all"):
			only = a.get_slice("=", 1).split_floats(",")
	var places: Array = []          # [metres, lane]
	var i := 0
	var found := 0
	while i < t.count():
		var j := i
		while j + 1 < t.count() and Walls.inside_of(t, i) != 0.0 and Walls.inside_of(t, j + 1) == Walls.inside_of(t, i):
			j += 1
		if j > i and absf(t.tangent(i).signed_angle_to(t.tangent(j), Vector3.UP)) > 1.6 and i * t.spacing > 200.0 and j * t.spacing < (t.count() - 1) * t.spacing - 200.0:
			# Its middle in one lane and one of its ends in the other, by turns.
			var lane := 1.0 if found % 2 == 0 else -1.0
			places.append([lerpf(i, j, 0.5) * t.spacing, lane])
			places.append([lerpf(i, j, 0.0 if found % 4 < 2 else 1.0) * t.spacing, -lane])
			found += 1
		i = j + 1
	# Where it went wrong before.
	places.append_array([[1301.0, -1.0], [3302.0, -1.0], [5176.0, -1.0], [7603.0, -1.0], [5087.0, 1.0], [9795.0, 1.0]])
	if not only.is_empty():
		places = []
		for d in only:
			places.append_array([[d, 1.0], [d, -1.0]])
	var car: Car = main.car
	var bad := PackedStringArray()
	var came := 0
	var went := 0
	var stopped := 0
	var near_first := traffic._near_first
	traffic._near_first = true
	for place: Array in places:
		var at := t.index_at(place[0])
		var xf := _pose(t, at, 1.0, traffic.lane_at(at) * float(place[1]))
		main.track_world.streamer.prime(xf.origin)
		car.freeze = false
		# The cars of the place before are taken off the road first, or the player may be put down inside one.
		traffic.set_enabled(false)
		await get_tree().physics_frame
		await get_tree().physics_frame
		car.reset_to(Transform3D(xf.basis, xf.origin + Vector3.UP * 0.5))
		traffic.reset()
		traffic.set_enabled(true)
		# Some come from in front and one from behind, close enough to arrive soon.
		for tick in 120 * 2:
			await get_tree().physics_frame
			if tick == 1:
				for dr in traffic.drivers:
					if dr.dir > 0 and dr.active and dr.slot == 1:
						dr.d = place[0] - 70.0
						dr.lat = traffic.lane_at(t.index_at(dr.d))
		car.linear_velocity = Vector3.ZERO
		var from := car.global_position
		var wrong := ""
		var side := {}
		for dr in traffic.drivers:
			if dr.active and absf(dr.d - float(place[0])) < 200.0:
				side[dr] = signf(dr.d - float(place[0]))
		var waits := 0
		var trail := {}          # where each car was lately, to tell why something went wrong
		for tick in 120 * 15:
			await get_tree().physics_frame
			for dr in traffic.drivers:
				if tick % 24 == 0 and dr.active:
					var been: PackedStringArray = trail.get(dr, PackedStringArray())
					been.append("%.1f:%.2f/%.1f" % [dr.d, dr.lat, dr.speed])
					trail[dr] = been.slice(-15)
			if not only.is_empty() and tick % 30 == 0:
				var line := "%5.2f s player %s, tilt %.2f, moved %.2f m" % [tick / 120.0, str(t.nearest_index(car.global_position) * t.spacing), car.global_basis.y.y, car.global_position.distance_to(from)]
				for dr in traffic.drivers:
					if dr.active and absf(dr.d - float(place[0])) < 60.0:
						line += " | %s%d d %+.1f lat %.1f v %.1f%s" % ["<" if dr.dir < 0 else ">", dr.slot, dr.d - float(place[0]), dr.lat, dr.speed, " CRASHED" if dr.car.crashed else ""]
				print(line)
			for dr in traffic.drivers:
				if wrong == "" and dr.active and dr.car.visible:
					if dr.car.crashed:
						wrong = "%d m %s lane: crash, %.1f m from the player" % [int(place[0]), "own" if place[1] > 0.0 else "other", dr.car.global_position.distance_to(car.global_position)]
						wrong += ", at %.1f m going %s, %.2f m to the right of the middle, %.1f m/s, blown %.2f m, slide %.2f" % [dr.d, "back" if dr.dir < 0 else "ahead", dr.lat, dr.speed, dr.blown, dr.slide]
						wrong += ", metres:side/speed every 0.2 s " + " ".join(trail.get(dr, PackedStringArray()))
						for body in dr.car.get_colliding_bodies():
							wrong += ", touching %s of %s" % [body.name, body.get_parent().name]
						for q in traffic.drivers:
							if q != dr and q.active and q.car.global_position.distance_to(dr.car.global_position) < 9.0:
								wrong += ", a %s %.1f m from a %s going the %s way, which was at %s" % [dr.kind["name"], q.car.global_position.distance_to(dr.car.global_position), q.kind["name"],
										"same" if q.dir == dr.dir else "other", " ".join(trail.get(q, PackedStringArray()))]
					elif dr.car.global_position.distance_to(car.global_position) < 6.0 and _overlap(dr.car.global_transform, car.global_transform, dr.car.def.collision_size.min(car.def.collision_size)):
						wrong = "%d m %s lane: bodies overlap" % [int(place[0]), "own" if place[1] > 0.0 else "other"]
						wrong += ", at %.1f m going %s, %.2f m to the right of the middle, %.1f m/s, blown %.2f m, slide %.2f, %s, %.1f m long, live %s; the player %.2f m to the right" % [dr.d, "back" if dr.dir < 0 else "ahead", dr.lat, dr.speed, dr.blown, dr.slide, dr.car.visual.style, dr.car.def.collision_size.z, dr.car.live, traffic._road_coords(car.global_position, at)[1]]
						wrong += ", metres:side/speed every 0.2 s " + " ".join(trail.get(dr, PackedStringArray()))
		for dr: Traffic.Driver in side:
			came += 1
			if absf(dr.d - float(place[0])) < 300.0 and signf(dr.d - float(place[0])) == side[dr]:
				waits += 1
			else:
				went += 1
		stopped += waits
		if car.global_position.distance_to(from) > 1.0 and wrong == "":
			wrong = "%d m: the player was pushed %.1f m" % [int(place[0]), car.global_position.distance_to(from)]
		if wrong != "":
			bad.append(wrong)
			print("    ", wrong)
	traffic._near_first = near_first
	_say(bad.is_empty() and came > places.size() and went > 0, "nobody touches a player standing in a hairpin", "%d places in %d hairpins, %d cars came, %d went round, %d waited%s" % [places.size(), found, came, went, stopped,
			"" if bad.is_empty() else "; " + ", ".join(bad)])


## Back to road just where another car is driving past or stands wrecked: nobody may be thrown over.
func _put_back(t: TrackData, traffic: Traffic) -> void:
	var car: Car = main.car
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var times := 0
	var least := 1.0
	var spin := 0.0
	for r in 48:
		var d := lerpf(900.0, t.finish_dist - 900.0, r / 47.0)
		var xf := t.frame_at(d, 0.0)
		main.track_world.streamer.prime(xf.origin)
		traffic.reset()
		car.freeze = true
		car.global_transform = Transform3D(xf.basis, xf.origin + xf.basis.x * 22.0 + Vector3.UP * 6.0)
		for tick in 60:
			await get_tree().physics_frame
		var to: Transform3D = main.track_world.road_transform_near(car.global_position)
		var there := t.nearest_index(to.origin) * t.spacing
		var other: Traffic.Driver = null
		for dr in traffic.drivers:
			if dr.active and not dr.car.crashed:
				other = dr
				break
		if other == null:
			continue
		other.d = there + rng.randf_range(-3.5, 3.5)
		for tick in 2:
			await get_tree().physics_frame
		if r % 3 == 2:
			other.car.crashed = true         # a wreck in the way, a little further in
			other.car.global_position = other.car.global_position.lerp(to.origin, 0.3)
		car.freeze = false
		var press := InputEventAction.new()
		press.action = "reset_to_road"
		press.pressed = true
		main._unhandled_input(press)
		times += 1
		for tick in 120:
			await get_tree().physics_frame
			least = minf(least, car.global_basis.y.y)
			spin = maxf(spin, car.angular_velocity.length())
	_say(times > 40 and least > 0.93 and spin < 1.5, "put back on the road where another car is", "%d times, least upright %.2f, fastest turn %.1f rad/s" % [times, least, spin])


## Knocks every kind of vehicle askew as it drives by, on level road, on slopes and in bends, and looks at its wheels
## once it has come to rest: none is in the road, and at least two stand on it. `--sink` tries only this.
func _after_a_knock(t: TrackData, traffic: Traffic) -> void:
	var car: Car = main.car
	var space := car.get_world_3d().direct_space_state
	var seen := {}
	var deepest := 0.0
	var deepest_at := ""
	var highest := 0.0
	var highest_at := ""
	var jump := 0.0             # the fastest any of them went up after the knock
	var jump_at := ""
	var rested := 0
	var over := 0
	var before := traffic.amount
	traffic.set_amount(traffic.amounts.size() - 1)
	for r in 16:
		var d := lerpf(900.0, t.finish_dist - 2600.0, r / 15.0)
		_wait_beside(t, d, 9.0)
		car.freeze = true
		traffic.reset()
		await get_tree().physics_frame
		for dr in traffic.drivers:
			if not dr.active:
				continue
			for other in traffic.drivers:         # one at a time: the others are far up the road
				if other != dr and other.car.crashed:
					other.car.restore(other.car.global_transform)
				other.d = d + 1500.0 + 60.0 * traffic.drivers.find(other)
			dr.d = d - dr.dir * 6.0
			dr.lat = dr.dir * traffic.lane_at(t.index_at(dr.d))
			dr.speed = 6.0
			dr.car.restore(dr.car.global_transform)
			for tick in 40:
				await get_tree().physics_frame
			if not dr.car.live or dr.car.crashed:
				continue
			var side := -1.0 if (r + dr.slot) % 2 == 0 else 1.0
			dr.car.linear_velocity += dr.car.global_basis.x * side * 2.5
			dr.car.angular_velocity.y = side * 2.0
			var what := "%s at %d m" % [dr.kind["name"], dr.d]
			for tick in 120 * 4:
				await get_tree().physics_frame
				if dr.car.linear_velocity.y > jump:
					jump = dr.car.linear_velocity.y
					jump_at = what
			if not dr.car.crashed:
				continue
			if dr.car.global_basis.y.y < 0.85:
				over += 1
				continue
			rested += 1
			seen[dr.kind["name"]] = true
			for a in OS.get_cmdline_user_args():         # --sink-shots=<path>: a picture of each
				if a.begins_with("--sink-shots="):
					var cam := Camera3D.new()
					main.add_child(cam)
					cam.global_position = dr.car.global_position + dr.car.global_basis.x * 4.6 - dr.car.global_basis.z * 1.5 + Vector3.UP * 1.3
					cam.look_at(dr.car.global_position + Vector3.UP * 0.5, Vector3.UP)
					cam.make_current()
					for tick in 12:
						await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s_%s.png" % [a.get_slice("=", 1), what.replace(" ", "_")])
					cam.queue_free()
			var gaps: Array[float] = []
			for k in 4:
				var hub: Vector3 = (dr.car.visual.wheel_nodes[k] as Node3D).global_position
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(hub + Vector3.UP * 0.6, hub + Vector3.DOWN * 1.5, Breakables.GROUND))
				if hit.is_empty():
					continue
				var gap := (hub - (hit["position"] as Vector3)).dot(hit["normal"]) - dr.car.def.wheel_radius
				gaps.append(gap)
				if gap < deepest:
					deepest = gap
					deepest_at = what
			# In a hairpin the road is twisted, and a stiff car stands on two wheels there, or on the bulge between them. The second lowest tells.
			gaps.sort()
			if gaps.size() == 4 and gaps[1] > highest:
				highest = gaps[1]
				highest_at = what
	traffic.set_amount(before)
	car.freeze = false
	_say(rested > 20 and deepest > -0.05 and highest < 0.1, "after a knock the wheels stand on the road", "%d of %d kinds, %d at rest, %d over; deepest wheel %.3f m in the road (%s), second lowest wheel at most %.3f m above it (%s), fastest up %.2f m/s (%s)" % [
			seen.size(), KnockableCar.variants(traffic.lane_share <= 0.0).reduce(func(a: Dictionary, k: Dictionary) -> Dictionary: a[k["name"]] = 1; return a, {}).size(), rested, over, -deepest, deepest_at, highest, highest_at, jump, jump_at])


## What busy traffic takes of the processor in one step, with the player going along the road at 30 m/s.
func _cost(t: TrackData, traffic: Traffic) -> void:
	traffic.amount = 2
	traffic.reset()
	traffic.set_physics_process(false)
	main.car.freeze = true
	var all := 0
	var most := 0
	var steps := 120 * 200
	for tick in steps:
		main.car.global_transform = t.frame_at(700.0 + tick * 0.25, 1.0)
		await get_tree().physics_frame
		var from := Time.get_ticks_usec()
		traffic._physics_process(1.0 / 120.0)
		var took := Time.get_ticks_usec() - from
		all += took
		if tick > 10:
			most = maxi(most, took)
	print("TRAFFIC COST: %.3f ms a step on average, %.2f ms at most, %d cars" % [all / 1000.0 / steps, most / 1000.0, traffic.drivers.size()])


func _say(ok: bool, what: String, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var car: Car = main.car
	var c: CarInput = main.controls
	var t: TrackData = main.track_world.track
	var traffic: Traffic = main.traffic
	if traffic == null:
		print("TRAFFIC TEST NOT RUN: this track has no traffic")
		get_tree().quit(2)
		return
	if OS.get_cmdline_user_args().has("--cost"):
		await _cost(t, traffic)
		get_tree().quit()
		return
	if traffic is LaneTraffic:        # a track with its own lanes has checks of its own
		var own: Node = load("res://tests/lane_traffic_test.gd").new()
		own.main = main
		main.add_child(own)
		return
	var def: CarDefinition = KnockableCar.named("saloon")["def"]
	c.scripted = true
	c.handbrake = true
	for a in OS.get_cmdline_user_args():
		if a == "--sink":
			await _after_a_knock(t, traffic)
			print("TRAFFIC TEST, KNOCKS ONLY: %s" % ("PASSED" if _failures == 0 else "FAILED"))
			get_tree().quit(0 if _failures == 0 else 1)
			return
		if a == "--long-way":
			await _long_way(t, traffic)
			print("TRAFFIC TEST, THE LONG DRIVE ONLY: %s" % ("PASSED" if _failures == 0 else "FAILED"))
			get_tree().quit(0 if _failures == 0 else 1)
			return
		if a.begins_with("--hairpin="):
			await _hairpins(t, traffic)
			print("TRAFFIC TEST, HAIRPINS ONLY: %s" % ("PASSED" if _failures == 0 else "FAILED"))
			get_tree().quit(0 if _failures == 0 else 1)
			return
	for case: Array in [["parked in the oncoming lane", 2600.0, false], ["road fully blocked", 6400.0, true]]:
		var d0 := _even(t, case[1])
		var xf := t.frame_at(d0, 0.0)
		main.track_world.streamer.prime(xf.origin)
		var start := xf.origin - xf.basis.x * traffic.lane_at(t.index_at(d0)) + Vector3.UP * 0.5
		car.reset_to(Transform3D(xf.basis, start))
		traffic.reset()
		var blockers: Array[KnockableCar] = []
		if case[2]:
			# Two more cars across the other lane and the shoulder, already knocked about.
			for offset: float in [0.2, 2.6, -4.9]:
				var b := KnockableCar.create(def, Color(0.3, 0.3, 0.3), false)
				main.add_child(b)
				b.global_transform = Transform3D(xf.basis.rotated(Vector3.UP, 0.6), xf.origin + xf.basis.x * offset)
				b.crashed = true
				blockers.append(b)
		var passed := 0
		var hit := false
		var closest := INF
		var moving := 0
		var worst_slip := 0.0     # largest angle between where a car points and where it moves
		var last := {}
		for tick in 120 * 30:
			await get_tree().physics_frame
			var now_past := 0
			moving = 0
			for dr in traffic.drivers:
				if dr.dir > 0 or not dr.active:
					continue
				var entry: Array = [dr.car, dr.d, dr.speed, 0.0, dr.lat]
				var k: KnockableCar = entry[0]
				if k.crashed and not hit:
					hit = true
					print("    crash at %.1f s: car %.0f m ahead, %.1f m right of centre, %.0f km/h" % [tick / 120.0, float(entry[1]) - d0, entry[4], float(entry[2]) * 3.6])
				if k.visible and last.has(k) and float(entry[2]) > 4.0:
					var step: Vector3 = k.global_position - last[k]
					step.y = 0.0
					var nose := -k.global_transform.basis.z
					nose.y = 0.0
					if step.length() > 0.02 and step.length() < 1.0:
						worst_slip = maxf(worst_slip, rad_to_deg(nose.normalized().angle_to(step.normalized())))
				last[k] = k.global_position
				if k.visible:
					closest = minf(closest, k.global_position.distance_to(car.global_position))
					if float(entry[2]) > 1.0:
						moving += 1
				if float(entry[1]) < d0 - 25.0 and float(entry[1]) > 0.0:
					now_past += 1
			passed = maxi(passed, now_past)
		var drift := Vector2(car.global_position.x - start.x, car.global_position.z - start.z).length()
		var ok := not hit and drift < 1.5 and worst_slip < 4.0
		if case[2]:
			ok = ok and passed == 0 and moving == 0
		else:
			ok = ok and passed >= 2
		if not ok:
			_failures += 1
		print("  [%s] %s: cars past %d, still moving %d, any crash=%s, closest %.1f m, player moved %.2f m, worst sideways slip %.1f deg" % [
			"ok" if ok else "FAIL", case[0], passed, moving, hit, closest, drift, worst_slip])
		for b in blockers:
			b.queue_free()
		await get_tree().physics_frame
	# A car that has been knocked askew but is still on its wheels: it must put its hazard lights
	# on, then straighten up and drive off, without anyone running into it.
	var d2 := _even(t, 9800.0)
	_wait_beside(t, d2, 7.5)
	traffic.reset()
	var victim: Traffic.Driver = null
	var wrecked_at := 0.0
	var hazards_seen := false
	var any_other_crash := false
	for tick in 120 * 40:
		await get_tree().physics_frame
		if victim == null:
			for dr in traffic.drivers:
				if dr.dir < 0 and dr.active and dr.car.visible and dr.d - d2 < 45.0 and dr.d - d2 > 25.0:
					victim = dr
					wrecked_at = dr.d
					dr.car.global_transform = Transform3D(dr.car.global_transform.basis.rotated(Vector3.UP, 1.2), dr.car.global_position)
					dr.car._wreck()
					break
			continue
		if victim.car.crashed and victim.car.visual._blink_l and victim.car.visual._blink_r:
			hazards_seen = true
		for dr in traffic.drivers:
			if dr != victim and dr.car.crashed:
				any_other_crash = true
	var drove := victim != null and not victim.car.crashed and wrecked_at - victim.d > 40.0
	var straight := victim != null and absf(victim.lat + traffic.lane_at(t.index_at(maxf(victim.d, 0.0)))) < 0.6 and victim.recover <= 0.0
	var ok3 := drove and straight and hazards_seen and not any_other_crash
	if not ok3:
		_failures += 1
	print("  [%s] knocked askew, then drives off: hazards=%s, drove %.0f m, back in lane=%s, others crashed=%s" % [
		"ok" if ok3 else "FAIL", hazards_seen, (wrecked_at - victim.d) if victim != null else 0.0, straight, any_other_crash])
	# Slower cars going the player's way exist and keep to the player's lane.
	var same := 0
	for dr in traffic.drivers:
		if dr.dir > 0 and dr.active and absf(dr.lat - traffic.lane_at(t.index_at(maxf(dr.d, 0.0)))) < 0.5 and dr.cruise < 19.0:
			same += 1
	if same < 2:
		_failures += 1
	print("  [%s] slower traffic in the player's lane: %d cars" % ["ok" if same >= 2 else "FAIL", same])
	# Splashes: with the player standing by the road, passing cars throw up water from the puddles
	# in heavy rain, and none on a dry day.
	var p: Puddles = main.puddles
	var thrown: Array = []
	for kind: int in [3, 0]:
		main.weather.apply(kind)
		_wait_beside(t, _even(t, 2600.0), 7.0)
		traffic.reset()
		for tick in 120 * 3:
			await get_tree().physics_frame
		var before := p.thrown
		for tick in 120 * 25:
			await get_tree().physics_frame
		thrown.append(p.thrown - before)
	var wet_ok: bool = thrown[0] > 20 and thrown[1] == 0
	if not wet_ok:
		_failures += 1
	print("  [%s] passing cars in 25 s: %d drops and sheets of water thrown up in heavy rain, %d on a dry day" % ["ok" if wet_ok else "FAIL", thrown[0], thrown[1]])
	main.weather.apply(0)
	if t.stacked:
		await _hairpins(t, traffic)
	if t.stacked:           # on the coast the cars that are only drawn have always been able to pass through each other
		await _meetings(t, traffic)
	car.freeze = false
	await _whole_road(t, traffic)
	await _put_back(t, traffic)
	await _after_a_knock(t, traffic)
	await _long_way(t, traffic)

	print("TRAFFIC TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
