class_name CloudMap
extends Node
## Clouds with depth for the sky (the "Volumetric" setting). Walking through a cloud layer for
## every pixel of the screen every frame would cost a great deal, and clouds are slow: so the walk
## is done into a picture of the whole sky, one small tile per frame, and the sky shader only looks
## the picture up. Three pictures take turns: two finished ones are shown, sliding and fading from
## the older to the newer, while the third is being drawn. The sky shader shifts each picture by
## how far the wind and the car have moved since it was drawn, so nothing jumps or lags.

const SIZE := 2048
const TILES := 16                # across; twice as many down: one of 512 tiles is drawn each frame
const DETAIL := 32               # size of the block of small lumps
const REF_HEIGHT := 0.45         # where in the layer a cloud is taken to be when a picture is shifted
const JUMP := 60.0               # metres from one frame to the next that no car drives: it was put somewhere else

var sky_material: ShaderMaterial
var noise: Texture2D
var enabled := false: set = set_enabled

# What the weather asks for now; copied into a picture's own settings when its turn starts.
var origin := Vector3.ZERO
var drift := Vector2.ZERO
var churn := 0.0
var light_dir := Vector3.UP
var cover := 0.4
var base_h := 1400.0
var thick := 900.0
var dense := 1.0
var sheet := 0.0
var heaps := 1.0
var plain := 0.0
var frames_drawn := 0            # for the tests and the benchmark

var _views: Array[SubViewport] = []
var _rects: Array[ColorRect] = []
var _mats: Array[ShaderMaterial] = []
var _detail: ImageTexture3D
var _detail_images: Array[Image] = []
var _task := -1
var _old := 0                    # which picture is fading out, which one in, and which one is being drawn
var _new := 0
var _next := 1
var _tile := 0
var _fill := false               # a picture has to be drawn whole, at the start or after a jump
var _last_origin := Vector3.INF
var _order: PackedInt32Array
var _last_cover := -1.0
var _last_base := 0.0
var _shown_light := Vector3.UP


