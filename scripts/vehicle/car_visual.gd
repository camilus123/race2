class_name CarVisual
extends Node3D
## A car's looks: body, wheels, lamps, plates, dents. The player's car and its ghost show the model in the
## car's folder (body.glb and look.json, see CarModel); the other cars on the road have a body generated in
## code. A model dropped at mods/cars/<id>/body.glb replaces either; any material in it whose name starts
## with "paint" takes the chosen paint colour.

var wheel_nodes: Array[Node3D] = []
var wheel_spinners: Array[Node3D] = []
var paint_material := StandardMaterial3D.new()

var _coat: ShaderMaterial       # the paint of a car with a model of its own
static var snow_falls := 0.0    # how hard it snows and how much lies, for the snow on the cars that are driven
static var snow_lies := 0.0
var snow_on := 0.0              # how much this one carries, 0 to 1. Those that stand by the road have a coat of another kind.
var _snow_shown := 0.0
var _own_paint := Color.TRANSPARENT      # the paint the car comes in, and how much metal is in that (below zero: go by the colour)
var _own_metal := -1.0
var _tail: Material
var _lamp: Material
static var beam_share := 1.0            # of the headlights' strength: by day on snow they would only dazzle
var _beams: Array[SpotLight3D] = []
var _lights_on := false
var _lit_once := false
var _braking := false
var _tools: Dictionary = {}     # material key -> SurfaceTool
var _mats: Dictionary = {}
var _hw := 0.86
var _hl := 2.23
var _warp_on := false
static var _wheel_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _one_cache: Dictionary = {}       # the same as one mesh, see draw_as_one()
static var _shape_cache: Dictionary = {}     # body shape -> what _build_body() makes of it
var _section_shade := PackedFloat32Array()
var contact_shadow: MeshInstance3D
var style := "saloon"           # body shape: saloon, estate, hatch or van. Set before build().
var damaged := false
var modelled := false           # show the car's own model, if its folder has one. Set before build().
var beams_allowed := true       # false: the lamps glow but throw no light (a graphics option)

var _amber: Array[Material] = []    # left and right indicators
var _blink_l := false
var _blink_r := false
var _glass: StandardMaterial3D
var _body_mi: MeshInstance3D
var _arrays: Array = []         # the body's surfaces as built, kept so that dents can be pressed in
var _array_keys: Array = []     # which part each of those surfaces is ("glass", "paint", ...)
var _cabin_shape: Array = []    # half width at the belt line and at the roof, height of the belt line and of the roof
static var european := false    # plates white at both ends, with a blue strip; set with the track
static var plate_arms := {}     # where the cars are from: name in SHIELDS -> how often. With it the plates are Slovenian ones
const PLATE_SIGNS := "ABCDEFGHJKLMNPRSTUVZ0123456789-"      # as in tools/signbuilder/build_plates.py
const SHIELDS := {              # the arms on Slovenian plates: the area they belong to, and their place in the picture
	"ljubljana": ["LJ", 0], "domzale": ["LJ", 1], "kamnik": ["LJ", 2], "kranj": ["KR", 3], "jesenice": ["KR", 4],
	"nova_gorica": ["GO", 5], "tolmin": ["GO", 6], "koper": ["KP", 7], "piran": ["KP", 8], "izola": ["KP", 9]}
var _pristine: Array = []       # the same before any damage, while there is damage

const NEAR_END := 16.0          # metres up to which the model is shown in full, and up to which in half detail
const MIDDLE_END := 55.0
const LID_TIME := 0.7           # seconds for lamps that fold away to rise
var _model: CarModel
var _with_inside: Dictionary = {}       # number of a level, see the next -> node of the model, for those with an inside
var _levels: Array = []         # of the model, near to far: [instance, own mesh or null, surfaces]
var _whole: Array = []          # those surfaces before any damage, while there is damage
var _task := -1                 # the dents being worked out on another thread
var _waiting: Array = []        # dents that arrived meanwhile
var _repairs := 0
var _lids: Node3D               # lamps that fold away, turning about their hinge; null if there are none
var _lift := 0.0                # how far up they are, 0 to 1
var _lift_to := 0.0
var _plate_lit: ShaderMaterial   # the rear plate with its lamp, where the plates are Slovenian ones
var _on_plates: Array = []      # what is written on the plates: node, its place on an undamaged car, surface


## xtras adds the things only a solid car has: number plates and the dark patch on the road under it.
func build(def: CarDefinition, extras := true) -> void:
	_own_paint = def.paint
	_own_metal = def.paint_metal
	paint_material.albedo_color = def.paint
	paint_material.metallic = 0.15
	paint_material.roughness = 0.32
	paint_material.clearcoat_enabled = true
	paint_material.clearcoat = 0.5
	paint_material.clearcoat_roughness = 0.08
	paint_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint_material.vertex_color_use_as_albedo = true   # grime and shading baked into the shell
	_mats["paint"] = paint_material
	_mats["body"] = paint_material
	var glass := _mat(Color(0.035, 0.055, 0.06, 0.8), 0.04, 0.0)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic_specular = 0.9
	_mats["glass"] = glass
	_glass = glass
	_mats["cabin"] = _mat(Color(0.045, 0.045, 0.05), 0.95, 0.0)
	_mats["seat"] = _lens(_mat(Color(0.16, 0.16, 0.18), 0.95, 0.0), "cloth", 9.0)
	_mats["mirror"] = _mat(Color(0.55, 0.6, 0.65), 0.05, 1.0)
	_mats["fog"] = _lens(_mat(Color(0.95, 0.85, 0.45), 0.12, 0.3), "ribs", 11.0)
	_mats["clear"] = _lens(_mat(Color(0.82, 0.82, 0.8), 0.2, 0.2), "grid", 14.0)
	_mats["reflector"] = _lens(_mat(Color(0.30, 0.02, 0.02), 0.2, 0.0), "grid", 22.0)
	_mats["plate_f"] = _mat(Color(0.88, 0.88, 0.86), 0.4, 0.0)
	_mats["plate_r"] = _mat(Color(0.88, 0.88, 0.86) if european else Color(0.88, 0.72, 0.12), 0.4, 0.0)
	_mats["trim"] = _mat(Color(0.035, 0.035, 0.04), 0.65, 0.0)
	_mats["chrome"] = _mat(Color(0.8, 0.8, 0.82), 0.25, 1.0)
	_mats["grille"] = _lens(_mat(Color(0.5, 0.5, 0.52), 0.6, 0.3), "mesh", 26.0)
	var lamp := _lens(_mat(Color(0.9, 0.9, 0.86), 0.1, 0.3), "ribs", 11.0)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.95, 0.82)
	lamp.emission_texture = _texture("ribs")
	lamp.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	_lamp = lamp
	_mats["lamp"] = lamp
	var tail := _lens(_mat(Color(0.55, 0.012, 0.012), 0.3, 0.0), "grid", 14.0)
	tail.emission_enabled = true
	tail.emission = Color(1.0, 0.03, 0.015)
	tail.emission_texture = _texture("grid")
	tail.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # added, the white pattern washed the red out to pink
	_tail = tail
	_mats["tail"] = tail
	for key: String in ["amber_l", "amber_r"]:
		var amber := _lens(_mat(Color(0.9, 0.45, 0.05), 0.25, 0.0), "grid", 14.0)
		amber.emission_enabled = true
		amber.emission = Color(1.0, 0.5, 0.05)
		amber.emission_energy_multiplier = 0.0
		_mats[key] = amber
		_amber.append(amber)
	set_process(false)

	var custom: String = Data.resolve("cars/%s/body.glb" % def.id)
	var from_mod := custom.begins_with(Data.mods_dir())
	if modelled or from_mod:
		_model = CarModel.read(custom)
	if _model != null:
		_show_model(extras)
	elif from_mod and FileAccess.file_exists(custom) and DisplayServer.get_name() != "headless":
		var scene := ModelLoader.load_scene(custom)
		if scene != null:
			add_child(scene)
			_adopt_paint(scene)
	if get_child_count() == 0:
		# There are a few shapes only and many cars of each: a shape is worked out once.
		var kind := "%s %s %s %s %s" % [style, def.collision_size, def.front_z, def.rear_z, def.wheel_radius]
		if _shape_cache.has(kind):
			var known: Array = _shape_cache[kind]
			_hw = known[0]
			_hl = known[1]
			_warp_on = known[2]
			_cabin_shape = (known[3] as Array).duplicate()
			_array_keys = (known[4] as Array).duplicate()
			_arrays = (known[5] as Array).duplicate(true)     # its own, for dents
			_show_body()
		else:
			_build_body(def)
			_shape_cache[kind] = [_hw, _hl, _warp_on, _cabin_shape.duplicate(), _array_keys.duplicate(), _arrays.duplicate(true)]
	if _model != null:
		_show_model_wheels(def, extras and modelled)
	else:
		_build_wheels(def)
	_build_beams(def)
	if extras and DisplayServer.get_name() != "headless":
		_build_extras(def)
	set_lights(false)
	set_braking(false)


## The most snow that stays on a car that is driven: some of what lay on it before it set off, more while it snows.
static func most_snow() -> float:
	return clampf(maxf(0.45 * snow_lies, 0.8 * smoothstep(0.0, 0.5, snow_falls)), 0.0, 1.0)


