class_name CarVisual
extends Node3D
## Placeholder car body built from primitives (a boxy three-box saloon).
## Replaced by a real model in the graphics milestone; the paint API stays the same.

var wheel_nodes: Array[Node3D] = []
var wheel_spinners: Array[Node3D] = []
var paint_material := StandardMaterial3D.new()


func build(def: CarDefinition) -> void:
	paint_material.albedo_color = def.paint
	paint_material.metallic = 0.55
	paint_material.roughness = 0.32
	paint_material.clearcoat_enabled = true
	paint_material.clearcoat = 0.8
	paint_material.clearcoat_roughness = 0.1

	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.03, 0.04, 0.05)
	glass.roughness = 0.08
	glass.metallic = 0.4
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.05, 0.05, 0.055)
	trim.roughness = 0.6
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(0.95, 0.93, 0.85)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.95, 0.8)
	lamp.emission_energy_multiplier = 0.6
	var tail := StandardMaterial3D.new()
	tail.albedo_color = Color(0.5, 0.02, 0.02)
	tail.emission_enabled = true
	tail.emission = Color(1.0, 0.05, 0.03)
	tail.emission_energy_multiplier = 0.5

	var w := def.collision_size.x
	var l := def.collision_size.z
	# Lower body, bonnet/boot deck, cabin, bumpers, lights.
	_box(Vector3(w, 0.42, l), Vector3(0, 0.50, 0), paint_material)
	_box(Vector3(w - 0.02, 0.16, l - 0.06), Vector3(0, 0.79, 0), paint_material)
	_box(Vector3(w - 0.14, 0.44, l * 0.47), Vector3(0, 1.08, 0.15), glass)
	_box(Vector3(w - 0.18, 0.05, l * 0.42), Vector3(0, 1.32, 0.15), paint_material)
	_box(Vector3(w + 0.04, 0.2, 0.18), Vector3(0, 0.36, -l * 0.5 + 0.05), trim)
	_box(Vector3(w + 0.04, 0.2, 0.18), Vector3(0, 0.36, l * 0.5 - 0.05), trim)
	_box(Vector3(w + 0.03, 0.08, l * 0.62), Vector3(0, 0.44, 0), trim)
	_box(Vector3(w * 0.9, 0.04, 0.3), Vector3(0, 0.9, l * 0.5 - 0.2), paint_material)   # boot spoiler
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.36, 0.13, 0.05), Vector3(side * (w * 0.5 - 0.24), 0.66, -l * 0.5 - 0.01), lamp)
		_box(Vector3(0.42, 0.14, 0.05), Vector3(side * (w * 0.5 - 0.26), 0.68, l * 0.5 + 0.01), tail)

	var tyre := StandardMaterial3D.new()
	tyre.albedo_color = Color(0.04, 0.04, 0.045)
	tyre.roughness = 0.9
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.75, 0.76, 0.78)
	rim.metallic = 0.9
	rim.roughness = 0.3
	for i in 4:
		var root := Node3D.new()
		add_child(root)
		var spinner := Node3D.new()
		root.add_child(spinner)
		var cyl := CylinderMesh.new()
		cyl.top_radius = def.wheel_radius
		cyl.bottom_radius = def.wheel_radius
		cyl.height = def.wheel_width
		cyl.radial_segments = 24
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.rotation.z = PI * 0.5
		mi.material_override = tyre
		spinner.add_child(mi)
		var hub := CylinderMesh.new()
		hub.top_radius = def.wheel_radius * 0.62
		hub.bottom_radius = def.wheel_radius * 0.62
		hub.height = def.wheel_width + 0.01
		hub.radial_segments = 5   # visible spin
		var hi := MeshInstance3D.new()
		hi.mesh = hub
		hi.rotation.z = PI * 0.5
		hi.material_override = rim
		spinner.add_child(hi)
		wheel_nodes.append(root)
		wheel_spinners.append(spinner)


func set_paint(color: Color) -> void:
	paint_material.albedo_color = color


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
