extends Node
## Hands the plants' shaders the wind of this frame, that of the frame before, and the moment they belong to (see
## shaders/wind.gdshaderinc). It counts the time the shaders know as TIME: the engine adds the length of a frame to
## that whenever it draws one. Where that count stood when this began is read once from a picture a shader draws.

var _time := 0.0
var _frame := -1
var _began := 0                 # microseconds when this frame began
var _seen := -1                 # the frame that is of
var _ticks := 0                 # and when the last one did
var _steps := 0                 # of the physics up to the last frame
var _now := Vector4(1, 0, 0, 0)
var _was := Vector4(1, 0, 0, 0)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	process_physics_priority = -1000
	_ticks = Time.get_ticks_usec()
	RenderingServer.frame_pre_draw.connect(_before_drawing)
	if DisplayServer.get_name() != "headless":
		_set_clock()


## Has a shader write its TIME into a picture of 4 by 4 pixels, in tenths of a millisecond, and sets the count by it.
func _set_clock() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(4, 4)
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var face := ColorRect.new()
	face.size = Vector2(4, 4)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type canvas_item;
void fragment() {
	float n = floor(TIME * 10000.0);
	COLOR = vec4(mod(floor(n / vec3(65536.0, 256.0, 1.0)), 256.0) / 255.0, 1.0);
}"""
	face.material = mat
	view.add_child(face)
	add_child(view)
	for k in 3:
		await RenderingServer.frame_post_draw
	var c := view.get_texture().get_image().get_pixel(1, 1)
	_time = (c.r8 * 65536 + c.g8 * 256 + c.b8) / 10000.0
	view.queue_free()


## What the shaders had as TIME in the last frame.
func now() -> float:
	return _time


## The wind of the frame that is about to be drawn: direction, metres a second, metres the gusts have travelled.
func show_wind(air: Vector4) -> void:
	_now = air


## Either of these is the first thing a frame does.
func _physics_process(_dt: float) -> void:
	_begin()


func _process(_dt: float) -> void:
	_begin()


func _begin() -> void:
	if _seen != Engine.get_frames_drawn():
		_seen = Engine.get_frames_drawn()
		_began = Time.get_ticks_usec()


func _before_drawing() -> void:
	var step := 0.0
	if Engine.get_process_frames() != _frame:
		_frame = Engine.get_process_frames()
		step = _frame_length()
	_time = fmod(_time + step, float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0)))
	# A jump (a restart, other weather, the Wind setting) is not a movement, nor is a frame that took very long.
	if absf(_now.w - _was.w) > 20.0 or step > 0.25:
		_was = _now
	RenderingServer.global_shader_parameter_set("wind", _now)
	RenderingServer.global_shader_parameter_set("wind_pace", (_now - _was) / step if step > 0.0 else Vector4.ZERO)
	RenderingServer.global_shader_parameter_set("wind_time", _time)
	_was = _now


## How much the engine adds to TIME for this frame. After a hitch it does no more than so many steps of the physics
## and tells the scripts a frame shorter by the steps it left out, but TIME goes on by the whole of it.
func _frame_length() -> float:
	var step := get_process_delta_time()
	var steps := Engine.get_physics_frames()
	if steps - _steps >= Engine.max_physics_steps_per_frame:
		var each := 1.0 / Engine.physics_ticks_per_second
		step += maxf(roundf(((_began - _ticks) / 1e6 - step) / each), 0.0) * each
	_ticks = _began
	_steps = steps
	return step
