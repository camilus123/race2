extends Node
## What the player's car costs to draw, part by part: add --car-cost=<seconds> to --drive-test.
## The car changes every few frames between the way it is and a way with something left out, and each time is
## compared with the times just before and after it. So it does not matter much what else the computer is doing.
##   godot --offscreen --path . -- --drive-test --car-cost=120 --quality=3 --with-traffic
## Prints for each way how many microseconds a frame takes less (-) or more (+) than with the car as it is.

const FRAMES := 26              # of one way in a row, of which the first few do not count
const SETTLE := 10

var seconds := 120.0
var main: Node
var _ways: Array = []           # [name, Callable to change to it, Callable to change back]
var _order: Array = []
var _at := -1
var _frame := 0
var _elapsed := 0.0
var _last := 0
var _now: Array = [[], [], [], []]
var _known: Array = []          # one after the other: [way or -1, [medians]]
var _own: CarVisual
var _generated: CarVisual


func _ready() -> void:
	process_priority = -1000
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)


func _set_up() -> void:
	_own = main.car.visual
	_generated = CarVisual.new()
	_generated.build(main.car.def)
	_generated.set_lights(true)
	Mirror.tag(_generated)
	_ways.append(["no car at all", func() -> void: _own.visible = false, func() -> void: _own.visible = true])
	_ways.append(["the generated car of before", _swap.bind(_generated), _swap.bind(_own)])
	_ways.append(["the same again", func() -> void: pass, func() -> void: pass])
	if _own._model == null:
		return
	var shades: Array = _own.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	_hidden("no shadow", shades)
	var far: Array = []
	for m: MeshInstance3D in _own.find_children("*", "MeshInstance3D", true, false):
		if m.visibility_range_begin > 0.0:
			far.append(m)
	_ways.append(["no versions for further away", _take.bind(far), _give.bind(far)])
	_hidden("no wheels", _own.wheel_nodes)
	_hidden("no number plates' writing", _own.find_children("*", "Label3D", true, false))
	_without("no glass", ["glass"])
	_without("no clear lenses", ["lens"])
	_without("no lamps", ["lamp", "fog", "tail", "reverse", "amber_l", "amber_r"])
	_without("nothing but paint", ["glass", "lens", "lamp", "fog", "tail", "reverse", "amber_l", "amber_r", "plate_f", "plate_r", "parts"])
	_ways.append(["one plain material", _plain.bind(true), _plain.bind(false)])
	_all_one()
	_hidden("no brake calipers", _own.find_children("*", "MeshInstance3D", true, false).filter(func(m: MeshInstance3D) -> bool: return m.get_parent() in _own.wheel_nodes))
	_hidden("no shadow of the wheels", shades.filter(func(m: MeshInstance3D) -> bool: return m.get_parent() in _own.wheel_spinners))
	if shades.size() > 0 and _own._model.nodes.has("body_2"):
		_other_mesh("shadow of the far version", _own._levels.back()[0], CarModel.build(_own._model.shadow_shape("body_2")))
		_other_mesh("half detail from close up", _own._levels[0][0], _own._model.mesh("body_1"))
	_hidden("no headlight beams", _own._beams)
	var one_sided := _own._coat.duplicate() as ShaderMaterial
	one_sided.shader = Shader.new()
	one_sided.shader.code = _own._coat.shader.code.replace("cull_disabled", "cull_back")
	var body := _own._levels[0][0] as MeshInstance3D
	for s in body.mesh.get_surface_count():
		if body.get_surface_override_material(s) == _own._coat:
			_ways.append(["paint seen from one side only", func() -> void: body.set_surface_override_material(s, one_sided), func() -> void: body.set_surface_override_material(s, _own._coat)])


func _other_mesh(what: String, mi: MeshInstance3D, mesh: Mesh) -> void:
	var full := mi.mesh
	_ways.append([what, func() -> void: mi.mesh = mesh, func() -> void: mi.mesh = full])


## Everything that is not see-through in one surface with one material: what the number of surfaces costs.
func _all_one() -> void:
	var st := SurfaceTool.new()
	var mi := _own._levels[0][0] as MeshInstance3D
	var full := mi.mesh
	var mats: Array = []
	var clear: Array = []
	for s in full.get_surface_count():
		mats.append(mi.get_surface_override_material(s))
		if _own._levels[0][2][s][0] in ["glass", "lens"]:
			clear.append(s)
		else:
			st.append_from(full, s, Transform3D.IDENTITY)
	var mesh := st.commit()
	for s: int in clear:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, full.surface_get_arrays(s))
	_ways.append(["all solid parts in one surface", func() -> void:
		mi.mesh = mesh
		mi.set_surface_override_material(0, _own._coat)
		for k in clear.size(): mi.set_surface_override_material(k + 1, mats[clear[k]]), func() -> void:
		mi.mesh = full
		for s in mats.size(): mi.set_surface_override_material(s, mats[s])])


