extends Node
## Checks every car that has a model of its own: its size, that no corner strays, lamps on the right side
## and in the right place, wheels in their arches, dents and repairs. Then the same for the other vehicles, and the boats:
##   godot --headless --path . --fixed-fps 120 -- --car-test

const LAMPS := ["paint", "glass", "lens", "lamp", "tail", "reverse", "amber_l", "amber_r", "plate_f", "plate_r", "parts"]
var main: Node
var _failures := 0
var _done := 0


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s%s" % ["PASS" if ok else "FAIL", what, ("  (%s)" % detail) if detail != "" else ""])
	if not ok:
		_failures += 1


func _run() -> void:
	var seen := 0
	for id in DirAccess.get_directories_at(Data.data_dir().path_join("cars")):
		if FileAccess.file_exists(Data.data_dir().path_join("cars/%s/body.glb" % id)):
			seen += 1
			_one(id)
	_few_versions()
	_others()
	_check("every car was looked at to the end", _done == seen)
	_check("there are cars with models", seen > 0, "%d" % seen)
	_check("the car being driven shows its model", main.car.visual._model != null)
	print("CAR TEST: %s" % ("all passed" if _failures == 0 else "%d failed" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _points(surfaces: Array, key: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s: Array in surfaces:
		if s[0] == key:
			out.append_array(s[1][Mesh.ARRAY_VERTEX])
	return out


func _box(pts: PackedVector3Array) -> AABB:
	if pts.is_empty():
		return AABB()
	var b := AABB(pts[0], Vector3.ZERO)
	for p in pts:
		b = b.expand(p)
	return b


## Where points of lamps that fold away are when those are up.
func _raised(model: CarModel, pts: PackedVector3Array) -> PackedVector3Array:
	var hinge := Vector3(0.0, model.facts["popup"][0], model.facts["popup"][1])
	return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(model.facts["popup"][2]))), hinge) * (Transform3D(Basis.IDENTITY, -hinge) * pts)


