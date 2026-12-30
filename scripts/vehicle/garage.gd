class_name Garage
extends Node
## The cars one can choose, for the menu: their models are read by another processor core, the one asked for
## first, and once read and put together they are kept, so that going through them never stops the picture.
## Nothing is read before begin(), so that the game starts as quickly as with one car, and let_go() drops
## all but the car that is driven.

var looks: Dictionary = {}       # car -> its CarVisual, built, whether it is on show or not
var worst_ms := 0.0              # the longest that building one held up a picture, for the tests

var cars: Array[Dictionary] = []  # what their car.json files say, in the order of the menu
var _infos: Dictionary = {}      # car -> the same
var _defs: Dictionary = {}
var _order: PackedStringArray = []
var _open := false
var _wanted := ""
var _task := -1
var _reading := ""
var _read: Array = [null]        # what the other core has read


func setup(all: Array[Dictionary], driven: Car) -> void:
	cars = all
	for info in cars:
		_infos[info["id"]] = info
		_order.append(info["id"])
	_defs[driven.def.id] = driven.def
	looks[driven.def.id] = driven.visual
	set_process(false)


func has(id: String) -> bool:
	return _infos.has(id)


func definition(id: String) -> CarDefinition:
	if not _defs.has(id):
		_defs[id] = CarDefinition.load_car(id)
	return _defs[id]


## Starts reading what has not been read.
func begin() -> void:
	_open = true
	set_process(true)


## This one next.
func want(id: String) -> void:
	_wanted = id
	begin()


func is_ready(id: String) -> bool:
	return looks.has(id)


## The car's looks, at once: waits for the model if it has not been read yet.
func look(id: String) -> CarVisual:
	if not looks.has(id):
		if _reading != "":
			_take()
		_build(id)
	return looks[id]


## Forgets every car but one: while driving, only that one should take up memory.
func let_go(but: String) -> void:
	_open = false
	_wanted = ""
	if _reading != "":
		_take()
	for id: String in looks.keys():
		if id != but:
			looks[id].queue_free()
			looks.erase(id)
			CarModel.forget(_path(id))
	set_process(false)


func _path(id: String) -> String:
	return Data.resolve("cars/%s/body.glb" % id)


func _process(_dt: float) -> void:
	if _reading != "":
		if WorkerThreadPool.is_task_completed(_task):
			_take()
		return
	# Built one picture after it was read, and no two in the same picture.
	for id: String in ([_wanted] if _wanted != "" else []) + Array(_order):
		if looks.has(id) or not _infos.has(id):
			continue
		if CarModel.is_known(_path(id)):
			_build(id)
		elif _open:
			_reading = id
			_task = WorkerThreadPool.add_task(_read_model.bind(_path(id)), false, "a car's model")
		return
	set_process(false)


func _read_model(path: String) -> void:
	_read[0] = CarModel.from_file(path)


func _take() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	CarModel.know(_path(_reading), _read[0])
	_read[0] = null
	_reading = ""


func _build(id: String) -> void:
	var t := Time.get_ticks_usec()
	var visual := CarVisual.new()
	visual.modelled = true
	visual.build(definition(id))
	visual.set_paint(Save.paint_of(id, definition(id).paint))
	Mirror.tag(visual)
	looks[id] = visual
	worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - t) / 1000.0)


func _exit_tree() -> void:
	if _reading != "":
		_take()
	for id: String in looks:
		if is_instance_valid(looks[id]) and not looks[id].is_inside_tree():
			looks[id].queue_free()
	looks.clear()
