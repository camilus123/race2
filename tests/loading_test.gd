extends Node
## Flies along the road while plants, trees and ground are made ready on other cores, changes the plants setting in the middle
## of it, and leaves in the middle of it. Everything that is due has to stand there afterwards, just as when it is all worked
## out at once, and nothing may be left over. It draws, so not headless:
##   godot --path . --offscreen --audio-driver Dummy -- --loading-test [--track=<id>]

var main: Node
var _failures := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _check(what: String, ok: bool, detail: String) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _frames(n: int) -> void:
	for k in n:
		await get_tree().process_frame


func _spare() -> int:
	return int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))


## Flies so many metres, `step` of them a frame.
func _fly(from: float, metres: float, step: float, midway := Callable()) -> void:
	var w: Node = main.track_world
	var n := int(metres / step)
	for k in n:
		main.car.global_transform = w.transform_at(from + k * step)
		main.car.linear_velocity = Vector3.ZERO
		if midway.is_valid() and k % 40 == 39:
			midway.call()
		await get_tree().process_frame


func _settle(w: Node) -> int:
	for k in 3000:
		await get_tree().process_frame
		var f: Forest = w.forest
		var s: TerrainStreamer = w.streamer
		if k > 30 and f._looking < 0 and f._busy.is_empty() and f._queue.is_empty() and f._to_put.is_empty() and f._done.is_empty() and f._old.is_empty() \
				and s._pending.is_empty() and s._steps.is_empty() and s._waiting.is_empty() and w.scatter.waiting() == 0:
			return k
	return -1


## What stands in every cell within reach: [layer, cell] -> how many plants in each of its batches.
func _stands(f: Forest, pos: Vector3) -> Dictionary:
	var out := {}
	var p := Vector2(pos.x, pos.z)
	var layers := f._layers()
	for layer: String in f._cells:
		for cell: Vector2i in f._cells[layer]:
			if f._centre(cell).distance_to(p) > float(layers[layer]):
				continue
			var has: Array = []
			for n: Variant in f._cells[layer][cell]:
				has.append((n as GrownCell).trees if n is GrownCell else [(n as MultiMeshInstance3D).multimesh.buffer, (n as MultiMeshInstance3D).visibility_range_end, (n as MultiMeshInstance3D).position])
			out[[layer, cell]] = hash(has)
	return out


func _run() -> void:
	main.controls.scripted = true
	main.controls.handbrake = true
	var w: Node = main.track_world
	var f: Forest = w.forest
	var level := f.plants
	main.car.freeze = true
	await _settle(w)
	var spare := _spare()
	await _fly(900.0, 1500.0, 1.2)
	var took := await _settle(w)
	_check("everything is put up in the end", took >= 0, "%d frames after the last metre" % took)
	_look_at(w, "after flying")
	await _fly(2400.0, 900.0, 1.2, func() -> void: f.set_plants((f.plants + 1) % 4))
	f.set_plants(level)
	took = await _settle(w)
	_check("and after the setting was changed on the way", took >= 0, "%d frames" % took)
	_look_at(w, "after that")
	_check("nothing is left over", _spare() <= spare, "%d nodes outside the world, %d before" % [_spare(), spare])
	await _fly(3300.0, 300.0, 4.0)
	reparent(get_tree().root)
	main.queue_free()                     # with work under way
	await _frames(10)
	_check("nothing is left over when it is left in the middle of it", _spare() <= spare, "%d nodes outside the world" % _spare())
	print("LOADING TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(mini(_failures, 1))


func _look_at(w: Node, when: String) -> void:
	var f: Forest = w.forest
	var pos: Vector3 = main.car.global_position
	var outside := 0
	var all := 0
	for layer: String in f._cells:
		for cell: Vector2i in f._cells[layer]:
			for n: Variant in f._cells[layer][cell]:
				all += 1
				if n is Node and (n as Node).get_parent() != f:
					outside += 1
	_check("every batch is in the world, " + when, outside == 0 and all > 0, "%d of %d are not" % [outside, all])
	var bare := 0
	for key: Vector2i in w.streamer._chunks:
		bare += int((w.streamer._chunks[key] as Node).find_children("*", "MeshInstance3D", false, false).is_empty())
	_check("every piece of ground is drawn, " + when, bare == 0, "%d of %d are not" % [bare, w.streamer._chunks.size()])
	var had := _stands(f, pos)
	for layer: String in f._cells:
		f._forget_looking()
		f._join_near()
		for cell: Vector2i in f._cells[layer]:
			f._drop(layer, cell)
		f._cells[layer].clear()
	f.prime(pos)
	var anew := _stands(f, pos)
	var differ := 0
	for key: Array in anew:
		differ += int(had.get(key) != anew[key])
	_check("it is the same as worked out at once, " + when, differ == 0 and had.size() == anew.size(), "%d of %d cells differ, %d before" % [differ, anew.size(), had.size()])
