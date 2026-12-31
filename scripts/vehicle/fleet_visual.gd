class_name FleetVisual
extends CarVisual
## The looks of the other vehicles on the road: a model from data/traffic/<name>/, made by tools/carbuilder. Many are in
## view at once, so all of one kind share their meshes, and all materials are shared too: paint by its colour, the rest
## by everyone. A vehicle gets its own only when it needs them: lamps once it lights them, a body once it has a dent.

const NEAR := 22.0              # metres up to which it is shown in full,
const FAR := 75.0               # and from which on it is one simple piece, wheels included
const PLATES_TO := 45.0

static var _paints: Dictionary = {}          # colour -> material
static var _shared: Dictionary = {}          # the other materials, by name
static var _shades: Dictionary = {}          # model -> the shape that throws the shadow, [mesh, surfaces]
static var _patches: Dictionary = {}         # size -> the dark patch under a vehicle

var driven := true              # someone sits at the wheel. Set before build().
var wheels := 0                 # which of the model's wheels it has. Set before build().
var black_bumpers := false      # not painted like the rest. Set before build().
var _painted: Array = []        # [instance, surface] of all that takes the paint
var _panes: Array = []          # and of the glass
var _lit: Array = []            # and of the lamps
var _lights: ShaderMaterial     # its own lamps, once it has lit any
var _driver_level := -1        # number of the driver in _levels, if there is one
var _energy := Vector4.ZERO
var _simple := false


## Whether the vehicle has a model to show.
static func has_model(def: CarDefinition) -> bool:
	return def.model != "" and CarModel.read(Data.resolve(def.model)) != null


static func _material(what: String) -> Material:
	if _shared.has(what):
		return _shared[what]
	var m: Material
	match what:
		"glass", "cracked", "shards":
			var glass := _mat(Color(0.035, 0.055, 0.06, 0.8), 0.16, 0.0)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.metallic_specular = 0.9
			glass.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			if what != "shards":                    # the far window's back would be drawn over the near one
				glass.cull_mode = BaseMaterial3D.CULL_BACK
			if what != "glass":
				_crack(glass, true)
			m = glass
		"window":                       # the glass of the far version: nothing inside to be seen
			var dark := _mat(Color(0.035, 0.055, 0.06), 0.16, 0.0)
			dark.metallic_specular = 0.72
			dark.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			m = dark
		"lights":
			m = _shader("car_lights")
		"patch":
			var dark := StandardMaterial3D.new()
			dark.albedo_color = Color.BLACK
			dark.albedo_texture = _texture("blob")
			dark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			dark.render_priority = -1
			m = dark
	_shared[what] = m
	return m


## All black and grey parts. The table is the same for every model the builder makes.
static func _parts(model: CarModel) -> Material:
	if not _shared.has("parts"):
		_shared["parts"] = _shader("car_parts", {"table": model.table})
	return _shared["parts"]


func build(def: CarDefinition, extras := true) -> void:
	_model = CarModel.read(Data.resolve(def.model))
	var said := _model.facts
	_own_paint = def.paint
	_hl = maxf(absf(float(said.get("nose", 2.2))), absf(float(said.get("tail", 2.2))))
	_hw = float(said.get("half_width", 0.85))
	set_process(false)
	(_material("lights") as ShaderMaterial).set_shader_parameter("plate", Color(0.88, 0.88, 0.86) if european else Color(0.88, 0.72, 0.12))
	for level in 3:
		var node := "body" if level == 0 else "body_%d" % level
		if not _model.nodes.has(node):
			continue
		var mi := _piece(node, level)
		add_child(mi)
		_with_inside[_levels.size()] = node
		_levels.append([mi, null, _model.nodes[node]])
	_add_shade(def.model)
	for i in 4:
		var root := Node3D.new()
		add_child(root)
		var spinner := Node3D.new()
		root.add_child(spinner)
		for level in 2:
			var node: String = ["wheel_b", "wheel_a"][0 if wheels == 1 and _model.nodes.has("wheel_b") else 1] + ("" if level == 0 else "_1")
			if _model.nodes.has(node):
				var mi := _piece(node, level)
				mi.rotation.y = PI if i % 2 == 0 else 0.0
				spinner.add_child(mi)
		wheel_nodes.append(root)
		wheel_spinners.append(spinner)
	if driven and _model.nodes.has("driver"):
		var who := _piece("driver", 0)
		who.visibility_range_end = 60.0
		add_child(who)
		# Pressed in with the door, or an arm would come out through it.
		_driver_level = _levels.size()
		_with_inside[_driver_level] = "driver"
		_levels.append([who, null, _model.nodes["driver"]])
	_build_beams(def)
	if extras and DisplayServer.get_name() != "headless":
		_build_extras(def)
	set_paint(def.paint)
	set_lights(false)
	set_braking(false)