## Snow gathers over minutes and goes within one under a roof. `roof`: how far inside a tunnel the car is, 0 to 1.
func gather_snow(dt: float, roof: float) -> void:
	var most := most_snow() * (1.0 - roof)
	if snow_on < most:
		snow_on = minf(snow_on + dt * (0.002 + 0.012 * snow_falls), most)
	else:
		snow_on = maxf(snow_on - dt * 0.02, most)
	_show_snow()


func set_snow(amount: float) -> void:
	snow_on = amount
	_show_snow()


## Handed on in small steps, so that hardly any frame has something to do.
func _show_snow() -> void:
	var now := snappedf(snow_on, 0.01)
	if now == _snow_shown:
		return
	_snow_shown = now
	for mi in _snowy_parts():
		mi.set_instance_shader_parameter("coat", now)


## What has paint and can hold snow: not the wheels.
func _snowy_parts() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for l: Array in _levels:
		var mi := l[0] as MeshInstance3D
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			out.append(mi)
	return out


func set_paint(color: Color) -> void:
	paint_material.albedo_color = color
	if _coat != null:
		_coat.set_shader_parameter("paint", color)
		_coat.set_shader_parameter("flakes", _flakes(color))


## How much metal is in a paint: all greys between nearly black and nearly white are silver, colours are not.
## A car can say otherwise for the paint it comes in.
func _flakes(color: Color) -> float:
	if _own_metal >= 0.0 and color.is_equal_approx(_own_paint):
		return clampf(_own_metal, 0.0, 1.0)
	return _usual_flakes(color)


static func _usual_flakes(color: Color) -> float:
	return smoothstep(0.22, 0.12, color.s) * smoothstep(0.2, 0.38, color.v) * smoothstep(0.86, 0.74, color.v)


## How brightly a lamp shines, whichever way its material is made.
static func _shine(m: Material, energy: float) -> void:
	if m is ShaderMaterial:
		(m as ShaderMaterial).set_shader_parameter("energy", energy)
	else:
		(m as StandardMaterial3D).emission_energy_multiplier = energy


func set_lights(on: bool) -> void:
	raise_lamps(on)
	_share_beams()
	var shine := on and beams_allowed and (_lids == null or _lift > 0.6)
	if on == _lights_on and (_beams.is_empty() or _beams[0].visible == shine) and _lit_once:
		return
	_lit_once = true
	_lights_on = on
	for beam in _beams:
		beam.visible = shine
	# The generated cars' flat lamps always glow a little, or they would look like holes; a bowl does not need it.
	_shine(_lamp, 4.0 if on else (0.25 if _model == null else 0.0))
	if _model != null:
		(_mats["plate_r"] as StandardMaterial3D).emission_energy_multiplier = 0.16 if on else 0.0      # the lamp over it
	_light_plate(on)
	_update_tail()


func _share_beams() -> void:
	for beam in _beams:
		if not beam.has_meta("full"):
			beam.set_meta("full", beam.light_energy)
		var energy: float = float(beam.get_meta("full")) * beam_share
		if absf(beam.light_energy - energy) > 0.01:
			beam.light_energy = energy


## Lamps that fold away rise or go down; at once on a car that has only just been made.
func raise_lamps(on: bool) -> void:
	if _lids == null or (_lift_to == (1.0 if on else 0.0) and _lit_once):
		return
	_lift_to = 1.0 if on else 0.0
	if not _lit_once:
		_lift = _lift_to
		_turn_lids()
	set_process(true)


func _turn_lids() -> void:
	_lids.rotation.x = deg_to_rad(float(_model.facts["popup"][2])) * smoothstep(0.0, 1.0, _lift)


## One wide beam in place of two, which fades out with distance: for the other cars on the road,
## whose headlights should light the road without costing much.
func single_beam() -> void:
	if _beams.size() < 2:
		return
	_beams[1].free()
	_beams.resize(1)
	var beam := _beams[0]
	beam.position.x = 0.0
	beam.rotation_degrees = Vector3(-5.0, 0, 0)
	beam.spot_range = 60.0
	beam.spot_angle = 44.0
	beam.light_energy = 16.0
	beam.remove_meta("full")
	beam.light_specular = 0.3
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 260.0
	beam.distance_fade_length = 60.0


## Its beam lights the road only near the camera, for where there are many of them: the lamps glow further on.
func near_beams() -> void:
	for beam in _beams:
		beam.distance_fade_enabled = true
		beam.distance_fade_begin = 110.0
		beam.distance_fade_length = 40.0


## Removes the headlight beams (the lamps still glow), for cars that are only scenery.
func drop_beams() -> void:
	for beam in _beams:
		beam.free()
	_beams.clear()


## Flashes the indicators on one side, or both as hazard lights.
func set_blink(left: bool, right: bool) -> void:
	if left == _blink_l and right == _blink_r:
		return
	_blink_l = left
	_blink_r = right
	set_process(left or right or _lift != _lift_to)
	_update_blink()


func _process(dt: float) -> void:
	_update_blink()
	if _lift != _lift_to:
		_lift = move_toward(_lift, _lift_to, dt / LID_TIME)
		_turn_lids()
	elif not _blink_l and not _blink_r:
		set_process(false)


func _update_blink() -> void:
	var on := Time.get_ticks_msec() % 760 < 400
	_shine(_amber[0], 6.0 if _blink_l and on else 0.0)
	_shine(_amber[1], 6.0 if _blink_r and on else 0.0)


## Glass and cabin trim that pokes out of the cabin: every point of them must lie within the
## outline of the cabin (which narrows from the belt line to the roof) and have a twin on the
## other side of the car. Returns a description of each point that does not; empty when all is well.
func stray_points() -> Array:
	var out: Array = []
	if _model != null:
		return _stray_model_points()
	if _cabin_shape.is_empty():
		return out
	var bw: float = _cabin_shape[0]
	var tw: float = _cabin_shape[1]
	var belt: float = _cabin_shape[2]
	var top: float = _cabin_shape[3]
	for k in _arrays.size():
		var key := String(_array_keys[k])
		if key != "glass" and key != "cabin":
			continue
		var verts: PackedVector3Array = _arrays[k][Mesh.ARRAY_VERTEX]
		for v in verts:
			var wide := lerpf(bw, tw, clampf((v.y - belt) / (top - belt), 0.0, 1.0)) + 0.02
			if absf(v.x) > wide or v.y > top + 0.02:
				out.append("%s at (%.2f, %.2f, %.2f) is outside the cabin, which is %.2f m to a side there" % [key, v.x, v.y, v.z, wide])
			elif key == "glass" and not damaged:
				var twin := false
				for u in verts:
					if u.distance_squared_to(Vector3(-v.x, v.y, v.z)) < 1e-6:
						twin = true
						break
				if not twin:
					out.append("glass at (%.2f, %.2f, %.2f) has no twin on the other side" % [v.x, v.y, v.z])
	return out


## Presses a dent into the body around a point (in the car's own space), pushing along dir.
func dent(at: Vector3, dir: Vector3, depth: float) -> void:
	if _model != null:
		_dent_model(at, dir, depth)
		return
	if _body_mi == null or _arrays.is_empty():
		return
	if _pristine.is_empty():
		_pristine = _arrays.duplicate(true)
	damaged = true
	# The collision box is taller and squarer than the body: bring the point onto the bodywork.
	at.y = clampf(at.y, 0.38, 0.68)
	at.z = clampf(at.z, -_hl, _hl)
	at.x = clampf(at.x, -_hw, _hw) * (0.55 if absf(at.z) > _hl - 0.35 else 1.0)
	var radius := 0.55 + depth * 1.8
	for arrays: Array in _arrays:
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var cols := PackedColorArray()
		if arrays[Mesh.ARRAY_COLOR] != null:
			cols = arrays[Mesh.ARRAY_COLOR]
		for i in v.size():
			if absf(v[i].z - at.z) >= radius:
				continue
			var dist := v[i].distance_to(at)
			if dist >= radius:
				continue
			var k := 1.0 - dist / radius
			k = k * k * (3.0 - 2.0 * k)
			# The same crumple for every vertex at the same place, so the surface does not tear.
			var p := v[i]
			var h1 := fposmod(sin(p.x * 37.1 + p.y * 91.7 + p.z * 53.3) * 4375.5, 1.0)
			var h2 := fposmod(sin(p.x * 71.3 + p.y * 17.9 + p.z * 29.1) * 2531.7, 1.0)
			v[i] = p + dir * (depth * k * (0.35 + 0.65 * h1)) + Vector3(0, (h2 - 0.5) * depth * 0.5 * k, 0)
			nm[i] = (nm[i] + Vector3(h1 - 0.5, h2 - 0.5, h1 * h2 - 0.25) * (2.4 * k)).normalized()
			if cols.size() == v.size():
				cols[i] = cols[i].darkened(0.3 * k * h2)     # scuffed paint
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = nm
		if cols.size() == v.size():
			arrays[Mesh.ARRAY_COLOR] = cols
	_rebuild_body()


func set_cracked(on: bool) -> void:
	if _glass == null:
		return
	damaged = damaged or on
	_crack(_glass, on)


