class_name Mirror
extends Node
## True mirror reflections for the wet road. A second camera looks at the world from below the
## road, as a mirror would show it, and draws the cars and the things that stand along the road
## into a picture that the road's shader lays into the puddles. Unlike reflections worked out from
## the screen, this also shows what is hidden or out of view: the underside of the car ahead, lamps
## just outside the picture, the car's own tail lights right behind it.
##
## Only things standing on the road are drawn (layer MIRROR_LAYER): the engine cannot cut the view
## off at the road surface, so ground and plants that lie below the road would show up wrongly.
## Those still reflect through the screen reflections.

const MIRROR_LAYER := 4        # bit value of render layer 3
const SCALE := 0.5             # size of the mirror picture against the window; ripples hide the rest
static var view_rid := RID()   # for the benchmark
static var active := false

var track: TrackData
var car: Car
var sky: SkyEnv
var material: ShaderMaterial   # the road's
var wanted := false            # the graphics option
var puddles := 0.0             # how much water stands on the road, set by the weather as it changes
var enabled := false: set = set_enabled

var _view: SubViewport
var _cam: Camera3D
var _env: Environment
var _hint := -1
var _tagged := {}
var _warm := 0


func setup(road_material: ShaderMaterial, track_data: TrackData, player: Car, sky_env: SkyEnv) -> void:
	material = road_material
	track = track_data
	car = player
	sky = sky_env
	process_priority = 100     # after the cameras have moved
	if DisplayServer.get_name() == "headless" or material == null:
		return
	_view = SubViewport.new()
	_view.transparent_bg = true
	_view.use_hdr_2d = true
	_view.positional_shadow_atlas_size = 0      # no lamp shadows in the mirror
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	view_rid = _view.get_viewport_rid()
	_cam = Camera3D.new()
	_cam.cull_mask = MIRROR_LAYER
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.fog_enabled = true
	_cam.environment = _env
	_view.add_child(_cam)
	material.set_shader_parameter("mirror_tex", _view.get_texture())
	material.set_shader_parameter("mirror_on", 0.0)


func set_enabled(on: bool) -> void:
	if on == enabled or _view == null:
		return
	enabled = on
	active = on
	if _view != null:
		_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
		material.set_shader_parameter("mirror_on", 1.0 if enabled else 0.0)


## Marks a node and everything under it as something the mirror shows.
static func tag(node: Node) -> void:
	if node is VisualInstance3D and not node is Light3D:
		(node as VisualInstance3D).layers |= MIRROR_LAYER
	for child in node.get_children():
		tag(child)


func _process(_dt: float) -> void:
	# The second camera only runs while there is standing water to show its picture. Puddles grow
	# from nothing as the road gets wetter, so the picture comes and goes with them unseen.
	# The first picture ever drawn takes the graphics card a few hundredths of a second to prepare
	# for, which would be felt as a hitch when rain starts mid-run. So a few are drawn at the start.
	if wanted and _warm < 6:
		_warm += 1
	set_enabled(wanted and (puddles > 0.004 or (_warm > 0 and _warm < 6)))
	if not enabled:
		return
	var main_cam := get_viewport().get_camera_3d()
	if main_cam == null or car == null:
		return
	# Other cars come and go; mark the new ones.
	for other in KnockableCar.all:
		if not _tagged.has(other.get_instance_id()):
			_tagged[other.get_instance_id()] = true
			tag(other)

	# The road surface under the car, as a plane.
	var point := car.global_position
	var normal := Vector3.UP
	if track != null:
		_hint = track.nearest_index(car.global_position, _hint)
		var i := clampi(_hint, 0, track.count() - 2)
		var along := track.tangent(i)
		var across := along.cross(Vector3.UP).normalized()
		var b := track.bank[i]
		across = (across * cos(b) + Vector3.UP * sin(b)).normalized()
		normal = across.cross(along).normalized()
		if normal.y < 0.0:
			normal = -normal
		# Through the road's middle line, unless the car has left the road.
		var mid := track.points[i]
		if absf((car.global_position - mid).dot(normal)) < 1.0:
			point = mid + along * (car.global_position - mid).dot(along)
	var d := -normal.dot(point)

	var size := Vector2i(Vector2(get_viewport().get_visible_rect().size) * SCALE)
	if _view.size != size:
		_view.size = size
	# As the main picture has it: the engine prepares new materials for one MSAA level only, and with
	# another one here the game stops for each when the mirror first shows it.
	if _view.msaa_3d != get_viewport().msaa_3d:
		_view.msaa_3d = get_viewport().msaa_3d
	var t := main_cam.global_transform
	var up := _flip(t.basis.y, normal)
	var back := _flip(t.basis.z, normal)
	var eye := t.origin - normal * 2.0 * (normal.dot(t.origin) + d)
	_cam.global_transform = Transform3D(Basis(up.cross(back), up, back).orthonormalized(), eye)
	_cam.fov = main_cam.fov
	_cam.near = main_cam.near
	_cam.far = 300.0
	if sky != null:
		_env.sky = sky.environment.sky
		_env.ambient_light_energy = sky.environment.ambient_light_energy
		_env.ambient_light_color = sky.environment.ambient_light_color
		_env.ambient_light_sky_contribution = sky.environment.ambient_light_sky_contribution
		_env.fog_density = sky.environment.fog_density
		_env.fog_light_color = sky.environment.fog_light_color
		# In the dark anything bright in the mirror is a lamp; by day only the brightest things are.
		material.set_shader_parameter("mirror_lamp_from", lerpf(0.25, 0.9, sky.daylight()))
	material.set_shader_parameter("mirror_plane", Plane(normal, -d))


static func _flip(v: Vector3, n: Vector3) -> Vector3:
	return v - n * 2.0 * n.dot(v)
