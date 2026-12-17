class_name CarVisual
extends Node3D
## The car body, generated in code: an original boxy three-box saloon in late-1980s style with no
## badges. A model dropped at mods/cars/<id>/body.glb replaces the generated body; any material in
## it whose name starts with "paint" takes the chosen paint colour.

var wheel_nodes: Array[Node3D] = []
var wheel_spinners: Array[Node3D] = []
var paint_material := StandardMaterial3D.new()

var _tail: StandardMaterial3D
var _lamp: StandardMaterial3D
var _beams: Array[SpotLight3D] = []
var _lights_on := false
var _braking := false
var _tools: Dictionary = {}     # material key -> SurfaceTool
var _mats: Dictionary = {}


func build(def: CarDefinition) -> void:
	paint_material.albedo_color = def.paint
	paint_material.metallic = 0.15
	paint_material.roughness = 0.32
	paint_material.clearcoat_enabled = true
	paint_material.clearcoat = 0.5
	paint_material.clearcoat_roughness = 0.08
	paint_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats["paint"] = paint_material
	_mats["glass"] = _mat(Color(0.02, 0.03, 0.04), 0.06, 0.5)
	_mats["trim"] = _mat(Color(0.035, 0.035, 0.04), 0.65, 0.0)
	_mats["chrome"] = _mat(Color(0.8, 0.8, 0.82), 0.25, 1.0)
	_lamp = _mat(Color(0.9, 0.9, 0.86), 0.1, 0.3)
	_lamp.emission_enabled = true
	_lamp.emission = Color(1.0, 0.95, 0.82)
	_mats["lamp"] = _lamp
	_tail = _mat(Color(0.45, 0.02, 0.02), 0.25, 0.0)
	_tail.emission_enabled = true
	_tail.emission = Color(1.0, 0.04, 0.02)
	_mats["tail"] = _tail
	_mats["amber"] = _mat(Color(0.9, 0.45, 0.05), 0.25, 0.0)

	var custom: String = Data.resolve("cars/%s/body.glb" % def.id)
	if FileAccess.file_exists(custom) and DisplayServer.get_name() != "headless":
		var scene := ModelLoader.load_scene(custom)
		if scene != null:
			add_child(scene)
			_adopt_paint(scene)
	if get_child_count() == 0:
		_build_body(def)
	_build_wheels(def)
	_build_beams(def)
	set_lights(false)
	set_braking(false)


func set_paint(color: Color) -> void:
	paint_material.albedo_color = color


func set_lights(on: bool) -> void:
	if on == _lights_on and not _beams.is_empty() and _beams[0].visible == on:
		return
	_lights_on = on
	for beam in _beams:
		beam.visible = on
	_lamp.emission_energy_multiplier = 4.0 if on else 0.25
	_update_tail()


func set_braking(on: bool) -> void:
	if on != _braking:
		_braking = on
		_update_tail()


func _update_tail() -> void:
	_tail.emission_energy_multiplier = 5.0 if _braking else (1.2 if _lights_on else 0.15)


