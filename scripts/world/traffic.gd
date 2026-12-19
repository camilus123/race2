class_name Traffic
extends Node3D
## A few cars coming the other way, in their own lane. Each is a KnockableCar: scenery while it
## drives, a real rigid body when the player is close, so a crash pushes both cars about. A car is
## recycled to a spot further up the road once the player has left it behind. Turn it off in the
## settings.

const CARS := 4
const LANE := 2.25              # metres left of the centreline
const PAINTS := [Color(0.75, 0.75, 0.73), Color(0.12, 0.2, 0.42), Color(0.5, 0.08, 0.07), Color(0.1, 0.1, 0.11),
	Color(0.85, 0.82, 0.7), Color(0.12, 0.3, 0.2), Color(0.55, 0.57, 0.6)]

var track: TrackData
var target: Node3D              # the player's car
var sky: SkyEnv
var enabled := true: set = set_enabled

var _cars: Array = []           # [KnockableCar, distance along the road, speed]
var _def: CarDefinition
var _hint := -1
var _rng := RandomNumberGenerator.new()
var _near_first := OS.get_cmdline_user_args().has("--traffic-near")


func setup(track_data: TrackData, player: Node3D, sky_env: SkyEnv) -> void:
	track = track_data
	target = player
	KnockableCar.player = player
	sky = sky_env
	_rng.seed = 99
	_def = CarDefinition.load_car("saloon_t4")
	if _def == null:
		return
	for k in CARS:
		var car := KnockableCar.create(_def, PAINTS[_rng.randi() % PAINTS.size()], true)
		_limit_range(car.visual)
		add_child(car)
		_cars.append([car, -1.0, 20.0])
	set_enabled(enabled)


func set_enabled(on: bool) -> void:
	enabled = on
	for c: Array in _cars:
		var car: KnockableCar = c[0]
		_park(car)
		car.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		c[1] = -1.0


## Sends every car back up the road, for the start of a run.
func reset() -> void:
	for c: Array in _cars:
		c[1] = -1.0
	KnockableCar.reset_all()


## Out of sight and out of the way, under the world.
func _park(car: KnockableCar) -> void:
	car.visible = false
	car.restore(Transform3D(Basis.IDENTITY, Vector3(0, -500, 0)))
	(car.get_child(1) as CollisionShape3D).disabled = true


static func _limit_range(node: Node) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			(child as GeometryInstance3D).visibility_range_end = 900.0
		_limit_range(child)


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
		var car: KnockableCar = c[0]
		var d: float = c[1]
		if car.crashed:
			# Left where the crash put it until the player has driven on.
			if car.global_position.distance_to(target.global_position) < 220.0:
				continue
			d = -1.0
		if d < 0.0 or d < me - 160.0 or d > me + 2600.0:
			# Back into the queue, well out of sight ahead and spaced from the others.
			d = me + 320.0 + 420.0 * slot + _rng.randf_range(0.0, 260.0)
			if _near_first:
				d = me + 20.0 + 45.0 * slot   # --traffic-near: for looking at them in a screenshot
			c[2] = _rng.randf_range(16.0, 24.0)
			car.visual.set_paint(PAINTS[_rng.randi() % PAINTS.size()])
			car.restore(car.global_transform)
		d -= float(c[2]) * dt
		c[1] = d
		var on_road := d > 30.0 and d < end - 30.0
		if not on_road:
			if car.visible:
				_park(car)
			continue
		var f := d / track.spacing
		var i := clampi(int(f), 1, track.points.size() - 3)
		var frac := clampf(f - i, 0.0, 1.0)
		var t := track.tangent(i).lerp(track.tangent(i + 1), frac).normalized()
		car.cruise = -t * float(c[2])
		car.visual.set_lights(dark)
		var spin := float(c[2]) * dt / _def.wheel_radius
		for s in car.visual.wheel_spinners:
			s.rotate_x(-spin)
		if car.live:
			continue    # a real body for the moment: physics is moving it
		var p := track.points[i].lerp(track.points[i + 1], frac)
		var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		var bank := lerpf(track.bank[i], track.bank[i + 1], frac)
		var pos := p - right * LANE - Vector3.UP * (LANE * tan(bank))
		# Facing back down the road, leaning with the camber.
		var basis := Basis.looking_at(-t, Vector3.UP).rotated(t, -bank)
		var first := not car.visible
		car.visible = true
		(car.get_child(1) as CollisionShape3D).disabled = false
		car.global_transform = Transform3D(basis, pos)
		if first:
			car.reset_physics_interpolation()