## A copy of the glass as it is when cracked, so that it can be drawn once ahead of time.
func cracked_glass() -> StandardMaterial3D:
	var m := _glass.duplicate() as StandardMaterial3D
	_crack(m, true)
	return m


static func _crack(_glass: StandardMaterial3D, on: bool) -> void:
	_glass.albedo_texture = _texture("crack") if on else null
	_glass.uv1_triplanar = on
	_glass.uv1_scale = Vector3.ONE * 0.55
	_glass.albedo_color = Color(1, 1, 1, 0.86) if on else Color(0.035, 0.055, 0.06, 0.8)


## Undoes dents and cracked glass.
func repair() -> void:
	if not _pristine.is_empty():
		_arrays = _pristine
		_pristine = []
		_rebuild_body()
	_repair_model()
	set_cracked(false)
	damaged = false


func _rebuild_body() -> void:
	var mesh := _body_mi.mesh as ArrayMesh
	var mats: Array = []
	for s in mesh.get_surface_count():
		mats.append(mesh.surface_get_material(s))
	mesh.clear_surfaces()
	for s in _arrays.size():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays[s])
		mesh.surface_set_material(s, mats[s])


func set_braking(on: bool) -> void:
	if on != _braking:
		_braking = on
		_update_tail()


func _update_tail() -> void:
	_shine(_tail, 5.0 if _braking else (1.2 if _lights_on else (0.15 if _model == null else 0.0)))