# ---------------------------------------------------------------- body
func _build_body(def: CarDefinition) -> void:
	var w := def.collision_size.x
	var hw := w * 0.5
	var hl := def.collision_size.z * 0.5
	var r := def.wheel_radius + 0.07
	var fz := def.front_z
	var rz := def.rear_z
	var low := 0.22
	var axle := def.wheel_radius

	# Side outline of the lower body (z, y), with the wheel arches cut out.
	var outline := PackedVector2Array([
		Vector2(-hl, 0.30), Vector2(-hl, 0.60), Vector2(-hl + 0.07, 0.75), Vector2(-0.98, 0.87),
		Vector2(1.22, 0.90), Vector2(hl - 0.05, 0.88), Vector2(hl, 0.62), Vector2(hl, 0.32), Vector2(hl - 0.2, low),
	])
	for arch: float in [rz, fz]:
		outline.append(Vector2(arch + r, low))
		for k in 9:
			var a := PI * k / 8.0
			outline.append(Vector2(arch + cos(a) * r, axle + sin(a) * r))
		outline.append(Vector2(arch - r, low))
	outline.append(Vector2(-hl + 0.2, low))
	var tris := Geometry2D.triangulate_polygon(outline)
	for side: float in [-1.0, 1.0]:
		for i in range(0, tris.size(), 3):
			_tri("paint", _zy(outline[tris[i]], side * hw), _zy(outline[tris[i + 1]], side * hw), _zy(outline[tris[i + 2]], side * hw))
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var under := a.y < 0.5 and b.y < 0.5 and absf(a.y - b.y) < 0.02   # flat underside
		_quad("trim" if under else "paint", _zy(a, -hw), _zy(b, -hw), _zy(b, hw), _zy(a, hw))
	# Dark liners inside the arches.
	for arch: float in [fz, rz]:
		_boxm(Vector3(w - 0.5, 0.5, r * 2.0 - 0.04), Vector3(0, 0.44, arch), "trim")

	# Greenhouse: glass all round, painted roof and pillars laid over it.
	var top_y := 1.37
	var bw := hw - 0.03     # half width at the belt line
	var tw := hw - 0.19     # half width at the roof
	var a_z := -0.98; var b_z := -0.38; var c_z := 0.78; var d_z := 1.22
	var belt_f := 0.87; var belt_r := 0.90
	for side: float in [-1.0, 1.0]:
		_quad("glass", Vector3(side * bw, belt_f, a_z), Vector3(side * tw, top_y, b_z), Vector3(side * tw, top_y, c_z), Vector3(side * bw, belt_r, d_z))
	_quad("glass", Vector3(-bw, belt_f, a_z), Vector3(bw, belt_f, a_z), Vector3(tw, top_y, b_z), Vector3(-tw, top_y, b_z))
	_quad("glass", Vector3(-bw, belt_r, d_z), Vector3(bw, belt_r, d_z), Vector3(tw, top_y, c_z), Vector3(-tw, top_y, c_z))
	# Roof panel with a small overhang.
	_slab("paint", Vector3(0, top_y + 0.012, (b_z + c_z) * 0.5), Vector3(tw * 2.0 + 0.04, 0.03, c_z - b_z + 0.10))
	for side: float in [-1.0, 1.0]:
		var o := side * 0.008
		# A pillar, B pillar, thick C pillar, roof rail and belt rail on each side.
		_strip("paint", Vector3(side * bw + o, belt_f, a_z), Vector3(side * tw + o, top_y, b_z), Vector3(0, 0, 0.09))
		_strip("paint", Vector3(side * bw + o, belt_r, d_z), Vector3(side * tw + o, top_y, c_z), Vector3(0, 0, -0.30))
		var mid_z := 0.14
		_strip("trim", Vector3(side * bw + o, lerpf(belt_f, belt_r, 0.5), mid_z), Vector3(side * tw + o, top_y, mid_z), Vector3(0, 0, 0.07))
		_strip("paint", Vector3(side * tw + o, top_y - 0.05, b_z), Vector3(side * tw + o, top_y - 0.05, c_z), Vector3(side * 0.02, 0.06, 0))
		# Windscreen and rear-window edge pillars seen from the front and back.
		_strip("paint", Vector3(side * (bw - 0.05), belt_f + 0.004, a_z - 0.008), Vector3(side * (tw - 0.05), top_y, b_z - 0.008), Vector3(side * 0.06, 0, 0))
		_strip("paint", Vector3(side * (bw - 0.05), belt_r + 0.004, d_z + 0.008), Vector3(side * (tw - 0.05), top_y, c_z + 0.008), Vector3(side * 0.06, 0, 0))
		# Door mirror, handles, rubbing strip, sill.
		_boxm(Vector3(0.10, 0.09, 0.16), Vector3(side * (hw + 0.07), 0.93, a_z + 0.16), "trim")
		_boxm(Vector3(0.02, 0.03, 0.12), Vector3(side * (hw + 0.008), 0.78, -0.02), "trim")
		_boxm(Vector3(0.02, 0.03, 0.12), Vector3(side * (hw + 0.008), 0.79, 0.86), "trim")
		_boxm(Vector3(0.025, 0.06, rz - fz - r * 2.0 - 0.04), Vector3(side * (hw + 0.008), 0.50, (fz + rz) * 0.5), "trim")
		_boxm(Vector3(0.04, 0.07, rz - fz - r * 2.0), Vector3(side * (hw - 0.005), 0.25, (fz + rz) * 0.5), "trim")
		# Door shut lines.
		for z: float in [a_z + 0.06, mid_z + 0.03, d_z - 0.28]:
			_boxm(Vector3(0.006, 0.55, 0.012), Vector3(side * (hw + 0.002), 0.58, z), "trim")
		# Front: twin rectangular lamps and an amber corner lamp. Rear: lamp cluster.
		_boxm(Vector3(0.19, 0.105, 0.03), Vector3(side * 0.69, 0.655, -hl - 0.012), "lamp")
		_boxm(Vector3(0.19, 0.105, 0.03), Vector3(side * 0.48, 0.655, -hl - 0.012), "lamp")
		_boxm(Vector3(0.03, 0.105, 0.12), Vector3(side * (hw + 0.004), 0.655, -hl + 0.07), "amber")
		_boxm(Vector3(0.13, 0.06, 0.03), Vector3(side * 0.55, 0.30, -hl - 0.085), "lamp")
		_boxm(Vector3(0.40, 0.15, 0.03), Vector3(side * 0.60, 0.70, hl + 0.006), "tail")
		_boxm(Vector3(0.10, 0.15, 0.03), Vector3(side * 0.345, 0.70, hl + 0.006), "amber")
	# Grille, bumpers, air dam, plates, boot spoiler, exhaust.
	_boxm(Vector3(0.74, 0.10, 0.03), Vector3(0, 0.655, -hl - 0.008), "trim")
	for k in 4:
		_boxm(Vector3(0.70, 0.008, 0.012), Vector3(0, 0.625 + k * 0.022, -hl - 0.026), "chrome")
	_boxm(Vector3(w + 0.05, 0.17, 0.20), Vector3(0, 0.44, -hl - 0.02), "trim")
	_boxm(Vector3(w - 0.06, 0.13, 0.12), Vector3(0, 0.29, -hl - 0.02), "trim")
	_boxm(Vector3(w + 0.05, 0.17, 0.20), Vector3(0, 0.44, hl + 0.02), "trim")
	_boxm(Vector3(0.52, 0.15, 0.02), Vector3(0, 0.70, hl + 0.004), "trim")
	_boxm(Vector3(0.50, 0.11, 0.012), Vector3(0, 0.44, hl + 0.125), "chrome")
	_boxm(Vector3(0.50, 0.11, 0.012), Vector3(0, 0.44, -hl - 0.125), "chrome")
	_boxm(Vector3(w - 0.10, 0.035, 0.22), Vector3(0, 0.975, hl - 0.16), "trim")
	_boxm(Vector3(0.05, 0.08, 0.05), Vector3(-hw + 0.20, 0.93, hl - 0.16), "trim")
	_boxm(Vector3(0.05, 0.08, 0.05), Vector3(hw - 0.20, 0.93, hl - 0.16), "trim")
	_boxm(Vector3(0.07, 0.07, 0.16), Vector3(-0.45, 0.25, hl + 0.02), "chrome")
	# Wipers and bonnet vents.
	_boxm(Vector3(0.50, 0.012, 0.02), Vector3(-0.32, belt_f + 0.03, a_z + 0.03), "trim")
	_boxm(Vector3(0.50, 0.012, 0.02), Vector3(0.32, belt_f + 0.03, a_z + 0.03), "trim")
	for side: float in [-1.0, 1.0]:
		_boxm(Vector3(0.22, 0.01, 0.30), Vector3(side * 0.42, 0.835, -1.45), "trim")
	_commit()