func _hidden(what: String, nodes: Array) -> void:
	_ways.append([what, func() -> void:
		for n: Node3D in nodes: n.visible = false, func() -> void:
		for n: Node3D in nodes: n.visible = true])


func _without(what: String, keys: Array) -> void:
	var mi := _own._levels[0][0] as MeshInstance3D
	var full := mi.mesh
	var less: Array = (_own._levels[0][2] as Array).filter(func(s: Array) -> bool: return not s[0] in keys)
	var mesh := CarModel.build(less)
	var mats: Array = []
	for s in full.get_surface_count():
		mats.append(mi.get_surface_override_material(s))
	_ways.append([what, func() -> void:
		mi.mesh = mesh
		for s in less.size(): mi.set_surface_override_material(s, _own._mats.get(less[s][0], _own._mats["parts"])), func() -> void:
		mi.mesh = full
		for s in mats.size(): mi.set_surface_override_material(s, mats[s])])


func _plain(on: bool) -> void:
	(_own._levels[0][0] as MeshInstance3D).material_override = _own.paint_material if on else null


var _parents: Dictionary = {}
func _take(nodes: Array) -> void:
	for n: Node in nodes:
		_parents[n] = n.get_parent()
		n.get_parent().remove_child(n)


func _give(nodes: Array) -> void:
	for n: Node in nodes:
		(_parents[n] as Node).add_child(n)


func _swap(to: CarVisual) -> void:
	var from: CarVisual = main.car.visual
	main.car.remove_child(from)
	main.car.add_child(to)
	for i in 4:
		to.wheel_nodes[i].transform = from.wheel_nodes[i].transform
		to.wheel_spinners[i].transform = from.wheel_spinners[i].transform
		main.car.wheels[i].node = to.wheel_nodes[i]
		main.car.wheels[i].spinner = to.wheel_spinners[i]
	main.car.visual = to


func _process(dt: float) -> void:
	_elapsed += dt
	var tick := Time.get_ticks_usec()
	var took := tick - _last
	_last = tick
	if _elapsed < 5.0:
		return
	if _ways.is_empty():
		_set_up()
		return
	_frame += 1
	if _frame > SETTLE:
		var vp := get_viewport().get_viewport_rid()
		_now[0].append(float(took))
		_now[1].append((RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()) * 1000.0)
		_now[2].append(RenderingServer.viewport_get_measured_render_time_gpu(vp) * 1000.0)
		_now[3].append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	if _frame < FRAMES:
		return
	_frame = 0
	var medians: Array = []
	for list: Array in _now:
		list.sort()
		medians.append(list[list.size() / 2])
		list.clear()
	_known.append([_at, medians])
	if _at >= 0:
		(_ways[_at][2] as Callable).call()
		_at = -1
		if _elapsed > seconds:
			_report()
		return
	if _order.is_empty():
		_order = range(_ways.size())
		_order.shuffle()
	_at = _order.pop_back()
	(_ways[_at][1] as Callable).call()


func _report() -> void:
	set_process(false)
	print("COST  way, less(-) or more(+) than the car as it is: whole frame us, drawing on the processor us, graphics card us, draw calls  (middle of n, give or take)")
	for w in _ways.size():
		var line := ""
		var n := 0
		for k in 4:
			var diffs: Array = []
			for i in range(1, _known.size() - 1):
				if _known[i][0] == w:
					diffs.append(float(_known[i][1][k]) - (float(_known[i - 1][1][k]) + float(_known[i + 1][1][k])) * 0.5)
			diffs.sort()
			n = diffs.size()
			if n > 3:
				# Half the middle spread over the root of n is about one standard error of the middle.
				var wide := (float(diffs[n * 3 / 4]) - float(diffs[n / 4])) * 0.93 / sqrt(n)
				line += "  %+7.0f ±%-4.0f" % [diffs[n / 2], wide]
		print("COST  %-30s%s  n %d" % [_ways[w][0], line, n])
	var usual: Array = []
	for k in 4:
		var list: Array = _known.filter(func(e: Array) -> bool: return e[0] == -1).map(func(e: Array) -> float: return e[1][k])
		list.sort()
		usual.append(list[list.size() / 2])
	print("COST  the car as it is: frame %.0f us, processor %.0f us, graphics card %.0f us, %.0f draw calls" % usual)
	get_tree().quit()