## Whether only the far version is wanted for now. Then the rest is hidden, wheels, driver and plates: the engine carries
## all that along with the car every frame, although the distance keeps it out of the picture.
func set_simple(on: bool) -> void:
	if on == _simple or not _model.nodes.has("body_2"):
		return
	_simple = on
	for n in wheel_nodes:
		n.visible = not on
	for level: int in _with_inside:
		var node := (_levels[level] as Array)[0] as Node3D
		if _with_inside[level] != "body_2":
			node.visible = not on
	for w: Array in _on_plates:
		(w[0] as Node3D).visible = not on


func _piece(node: String, level: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _model.mesh(node)
	var surfaces: Array = _model.nodes[node]
	for s in surfaces.size():
		var what: String = surfaces[s][0]
		match what:
			"paint":
				_painted.append([mi, s])
			"bumper":
				if black_bumpers:
					mi.set_surface_override_material(s, _plastic())
				else:
					_painted.append([mi, s])
			"glass":
				_panes.append([mi, s])
				mi.set_surface_override_material(s, _material("glass"))
			"window":
				mi.set_surface_override_material(s, _material("window"))
			"lights":
				_lit.append([mi, s])
				mi.set_surface_override_material(s, _material("lights"))
			_:
				mi.set_surface_override_material(s, _parts(_model))
	mi.visibility_range_begin = [0.0, NEAR, FAR][level]
	mi.visibility_range_end = [NEAR, FAR, 0.0][level]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Bumpers in plain black plastic: the same shader as all the other parts, with a table of one entry.
static func _plastic() -> Material:
	if not _shared.has("plastic"):
		_shared["plastic"] = _shader("car_parts", {"table": _flat_table(0.6, 0.0), "tint": Color(0.06, 0.06, 0.063)})
	return _shared["plastic"]


## The far version throws the shadow, a few centimetres slimmer, so that it does not shade the finer ones.
func _add_shade(of: String) -> void:
	if not _shades.has(of):
		var node := "body_2" if _model.nodes.has("body_2") else "body"
		var solid := _model.shadow_shape(node, 0.03)
		_shades[of] = [CarModel.build(solid), solid]
	var shade := MeshInstance3D.new()
	shade.mesh = _shades[of][0]
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(shade)
	_levels.append([shade, null, _shades[of][1]])


## Tells the coat of snow on a parked one where its cabin is: half its width, its top, and from where to where it
## reaches. What is in there stays free of snow.
func show_cabin() -> void:
	for level: int in _with_inside:
		var box := AABB()
		for s: Array in _model.nodes[_with_inside[level]]:
			if s[0] == "glass":
				for p: Vector3 in s[1][Mesh.ARRAY_VERTEX]:
					box = box.expand(p) if box.has_volume() or box.size != Vector3.ZERO else AABB(p, Vector3.ONE * 0.001)
		if box.size != Vector3.ZERO:
			(_levels[level][0] as MeshInstance3D).set_instance_shader_parameter("cabin", Vector4(box.end.x, box.end.y, box.position.z, box.end.z))


func set_paint(color: Color) -> void:
	paint_material.albedo_color = color       # what flies off in a crash asks for it
	for p: Array in _painted:
		(p[0] as MeshInstance3D).set_surface_override_material(p[1], _paint(color))


static func _paint(color: Color) -> Material:
	if not _paints.has(color):
		_paints[color] = _shader("car_paint", {"paint": color, "flakes": _usual_flakes(color)})
	return _paints[color]


## A piece of a model that only stands there, a boat for instance, in one colour.
static func still(model: CarModel, node: String, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = model.mesh(node)
	var surfaces: Array = model.nodes[node]
	for s in surfaces.size():
		mi.set_surface_override_material(s, _paint(color) if surfaces[s][0] == "paint" else _parts(model))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Its lamps from now on shine as they are told. One that stands dark by the road shares its lamps with the others.
func _glow(now: Vector4) -> void:
	if now == _energy:
		return
	_energy = now
	if _lights == null:
		_lights = _material("lights").duplicate() as ShaderMaterial
		for p: Array in _lit:
			(p[0] as MeshInstance3D).set_surface_override_material(p[1], _lights)
	_lights.set_shader_parameter("energy", now)


func set_lights(on: bool) -> void:
	_share_beams()
	_lights_on = on
	for beam in _beams:
		beam.visible = on and beams_allowed
	_light_plate(on)
	_update_tail()


func _update_tail() -> void:
	_glow(Vector4(4.0 if _lights_on else 0.0, 5.0 if _braking else (1.2 if _lights_on else 0.0), _energy.z, _energy.w))


func _update_blink() -> void:
	var on := Time.get_ticks_msec() % 760 < 400
	_glow(Vector4(_energy.x, _energy.y, 6.0 if _blink_l and on else 0.0, 6.0 if _blink_r and on else 0.0))


func set_cracked(on: bool) -> void:
	damaged = damaged or on
	for p: Array in _panes:
		(p[0] as MeshInstance3D).set_surface_override_material(p[1], _material("cracked" if on else "glass"))


func cracked_glass() -> StandardMaterial3D:
	return _material("shards") as StandardMaterial3D


func draw_as_one(_from: float, _to: float) -> void:
	pass                          # its far version is that already


func _build_extras(def: CarDefinition) -> void:
	_write_plates(def, PLATES_TO)
	var size := Vector2(def.collision_size.x + 0.75, def.collision_size.z + 0.9)
	if not _patches.has(size):
		var plane := PlaneMesh.new()
		plane.size = size
		plane.material = _material("patch")
		_patches[size] = plane
	contact_shadow = MeshInstance3D.new()
	contact_shadow.mesh = _patches[size]
	contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contact_shadow.position.y = 0.05
	add_child(contact_shadow)


func _plate_places() -> Array:
	return [_model.place("plate_front", Vector3.ZERO), _model.place("plate_rear", Vector3.ZERO)]


## The plates are part of larger pieces here.
func _stiff(level: int, surface: int) -> Array:
	var s: Array = _whole[level][surface]
	return [s[1][Mesh.ARRAY_VERTEX], _plate_places()] if s[0] in ["parts", "lights"] else []


## The writing goes where the corners of its plate have gone.
func _place_writing() -> void:
	for w: Array in _on_plates:
		var node: Node3D = w[0]
		node.transform = w[1]
		if _whole.is_empty():
			continue
		var place: Vector3 = _plate_places()[1 if w[2] == "plate_r" else 0]
		for s in (_whole[0] as Array).size():
			if not _whole[0][s][0] in ["parts", "lights"]:
				continue
			var was: PackedVector3Array = _whole[0][s][1][Mesh.ARRAY_VERTEX]
			var is_now: PackedVector3Array = _levels[0][2][s][1][Mesh.ARRAY_VERTEX]
			var before := PackedVector3Array()
			var now := PackedVector3Array()
			for i in CarModel.corners_of_plate(was, place):
				before.append(was[i])
				now.append(is_now[i])
			if before.size() >= 4:
				node.transform = CarModel.way(before, now) * (w[1] as Transform3D)
				break


func _lowest(level: int) -> float:
	return 0.05 if level < 2 else -0.01          # the far version has its wheels on