func _build_wheels(def: CarDefinition) -> void:
	var tyre := _mat(Color(0.03, 0.03, 0.035), 0.9, 0.0)
	var rim := _mat(Color(0.78, 0.79, 0.81), 0.28, 0.95)
	var dark := _mat(Color(0.05, 0.05, 0.055), 0.6, 0.4)
	var rr := def.wheel_radius
	for i in 4:
		var root := Node3D.new()
		add_child(root)
		var spinner := Node3D.new()
		root.add_child(spinner)
		var outer := -1.0 if i % 2 == 0 else 1.0
		_cyl(spinner, rr, def.wheel_width, 28, tyre, 0.0)
		_cyl(spinner, rr * 0.66, def.wheel_width + 0.006, 24, dark, 0.0)
		_cyl(spinner, rr * 0.70, 0.02, 24, rim, outer * (def.wheel_width * 0.5 - 0.004))
		_cyl(spinner, rr * 0.18, 0.03, 12, rim, outer * (def.wheel_width * 0.5 + 0.004))
		for k in 5:   # five flat spokes
			var spoke := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(0.018, rr * 0.62, rr * 0.2)
			spoke.mesh = box
			spoke.material_override = rim
			spoke.rotation.x = TAU * k / 5.0
			spoke.position = Vector3(outer * (def.wheel_width * 0.5 + 0.002), 0, 0) + Vector3(0, cos(spoke.rotation.x), sin(spoke.rotation.x)) * rr * 0.36
			spinner.add_child(spoke)
		wheel_nodes.append(root)
		wheel_spinners.append(spinner)