func setup(material: ShaderMaterial, noise_tex: Texture2D) -> void:
	sky_material = material
	noise = noise_tex
	process_priority = 90       # after the camera has moved
	if DisplayServer.get_name() == "headless":
		return
	_task = WorkerThreadPool.add_task(_make_detail)
	var shader: Shader = load("res://shaders/cloud_map.gdshader")
	for i in 3:
		var view := SubViewport.new()
		view.size = Vector2i(SIZE, SIZE)
		view.transparent_bg = true
		view.use_hdr_2d = true
		view.disable_3d = true
		view.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(view)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("noise_tex", noise)
		mat.set_shader_parameter("map_size", float(SIZE))
		var rect := ColorRect.new()
		rect.material = mat
		view.add_child(rect)
		_views.append(view)
		_rects.append(rect)
		_mats.append(mat)
	# Tiles are drawn in a scattered order, so a turn never shows as a line moving over the sky.
	var order: Array = range(TILES * TILES * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var keep: int = order[i]
		order[i] = order[j]
		order[j] = keep
	_order = PackedInt32Array(order)


func set_enabled(on: bool) -> void:
	enabled = on and not _views.is_empty()
	if not enabled:
		sky_material.set_shader_parameter("volumetric", false)
	elif _detail != null:
		refresh()


## Draws one picture whole in the next frame and shows only that: at the start, when the weather jumps, and
## when the car is put somewhere else. The others follow piece by piece as always.
func refresh() -> void:
	_fill = true
	_tile = 0


func _snapshot(i: int) -> void:
	var m := _mats[i]
	m.set_shader_parameter("origin", origin)
	m.set_shader_parameter("drift", drift)
	m.set_shader_parameter("churn", churn)
	m.set_shader_parameter("light_dir", light_dir)
	m.set_shader_parameter("cover", cover)
	m.set_shader_parameter("base_h", base_h)
	m.set_shader_parameter("thick", thick)
	m.set_shader_parameter("dense", dense)
	m.set_shader_parameter("sheet", sheet)
	m.set_shader_parameter("heaps", heaps)
	m.set_shader_parameter("plain", plain)
	_views[i].set_meta("origin", origin)
	_views[i].set_meta("drift", drift)
	_views[i].set_meta("ref", base_h + thick * REF_HEIGHT)
	_shown_light = light_dir


func _process(_dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_detail = ImageTexture3D.new()
		_detail.create(Image.FORMAT_R8, DETAIL, DETAIL, DETAIL, false, _detail_images)
		_detail_images = []
		for m in _mats:
			m.set_shader_parameter("detail_tex", _detail)
		if enabled:
			refresh()
	if not enabled or _detail == null:
		return
	# A jump (weather picked in the menu, a restart, the sun giving way to the moon) cannot be slid into.
	# Nor can one of the car: a picture drawn kilometres away, slid that far, is pulled into long slanted streaks.
	var put_elsewhere := _last_origin.is_finite() and origin.distance_to(_last_origin) > JUMP
	_last_origin = origin
	if put_elsewhere:
		refresh()
	# Weather that turns by itself is not a jump, however far it goes: there one picture fades into the next.
	var picked := _last_cover >= 0.0 and (absf(cover - _last_cover) > 0.05 or absf(base_h - _last_base) > 80.0)
	_last_cover = cover
	_last_base = base_h
	if picked or light_dir.dot(_shown_light) < 0.9:
		refresh()
	if _fill:
		_snapshot(0)
		_rects[0].position = Vector2.ZERO
		_rects[0].size = Vector2(SIZE, SIZE)
		_views[0].render_target_update_mode = SubViewport.UPDATE_ONCE
		_fill = false
		_old = 0
		_new = 0
		_next = 1
	else:
		var target := _next
		if _tile == 0:
			_snapshot(target)
		var cell := _order[_tile]
		var side := float(SIZE) / TILES
		_rects[target].position = Vector2(cell % TILES, (cell / TILES) * 0.5) * side
		_rects[target].size = Vector2(side, side * 0.5)
		_views[target].render_target_update_mode = SubViewport.UPDATE_ONCE
		_tile += 1
		if _tile >= TILES * TILES * 2:
			_tile = 0
			_next = 3 - _new - target if _new != target else (target + 1) % 3
			_old = _new
			_new = target
	frames_drawn += 1
	var a := _views[_old]
	var b := _views[_new]
	var blend := float(_tile) / (TILES * TILES * 2)
	sky_material.set_shader_parameter("volumetric", true)
	sky_material.set_shader_parameter("map_a", a.get_texture())
	sky_material.set_shader_parameter("map_b", b.get_texture())
	sky_material.set_shader_parameter("map_blend", smoothstep(0.0, 1.0, blend))
	# How far each picture's clouds have moved against the eye since it was drawn.
	for pair: Array in [["shift_a", a], ["shift_b", b]]:
		var v: SubViewport = pair[1]
		var o: Vector3 = v.get_meta("origin", origin)
		var dr: Vector2 = v.get_meta("drift", drift)
		var moved := Vector3(drift.x - dr.x, 0.0, drift.y - dr.y) - (origin - o)
		sky_material.set_shader_parameter(pair[0], Vector4(moved.x, moved.y, moved.z, float(v.get_meta("ref", 1800.0)) - origin.y))


## Small lumps for the edges of the clouds: billows, made once on another processor core and
## wrapped so they repeat.
func _make_detail() -> void:
	var n := DETAIL
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var cells := 4
	var points := PackedVector3Array()
	for i in cells * cells * cells:
		points.append(Vector3(rng.randf(), rng.randf(), rng.randf()))
	var images: Array[Image] = []
	for z in n:
		var data := PackedByteArray()
		data.resize(n * n)
		for y in n:
			for x in n:
				var p := Vector3(x + 0.5, y + 0.5, z + 0.5) / n * cells
				var cx := int(p.x)
				var cy := int(p.y)
				var cz := int(p.z)
				var best := 9.0
				for dz in range(-1, 2):
					for dy in range(-1, 2):
						for dx in range(-1, 2):
							var ix := posmod(cx + dx, cells)
							var iy := posmod(cy + dy, cells)
							var iz := posmod(cz + dz, cells)
							var q := points[(iz * cells + iy) * cells + ix] + Vector3(cx + dx, cy + dy, cz + dz)
							best = minf(best, p.distance_squared_to(q))
				data[y * n + x] = clampi(int(sqrt(best) * 0.85 * 255.0), 0, 255)
		images.append(Image.create_from_data(n, n, false, Image.FORMAT_R8, data))
	_detail_images = images
