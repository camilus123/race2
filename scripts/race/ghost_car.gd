class_name GhostCar
extends Node3D
## Translucent replay of the best run. Frames are 7 floats each: position xyz, rotation quaternion xyzw.

const PALE := Color(0.6, 0.85, 1.0)

var frames := PackedFloat32Array()
var tint := PALE
var playing := false            # true while the replay is running, also when the ghost is faded out
var _dists := PackedFloat32Array()    # how far along the road the ghost was at each frame
var _seek := 0
var of_car := ""                # whose body it has
var _visual: CarVisual
var _mat: ShaderMaterial


## Also gives it the body of another car.
func setup(def: CarDefinition) -> void:
	if _visual != null:
		remove_child(_visual)
		_visual.queue_free()
	of_car = def.id
	_visual = CarVisual.new()
	_visual.modelled = true
	add_child(_visual)
	_visual.build(def, false)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/ghost_car.gdshader")
	mat.render_priority = 1
	# Drawn first, unseen: only its depth counts, so that one sees the ghost's outside and not through to its seats.
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(1, 1, 1, 0)
	skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	skin.grow = true
	skin.grow_amount = -0.008      # just inside, or the two would fight for the same depth
	skin.next_pass = mat
	_tint(_visual, skin)
	_mat = mat
	for i in 4:   # wheels sit at ride height
		_visual.wheel_nodes[i].position = Vector3(
			(-def.half_track if i % 2 == 0 else def.half_track), def.wheel_radius if i < 2 else def.wheel_radius_rear, def.front_z if i < 2 else def.rear_z)
	visible = false


func _tint(node: Node, mat: Material) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			child.material_override = mat
			child.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tint(child, mat)


## The colour of the car in the run, light enough to be seen through. Runs saved without one keep the pale blue.
func set_paint(paint: Color) -> void:
	tint = PALE
	if paint.a > 0.0:
		tint = Color.from_hsv(paint.h, paint.s * 0.8, maxf(paint.v, 0.8))
	_mat.set_shader_parameter("tint", tint)


## 0 = invisible, 1 = normal ghost look.
func set_fade(a: float) -> void:
	_mat.set_shader_parameter("strength", clampf(a, 0.0, 1.0))


## Raises or lowers lamps that fold away, so that the ghost looks like the car it runs against.
func set_lights(on: bool) -> void:
	_visual.raise_lamps(on)


func frame_count() -> int:
	return frames.size() / 7


func show_at(time: float) -> void:
	var n := frame_count()
	playing = false
	if n < 2:
		visible = false
		return
	var f := time * RaceSession.GHOST_RATE
	var i := int(f)
	if i >= n - 1:
		visible = false
		return
	visible = true
	playing = true
	var t := f - i
	var a := i * 7
	var b := a + 7
	var pa := Vector3(frames[a], frames[a + 1], frames[a + 2])
	var pb := Vector3(frames[b], frames[b + 1], frames[b + 2])
	var qa := Quaternion(frames[a + 3], frames[a + 4], frames[a + 5], frames[a + 6]).normalized()
	var qb := Quaternion(frames[b + 3], frames[b + 4], frames[b + 5], frames[b + 6]).normalized()
	global_transform = Transform3D(Basis(qa.slerp(qb, t)), pa.lerp(pb, t))



## Works out where along the road the ghost was at every moment, so that the gap to it can be shown.
func index(track: TrackData) -> void:
	_dists.clear()
	_seek = 0
	var hint := -1
	var best := 0.0
	for k in frame_count():
		var p := Vector3(frames[k * 7], frames[k * 7 + 1], frames[k * 7 + 2])
		hint = track.nearest_index(p, hint)
		best = maxf(best, track.distance_at(p, hint))    # never backwards, so it can be searched
		_dists.append(best)


## Seconds into its run at which the ghost reached a distance along the road, or -1 if it never did.
func time_at(dist: float) -> float:
	var n := _dists.size()
	if n < 2 or dist > _dists[n - 1]:
		return -1.0
	if dist <= _dists[0]:
		return 0.0
	_seek = clampi(_seek, 0, n - 2)
	while _seek > 0 and _dists[_seek] > dist:
		_seek -= 1
	while _seek < n - 2 and _dists[_seek + 1] < dist:
		_seek += 1
	var span := _dists[_seek + 1] - _dists[_seek]
	var part := clampf((dist - _dists[_seek]) / span, 0.0, 1.0) if span > 0.001 else 0.0
	return (_seek + part) / RaceSession.GHOST_RATE