func _build_beams(def: CarDefinition) -> void:
	for side: float in [-1.0, 1.0]:
		var beam := SpotLight3D.new()
		beam.position = Vector3(side * 0.58, 0.66, -def.collision_size.z * 0.5 - 0.05)
		beam.rotation_degrees = Vector3(-4.0, -side * 2.0, 0)
		beam.spot_range = 95.0
		beam.spot_angle = 38.0
		beam.spot_attenuation = 0.7
		beam.light_energy = 20.0
		beam.light_color = Color(1.0, 0.93, 0.78)
		beam.shadow_enabled = false
		add_child(beam)
		_beams.append(beam)


func _adopt_paint(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m != null and m.resource_name.to_lower().begins_with("paint"):
				mi.set_surface_override_material(s, paint_material)
	for child in node.get_children():
		_adopt_paint(child)


# ---------------------------------------------------------------- mesh helpers
static func _mat(color: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func _zy(p: Vector2, x: float) -> Vector3:
	return Vector3(x, p.y, p.x)


func _tool(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools[key] = st
	return _tools[key]


## One flat triangle. The winding and normal are both turned to face away from `centre`, so callers
## never have to think about vertex order.
func _tri(key: String, a: Vector3, b: Vector3, c: Vector3, centre := Vector3(0, 0.6, 0)) -> void:
	var st := _tool(key)
	var n := (c - a).cross(b - a).normalized()
	if n.dot((a + b + c) / 3.0 - centre) < 0.0:
		n = -n
		var swap := b
		b = c
		c = swap
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)


func _quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(key, a, b, c)
	_tri(key, a, c, d)


## A flat strip from a to b, `width` wide.
func _strip(key: String, a: Vector3, b: Vector3, width: Vector3) -> void:
	_quad(key, a, b, b + width, a + width)


func _slab(key: String, centre: Vector3, size: Vector3) -> void:
	_boxm(size, centre, key)


func _boxm(size: Vector3, pos: Vector3, key: String) -> void:
	var h := size * 0.5
	var c: Array[Vector3] = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				c.append(pos + Vector3(sx * h.x, sy * h.y, sz * h.z))
	for f: Array in [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]:
		_tri(key, c[f[0]], c[f[1]], c[f[2]], pos)
		_tri(key, c[f[0]], c[f[2]], c[f[3]], pos)


func _commit() -> void:
	var mesh := ArrayMesh.new()
	for key: String in _tools:
		(_tools[key] as SurfaceTool).commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, _mats[key])
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	_tools.clear()


static func _cyl(parent: Node3D, radius: float, height: float, segments: int, mat: Material, x: float) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = segments
	var mi := MeshInstance3D.new()
	mi.mesh = cyl
	mi.rotation.z = PI * 0.5
	mi.position.x = x
	mi.material_override = mat
	parent.add_child(mi)
