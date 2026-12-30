class_name BenchWho
extends Node
## --bench-who with --bench: how long every single node takes in a frame, whether it has a label of its own or not.
## A marker is put behind each node that works in every frame. Nodes that come later are counted as "newcomers".

static var _last := 0


class Mark:
	extends Node
	var label := ""
	var first := false

	func _note() -> void:
		var now := Time.get_ticks_usec()
		if Perf.on:
			Perf.frame[label] = int(Perf.frame.get(label, 0)) + now - BenchWho._last
		BenchWho._last = Time.get_ticks_usec()

	func _process(_dt: float) -> void:
		_note()

	func _physics_process(_dt: float) -> void:
		_note()


## Puts the marks in, once everything is there.
func _ready() -> void:
	for step: bool in [false, true]:
		var by := {}
		_collect(get_tree().root, step, by)
		var levels: Array = by.keys()
		levels.sort()
		for level: int in levels:
			if absi(level) > 1500:
				continue
			var at := level * 20000
			_mark(step, at - 2, "~before level %d%s" % [level, " step" if step else ""], true)
			_mark(step, at + 1, "~newcomers %d%s" % [level, " step" if step else ""], false)
			var n := at + 2
			for node: Node in by[level]:
				if step:
					node.process_physics_priority = n
				else:
					node.process_priority = n
				var s: Script = node.get_script()
				var what := String(s.resource_path.get_file().get_basename()) if s != null else node.get_class()
				_mark(step, n + 1, "~%s%s" % [what, " step" if step else ""], false)
				n += 2
		_mark(step, 79000000, "~after all%s" % (" step" if step else ""), false)


func _collect(node: Node, step: bool, by: Dictionary) -> void:
	if node != self and node.get_parent() != self:
		if (node.is_physics_processing() or node.is_physics_processing_internal()) if step else (node.is_processing() or node.is_processing_internal()):
			(by.get_or_add(node.process_physics_priority if step else node.process_priority, []) as Array).append(node)
	for c in node.get_children():
		_collect(c, step, by)


func _mark(step: bool, level: int, label: String, first: bool) -> void:
	var m := Mark.new()
	m.label = label
	m.first = first
	m.process_priority = level
	m.process_physics_priority = level
	add_child(m)
	m.set_process(not step)
	m.set_physics_process(step)
