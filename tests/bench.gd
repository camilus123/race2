extends Node
## Frame-rate benchmark: add --bench=<seconds> to --drive-test in a window (not headless).
## Prints the average and the slowest 1 % of frames, then quits.

var seconds := 60.0
var _times := PackedFloat32Array()
var _elapsed := 0.0
var _gpu := 0.0
var _cpu := 0.0
var _script := 0.0
var _physics := 0.0
var _draws := 0.0
var _prims := 0.0
var _slow := 0
var _slow_with := {}      # label -> slow frames in which it took over 1 ms
var _slow_ms := {}
var _unexplained := 0
var _since_piece := 99     # frames since a piece of terrain was added
var _slow_after_piece := 0
var _slow_gpu := 0.0
var _slow_cpu := 0.0
var _slow_steps := 0.0
var _last_tick := 0
var _mirror_gpu := 0.0
var _mirror_cpu := 0.0
const WATCHED := {"pipelines for the canvas": Performance.PIPELINE_COMPILATIONS_CANVAS, "for meshes": Performance.PIPELINE_COMPILATIONS_MESH,
	"for surfaces": Performance.PIPELINE_COMPILATIONS_SURFACE, "for drawing": Performance.PIPELINE_COMPILATIONS_DRAW,
	"specialised": Performance.PIPELINE_COMPILATIONS_SPECIALIZATION, "nodes": Performance.OBJECT_NODE_COUNT,
	"collision pairs": Performance.PHYSICS_3D_COLLISION_PAIRS, "active bodies": Performance.PHYSICS_3D_ACTIVE_OBJECTS}
var _before := {}
var _frames: Array = []     # of each frame: how long it took, and in ms what the processor spent on what in it
var _began := 0             # microseconds when this frame's scripts began,
var _drew := 0              # when they were done and drawing began
var _drawn := 0             # and when that was over
var _stepped := 0           # the last script of the last step of the physics
var _processed := 0         # the first script of the frame itself
var _scripted := 0          # and its last
var _parts := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _script_ms := 0.0
var _draw_ms := 0.0
var _hint := -1
var _costs := {}
var _hitches := PackedStringArray()


func _ready() -> void:
	var last := Last.new()
	last.bench = self
	add_child(last)
	process_priority = -2000
	process_physics_priority = -2000
	RenderingServer.frame_pre_draw.connect(func() -> void: _drew = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void:
		_drawn = Time.get_ticks_usec()
		_script_ms = (_drew - _began) / 1000.0
		_parts = PackedFloat32Array([_stepped - _began, _processed - _stepped, _scripted - _processed, _drew - _scripted])
		_draw_ms = (_drawn - _drew) / 1000.0
		_costs = Perf.frame
		Perf.frame = {})
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if Mirror.view_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(Mirror.view_rid, true)


## How far along the road the car is.
func _metre() -> float:
	var main: Node = get_tree().current_scene
	if main == null or main.get("track_world") == null or main.track_world.track == null:
		return 0.0
	_hint = main.track_world.track.nearest_index(main.car.global_position, _hint)
	return _hint * main.track_world.track.spacing


## --bench-hide=<class or node name>,...: how much time goes without them.
func _hide() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bench-hide="):
			var names := a.get_slice("=", 1).split(",")
			for n in get_tree().root.find_children("*", "Node3D", true, false):
				var s: Script = n.get_script()
				if String(n.name) in names or (s != null and String(s.get_global_name()) in names):
					print("BENCH hidden: %s" % n.get_path())
					(n as Node3D).hide()


## The first thing a frame does is a step of the physics, if it has one.
func _physics_process(_dt: float) -> void:
	_begin()


func _begin() -> void:
	if _began <= _drawn:
		_began = Time.get_ticks_usec()
		_stepped = _began


## The last node of all in a frame: what comes after its steps is the engine's own physics.
class Last:
	extends Node
	var bench: Node

	func _ready() -> void:
		process_priority = 4000
		process_physics_priority = 4000

	func _physics_process(_dt: float) -> void:
		bench._stepped = Time.get_ticks_usec()

	func _process(_dt: float) -> void:
		bench._scripted = Time.get_ticks_usec()