# ---------------------------------------------------------------- body
## The shell is lofted: a cross-section (sill, curved side, rounded shoulder, crowned top) is swept
## from the front air dam, over the bonnet, under the cabin and over the boot to the rear bumper,
## with the wheel arches cut into its lower edge. Everything is then bent a little in plan so the
## nose and tail narrow and their corners are rounded.
func _build_body(def: CarDefinition) -> void:
	var w := def.collision_size.x
	var hw := w * 0.5
	var hl := def.collision_size.z * 0.5
	var r := def.wheel_radius + 0.07
	var fz := def.front_z
	var rz := def.rear_z
	var axle := def.wheel_radius
	_hw = hw
	_hl = hl
	_warp_on = true
	# The cabin: where the glass starts and ends, and how tall and how tucked in the roof is.
	var top_y := 1.37
	var a_z := -0.98; var b_z := -0.36; var c_z := 0.78; var d_z := 1.22
	var tuck := 0.20
	match style:
		"estate":
			c_z = hl - 0.42
			d_z = hl - 0.07
		"hatch":
			c_z = hl - 0.66
			d_z = hl - 0.12
		"van":
			top_y = 1.78
			b_z = -0.62
			c_z = hl - 0.2
			d_z = hl - 0.05
			tuck = 0.1

	# ---- shell
	var front := -hl
	# [z, top height, crown, new crease] from the bottom of the air dam up the nose.
	var rings: Array = [
		[front, 0.18, 0.0, false], [front, 0.34, 0.0, false], [front, 0.50, 0.0, true],
		[front + 0.03, 0.535, 0.0, true], [front + 0.04, 0.585, 0.0, true], [front + 0.052, 0.715, 0.0, true],
	]
	var top_line := [Vector2(front + 0.09, 0.742), Vector2(front + 0.5, 0.792), Vector2(-1.3, 0.838), Vector2(-0.98, 0.868),
		Vector2(0.0, 0.885), Vector2(1.22, 0.90), Vector2(hl - 0.4, 0.925), Vector2(hl - 0.10, 0.93)]
	var zs: Array[float] = []
	var z := front + 0.09
	while z < hl - 0.10:
		zs.append(z)
		z += 0.075
	zs.append(hl - 0.10)
	for arch: float in [fz, rz]:
		for k in 15:
			zs.append(arch + cos(PI * k / 14.0) * r)
	zs.sort()
	for zi in zs.size():
		if zi > 0 and zs[zi] - zs[zi - 1] < 0.004:
			continue
		var zz: float = zs[zi]
		var yt := 0.0
		for k in top_line.size() - 1:
			if zz >= top_line[k].x - 0.0001 and zz <= top_line[k + 1].x + 0.0001:
				yt = lerpf(top_line[k].y, top_line[k + 1].y, smoothstep(top_line[k].x, top_line[k + 1].x, zz))
		var crown := 0.022 * minf(minf(zz - front - 0.09, hl - 0.10 - zz) / 0.3, 1.0)
		crown *= 1.0 - smoothstep(-1.2, -0.98, zz) * (1.0 - smoothstep(d_z, d_z + 0.23, zz))   # flat under the cabin
		rings.append([zz, yt, crown, false])
	rings.append_array([[hl - 0.04, 0.915, 0.0, true], [hl - 0.012, 0.80, 0.0, false], [hl, 0.57, 0.0, true],
		[hl + 0.035, 0.545, 0.0, true], [hl + 0.04, 0.34, 0.0, false], [hl + 0.01, 0.25, 0.0, false]])
	var st := _tool("body")
	var group := 0
	var prev := PackedVector3Array()
	var prev_cols := PackedFloat32Array()
	for ring: Array in rings:
		var rz_ring: float = ring[0]
		var yb := 0.20
		if rz_ring < fz - r:
			yb = 0.18
		elif rz_ring > rz + r:
			yb = 0.25
		for arch: float in [fz, rz]:
			var dz := absf(rz_ring - arch)
			if dz < r:
				yb = maxf(yb, axle + sqrt(r * r - dz * dz))
		var pts := _section(rz_ring, minf(yb, ring[1]), ring[1], ring[2])
		var cols := _section_shade.duplicate()
		if not prev.is_empty():
			st.set_smooth_group(group)
			for k in pts.size() - 1:
				_loft_tri(st, prev[k], prev[k + 1], pts[k + 1], prev_cols[k], prev_cols[k + 1], cols[k + 1])
				_loft_tri(st, prev[k], pts[k + 1], pts[k], prev_cols[k], cols[k + 1], cols[k])
		prev_cols = cols
		if ring[3]:
			group += 1
		prev = pts
	# Floor, and dark liners inside the arches.
	_boxm(Vector3(w - 0.12, 0.02, hl * 2.0 - 0.3), Vector3(0, 0.235, 0), "trim")
	for arch: float in [fz, rz]:
		_boxm(Vector3(w - 0.5, 0.5, r * 2.0 - 0.04), Vector3(0, 0.44, arch), "trim")

	# ---- cabin: tinted glass all round, painted roof and pillars laid over it, seats inside
	var bw := hw - 0.045    # half width at the belt line
	var tw := hw - tuck     # half width at the roof
	var belt_f := 0.868; var belt_r := 0.90
	_cabin_shape = [bw, tw, belt_f, top_y]
	for side: float in [-1.0, 1.0]:
		_quad("glass", Vector3(side * bw, belt_f, a_z), Vector3(side * tw, top_y, b_z), Vector3(side * tw, top_y, c_z), Vector3(side * bw, belt_r, d_z))
	_quad("glass", Vector3(-bw, belt_f, a_z), Vector3(bw, belt_f, a_z), Vector3(tw, top_y, b_z), Vector3(-tw, top_y, b_z))
	_quad("glass", Vector3(-bw, belt_r, d_z), Vector3(bw, belt_r, d_z), Vector3(tw, top_y, c_z), Vector3(-tw, top_y, c_z))
	_slab("paint", Vector3(0, top_y + 0.012, (b_z + c_z) * 0.5), Vector3(tw * 2.0 + 0.03, 0.03, c_z - b_z + 0.03))
	# The headlining. (Its front left corner was once given the width of the belt line instead of
	# the roof, and stuck out past the roof above the door mirror as a dark triangle.)
	_quad("cabin", Vector3(-tw + 0.01, top_y - 0.004, b_z), Vector3(tw - 0.01, top_y - 0.004, b_z),
		Vector3(tw - 0.01, top_y - 0.004, c_z), Vector3(-tw + 0.01, top_y - 0.004, c_z))
	for side: float in [-1.0, 1.0]:
		var o := side * 0.008
		# A pillar, B pillar, thick C pillar, roof rail and a black frame along the belt.
		_strip("paint", Vector3(side * bw + o, belt_f, a_z), Vector3(side * tw + o, top_y, b_z), Vector3(0, 0, 0.08))
		_strip("paint", Vector3(side * bw + o, belt_r, d_z), Vector3(side * tw + o, top_y, c_z), Vector3(0, 0, -0.27 if style == "saloon" else -0.11))
		var mid_z := 0.14
		var mid_belt := lerpf(belt_f, belt_r, (mid_z - a_z) / (d_z - a_z))
		_strip("trim", Vector3(side * bw + o, mid_belt, mid_z), Vector3(side * tw + o, top_y, mid_z), Vector3(0, 0, 0.08))
		if style == "estate":
			var pz := 1.08
			_strip("paint", Vector3(side * bw + o, lerpf(belt_f, belt_r, (pz - a_z) / (d_z - a_z)), pz), Vector3(side * tw + o, top_y, pz), Vector3(0, 0, 0.09))
		elif style == "van":
			# Panelled sides behind the front doors, and a panel under a small back window.
			_quad("paint", Vector3(side * bw + o, mid_belt, mid_z), Vector3(side * tw + o, top_y, mid_z), Vector3(side * tw + o, top_y, c_z), Vector3(side * bw + o, belt_r, d_z))
		_strip("paint", Vector3(side * tw + o, top_y - 0.05, b_z), Vector3(side * tw + o, top_y - 0.05, c_z), Vector3(side * 0.02, 0.06, 0))
		_strip("trim", Vector3(side * (bw + 0.003) + o, belt_f, a_z), Vector3(side * (bw + 0.003) + o, belt_r, d_z), Vector3(-side * 0.012, 0.028, 0))
		# Windscreen and rear-window edge pillars seen from the front and back.
		_strip("paint", Vector3(side * (bw - 0.05), belt_f + 0.004, a_z - 0.008), Vector3(side * (tw - 0.05), top_y, b_z - 0.008), Vector3(side * 0.06, 0, 0))
		_strip("paint", Vector3(side * (bw - 0.05), belt_r + 0.004, d_z + 0.008), Vector3(side * (tw - 0.05), top_y, c_z + 0.008), Vector3(side * 0.06, 0, 0))
		# Door mirror, handles, rubbing strip, side skirt.
		_boxm(Vector3(0.11, 0.09, 0.15), Vector3(side * (hw + 0.06), 0.94, a_z + 0.17), "paint")
		_boxm(Vector3(0.012, 0.075, 0.13), Vector3(side * (hw + 0.065), 0.94, a_z + 0.245), "mirror")
		_boxm(Vector3(0.05, 0.035, 0.05), Vector3(side * (hw - 0.01), 0.90, a_z + 0.16), "trim")
		for hz: float in [-0.04, 0.84]:
			_boxm(Vector3(0.016, 0.028, 0.13), Vector3(side * (_side_x(0.775) + 0.004), 0.775, hz), "trim")
		var between := rz - fz - r * 2.0
		_boxm(Vector3(0.014, 0.055, between - 0.02), Vector3(side * (_side_x(0.50) + 0.004), 0.50, (fz + rz) * 0.5), "trim")
		_boxm(Vector3(0.014, 0.055, hl + fz - r - 0.16), Vector3(side * (_side_x(0.50) + 0.004), 0.50, (fz - r - hl + 0.12) * 0.5), "trim")
		_boxm(Vector3(0.014, 0.055, hl - rz - r - 0.14), Vector3(side * (_side_x(0.50) + 0.004), 0.50, (rz + r + hl - 0.10) * 0.5), "trim")
		_boxm(Vector3(0.045, 0.085, between - 0.01), Vector3(side * (_side_x(0.24) + 0.004), 0.238, (fz + rz) * 0.5), "paint")
		# Door shut lines following the curve of the side.
		for sz: float in [a_z + 0.05, mid_z + 0.04, 0.96]:
			for k in 6:
				var y0 := lerpf(0.29, 0.865, k / 6.0)
				var y1 := lerpf(0.29, 0.865, (k + 1) / 6.0)
				_strip("trim", Vector3(side * (_side_x(y0) + 0.003), y0, sz), Vector3(side * (_side_x(y1) + 0.003), y1, sz), Vector3(0, 0, 0.012))
		# Front: one wide slim lamp unit each side with an amber corner, fog lamps in the air dam.
		_boxm(Vector3(0.50, 0.115, 0.02), Vector3(side * 0.53, 0.65, front + 0.034), "trim")
		_boxm(Vector3(0.47, 0.092, 0.02), Vector3(side * 0.515, 0.65, front + 0.026), "lamp")
		_boxm(Vector3(0.006, 0.092, 0.022), Vector3(side * 0.50, 0.65, front + 0.025), "trim")
		_boxm(Vector3(0.11, 0.092, 0.02), Vector3(side * 0.795, 0.65, front + 0.03), "amber_l" if side < 0.0 else "amber_r")
		_boxm(Vector3(0.25, 0.10, 0.02), Vector3(side * 0.56, 0.31, front - 0.002), "trim")
		_boxm(Vector3(0.21, 0.07, 0.02), Vector3(side * 0.56, 0.31, front - 0.008), "fog")
		# Rear: wide lamp clusters, red with an amber outer corner and a clear inner lamp.
		_boxm(Vector3(0.54, 0.17, 0.02), Vector3(side * 0.565, 0.69, hl + 0.002), "trim")
		_boxm(Vector3(0.30, 0.15, 0.02), Vector3(side * 0.53, 0.69, hl + 0.008), "tail")
		_boxm(Vector3(0.12, 0.15, 0.02), Vector3(side * 0.755, 0.69, hl + 0.008), "amber_l" if side < 0.0 else "amber_r")
		_boxm(Vector3(0.07, 0.15, 0.02), Vector3(side * 0.34, 0.69, hl + 0.008), "clear")
		_boxm(Vector3(0.52, 0.004, 0.022), Vector3(side * 0.565, 0.69, hl + 0.009), "trim")
		# Boot spoiler ends and stalks.
		if style == "saloon":
			_boxm(Vector3(0.03, 0.075, 0.19), Vector3(side * (hw - 0.075), 0.965, hl - 0.135), "paint")
		# Front seats and head restraints.
		_boxm(Vector3(0.44, 0.30, 0.11), Vector3(side * 0.36, 1.04, 0.10), "seat")
		_boxm(Vector3(0.22, 0.13, 0.08), Vector3(side * 0.36, 1.24, 0.11), "seat")
		_boxm(Vector3(0.20, 0.11, 0.07), Vector3(side * 0.40, 1.185, 0.83), "seat")
	# Nose panel slot, bumper inserts, intake, plates, tail panel, spoiler, exhaust.
	_boxm(Vector3(0.52, 0.022, 0.02), Vector3(0, 0.655, front + 0.036), "trim")
	_boxm(Vector3(0.52, 0.022, 0.02), Vector3(0, 0.615, front + 0.036), "trim")
	_boxm(Vector3(w - 0.02, 0.03, 0.02), Vector3(0, 0.455, front - 0.003), "trim")
	_boxm(Vector3(0.62, 0.075, 0.02), Vector3(0, 0.31, front - 0.003), "grille")
	_boxm(Vector3(0.62, 0.03, 0.02), Vector3(0, 0.225, front - 0.003), "grille")
	_boxm(Vector3(0.50, 0.11, 0.012), Vector3(0, 0.41, front - 0.01), "plate_f")
	_boxm(Vector3(0.58, 0.15, 0.02), Vector3(0, 0.69, hl + 0.004), "reflector")
	_boxm(Vector3(w - 0.02, 0.03, 0.02), Vector3(0, 0.47, hl + 0.038), "trim")
	_boxm(Vector3(0.50, 0.11, 0.012), Vector3(0, 0.40, hl + 0.046), "plate_r")
	if style == "saloon":
		_boxm(Vector3(w - 0.15, 0.028, 0.19), Vector3(0, 0.992, hl - 0.135), "paint")
	elif style == "van":
		var half := lerpf(belt_r, top_y, 0.5)
		_quad("paint", Vector3(-bw, belt_r, d_z + 0.006), Vector3(bw, belt_r, d_z + 0.006), Vector3(lerpf(bw, tw, 0.5), half, lerpf(d_z, c_z, 0.5) + 0.006), Vector3(-lerpf(bw, tw, 0.5), half, lerpf(d_z, c_z, 0.5) + 0.006))
	# Exhaust: a dark pipe tucked up under the bumper, its end just showing.
	_boxm(Vector3(0.06, 0.05, 0.16), Vector3(-0.47, 0.262, hl - 0.062), "trim")
	_boxm(Vector3(0.04, 0.03, 0.006), Vector3(-0.47, 0.262, hl + 0.019), "grille")
	# Wipers, cabin floor at the belt line, dashboard, steering wheel, rear seat.
	_boxm(Vector3(0.50, 0.012, 0.02), Vector3(-0.32, belt_f + 0.03, a_z + 0.035), "trim")
	_boxm(Vector3(0.50, 0.012, 0.02), Vector3(0.30, belt_f + 0.03, a_z + 0.035), "trim")
	_quad("cabin", Vector3(-bw + 0.01, belt_f + 0.004, a_z + 0.01), Vector3(bw - 0.01, belt_f + 0.004, a_z + 0.01),
		Vector3(bw - 0.01, belt_r + 0.004, d_z - 0.01), Vector3(-bw + 0.01, belt_r + 0.004, d_z - 0.01))
	_boxm(Vector3(bw * 2.0 - 0.08, 0.07, 0.30), Vector3(0, belt_f + 0.035, a_z + 0.27), "cabin")
	_boxm(Vector3(0.36, 0.06, 0.16), Vector3(-0.36, belt_f + 0.09, a_z + 0.30), "cabin")
	_ring("seat", Vector3(-0.36, 1.0, a_z + 0.50), 0.17, 0.035, Vector3(0, 0.42, 1.0).normalized())
	_boxm(Vector3(1.22, 0.24, 0.11), Vector3(0, 1.02, 0.90), "seat")
	_warp_on = false
	_commit()


## Half-width of the body side at a height: fullest at the waist, tucking in above and below.
func _side_x(y: float) -> float:
	var u := (y - 0.55) / 0.35
	return _hw * (1.0 - 0.02 * u * u)


