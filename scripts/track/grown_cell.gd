class_name GrownCell
extends RefCounted
## The trees of TreeModels that stand in one cell of the forest, near enough to be models. Each tree is an object of
## its own for the engine, so what is out of view costs nothing. It has only the mesh that it needs for the next few
## metres of the viewer's way, and a second object for its shadow as long as twigs throw it. The engine still draws
## all that use the same mesh in one go.
## A lighter mesh merely leaves out what the shader has shrunk away by then, so a fuller one than needed looks the same
## and only one that comes too early would show. That is why Forest looks at a cell again before the viewer has
## gone RESERVE metres, and why a tree is always ready for that far ahead.

static var without := PackedStringArray()
const RESERVE := 16.0          # metres the viewer may go before a cell has to be looked at again
const STEP := 6.0              # and after which it is worth it
const NONE := 255

var trees := PackedFloat32Array()    # 16 numbers each, as Forest.trees_of gives them, in the last one its row
var models: TreeModels
var scenario: RID
var seen_from := Vector3.INF         # where the viewer was when it was looked at last
var _middle := PackedVector3Array()
var _per := PackedFloat32Array()     # how many of its heights a metre is, for the viewer's picture
var _row := PackedByteArray()
var _ends := PackedFloat32Array()    # heights away where the picture has taken over, and where the shadow of the twigs ends
var _has := PackedByteArray()        # which mesh each one has now
var _tree: Array[RID] = []
var _shade: Array[RID] = []


## `detail`: Forest's.
func begin(detail: float) -> void:
	var n := trees.size() / 16
	_middle.resize(n)
	_per.resize(n)
	_row.resize(n)
	_ends.resize(n * 2)
	_has.resize(n)
	_has.fill(NONE)
	_tree.resize(n)
	_shade.resize(n)
	for i in n:
		var t := i * 16
		var tall := trees[t + 5]
		_row[i] = roundi(trees[t + 15] * 16.0)
		_middle[i] = Vector3(trees[t + 3], trees[t + 7] + tall * 0.5, trees[t + 11])
		_per[i] = detail / (tall * TreeModels.own_size(trees[t + 3], trees[t + 11]))
		_ends[i * 2] = 0.0 if without.has("near") else end(float(models.trees[_row[i]]["picture_from"]), TreeModels.BAND, tall)
		_ends[i * 2 + 1] = 0.0 if without.has("shade") or models.shade_to < 0.1 else end(models.shade_to, TreeModels.SHADE_BAND, tall)


## Where a crossfade is over, in heights: as as_picture() in shaders/tree_detail.gdshaderinc has it.
static func end(to: float, band: float, tall: float) -> float:
	return to + minf(band * 0.5 / tall, to * 0.45)


## Gives every tree what it needs until the viewer is RESERVE metres from here.
func look(from: Vector3) -> void:
	seen_from = from
	for i in _row.size():
		var per := _per[i]
		var least := (_middle[i].distance_to(from) - RESERVE) * per       # heights away at the nearest until then
		var had := _has[i]
		if least > _ends[i * 2]:
			if had != NONE and least > _ends[i * 2] + 3.0 * per:
				_has[i] = NONE
				RenderingServer.free_rid(_tree[i])
				_tree[i] = RID()
		else:
			var starts := models.starts[_row[i]]
			var level := starts.size() - 1
			while level > 0 and starts[level] > least:
				level -= 1
			if level != had:
				_has[i] = level
				if had == NONE:
					_tree[i] = _put(models.near[_row[i]][level], i, _ends[i * 2], false)
				else:
					RenderingServer.instance_set_base(_tree[i], (models.near[_row[i]][level] as Mesh).get_rid())
		var dark := _shade[i].is_valid()
		if least <= _ends[i * 2 + 1]:
			if not dark:
				_shade[i] = _put(models.shade[_row[i]], i, _ends[i * 2 + 1], true)
		elif dark and least > _ends[i * 2 + 1] + 3.0 * per:
			RenderingServer.free_rid(_shade[i])
			_shade[i] = RID()


func _put(mesh: Mesh, i: int, to: float, shadow: bool) -> RID:
	var t := i * 16
	var r := RenderingServer.instance_create2(mesh.get_rid(), scenario)
	RenderingServer.instance_set_transform(r, Transform3D(Basis(Vector3(trees[t], trees[t + 4], trees[t + 8]), Vector3(trees[t + 1], trees[t + 5], trees[t + 9]),
			Vector3(trees[t + 2], trees[t + 6], trees[t + 10])), Vector3(trees[t + 3], trees[t + 7], trees[t + 11])))
	# Its middle is the tree's, as the shader measures from there and the engine from the middle of this box.
	RenderingServer.instance_set_custom_aabb(r, AABB(Vector3(-0.42, -0.10, -0.42), Vector3(0.84, 1.20, 0.84)))
	RenderingServer.instance_geometry_set_cast_shadows_setting(r, RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_geometry_set_visibility_range(r, 0.0, to / _per[i] + 0.2, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
	return r


func clear() -> void:
	for list: Array[RID] in [_tree, _shade]:
		for i in list.size():
			if list[i].is_valid():
				RenderingServer.free_rid(list[i])
				list[i] = RID()
	_has.fill(NONE)
	seen_from = Vector3.INF


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:          # by now it cannot call its own clear() any more
		for list: Array[RID] in [_tree, _shade]:
			for r in list:
				if r.is_valid():
					RenderingServer.free_rid(r)