func _process(dt: float) -> void:
	_begin()
	_processed = Time.get_ticks_usec()
	Perf.on = true
	var costs := _costs             # like _parts of the frame before, whose length `dt` is
	_elapsed += dt
	# What may have held a frame up: drawing methods made in it, things added to the world, physics steps.
	var now := {}
	for what: String in WATCHED:
		now[what] = Performance.get_monitor(WATCHED[what])
	var news := PackedStringArray()
	for what: String in now:
		if _before.has(what) and now[what] != _before[what]:
			news.append("%s %+d" % [what, now[what] - _before[what]])
	_before = now
	if _elapsed < 4.0:   # let loading settle
		return
	if _times.is_empty():
		_hide()
		if OS.get_cmdline_user_args().has("--bench-who"):
			for node: Node in [self, get_child(0)]:         # outside of all the marks
				node.process_priority *= 100000
				node.process_physics_priority *= 100000
			add_child(BenchWho.new())
	_times.append(dt)
	var own := {"physics and scripts": _script_ms, "drawing, waiting for the card included": _draw_ms, "steps of the physics": Engine.get_physics_frames() - _last_tick}
	for k in 4:
		own[["= scripts of the physics", "= the engine's physics", "= scripts of the frame", "= until drawing begins"][k]] = _parts[k] / 1000.0
	for label: String in costs:
		own[label] = int(costs[label]) / 1000.0
	_frames.append([dt, own, RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), _metre()])
	if dt > 0.02:
		var main: Node = get_tree().current_scene
		# Printed at the end, and not looked for along the whole drive: that held up the next frame, so one hitch became a row of them.
		var at := _metre()
		_hitches.append("BENCH hitch at %.0f m: scripts %.1f ms, physics %.1f ms, %s, %s" % [at, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, ", ".join(news), str(costs)])
		# Looking through the whole tree for it here would hold up the next frame as well.
		var node: Weather = main.get("weather") if main != null else null
		if node != null:
			_hitches.append("BENCH hitch  %.1f ms at %.1f s, weather clock %.0f s, overcast %.2f, wetness %.2f, puddles %.3f" % [dt * 1000.0, _elapsed, node.clock, node.overcast, node.wetness, node.puddles])
	_since_piece = 0 if costs.has("terrain piece") else _since_piece + 1
	var tick := Engine.get_physics_frames()
	var steps := tick - _last_tick
	_last_tick = tick
	if dt > 1.0 / 120.0:
		_slow += 1
		if _since_piece <= 3:
			_slow_after_piece += 1
		var v := get_viewport().get_viewport_rid()
		_slow_gpu += RenderingServer.viewport_get_measured_render_time_gpu(v)
		_slow_cpu += RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu()
		_slow_steps += steps
		var known := false
		for label: String in costs:
			if int(costs[label]) > 300:
				known = true
				_slow_with[label] = int(_slow_with.get(label, 0)) + 1
				_slow_ms[label] = float(_slow_ms.get(label, 0.0)) + int(costs[label]) / 1000.0
		if not known:
			_unexplained += 1
	var vp := get_viewport().get_viewport_rid()
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	_cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	if Mirror.active:
		_mirror_gpu += RenderingServer.viewport_get_measured_render_time_gpu(Mirror.view_rid)
		_mirror_cpu += RenderingServer.viewport_get_measured_render_time_cpu(Mirror.view_rid)
	_script += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_physics += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	_draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	if _elapsed >= seconds + 4.0:
		for line in _hitches:
			print(line)
		_times.sort()
		var total := 0.0
		for t in _times:
			total += t
		var worst := _times.slice(int(_times.size() * 0.99))
		var worst_total := 0.0
		for t in worst:
			worst_total += t
		print("BENCH frames %d  avg %.0f fps  1%% low %.0f fps  slowest frame %.1f ms" % [
			_times.size(), _times.size() / total, worst.size() / worst_total, _times[-1] * 1000.0])
		var scene: Node = get_tree().current_scene
		if scene != null and scene.get("track_world") != null and scene.track_world.track != null:
			print("BENCH ends at %.0f m" % (scene.track_world.track.nearest_index(scene.car.global_position) * scene.track_world.track.spacing))
		var n := float(_times.size())
		print("BENCH upscaler  %s  msaa %d" % [Save.upscaler_text(), get_viewport().msaa_3d])
		print("BENCH detail  %s  gpu %.2f ms  render cpu %.2f ms  scripts %.2f ms  physics step %.2f ms  draw calls %d  triangles %.1f M" % [
			DisplayServer.window_get_size(), _gpu / n, _cpu / n, _script / n, _physics / n, int(_draws / n), _prims / n / 1e6])
		print("BENCH mirror  gpu %.2f ms  render cpu %.2f ms (average over all frames; 0 when it never ran)" % [_mirror_gpu / n, _mirror_cpu / n])
		for node in get_tree().root.find_children("*", "Weather", true, false):
			if node.changing:
				print("BENCH weather  %.0f s into the changing sequence, now '%s', road wetness %.2f, puddles %.2f" % [node.clock, node.stage_name(), node.wetness, node.puddles])
		var why := ""
		for label: String in _slow_with:
			why += "  %s in %d (avg %.1f ms)" % [label, _slow_with[label], float(_slow_ms[label]) / int(_slow_with[label])]
		for node in get_tree().root.find_children("*", "TrackWorld", true, false):
			if node.scatter != null:
				print("BENCH plants  %d batches, longest queue %d" % [node.scatter.total_batches, node.scatter.longest_queue])
		if CrashFx.instance != null:
			print("BENCH knocks  %d crashes shown, %d signs and posts down" % [CrashFx.instance.hits, Breakables.instance.broken if Breakables.instance != null else 0])
		# What the slowest hundredth of the frames did more than an ordinary one.
		_frames.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var means := func(from: int, to: int) -> Dictionary:
			var sum := {}
			for f: Array in _frames.slice(from, to):
				for label: String in f[1]:
					sum[label] = float(sum.get(label, 0.0)) + float(f[1][label]) / maxi(to - from, 1)
			return sum
		var few := maxi(_frames.size() / 100, 1)
		var bad: Dictionary = means.call(0, few)
		var usual: Dictionary = means.call(_frames.size() / 4, _frames.size() * 3 / 4)
		for f: Array in _frames.slice(0, few):
			var most := PackedStringArray()
			for label: String in f[1]:
				if float(f[1][label]) > 0.35:
					most.append("%s %.1f" % [label, f[1][label]])
			print("BENCH slowest  %.1f ms at %.0f m, graphics card %.1f: %s" % [f[0] * 1000.0, f[3], f[2], ", ".join(most)])
		var along := {}
		for f: Array in _frames:
			var a: Array = along.get_or_add(int(f[3] / 100.0) * 100, [0, 0.0, 0.0])
			a[0] += 1
			a[1] += f[0] * 1000.0
			a[2] += f[2]
		var stretch := PackedStringArray()
		for at: int in along:
			stretch.append("%d: %.1f (%.1f)" % [at, along[at][1] / along[at][0], along[at][2] / along[at][0]])
		print("BENCH along the road, ms a frame (of the graphics card): %s" % "  ".join(stretch))
		var told := PackedStringArray()
		for label: String in bad:
			told.append("%s %.2f (usually %.2f)" % [label, bad[label], usual.get(label, 0.0)])
		print("BENCH slowest hundredth, ms:  %s" % "  ".join(told))
		var s := maxf(float(_slow), 1.0)
		print("BENCH slow  %d frames over 8.3 ms (%.1f%%):%s  within 3 frames of new terrain %d  in them: gpu %.2f ms  render cpu %.2f ms  physics steps %.2f" % [_slow, 100.0 * _slow / n, why, _slow_after_piece, _slow_gpu / s, _slow_cpu / s, _slow_steps / s])
		get_tree().quit()
