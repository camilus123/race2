class_name DentsAhead
extends Node
## Works out ahead what lies inside the cars on the road and the player's own (CarModel.depth_inside), one version of
## one body at a time on another processor core. Left until the first knock, it made that dent show up to 0.7 s late.
## A knock that comes sooner works it out itself, or waits for the rest of it, on its own core.

const LOOK_EVERY := 1.0          # seconds between looks for a kind not seen yet, once all are done

var car: Car
var worked_out := 0              # how many so far, for the tests

var _task := -1
var _model: CarModel             # the one being looked at: a call does not keep it, and the menu may let go of a car meanwhile
var _wait := 0.0


func _process(dt: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_model = null
		worked_out += 1
	_wait -= dt
	if _wait > 0.0:
		return
	var work := _next()
	if not work.is_empty():
		_model = work[0]
		_task = WorkerThreadPool.add_task(_model.inside_of.bind(work[1], work[2], work[3]), false, "the inside of a car")
	else:
		_wait = LOOK_EVERY


func _next() -> Array:
	if is_instance_valid(car) and is_instance_valid(car.visual):
		var work := car.visual.inside_to_work_out()
		if not work.is_empty():
			return work
	for other: RigidBody3D in KnockableCar.everyone():
		if is_instance_valid(other) and is_instance_valid(other.visual):
			var work: Array = other.visual.inside_to_work_out()
			if not work.is_empty():
				return work
	return []


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