## How large each lamp is, by material, side and end of the car, in square metres.
func _lamps(surfaces: Array) -> Dictionary:
	var out := {}
	for s: Array in surfaces:
		if not s[0] in ["lamp", "fog", "tail", "reverse", "amber_l", "amber_r"]:
			continue
		var v: PackedVector3Array = s[1][Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = s[1][Mesh.ARRAY_INDEX]
		for i in range(0, idx.size(), 3):
			var mid := (v[idx[i]] + v[idx[i + 1]] + v[idx[i + 2]]) / 3.0
			if absf(mid.z) > 1.2:         # not the small ones on the wings, which only the near version has
				var key := "%s %s %s" % [s[0], "left" if mid.x < 0.0 else "right", "front" if mid.z < 0.0 else "rear"]
				out[key] = float(out.get(key, 0.0)) + (v[idx[i + 1]] - v[idx[i]]).cross(v[idx[i + 2]] - v[idx[i]]).length() * 0.5
	return out


## A model from a mod may lack the versions for further away: what there is has to be seen from any distance.
func _few_versions() -> void:
	var def := CarDefinition.load_car("saloon_t4")
	var path := Data.data_dir().path_join("cars/saloon_t4/body.glb")
	var full := CarModel.read(path)
	for left_out: Array in [["_1", "_2"], ["_2"], ["_1"]]:
		var some := CarModel.new()
		some.facts = full.facts
		some.table = full.table
		for node: String in full.nodes:
			if not left_out.any(func(tail: String) -> bool: return node.ends_with(tail)):
				some.nodes[node] = full.nodes[node]
		CarModel._known[path] = some
		for own: bool in [true, false]:
			var look := CarVisual.new()
			look.modelled = true
			main.add_child(look)
			look.build(def, own)
			var body: Array = look._levels.map(func(l: Array) -> MeshInstance3D: return l[0])
			var bad: Array = []
			for d: float in [2.0, 15.0, 17.0, 54.0, 56.0, 400.0]:
				if _shown(body, d) != 1:
					bad.append("body at %.0f m" % d)
				for w in 4:
					if _shown(look.wheel_spinners[w].get_children(), d) != 1:
						bad.append("wheel %d at %.0f m" % [w, d])
			_check("a model without %s is seen once at any distance, %s" % [" and ".join(left_out), "driven" if own else "in traffic"], look._model == some and bad.is_empty(), ", ".join(bad))
			look.free()
	CarModel._known[path] = full


## How many of these are drawn at a distance, shadows aside.
func _shown(parts: Array, distance: float) -> int:
	var n := 0
	for mi: MeshInstance3D in parts:
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY and distance >= mi.visibility_range_begin and (mi.visibility_range_end == 0.0 or distance < mi.visibility_range_end):
			n += 1
	return n


func _one(id: String) -> void:
	var def := CarDefinition.load_car(id)
	var path := Data.data_dir().path_join("cars/%s/body.glb" % id)
	CarModel._known.erase(path)
	var t := Time.get_ticks_usec()
	var model := CarModel.read(path)
	var took := (Time.get_ticks_usec() - t) / 1000.0
	_check("%s: the model can be read" % id, model != null, "%.0f ms, %.1f MB" % [took, FileAccess.get_file_as_bytes(path).size() / 1048576.0])
	if model == null:
		return
	var counts: Array = []
	for tail: String in ["", "_1", "_2"]:
		var n := 0
		var complete := true
		for node: String in ["body", "wheel_f", "wheel_r", "hub_f", "hub_r"]:
			if not model.nodes.has(node + tail):
				complete = complete and node.begins_with("hub")
				continue
			for s: Array in model.nodes[node + tail]:
				n += (s[1][Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 * (1 if node == "body" else 2)
		counts.append(n)
		_check("%s: body and wheels%s are there" % [id, tail], complete)
	_check("%s: fewer triangles further away" % id, counts[0] > counts[1] * 2 and counts[1] > counts[2] * 2, "%d, %d, %d" % counts)

	var look := CarVisual.new()
	look.modelled = true
	main.add_child(look)
	look.build(def)
	var stray := look.stray_points()
	_check("%s: no corner strays" % id, stray.is_empty(), "; ".join(stray.slice(0, 4)))

	var near: Array = model.nodes["body"]
	var all: Array = near + model.nodes.get("popup", [])
	var missing: Array = []
	for key: String in LAMPS:
		if _points(all, key).is_empty():
			missing.append(key)
	_check("%s: every part has its material" % id, missing.is_empty(), ", ".join(missing))
	var lit := _lamps(all)
	for tail_: String in ["_1", "_2"]:
		var there := _lamps(model.nodes["body" + tail_] + model.nodes.get("popup" + tail_, []))
		var lost := lit.keys().filter(func(key: String) -> bool: return float(there.get(key, 0.0)) < float(lit[key]) * 0.3)
		_check("%s: every lamp of the near version is in body%s, on both sides" % [id, tail_], lost.is_empty() and lit.size() >= 12, ", ".join(lost) if not lost.is_empty() else "%d lamps" % lit.size())
	# The real car's length, width without mirrors, height, wheelbase.
	var real: Array = model.facts["real"]
	var paint := _points(near, "paint")
	var whole := _box(paint)
	var wide := 0.0
	for p in paint:
		if p.y < 0.78:             # below the mirrors
			wide = maxf(wide, absf(p.x) * 2.0)
	if model.facts.get("dark_roof") == true:          # the top is not painted
		for p in _points(near, "parts"):
			if absf(p.x) < 0.3 and absf(p.z) < 0.9:
				whole = whole.expand(p)
	# The length runs over rubber bumpers and lips as well, though not over number plates and exhaust pipes.
	var long := whole
	for p in _points(near, "parts"):
		if (p.y > 0.3 or p.z < 0.0) and absf(p.x) > 0.3:
			long = long.expand(p)
	var size := [long.size.z, wide, whole.end.y, def.rear_z - def.front_z]
	for k in 4:
		_check("%s: %s as the real car's" % [id, ["length", "width", "height", "wheelbase"][k]], absf(float(size[k]) - float(real[k])) <= 0.0201, "%.3f m, should be %.3f" % [size[k], real[k]])

	var lamp := model.place("headlights", Vector3.ZERO)
	var lamps := _box(_points(near, "lamp"))
	if model.facts.has("popup"):          # the beams come from the raised lamps
		lamps = _box(_raised(model, _points(model.nodes["popup"], "lamp")))
	_check("%s: headlights where the lamps are" % id, lamp.x > 0.2 and lamp.x < lamps.end.x and lamp.y > lamps.position.y and lamp.y < lamps.end.y and absf(lamp.z - lamps.position.z) < 0.2,
		"beam at (%.2f, %.2f, %.2f), lamps from y %.2f to %.2f, z %.2f" % [lamp.x, lamp.y, lamp.z, lamps.position.y, lamps.end.y, lamps.position.z])
	var tail := _box(_points(near, "tail"))
	_check("%s: tail lamps at the back, on both sides" % id, tail.position.z > long.end.z - 0.45 and tail.position.x < -0.3 and tail.end.x > 0.3)
	_check("%s: indicators on their own sides" % id, _box(_points(near, "amber_l")).end.x < 0.0 and _box(_points(near, "amber_r")).position.x > 0.0)
	for rear: bool in [false, true]:
		var at := model.place("plate_rear" if rear else "plate_front", Vector3.ZERO)
		var plate := _box(_points(near, "plate_r" if rear else "plate_f"))
		# Measured square to the plate, which may lean with the tail.
		var lean := deg_to_rad(float((model.facts["plate_rear" if rear else "plate_front"] as Array)[3]))
		var out := Vector3(0.0, sin(lean), cos(lean) if rear else -cos(lean))
		var face := -INF
		for p in _points(near, "plate_r" if rear else "plate_f"):
			face = maxf(face, p.dot(out))
		var gap := at.dot(out) - face
		_check("%s: the writing lies on the %s plate" % [id, "rear" if rear else "front"], gap > -0.004 and gap < 0.006 and absf(at.y - plate.get_center().y) < 0.01, "%.1f mm off it" % (gap * 1000.0))

	# Wheels stand in the arches: no paint inside a tyre, and no tyre further out than the body over it.
	var said: Dictionary = model.facts["wheels"]
	for front: bool in [true, false]:
		var radius := def.wheel_radius if front else def.wheel_radius_rear
		var hub := Vector3(float(said["half_track_f" if front else "half_track_r"]), radius, def.front_z if front else def.rear_z)
		var tyre := _box(_points(model.nodes["wheel_f" if front else "wheel_r"], "parts"))
		var inside := 0
		var over := 0.0
		for p in paint:
			var r := Vector2(p.y - hub.y, p.z - hub.z).length()
			if p.x > hub.x + tyre.position.x and p.x < hub.x + tyre.end.x and r < tyre.end.y + 0.005:
				inside += 1
			if r < tyre.end.y + 0.10 and p.y > hub.y + 0.1:
				over = maxf(over, p.x)
		_check("%s: %s wheels stand free in their arches" % [id, "front" if front else "rear"], inside == 0 and hub.x + tyre.end.x < over + 0.004 and hub.x + tyre.end.x > over - 0.05,
			"%d corners in the tyre; it ends %.0f mm inside the wing" % [inside, (over - hub.x - tyre.end.x) * 1000.0])
		_check("%s: %s tyre as big as the one driven on" % [id, "front" if front else "rear"], absf(tyre.end.y - radius) < 0.003, "%.3f and %.3f m" % [tyre.end.y, radius])

	# What a dent sends to the graphics card has to be laid out the way the engine keeps it.
	var alike := true
	for s in near.size():
		var kept: PackedByteArray = RenderingServer.mesh_get_surface(look._levels[0][1].get_rid(), s)["vertex_data"]
		var sent := CarModel.packed(near[s][1])
		alike = alike and kept.size() == sent.size()
		if not alike:
			break
		var first: int = (near[s][1][Mesh.ARRAY_VERTEX] as PackedVector3Array).size() * 12
		alike = kept.slice(0, first) == sent.slice(0, first)
		for i in range(first, kept.size(), 8):
			alike = alike and absi(kept.decode_u16(i) - sent.decode_u16(i)) < 3 and absi(kept.decode_u16(i + 2) - sent.decode_u16(i + 2)) < 3
	_check("%s: a dent's points and normals fit the engine's mesh" % id, alike)
	look.set_lights(true)
	var bowl := look._lamp as ShaderMaterial
	_check("%s: the headlights glow when lit" % id, float(bowl.get_shader_parameter("energy")) > 1.0 and (bowl.get_shader_parameter("glow") as Color).v > 0.5)
	if model.facts.has("popup"):
		look._process(5.0)
		look.set_lights(true)
		var up := look._lids.rotation.x
		var beams := look._beams[0].visible
		look.set_lights(false)
		look._process(5.0)
		_check("%s: its lamps rise and go down again" % id, absf(up - deg_to_rad(float(model.facts["popup"][2]))) < 0.001 and beams and look._lids.rotation.x == 0.0 and not look._beams[0].visible)
	look.set_lights(false)
	_check("%s: and are dark when not" % id, float(bowl.get_shader_parameter("energy")) == 0.0)

	# Dents move the body everywhere alike, and a repair puts every corner back.
	var before: PackedVector3Array = (look._levels[0][2][0][1][Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	t = Time.get_ticks_usec()
	look.dent(Vector3(0.8, 0.9, -1.0), Vector3(-1, -0.15, 0), 0.2)
	took = (Time.get_ticks_usec() - t) / 1000.0
	var now: PackedVector3Array = look._levels[0][2][0][1][Mesh.ARRAY_VERTEX]
	var most := 0.0
	for i in now.size():
		most = maxf(most, now[i].distance_to(before[i]))
	stray = look.stray_points()
	_check("%s: a knock dents it" % id, look.damaged and most > 0.08 and most < 0.4 and stray.is_empty(), "%.0f mm at most, worked out in %.0f ms%s" % [most * 1000.0, took, "" if stray.is_empty() else ", " + String(stray[0])])
	look.repair()
	_check("%s: a repair undoes it" % id, not look.damaged and look._levels[0][2][0][1][Mesh.ARRAY_VERTEX] == before)
	look.queue_free()
	var ghost := GhostCar.new()
	main.add_child(ghost)
	ghost.setup(def)
	_check("%s: a ghost can be made of it" % id, ghost._visual._model == model and ghost._visual.wheel_nodes.size() == 4)
	ghost.queue_free()
	_done += 1


# ---------------------------------------------------------------- the other vehicles
const MOST := [[42000, 22000, 8000], [9000, 2600, 0]]      # triangles by distance: body, four wheels
const KINDS := ["lamp", "fog", "tail", "reverse", "amber_l", "amber_r", "plate"]


func _others() -> void:
	var listed := {}
	for kind: Dictionary in KnockableCar.variants():
		listed[kind["name"]] = kind
	_check("there are eight other vehicles", listed.size() >= 8, ", ".join(listed.keys()))
	for id: String in listed:
		_other(id, listed[id])
	for id: String in ["yacht", "cruiser", "fisher", "freighter"]:
		var model := CarModel.read(Data.data_dir().path_join("traffic/%s/body.glb" % id))
		var ok := model != null and model.nodes.has("body_1")
		var detail := ""
		if ok:
			var pts := PackedVector3Array()
			for s: Array in model.nodes["body"]:
				pts.append_array(s[1][Mesh.ARRAY_VERTEX])
			var b := _box(pts)
			var long := b.size.z * float(model.facts["scale"])
			detail = "%.1f m long, %d and %d triangles" % [long, _triangles(model.nodes["body"]), _triangles(model.nodes["body_1"])]
			ok = absf(long - float(model.facts["length"])) < float(model.facts["length"]) * 0.12 and b.position.y < -0.05 and b.end.y > 1.0 and _triangles(model.nodes["body"]) < 16000
		_check("%s: a boat of the right size" % id, ok, detail)
	for id: String in ["yacht", "freighter"]:
		var boat := AmbientLife._boat(id, 20.0, Color.WHITE, 4000.0)
		_check("%s: the sea shows it" % id, boat.get_child_count() == 2)
		boat.free()


func _triangles(surfaces: Array) -> int:
	var n := 0
	for s: Array in surfaces:
		n += (s[1][Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


func _other(id: String, kind: Dictionary) -> void:
	var def: CarDefinition = kind["def"]
	_check("%s: it has a model" % id, FleetVisual.has_model(def))
	if not FleetVisual.has_model(def):
		return
	var model := CarModel.read(Data.resolve(def.model))
	var bodies: Array = []
	var wheels: Array = []
	for tail: String in ["", "_1", "_2"]:
		bodies.append(_triangles(model.nodes["body" + tail]) if model.nodes.has("body" + tail) else 0)
		wheels.append(4 * maxi(_triangles(model.nodes.get("wheel_a" + tail, [])), _triangles(model.nodes.get("wheel_b" + tail, []))))
	var thrifty := true
	for l in 3:
		thrifty = thrifty and bodies[l] > 0 and bodies[l] <= MOST[0][l] and wheels[l] <= MOST[1][l]
	_check("%s: no more triangles than planned" % id, thrifty, "body %d, %d, %d; wheels %d, %d" % [bodies[0], bodies[1], bodies[2], wheels[0], wheels[1]])

	var car := KnockableCar.of_kind(kind, true, 5, [Color.WHITE])
	main.add_child(car)
	var look := car.visual as FleetVisual
	var stray := look.stray_points()
	_check("%s: no corner strays" % id, stray.is_empty(), "; ".join(stray.slice(0, 4)))
	var near: Array = model.nodes["body"]
	var paint := _points(near, "paint")
	paint.append_array(_points(near, "bumper"))
	var all := PackedVector3Array()
	for s: Array in near:
		all.append_array(s[1][Mesh.ARRAY_VERTEX])
	var box := _box(all)
	var size := def.collision_size
	_check("%s: as large as what other cars run into" % id, absf(box.size.z - size.z) < 0.24 and minf(absf(box.end.y - size.y), absf(_box(paint).end.y - size.y)) < 0.12 and _box(paint).size.x < size.x + 0.03 and _box(paint).size.x > size.x - 0.10,
		"%.2f x %.2f x %.2f m, the box %.2f x %.2f x %.2f m" % [box.size.z, _box(paint).size.x, box.end.y, size.z, size.x, size.y])
	_check("%s: narrow enough for its roads" % id, size.x <= (2.20 if kind["wide_only"] else 1.82), "%.2f m" % size.x)

	# Lamps: in every version, on both sides, at the right end.
	for tail: String in ["", "_1", "_2"]:
		var found := {}
		var wrong := 0
		for s: Array in model.nodes["body" + tail]:
			if s[0] != "lights":
				continue
			var v: PackedVector3Array = s[1][Mesh.ARRAY_VERTEX]
			var c: PackedColorArray = s[1][Mesh.ARRAY_COLOR]
			for i in v.size():
				var what: String = KINDS[int(c[i].a * 8.0)]
				var rear := v[i].z > 0.0
				found["%s %s %s" % [what, "left" if v[i].x < 0.0 else "right", "rear" if rear else "front"]] = true
				if (what in ["tail", "reverse", "plate"]) != rear and not what.begins_with("amber"):
					wrong += 1
				if (what == "amber_l" and v[i].x > 0.0) or (what == "amber_r" and v[i].x < 0.0):
					wrong += 1
		var missing: Array = []
		for what: String in ["lamp left front", "lamp right front", "tail left rear", "tail right rear", "amber_l left front", "amber_r right front", "amber_l left rear", "amber_r right rear", "reverse left rear", "plate left rear"]:
			if not found.has(what):
				missing.append(what)
		_check("%s: lamps%s where they belong" % [id, tail], missing.is_empty() and wrong == 0, "missing: %s; %d corners in the wrong place" % [", ".join(missing), wrong])

	for front: bool in [true, false]:
		var hub := Vector3(def.half_track, def.wheel_radius, def.front_z if front else def.rear_z)
		for which: String in ["wheel_a", "wheel_b"]:
			var tyre := _box(_points(model.nodes[which], "parts"))
			var inside := 0
			var over := 0.0
			for p in all if not front and id == "lorry" else paint:
				var r := Vector2(p.y - hub.y, p.z - hub.z).length()
				if p.x > hub.x + tyre.position.x and p.x < hub.x + tyre.end.x and r < tyre.end.y + 0.005:
					inside += 1
				if r < tyre.end.y + 0.45 and p.y > hub.y + 0.1:
					over = maxf(over, p.x)
			_check("%s: %s %s stands free in its arch" % [id, "front" if front else "rear", which], inside == 0 and hub.x + tyre.end.x < over + 0.004 and hub.x + tyre.end.x > over - 0.14 and absf(tyre.end.y - def.wheel_radius) < 0.004,
				"%d corners in the tyre; it ends %.0f mm inside the wing" % [inside, (over - hub.x - tyre.end.x) * 1000.0])

	look.set_lights(true)
	look.set_braking(true)
	var energy: Vector4 = look._lights.get_shader_parameter("energy")
	look.set_braking(false)
	look.set_lights(false)
	_check("%s: lamps and brake lamps glow, and go dark" % id, energy.x > 1.0 and energy.y > 4.0 and look._lights.get_shader_parameter("energy") == Vector4.ZERO)

	var before: PackedVector3Array = (look._levels[0][2][0][1][Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
	var t := Time.get_ticks_usec()
	look.dent(Vector3(0.75, 0.7, def.front_z), Vector3(-1, -0.15, 0), 0.2)
	var took := (Time.get_ticks_usec() - t) / 1000.0
	var most := 0.0
	var now: PackedVector3Array = look._levels[0][2][0][1][Mesh.ARRAY_VERTEX]
	for i in now.size():
		most = maxf(most, now[i].distance_to(before[i]))
	stray = look.stray_points()
	_check("%s: a knock dents it" % id, look.damaged and most > 0.05 and most < 0.4 and stray.is_empty(), "%.0f mm at most, %.0f ms%s" % [most * 1000.0, took, "" if stray.is_empty() else ", " + String(stray[0])])
	look.repair()
	_check("%s: a repair undoes it" % id, not look.damaged and look._levels[0][2][0][1][Mesh.ARRAY_VERTEX] == before)
	# The front plate stays flat when the nose is pushed in.
	var nose := look._hl
	look.dent(Vector3(-0.3, 0.45, -nose), Vector3(0.2, 0.0, 1.0), 0.2)
	var place := look._model.place("plate_front", Vector3.ZERO)
	var bent := 0.0
	var gone := 0.0
	var corners := 0
	for k in look._whole[0].size():
		var was: PackedVector3Array = look._whole[0][k][1][Mesh.ARRAY_VERTEX]
		var is_now: PackedVector3Array = look._levels[0][2][k][1][Mesh.ARRAY_VERTEX]
		var of_plate := CarModel.corners_of_plate(was, place)
		for a in of_plate:
			corners += 1
			gone = maxf(gone, was[a].distance_to(is_now[a]))
			for b in of_plate:
				bent = maxf(bent, absf(was[a].distance_to(was[b]) - is_now[a].distance_to(is_now[b])))
	_check("%s: a dented nose takes its plate along in one piece" % id, corners >= 8 and gone > 0.02 and bent < 0.002, "%d corners, moved %.0f mm, bent by %.1f mm" % [corners, gone * 1000.0, bent * 1000.0])
	look.repair()
	car.queue_free()