## One cross-section of the shell, from the bottom of the left side over the top to the right.
func _section(z: float, yb: float, yt: float, crown: float) -> PackedVector3Array:
	var c := clampf((yt - yb) * 0.45, 0.0, 0.045)
	var ys := yt - c
	var half: Array[Vector2] = []
	for j in 6:
		var y := lerpf(yb, ys, j / 5.0)
		half.append(Vector2(_side_x(y), y))
	for deg: float in [30.0, 60.0]:
		var a := deg_to_rad(deg)
		half.append(Vector2(_side_x(ys) - c * (1.0 - cos(a)), ys + c * sin(a)))
	var hx := _side_x(ys) - c
	for u: float in [1.0, 0.95, 0.84, 0.62, 0.35, 0.0]:
		half.append(Vector2(hx * u, yt + crown * (1.0 - u * u)))
	var pts := PackedVector3Array()
	_section_shade.clear()
	for p in half:
		pts.append(_warp(Vector3(-p.x, p.y, z)))
		_section_shade.append(_shade(p.y, yb))
	for k in range(half.size() - 2, -1, -1):
		pts.append(_warp(Vector3(half[k].x, half[k].y, z)))
		_section_shade.append(_shade(half[k].y, yb))
	return pts


## How dark the paint is at a height: shaded just above the lower edge and inside the arches, and
## dusty low down.
static func _shade(y: float, yb: float) -> float:
	return (1.0 - 0.5 * (1.0 - smoothstep(0.0, 0.14, y - yb))) * lerpf(0.84, 1.0, smoothstep(0.22, 0.6, y))


## Narrows the nose and tail in plan and rounds their corners.
func _warp(v: Vector3) -> Vector3:
	if not _warp_on:
		return v
	var u := clampf(absf(v.x) / _hw, 0.0, 1.08)
	var tf := clampf((-v.z - 1.0) / (_hl - 1.0), 0.0, 1.0)
	var tr := clampf((v.z - 1.25) / (_hl - 1.25), 0.0, 1.0)
	var ef := smoothstep(_hl - 0.55, _hl - 0.02, -v.z)
	var er := smoothstep(_hl - 0.55, _hl - 0.02, v.z)
	v.x *= 1.0 - 0.07 * tf * tf - 0.05 * tr * tr
	v.z += (0.06 * u * u + 0.08 * pow(u, 8.0)) * ef - (0.04 * u * u + 0.07 * pow(u, 8.0)) * er
	return v


func _loft_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: float, cb: float, cc: float) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-12:
		return
	st.set_color(Color(ca, ca, ca))
	st.add_vertex(a)
	st.set_color(Color(cb, cb, cb))
	st.add_vertex(b)
	st.set_color(Color(cc, cc, cc))
	st.add_vertex(c)


## A flat ring, for the steering wheel.
func _ring(key: String, centre: Vector3, radius: float, band: float, normal: Vector3) -> void:
	var x := normal.cross(Vector3.UP).normalized()
	var y := x.cross(normal).normalized()
	for k in 14:
		var a0 := TAU * k / 14.0
		var a1 := TAU * (k + 1) / 14.0
		var d0 := x * cos(a0) + y * sin(a0)
		var d1 := x * cos(a1) + y * sin(a1)
		_tri(key, centre + d0 * radius, centre + d1 * radius, centre + d1 * (radius - band), centre - normal)
		_tri(key, centre + d0 * radius, centre + d1 * (radius - band), centre + d0 * (radius - band), centre - normal)
	_boxm(Vector3(radius * 1.8, 0.03, 0.02), centre, key)


func _build_wheels(def: CarDefinition) -> void:
	for i in 4:
		var root := Node3D.new()
		add_child(root)
		var spinner := Node3D.new()
		root.add_child(spinner)
		var outer := -1.0 if i % 2 == 0 else 1.0
		var mi := MeshInstance3D.new()
		mi.mesh = _wheel_mesh(def, outer)
		spinner.add_child(mi)
		wheel_nodes.append(root)
		wheel_spinners.append(spinner)


## One mesh per side, shared by every car of the same kind: a tyre with a rounded shoulder and a
## dished alloy with a polished lip and angled slots.
static func _wheel_mesh(def: CarDefinition, outer: float) -> ArrayMesh:
	var cache_key := "%s:%d" % [def.id, int(outer)]
	if _wheel_cache.has(cache_key):
		return _wheel_cache[cache_key]
	var rr := def.wheel_radius
	var hwid := def.wheel_width * 0.5
	var parts := {"tyre": SurfaceTool.new(), "rim": SurfaceTool.new(), "dark": SurfaceTool.new()}
	for key: String in parts:
		(parts[key] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := Basis(Vector3.FORWARD, -PI * 0.5)   # turns a cylinder's axis onto the axle
	# [surface, radius, width, segments, position along the axle]
	for c: Array in [["tyre", rr, def.wheel_width * 0.78, 28, 0.0], ["tyre", rr * 0.965, def.wheel_width * 0.92, 28, 0.0],
			["tyre", rr * 0.90, def.wheel_width, 28, 0.0], ["rim", rr * 0.70, def.wheel_width + 0.004, 28, 0.0],
			["dark", rr * 0.645, 0.012, 28, outer * (hwid - 0.002)], ["rim", rr * 0.60, 0.012, 28, outer * (hwid + 0.002)],
			["rim", rr * 0.19, 0.02, 14, outer * (hwid + 0.012)], ["dark", rr * 0.07, 0.024, 10, outer * (hwid + 0.012)]]:
		var cyl := CylinderMesh.new()
		cyl.top_radius = c[1]
		cyl.bottom_radius = c[1]
		cyl.height = c[2]
		cyl.radial_segments = c[3]
		cyl.rings = 1
		(parts[c[0]] as SurfaceTool).append_from(cyl, 0, Transform3D(side, Vector3(c[4], 0, 0)))
	for k in 12:   # angled slots, like a turbine
		var box := BoxMesh.new()
		box.size = Vector3(0.012, rr * 0.30, rr * 0.07)
		var a := TAU * k / 12.0
		var xf := Transform3D(Basis(Vector3.RIGHT, a + 0.55 * outer), Vector3(outer * (hwid + 0.004), 0, 0) + Vector3(0, cos(a), sin(a)) * rr * 0.40)
		(parts["dark"] as SurfaceTool).append_from(box, 0, xf)
	var tyre_mat := _mat(Color(0.075, 0.075, 0.08), 0.9, 0.0)
	tyre_mat.albedo_texture = _texture("tyre")
	var mats := {"tyre": tyre_mat, "rim": _mat(Color(0.74, 0.75, 0.77), 0.3, 0.9), "dark": _mat(Color(0.04, 0.04, 0.045), 0.7, 0.3)}
	var mesh := ArrayMesh.new()
	for key: String in parts:
		(parts[key] as SurfaceTool).commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats[key])
	_wheel_cache[cache_key] = mesh
	return mesh


func _build_beams(def: CarDefinition) -> void:
	for side: float in [-1.0, 1.0]:
		var beam := SpotLight3D.new()
		beam.position = Vector3(side * 0.52, 0.66, -def.collision_size.z * 0.5 - 0.05)
		if _model != null:
			var lamp := _model.place("headlights", Vector3(0.52, 0.66, beam.position.z + 0.05))
			beam.position = Vector3(side * lamp.x, lamp.y, lamp.z - 0.05)
		beam.rotation_degrees = Vector3(-4.0, -side * 2.0, 0)
		beam.spot_range = 95.0
		beam.spot_angle = 38.0
		beam.spot_attenuation = 0.7
		beam.light_energy = 20.0
		beam.light_color = Color(1.0, 0.93, 0.78)
		beam.shadow_enabled = false
		add_child(beam)
		_beams.append(beam)


