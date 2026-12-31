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
## Those still reflect through the screen reflections. Trees are the exception: their far pictures cut
## themselves off at the water (MIRROR in shaders/tree_far.gdshader), and so hide what stands behind them.
##
## A camera can mirror the world in one flat plane only, and a road bends and tilts. So the picture is
## taken in the plane of the road under the car, which turns smoothly as the car goes, and the shader is
## told how the road lies every STATION metres: each spot of water looks up what it would see itself.

const MIRROR_LAYER := 4        # bit value of render layer 3
const ONLY_LAYER := 8          # of layer 4: what the mirror alone shows
const TREES_TO := 300.0        # metres to which it shows trees
const TREES_END := 60.0        # and over how many of them, before that, they thin out
const SCALE := 0.56            # size of the mirror picture against the window; ripples hide the rest
const WIDER := 1.15            # and it shows this much more than the window: water tilted another way looks past its edge
const STATION := 4.0           # metres along the road between the places where its tilt is worked out
const STATIONS := 64           # of them known to the shader at a time, as in road.gdshaderinc
const SMOOTH := 6.0            # metres of road to either side that a place's tilt is averaged over
const LEAD := 1.0              # metres ahead of the car, the way the camera looks
const FOLLOW := 12.0           # how fast the plane goes after the car; only felt where the nearest point of the road leaps
static var view_rid := RID()   # for the benchmark
static var active := false
static var trees: ShaderMaterial        # their material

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
var _at := -1.0                # metres along the road where the picture's plane lies
var _tilts := PackedVector3Array()   # which way the road faces, every STATION metres of the whole track
var _first := -1               # the first of those the shader has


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
	_cam.cull_mask = MIRROR_LAYER | ONLY_LAYER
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
	if track != null:
		_tilts = tilts(track)


func set_enabled(on: bool) -> void:
	if on == enabled or _view == null:
		return
	enabled = on
	active = on
	get_tree().set_group("mirror_only", "visible", on)
	if _view != null:
		_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
		material.set_shader_parameter("mirror_on", 1.0 if enabled else 0.0)


## For a thing that nothing but the mirror shows.
static func only(thing: VisualInstance3D) -> void:
	thing.layers = ONLY_LAYER
	thing.visible = active
	thing.add_to_group("mirror_only")


## Marks a node and everything under it as something the mirror shows.
static func tag(node: Node) -> void:
	if node is VisualInstance3D and not node is Light3D:
		(node as VisualInstance3D).layers |= MIRROR_LAYER
	for child in node.get_children():
		tag(child)


func _process(dt: float) -> void:
	var t0 := Perf.begin()
	_each_frame(dt)
	Perf.end("mirror", t0)


