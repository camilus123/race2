class_name GrownCell
extends Node
## The trees of TreeModels that stand in one cell of the forest, near enough to be models. Each tree is an object of
## its own for the engine, so what is out of view, or too near or too far for a mesh, costs nothing: a cell's trees
## share no batch. The engine still draws all that use the same mesh in one go.

static var without := PackedStringArray()
const AT_ONCE := 24            # trees put up in one frame

var trees := PackedFloat32Array()    # 16 numbers each, as Forest.trees_of gives them, in the last one its row
var models: TreeModels
var scenario: RID
var detail := 1.0
var hurry := false             # all at once: the loading screen hides it
var _rids: Array[RID] = []
var _ranges := PackedFloat32Array()  # for each of _rids: heights away it starts and ends (a shadow: minus how tall it is), metres in one height
var _at := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if hurry:
		while _at < trees.size():
			_plant()
		set_process(false)


func _process(_dt: float) -> void:
	for k in AT_ONCE:
		if _at >= trees.size():
			set_process(false)
			return
		_plant()


func _plant() -> void:
	var i := _at
	_at += 16
	var t := trees.slice(i, i + 16)
	var row := roundi(t[15] * 16.0)
	var info: Dictionary = models.trees[row]
	var place := Transform3D(Basis(Vector3(t[0], t[4], t[8]), Vector3(t[1], t[5], t[9]), Vector3(t[2], t[6], t[10])), Vector3(t[3], t[7], t[11]))
	var metre := t[5] * TreeModels.own_size(t[3], t[11])      # a height of the tree, in metres of distance
	var meshes: Array = info["meshes"]
	for k in 0 if without.has("near") else meshes.size():
		var from := float(meshes[k]["starts"])
		var to := float(meshes[k + 1]["starts"]) if k + 1 < meshes.size() else _end(float(info["picture_from"]), TreeModels.BAND, t[5])
		_put(models.near[row][k], place, from, to, metre, false)
	if not without.has("shade"):
		_put(models.shade[row], place, 0.0, -t[5], metre, true)


## Where a crossfade is over, in heights: as as_picture() in shaders/tree_detail.gdshaderinc has it.
static func _end(to: float, band: float, tall: float) -> float:
	return to + minf(band * 0.5 / tall, to * 0.45)


func _put(mesh: Mesh, place: Transform3D, from: float, to: float, metre: float, shadow: bool) -> void:
	var r := RenderingServer.instance_create2(mesh.get_rid(), scenario)
	RenderingServer.instance_set_transform(r, place)
	# Its middle is the tree's, as the shader measures from there and the engine from the middle of this box.
	RenderingServer.instance_set_custom_aabb(r, AABB(Vector3(-0.42, -0.10, -0.42), Vector3(0.84, 1.20, 0.84)))
	RenderingServer.instance_geometry_set_cast_shadows_setting(r, RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else RenderingServer.SHADOW_CASTING_SETTING_OFF)
	_rids.append(r)
	_ranges.append_array([from, to, metre])
	_set_range(_rids.size() - 1)


func _set_range(i: int) -> void:
	var metre := _ranges[i * 3 + 2] / detail
	var to := _ranges[i * 3 + 1]
	if to < 0.0:
		to = _end(models.shade_to, TreeModels.SHADE_BAND, -to)
	RenderingServer.instance_geometry_set_visibility_range(_rids[i], _ranges[i * 3] * metre, to * metre + 0.2, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)


func set_detail(to: float) -> void:
	detail = to
	for i in _rids.size():
		_set_range(i)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for r in _rids:
			RenderingServer.free_rid(r)