# ---------------------------------------------------------------- the car's own model
## The body in three levels of detail. Its shadow is always thrown by the middle one.
func _show_model(own: bool) -> void:
	var said := _model.facts
	_hl = maxf(absf(float(said.get("nose", -_hl))), absf(float(said.get("tail", _hl))))
	_hw = float(said.get("half_width", _hw))
	_glass.cull_mode = BaseMaterial3D.CULL_BACK      # near and far panes are one piece: drawn both ways, they would mix
	# Any sharper, and flat panes show the squares the picture of the sky is made of. But this soft, the sun itself
	# would turn a whole rear window white, so it leaves no glint on the glass.
	_glass.roughness = 0.16
	_glass.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_coat = _shader("car_paint", {"paint": paint_material.albedo_color, "flakes": _flakes(paint_material.albedo_color)})
	_mats["paint"] = _coat
	_mats["parts"] = _shader("car_parts", {"table": _model.table})
	_mats["lens"] = _shader("car_lens")
	_mats["fog"] = _shader("car_parts", {"table": _flat_table(0.6, 0.9), "tint": 0.85 * Color(String(said.get("fog_colour", "#eceade")))})
	# The bowls behind clear lenses: metal, all aglow when lit. Not too smooth, or the sun burns them out.
	_lamp = _shader("car_parts", {"table": _flat_table(0.6, 0.9), "tint": Color(0.52, 0.535, 0.55), "glow": Color(1.0, 0.95, 0.82)})
	_mats["lamp"] = _lamp
	_tail = _shader("car_lamp", {"colour": Color(1.0, 0.09, 0.07), "glow": Color(1.0, 0.03, 0.015)})
	_mats["tail"] = _tail
	_mats["reverse"] = _shader("car_lamp", {"colour": Color(0.52, 0.5, 0.47)})
	for k in 2:
		_amber[k] = _shader("car_lamp", {"colour": Color(0.95, 0.42, 0.05), "glow": Color(1.0, 0.5, 0.05)})
		_mats[["amber_l", "amber_r"][k]] = _amber[k]
	if said.get("plain_lamps") == true:          # smooth covers over light guides, without prisms
		for key: String in ["tail", "reverse", "amber_l", "amber_r"]:
			(_mats[key] as ShaderMaterial).set_shader_parameter("prisms", 0.0)
	var plate := _mats["plate_r"] as StandardMaterial3D
	plate.emission_enabled = true
	plate.emission = plate.albedo_color
	var near := own and modelled        # other cars on the road, and a ghost, do with less
	var first := 0 if near or not _model.nodes.has("body_1") else 1
	for level in 3:
		var node := "body" if level == 0 else "body_%d" % level
		if not _model.nodes.has(node):
			continue
		if level < first:
			continue
		var surfaces: Array = _model.nodes[node]
		# A car that can be dented has a mesh of its own from the start, so that the first knock costs nothing.
		var mesh := _model.own_mesh(node) if near else null
		var mi := _model_part(mesh if near else _model.mesh(node), surfaces, level, first, _next_level("body", level))
		add_child(mi)
		_with_inside[_levels.size()] = node
		_levels.append([mi, mesh, surfaces])
	if near and _model.nodes.has("body_1"):
		# One plain shape throws the shadow: the middle level without its glass, a little slimmer than the
		# body, so that it does not shade the body itself.
		var solid := _model.shadow_shape("body_1")
		var mesh := _model.own_mesh("body_1", true)
		var shade := MeshInstance3D.new()
		shade.mesh = mesh
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(shade)
		for l: Array in _levels:
			(l[0] as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_levels.append([shade, mesh, solid])
	if _model.nodes.has("popup") and said.has("popup"):
		_show_lids(near, first)


## Lamps that fold away. Dents are pressed into them with the body, as they lie when shut; then they are turned.
func _show_lids(near: bool, first: int) -> void:
	var hinge := Vector3(0.0, _model.facts["popup"][0], _model.facts["popup"][1])
	_lids = Node3D.new()
	_lids.position = hinge
	add_child(_lids)
	var parts: Array = []
	for level in range(first, 3):
		var node := "popup" if level == 0 else "popup_%d" % level
		if _model.nodes.has(node):
			var mesh := _model.own_mesh(node) if near else null
			var mi := _model_part(mesh if near else _model.mesh(node), _model.nodes[node], level, first, _next_level("popup", level))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parts.append([mi, mesh, _model.nodes[node]])
	if near:
		var lid := "popup_1" if _model.nodes.has("popup_1") else "popup"
		var solid := _model.shadow_shape(lid)
		var shade := MeshInstance3D.new()
		shade.mesh = _model.own_mesh(lid, true)
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		parts.append([shade, shade.mesh, solid])
	for p: Array in parts:
		(p[0] as MeshInstance3D).position = -hinge
		_lids.add_child(p[0])
	_levels.append_array(parts)


## first: the finest version this car shows; next: the one that takes over further away, 3 if none does.
func _model_part(mesh: ArrayMesh, surfaces: Array, level: int, first: int, next: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	for s in surfaces.size():
		mi.set_surface_override_material(s, _mats.get(surfaces[s][0], _mats["parts"]))
	mi.visibility_range_begin = [0.0, NEAR_END, MIDDLE_END][level] if level > first else 0.0
	mi.visibility_range_end = [0.0, NEAR_END, MIDDLE_END, 0.0][next]
	return mi


## The version of a part that takes over further away, or 3 if this one has to do for the rest.
func _next_level(part: String, level: int) -> int:
	for k in range(level + 1, 3):
		if _model.nodes.has("%s_%d" % [part, k]):
			return k
	return 3


## The model has one front and one rear wheel, for the right-hand side; turned round they do for the left.
## Where they stand across the car is the model's affair: a little further in or out than the wheel that is driven.
func _show_model_wheels(def: CarDefinition, near: bool) -> void:
	var said: Dictionary = _model.facts.get("wheels", {})
	var shaded := near and _model.nodes.has("body_1")        # the near version has no shadow of its own
	for i in 4:
		var root := Node3D.new()
		add_child(root)
		var spinner := Node3D.new()
		root.add_child(spinner)
		var end := "f" if i < 2 else "r"
		var outer := -1.0 if i % 2 == 0 else 1.0
		var x := outer * (float(said.get("half_track_" + end, def.half_track)) - def.half_track)
		var first := 0 if near or not _model.nodes.has("wheel_%s_1" % end) else 1
		for level in range(first, 3):
			var tail := "" if level == 0 else "_%d" % level
			var node := "wheel_" + end + tail
			if _model.nodes.has(node):
				var mi := _model_part(_model.mesh(node), _model.nodes[node], level, first, _next_level("wheel_" + end, level))
				mi.position.x = x
				mi.rotation.y = PI if outer < 0.0 else 0.0
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level > 0 or not shaded else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				spinner.add_child(mi)
				if level == 1 and shaded:
					var shade := mi.duplicate() as MeshInstance3D
					shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
					shade.visibility_range_begin = 0.0
					shade.visibility_range_end = NEAR_END
					spinner.add_child(shade)
			node = "hub_" + end + tail
			if _model.nodes.has(node):
				var hub := _model_part(_model.mesh(node), _model.nodes[node], level, first, _next_level("wheel_" + end, level))
				hub.position.x = x
				hub.scale.x = outer
				hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(hub)
		wheel_nodes.append(root)
		wheel_spinners.append(spinner)


## Works a dent out on another thread and shows it a moment later: the body has some hundred thousand corners.
func _dent_model(at: Vector3, dir: Vector3, depth: float) -> void:
	damaged = true
	at.y = clampf(at.y, 0.38, 0.72)
	at.z = clampf(at.z, -_hl, _hl)
	at.x = clampf(at.x, -_hw, _hw) * (0.55 if absf(at.z) > _hl - 0.35 else 1.0)
	_waiting.append([at, dir, depth, 0.45 + depth * 1.6])
	if _task < 0:
		_start_press()


func _start_press() -> void:
	if _whole.is_empty():
		for l: Array in _levels:
			if l[1] == null:        # until now it shared its mesh with others of its kind
				l[1] = CarModel.build(l[2])
				(l[0] as MeshInstance3D).mesh = l[1]
			_whole.append(l[2])
	var dents := _waiting
	_waiting = []
	var work: Array = []
	for l: Array in _levels:
		var surfaces: Array = []
		for s: Array in l[2]:
			surfaces.append([s[0], (s[1] as Array).duplicate()])
			surfaces.back().append_array(_stiff(work.size(), surfaces.size() - 1))
		work.append(surfaces)
	if DisplayServer.get_name() == "headless":
		_press(work, dents, _repairs)
	else:
		_task = WorkerThreadPool.add_task(_press.bind(work, dents, _repairs), false, "dents")


## What of a surface goes with a dent in one piece (see CarModel.press): nothing here, plates are surfaces of their own.
func _stiff(_level: int, _surface: int) -> Array:
	return []


## How far inside the car the points of a level lie, see CarModel.depth_inside(). What throws the shadow and lamps that
## fold away have no inside.
func _inner(level: int) -> Array:
	return _model.inside_of(_with_inside[level], _hw, _hl) if _with_inside.has(level) else []


## What the next of those that nobody has asked for yet is worked out from: the model, which several cars may share, and
## what inside_of() wants to know. Empty once all have been asked for.
func inside_to_work_out() -> Array:
	if _model != null:
		for level: int in _with_inside:
			var node: String = _with_inside[level]
			if not _model.inside_asked.has(node):
				_model.inside_asked[node] = true
				return [_model, node, _hw, _hl]
	return []


func _press(work: Array, dents: Array, repairs: int) -> void:
	var bytes: Array = []
	for level in work.size():
		var surfaces: Array = work[level]
		var moved := CarModel.press(surfaces, dents, _inner(level))
		var of_level: Array = []
		for s in surfaces.size():
			of_level.append(CarModel.packed(surfaces[s][1]) if moved[s] == 1 else PackedByteArray())
		bytes.append(of_level)
	if _task < 0 and DisplayServer.get_name() == "headless":
		_pressed(work, bytes, repairs)
	else:
		_pressed.call_deferred(work, bytes, repairs)


func _pressed(work: Array, bytes: Array, repairs: int) -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if repairs == _repairs:
		for l in _levels.size():
			_levels[l][2] = work[l]
			_send(_levels[l][1], bytes[l])
		_place_writing()
	if not _waiting.is_empty():
		_start_press()


func _send(mesh: ArrayMesh, bytes: Array) -> void:
	if mesh == null or DisplayServer.get_name() == "headless":
		return
	for s in bytes.size():
		if not (bytes[s] as PackedByteArray).is_empty():
			RenderingServer.mesh_surface_update_vertex_region(mesh.get_rid(), s, 0, bytes[s])


func _repair_model() -> void:
	_waiting = []
	_repairs += 1
	if _whole.is_empty():
		return
	for l in _levels.size():
		var bytes: Array = []
		for s in (_whole[l] as Array).size():
			var now: Array = _levels[l][2][s][1]
			var before: Array = _whole[l][s][1]
			bytes.append(CarModel.packed(before) if now[Mesh.ARRAY_VERTEX] != before[Mesh.ARRAY_VERTEX] else PackedByteArray())
		_levels[l][2] = _whole[l]
		_send(_levels[l][1], bytes)
	_whole = []
	_place_writing()


func _place_writing() -> void:
	for w: Array in _on_plates:
		var node: Node3D = w[0]
		node.transform = w[1]
		if _whole.is_empty():
			continue
		for s in (_whole[0] as Array).size():
			if _whole[0][s][0] == w[2]:
				node.transform = CarModel.way(_whole[0][s][1][Mesh.ARRAY_VERTEX], _levels[0][2][s][1][Mesh.ARRAY_VERTEX]) * (w[1] as Transform3D)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## How low the pieces of a version may reach.
func _lowest(_level: int) -> float:
	return 0.05


## Corners of the model outside the measurements its own sheet gives.
func _stray_model_points() -> Array:
	var out: Array = []
	var wide := float(_model.facts.get("half_width_mirrors", 1.05)) + 0.02
	var high := float(_model.facts.get("height", 1.45)) + 0.02
	for l in _levels.size():
		for s: Array in _levels[l][2]:
			var glass: bool = s[0] in ["glass", "window"]
			for v: Vector3 in s[1][Mesh.ARRAY_VERTEX]:
				if not v.is_finite() or absf(v.x) > (_hw if glass else wide) or absf(v.z) > _hl + 0.04 or v.y > high + (0.0 if glass else 0.45) or v.y < _lowest(l):
					out.append("%s at (%.2f, %.2f, %.2f), level %d, is outside the car" % [s[0], v.x, v.y, v.z, l])
					if out.size() > 20:
						return out
	return out


static func _shader(name_: String, values := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % name_)
	for key: String in values:
		m.set_shader_parameter(key, values[key])
	return m


## A table for the parts shader that says the same everywhere.
static func _flat_table(rough: float, metal: float) -> ImageTexture:
	var key := "%s %s" % [rough, metal]
	if not _tex_cache.has(key):
		var img := Image.create(1, 1, false, Image.FORMAT_RGB8)
		img.set_pixel(0, 0, Color(1.0, rough, metal))
		_tex_cache[key] = ImageTexture.create_from_image(img)
	return _tex_cache[key]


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
	var outward := n.dot((a + b + c) / 3.0 - centre) >= 0.0
	a = _warp(a)
	b = _warp(b)
	c = _warp(c)
	n = (c - a).cross(b - a).normalized()
	if not outward:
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
	for key: String in _tools:
		if key == "body":
			(_tools[key] as SurfaceTool).generate_normals()
		_arrays.append((_tools[key] as SurfaceTool).commit_to_arrays())
		_array_keys.append(key)
	_tools.clear()
	_show_body()


func _show_body() -> void:
	var mesh := ArrayMesh.new()
	for s in _arrays.size():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays[s])
		mesh.surface_set_material(s, _mats[_array_keys[s]])
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	_body_mi = mi


## For a car that stands somewhere: beyond `from` metres, up to `to`, it is drawn as its paint and the rest in
## one piece, and one shape throws its shadow, instead of some twenty parts each time.
func draw_as_one(from: float, to: float) -> void:
	if _body_mi == null or _arrays.is_empty():
		return
	var kind := "%s %s %s %s" % [style, _hw, _hl, (wheel_nodes[0] as Node3D).position]
	if not _one_cache.has(kind):
		var parts := [[], []]           # the paint, everything else: [arrays, where, colour]
		for s in _arrays.size():
			var painted: bool = _mats[_array_keys[s]] == paint_material
			var c: Color = Color.WHITE if painted else (_mats[_array_keys[s]] as StandardMaterial3D).albedo_color.srgb_to_linear()
			(parts[0 if painted else 1] as Array).append([_arrays[s], Transform3D.IDENTITY, c])
		for w in wheel_nodes:
			for mi: MeshInstance3D in w.find_children("*", "MeshInstance3D", true, false):
				for s in mi.mesh.get_surface_count():
					var mat := mi.mesh.surface_get_material(s) as StandardMaterial3D
					(parts[1] as Array).append([mi.mesh.surface_get_arrays(s), w.transform * (mi.get_parent() as Node3D).transform * mi.transform,
							mat.albedo_color.srgb_to_linear() if mat != null else Color(0.02, 0.02, 0.02)])
		var whole := ArrayMesh.new()
		whole.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _joined(parts[0]))
		whole.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _joined(parts[1]))
		var plain := _mat(Color.WHITE, 0.4, 0.0)
		plain.vertex_color_use_as_albedo = true
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED
		whole.surface_set_material(1, plain)
		var shape := ArrayMesh.new()
		shape.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _joined(parts[0] + parts[1]))
		shape.surface_set_material(0, plain)
		_one_cache[kind] = [whole, shape]
	var near: Array = [_body_mi]
	for w in wheel_nodes:
		near.append_array(w.find_children("*", "MeshInstance3D", true, false))
	for mi: MeshInstance3D in near:
		mi.visibility_range_end = from
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var far := MeshInstance3D.new()
	far.mesh = _one_cache[kind][0]
	far.set_surface_override_material(0, paint_material)
	far.visibility_range_begin = from
	far.visibility_range_end = to
	far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(far)
	var shade := MeshInstance3D.new()
	shade.mesh = _one_cache[kind][1]
	shade.visibility_range_end = to
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(shade)