func _each_frame(dt: float) -> void:
	# The second camera only runs while there is standing water to show its picture. Puddles grow
	# from nothing as the road gets wetter, so the picture comes and goes with them unseen.
	# The first picture ever drawn takes the graphics card a few hundredths of a second to prepare
	# for, which would be felt as a hitch when rain starts mid-run. So a few are drawn at the start.
	if wanted and _warm < 6:
		_warm += 1
	set_enabled(wanted and (puddles > 0.004 or (_warm > 0 and _warm < 6)))
	if _view == null or not (enabled or puddles > 0.0):
		return
	var main_cam := get_viewport().get_camera_3d()
	if main_cam == null or car == null:
		return
	main_cam.cull_mask &= ~ONLY_LAYER
	# How the road lies is wanted for the screen reflections too, mirror or not.
	var t := main_cam.global_transform
	if track != null:
		_follow(dt, t)
	if not enabled:
		return
	# Other cars come and go; mark the new ones.
	for other: RigidBody3D in KnockableCar.everyone():
		if not _tagged.has(other.get_instance_id()):
			_tagged[other.get_instance_id()] = true
			tag(other)

	var plane := Plane(Vector3.UP, car.global_position.y) if track == null else plane_at(track, _at)
	var normal := plane.normal

	var size := Vector2i(Vector2(get_viewport().get_visible_rect().size) * SCALE)
	if _view.size != size:
		_view.size = size
	# As the main picture has it: the engine prepares new materials for one MSAA level only, and with
	# another one here the game stops for each when the mirror first shows it.
	if _view.msaa_3d != get_viewport().msaa_3d:
		_view.msaa_3d = get_viewport().msaa_3d
	var up := _flip(t.basis.y, normal)
	var back := _flip(t.basis.z, normal)
	var eye := t.origin - normal * 2.0 * plane.distance_to(t.origin)
	_cam.global_transform = Transform3D(Basis(up.cross(back), up, back).orthonormalized(), eye)
	_cam.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(main_cam.fov) * 0.5) * WIDER))
	_cam.near = main_cam.near
	_cam.far = TREES_TO
	if sky != null:
		_env.sky = sky.environment.sky
		_env.ambient_light_energy = sky.environment.ambient_light_energy
		_env.ambient_light_color = sky.environment.ambient_light_color
		_env.ambient_light_sky_contribution = sky.environment.ambient_light_sky_contribution
		_env.fog_density = sky.environment.fog_density
		_env.fog_light_color = sky.environment.fog_light_color
		# In the dark anything bright in the mirror is a lamp; by day only the brightest things are.
		material.set_shader_parameter("mirror_lamp_from", lerpf(0.25, 0.9, sky.daylight()))
	material.set_shader_parameter("mirror_plane", plane)
	if trees != null:
		trees.set_shader_parameter("water", plane)
		trees.set_shader_parameter("mirror_eye", eye)
	material.set_shader_parameter("mirror_view", _cam.get_camera_projection() * Projection(_cam.global_transform.affine_inverse()))


## Goes along the road with the car, and hands the shader the tilts of the road around there.
func _follow(dt: float, view: Transform3D) -> void:
	var at := car.get_global_transform_interpolated().origin
	_hint = track.nearest_index(at, _hint)
	var along := track.distance_between(at, _hint) + LEAD * -view.basis.z.dot(track.tangent(_hint))
	_at = gone(_at, along, dt)
	var first := clampi(int(_at / STATION) - STATIONS / 2, 0, maxi(_tilts.size() - STATIONS, 0))
	if first != _first:
		_first = first
		material.set_shader_parameter("road_tilts", _tilts.slice(first, first + STATIONS))
		material.set_shader_parameter("road_tilts_from", first * STATION)
		material.set_shader_parameter("road_tilts_on", true)


## Where the plane is after `dt` seconds on its way from one place along the road to another. On the inside
## of a hairpin the nearest point of the road runs several metres ahead at once; the plane does not.
static func gone(from: float, to: float, dt: float) -> float:
	return to if from < 0.0 or absf(to - from) > 40.0 else lerpf(from, to, 1.0 - exp(-dt * FOLLOW))


## The road's surface as a plane, so many metres along it. It is averaged over the points nearby, each
## counting for less the further off it is, so it turns and moves evenly on the way from one to the next.
static func plane_at(on: TrackData, along: float) -> Plane:
	var last := on.count() - 1
	along = clampf(along, 0.0, last * on.spacing)
	var from := clampi(ceili((along - SMOOTH) / on.spacing), 0, last)
	var to := clampi(floori((along + SMOOTH) / on.spacing), 0, last)
	var middle := Vector3.ZERO
	var facing := Vector3.ZERO
	var sum := 0.0
	for i in range(from, to + 1):
		var share := 1.0 + cos(PI * (i * on.spacing - along) / SMOOTH)
		var way := on.tangent(i)
		var across := way.cross(Vector3.UP).normalized()
		facing += (across + Vector3.UP * tan(on.bank[i])).cross(way).normalized() * share
		middle += (on.points[i] - on.points[from]) * share
		sum += share
	return Plane(facing.normalized(), on.points[from] + middle / sum)


static func tilts(on: TrackData) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in maxi(ceili((on.count() - 1) * on.spacing / STATION) + 1, STATIONS):
		out.append(plane_at(on, k * STATION).normal)
	return out


static func _flip(v: Vector3, n: Vector3) -> Vector3:
	return v - n * 2.0 * n.dot(v)
