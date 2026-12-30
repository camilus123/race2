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


func _ready() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if Mirror.view_rid.is_valid():
		RenderingServer.viewport_set_measure_render_time(Mirror.view_rid, true)


func _process(dt: float) -> void:
	Perf.on = true
	var costs := Perf.frame
	Perf.frame = {}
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
	_times.append(dt)
	if dt > 0.02:
		var main: Node = get_tree().current_scene
		var at: float = main.track_world.track.nearest_index(main.car.global_position) * main.track_world.track.spacing if main != null and main.get("car") != null else -1.0
		print("BENCH hitch at %.0f m: scripts %.1f ms, physics %.1f ms, %s, %s" % [at, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, ", ".join(news), str(costs)])
		# Looking through the whole tree for it here would hold up the next frame as well.
		var node: Weather = main.get("weather") if main != null else null
		if node != null:
			print("BENCH hitch  %.1f ms at %.1f s, weather clock %.0f s, overcast %.2f, wetness %.2f, puddles %.3f" % [dt * 1000.0, _elapsed, node.clock, node.overcast, node.wetness, node.puddles])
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
		var s := maxf(float(_slow), 1.0)
		print("BENCH slow  %d frames over 8.3 ms (%.1f%%):%s  within 3 frames of new terrain %d  in them: gpu %.2f ms  render cpu %.2f ms  physics steps %.2f" % [_slow, 100.0 * _slow / n, why, _slow_after_piece, _slow_gpu / s, _slow_cpu / s, _slow_steps / s])
		get_tree().quit()