## Nothing of it is drawn beyond so many metres.
func limit_range(far: float) -> void:
	for mi: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		if mi.visibility_range_end <= 0.0 or mi.visibility_range_end > far:
			mi.visibility_range_end = far


## Several surfaces as one, each with its colour put into its corners.
static func _joined(parts: Array) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var ix := PackedInt32Array()
	for p: Array in parts:
		var at: Transform3D = p[1]
		var v: PackedVector3Array = p[0][Mesh.ARRAY_VERTEX]
		var first := verts.size()
		verts.append_array(at * v)
		if p[0][Mesh.ARRAY_NORMAL] != null:
			normals.append_array(Transform3D(at.basis, Vector3.ZERO) * (p[0][Mesh.ARRAY_NORMAL] as PackedVector3Array))
		else:
			var up := PackedVector3Array()
			up.resize(v.size())
			up.fill(Vector3.UP)
			normals.append_array(up)
		var own: Variant = p[0][Mesh.ARRAY_COLOR]
		for k in v.size():
			colors.append((own[k] as Color) * (p[2] as Color) if own != null else p[2])
		if p[0][Mesh.ARRAY_INDEX] != null:
			for k: int in p[0][Mesh.ARRAY_INDEX]:
				ix.append(first + k)
		else:
			for k in v.size():
				ix.append(first + k)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_INDEX] = ix
	return out


# ---------------------------------------------------------------- textures, plates, contact shadow
## Lays a small generated pattern over a material without needing texture coordinates.
static func _lens(m: StandardMaterial3D, kind: String, per_metre: float) -> StandardMaterial3D:
	m.albedo_texture = _texture(kind)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * per_metre
	return m


## Patterns drawn in code and shared by every car: lamp lenses, grille mesh, seat cloth, tyres and
## the soft dark patch under a car.
static func _texture(kind: String) -> ImageTexture:
	if _tex_cache.has(kind):
		return _tex_cache[kind]
	if kind == "crack":
		_tex_cache[kind] = _crack_texture()
		return _tex_cache[kind]
	var n := 256 if kind == "tyre" else 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var v := 1.0
			var a := 1.0
			match kind:
				"ribs":     # vertical flutes of a headlamp lens, with a faint cross line
					v = 0.72 + 0.28 * absf(sin(PI * x * 8.0 / n))
					if y % 32 == 0:
						v *= 0.8
				"grid":     # the small squares of a tail-lamp lens
					v = 1.0 if (x % 16 > 1 and y % 16 > 1) else 0.55
					v *= 0.85 + 0.15 * sin(PI * (x % 16) / 16.0) * sin(PI * (y % 16) / 16.0)
				"mesh":     # diagonal grille mesh, mostly dark holes
					var d1 := absf(fposmod(float(x + y), 16.0) - 8.0)
					var d2 := absf(fposmod(float(x - y), 16.0) - 8.0)
					v = 0.9 if minf(d1, d2) < 1.3 else 0.07
				"cloth":    # woven seat fabric with a stripe
					v = 0.8 + 0.2 * (float((x / 2 + y / 2) % 2))
					if x % 32 < 5:
						v *= 1.5
				"blob":     # soft rounded rectangle, darkest in the middle
					var px := absf((x + 0.5) / n * 2.0 - 1.0)
					var py := absf((y + 0.5) / n * 2.0 - 1.0)
					var edge := pow(pow(px, 4.0) + pow(py, 4.0), 0.25)
					v = 0.0
					a = (1.0 - smoothstep(0.45, 1.0, edge)) * 0.62
				"tyre":
					if y < n / 2:
						# Tread, wrapped round the tyre: four grooves and angled blocks at the shoulders.
						var across := float(y) / (n * 0.5)
						v = 0.95
						for groove: float in [0.3, 0.44, 0.56, 0.7]:
							if absf(across - groove) < 0.022:
								v = 0.25
						var shoulder := across < 0.24 or across > 0.76
						if shoulder and (x + int(absf(across - 0.5) * 40.0)) % 16 < 3:
							v = 0.3
						if not shoulder and (x + y / 3) % 32 < 2:
							v = 0.45
					else:
						# Sidewall, as rings round the centre of each cap.
						var cx := n * 0.25 if x < n / 2 else n * 0.75
						var offset := Vector2(x + 0.5 - cx, y + 0.5 - n * 0.75)
						var rad := offset.length() / (n * 0.25)
						v = 0.8
						if absf(rad - 0.97) < 0.02 or absf(rad - 0.74) < 0.012:
							v = 0.45
						if rad > 0.82 and rad < 0.9 and int(offset.angle() * 18.0 / PI + 40.0) % 3 != 0 and absf(sin(offset.angle() * 2.0)) > 0.75:
							v = 1.5    # raised lettering, as a broken band
			img.set_pixel(x, y, Color(minf(v, 1.0), minf(v, 1.0), minf(v, 1.0), a))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[kind] = tex
	return tex


