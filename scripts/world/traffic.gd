class_name Traffic
extends Node3D
## A few cars coming the other way, in their own lane. They are solid. Each one is recycled to
## a spot further up the road once the player has passed it. Turn it off in the settings.

const CARS := 4
const LANE := 2.25              # metres left of the centreline
const PAINTS := [Color(0.75, 0.75, 0.73), Color(0.12, 0.2, 0.42), Color(0.5, 0.08, 0.07), Color(0.1, 0.1, 0.11),
	Color(0.85, 0.82, 0.7), Color(0.12, 0.3, 0.2), Color(0.55, 0.57, 0.6)]

var track: TrackData
var target: Node3D              # the player's car
var sky: SkyEnv
var enabled := true: set = set_enabled

var _cars: Array = []           # [body, visual, distance along the road, speed]
var _def: CarDefinition
var _hint := -1
var _rng := RandomNumberGenerator.new()
var _near_first := OS.get_cmdline_user_args().has("--traffic-near")


func setup(track_data: TrackData, player: Node3D, sky_env: SkyEnv) -> void:
	track = track_data
	target = player
	sky = sky_env
	_rng.seed = 99
	_def = CarDefinition.load_car("saloon_t4")
	if _def == null:
		return
	for k in CARS:
		var body := AnimatableBody3D.new()
		body.sync_to_physics = false
		var visual := CarVisual.new()
		body.add_child(visual)
		visual.build(_def)
		var rest := _def.mount_height - _def.susp_travel * 0.55
		visual.position.y = _def.wheel_radius - rest
		for w in 4:
			var x := -_def.half_track if w % 2 == 0 else _def.half_track
			visual.wheel_nodes[w].position = Vector3(x, rest, _def.front_z if w < 2 else _def.rear_z)
		visual.set_paint(PAINTS[_rng.randi() % PAINTS.size()])
		visual.drop_beams()
		_strip_lights(visual)
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.7, 1.3, 4.4)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position.y = 0.7
		body.add_child(cs)
		add_child(body)
		_cars.append([body, visual, -1.0, 20.0])
	set_enabled(enabled)


func set_enabled(on: bool) -> void:
	enabled = on
	for c: Array in _cars:
		var body: AnimatableBody3D = c[0]
		body.visible = on
		body.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		(body.get_child(1) as CollisionShape3D).disabled = not on
		c[2] = -1.0


## Sends every car back up the road, for the start of a run.
func reset() -> void:
	for c: Array in _cars:
		c[2] = -1.0


## Headlight beams on several cars cost too much; the lamps still glow.
static func _strip_lights(node: Node) -> void:
	for child in node.get_children():
		if child is Light3D:
			child.free()
		else:
			if child is GeometryInstance3D:
				(child as GeometryInstance3D).visibility_range_end = 900.0
			_strip_lights(child)


func _physics_process(dt: float) -> void:
	if not enabled or target == null or track == null or _cars.is_empty():
		return
	_hint = track.nearest_index(target.global_position, _hint)
	var me := _hint * track.spacing
	var end := (track.points.size() - 1) * track.spacing
	var dark := sky != null and sky.sun_elevation < 4.0
	var slot := 0
	for c: Array in _cars:
		slot += 1
		var d: float = c[2]
		if d < 0.0 or d < me - 160.0 or d > me + 2600.0:
			# Back into the queue, well out of sight ahead and spaced from the others.
			d = me + 320.0 + 420.0 * slot + _rng.randf_range(0.0, 260.0)
			if _near_first:
				d = me + 20.0 + 45.0 * slot   # --traffic-near: for looking at them in a screenshot
			c[3] = _rng.randf_range(16.0, 24.0)
			(c[1] as CarVisual).set_paint(PAINTS[_rng.randi() % PAINTS.size()])
		d -= float(c[3]) * dt
		c[2] = d
		var body: AnimatableBody3D = c[0]
		var on_road := d > 30.0 and d < end - 30.0
		body.visible = on_road
		(body.get_child(1) as CollisionShape3D).disabled = not on_road
		if not on_road:
			continue
		var f := d / track.spacing
		var i := clampi(int(f), 1, track.points.size() - 3)
		var frac := clampf(f - i, 0.0, 1.0)
		var p := track.points[i].lerp(track.points[i + 1], frac)
		var t := track.tangent(i).lerp(track.tangent(i + 1), frac).normalized()
		var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		var bank := lerpf(track.bank[i], track.bank[i + 1], frac)
		var pos := p - right * LANE - Vector3.UP * (LANE * tan(bank))
		# Facing back down the road, leaning with the camber.
		var basis := Basis.looking_at(-t, Vector3.UP).rotated(t, -bank)
		body.global_transform = Transform3D(basis, pos)
		var visual: CarVisual = c[1]
		visual.set_lights(dark)
		var spin := float(c[3]) * dt / _def.wheel_radius
		for s in visual.wheel_spinners:
			s.rotate_x(-spin)