## Broken glass: fine cracks running out from a few impact points, joined here and there by shorter ones, on the
## dark tint of the glass. It tiles.
static func _crack_texture() -> ImageTexture:
	var n := 1024
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.035, 0.055, 0.06))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for centre: Vector2 in [Vector2(280, 360), Vector2(760, 800)]:
		var rays := 13
		var ends: Array = []
		for k in rays:
			var ang := TAU * (k + rng.randf_range(-0.3, 0.3)) / rays
			var p := centre
			var pieces := rng.randi_range(9, 20)
			var stops: Array[Vector2] = [p]
			for piece in pieces:
				ang += rng.randf_range(-0.11, 0.11)
				var q := p + Vector2(cos(ang), sin(ang)) * 25.0
				var left := 1.0 - float(piece) / pieces
				_draw_crack(img, p, q, 0.7 + 1.1 * left, 0.35 + 0.65 * left)
				p = q
				stops.append(p)
			ends.append(stops)
		# Short cracks from one ray to the next, closer together near the middle.
		for k in rays:
			var a: Array = ends[k]
			var b: Array = ends[(k + 1) % rays]
			for j: int in [1, 2, 4, 7, 11]:
				if j < mini(a.size(), b.size()) and rng.randf() < 0.62:
					var bend: Vector2 = (a[j] as Vector2).lerp(b[j], 0.5).lerp(centre, rng.randf_range(0.0, 0.1))
					_draw_crack(img, a[j], bend, 0.9, 0.6)
					_draw_crack(img, bend, b[j], 0.9, 0.6)
		_draw_crack(img, centre, centre + Vector2(0.5, 0.0), 7.0, 1.0)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## A line with soft edges, `wide` pixels to either side.
static func _draw_crack(img: Image, a: Vector2, b: Vector2, wide: float, strong: float) -> void:
	var n := img.get_width()
	var line := Color(0.74, 0.8, 0.8)
	var r := int(ceil(wide + 1.0))
	for y in range(int(minf(a.y, b.y)) - r, int(maxf(a.y, b.y)) + r + 1):
		for x in range(int(minf(a.x, b.x)) - r, int(maxf(a.x, b.x)) + r + 1):
			var p := Vector2(x, y)
			var k := clampf(wide + 0.5 - p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)), 0.0, 1.0) * strong
			if k > 0.0:
				var had := img.get_pixel(posmod(x, n), posmod(y, n))
				if had.r < lerpf(0.035, line.r, k):
					img.set_pixel(posmod(x, n), posmod(y, n), Color(0.035, 0.055, 0.06).lerp(line, k))


func _build_extras(def: CarDefinition) -> void:
	_write_plates(def, 60.0)
	# A soft dark patch on the road under the car, where the sky cannot reach.
	var plane := PlaneMesh.new()
	plane.size = Vector2(def.collision_size.x + 0.75, def.collision_size.z + 0.9)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0, 0, 0)
	m.albedo_texture = _texture("blob")
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.render_priority = -1
	contact_shadow = MeshInstance3D.new()
	contact_shadow.mesh = plane
	contact_shadow.material_override = m
	contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	contact_shadow.position.y = def.mount_height - def.susp_travel * 0.55 - def.wheel_radius + 0.05
	add_child(contact_shadow)


## Hides the patch under the car while it is in the air.
func set_grounded(on: bool) -> void:
	if contact_shadow != null:
		contact_shadow.visible = on


func _light_plate(on: bool) -> void:
	if _plate_lit != null:
		_plate_lit.set_shader_parameter("energy", 1.2 if on else 0.0)


## A Slovenian plate with a made-up number, all in one piece: border, blue band with stars, area, arms and number.
func _slovenian(seed_of: int, letters: String) -> ShaderMaterial:
	var all := 0.0
	for k: String in plate_arms:
		all += float(plate_arms[k])
	var pick := float(seed_of % 997) / 997.0 * all
	var from := "ljubljana"
	for k: String in plate_arms:
		pick -= float(plate_arms[k])
		if pick < 0.0 and SHIELDS.has(k):
			from = k
			break
	var signs := PackedInt32Array()
	for c in String(SHIELDS[from][0]) + letters + ("%03d" % (seed_of % 1000)):
		signs.append(maxi(PLATE_SIGNS.find("0" if c == "O" else c), 0))     # the picture has one sign for O and nought
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/plate.gdshader")
	Tex.bind(m, {"plate_tex": "plates_slo"})
	m.set_shader_parameter("signs", signs)
	m.set_shader_parameter("arms", SHIELDS[from][1])
	return m


## Number plates with made-up numbers: white at the front, yellow at the back. up_to: metres they are readable from.
func _write_plates(def: CarDefinition, up_to: float) -> void:
	var hl := def.collision_size.z * 0.5
	var number := "%d %s%s %02d" % [randi_range(1000, 9999), char(65 + randi() % 26), char(65 + randi() % 26), randi_range(1, 95)]
	if european:
		var parts := number.split(" ")
		number = "%s  %s-%s" % [["KR", "GO", "LJ", "KP"][int(parts[0]) % 4], parts[1], parts[0].right(3)]
	var whole: ShaderMaterial = null
	if european and not plate_arms.is_empty():
		whole = _slovenian(randi_range(0, 996999), PLATE_SIGNS[randi() % 20] + PLATE_SIGNS[randi() % 20])
	for rear: bool in [false, true]:
		# Where the plate is, and how far it leans back.
		var at := Vector3(0, 0.40, hl + 0.053) if rear else Vector3(0, 0.41, -hl - 0.017)
		var lean := 0.0
		var small := 1.0             # a front plate narrower than the usual 52 cm has smaller writing
		if _model != null:
			var key := "plate_rear" if rear else "plate_front"
			at = _model.place(key, at)
			var all: Array = _model.facts.get(key, [])
			lean = deg_to_rad(float(all[3])) if all.size() > 3 else 0.0
			if not rear and _model.facts.has("plate_size_front"):
				small = float(_model.facts["plate_size_front"][0]) / 0.52
		var turned := Basis(Vector3.UP, 0.0 if rear else PI) * Basis(Vector3.RIGHT, -lean)
		if whole != null:
			var face := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(0.52, 0.112) * small * 0.996
			face.mesh = quad
			face.material_override = whole
			if rear:
				_plate_lit = whole.duplicate()
				face.material_override = _plate_lit
				_light_plate(_lights_on)
			face.transform = Transform3D(turned, at + turned * Vector3(0.0, 0.0, 0.001))
			face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			face.visibility_range_end = up_to
			add_child(face)
			_on_plates.append([face, face.transform, "plate_r" if rear else "plate_f"])
			continue
		var label := Label3D.new()
		if european:
			var strip := MeshInstance3D.new()
			var blue := QuadMesh.new()
			blue.size = Vector2(0.045, 0.108) * small
			if not _one_cache.has("blue"):
				_one_cache["blue"] = _mat(Color(0.02, 0.09, 0.42), 0.4, 0.0)
			blue.material = _one_cache["blue"]
			strip.mesh = blue
			strip.transform = Transform3D(turned, at + turned * Vector3(-0.227 * small, 0.0, 0.0005))
			strip.visibility_range_end = up_to
			add_child(strip)
			_on_plates.append([strip, strip.transform, "plate_r" if rear else "plate_f"])
		label.text = number
		label.font_size = 96
		label.pixel_size = (0.00074 if european else 0.00082) * small
		label.outline_size = 0
		label.modulate = Color(0.04, 0.04, 0.05)
		label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		label.transform = Transform3D(turned, at + turned * Vector3(0.022 * small if european else 0.0, 0.0, 0.001))
		label.visibility_range_end = up_to
		add_child(label)
		_on_plates.append([label, label.transform, "plate_r" if rear else "plate_f"])
