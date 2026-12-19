class_name Traffic
extends Node3D
## A few cars coming the other way, in their own lane. Their drivers look ahead: they go round a
## crashed car or the player through whichever lane or shoulder is clear, and stop if none is. Each is a KnockableCar: scenery while it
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

var _cars: Array = []           # [KnockableCar, distance along the road, speed, cruising speed, sideways position]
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
		_cars.append([car, -1.0, 20.0, 20.0, -LANE, 0.0])   # car, distance, speed, cruising speed, sideways position, sideways speed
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
	_hint = -1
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


## Where a point is in road terms: [distance along the road, metres right of the centreline].
func _road_coords(pos: Vector3, hint: int) -> Array:
	var i := track.nearest_index(pos, hint)
	var t := track.tangent(i)
	var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
	var off := pos - track.points[i]
	return [i * track.spacing + off.dot(t), off.dot(right), i]


func _physics_process(dt: float) -> void:
	if not enabled or target == null or track == null or _cars.is_empty():
		return
	_hint = track.nearest_index(target.global_position, _hint)
	if track.points[_hint].distance_squared_to(target.global_position) > 60.0 * 60.0:
		_hint = track.nearest_index(target.global_position)   # the player was moved: search the whole road
	var me := _hint * track.spacing
	var end := (track.points.size() - 1) * track.spacing
	var dark := sky != null and sky.sun_elevation < 4.0

	# Everything a driver has to look out for: [distance along the road, sideways position, who].
	var hazards: Array = []
	var mine := _road_coords(target.global_position, _hint)
	hazards.append([mine[0], mine[1], target])
	for other in KnockableCar.all:
		if not other.visible or other.global_position.y < -100.0:
			continue
		var is_traffic := other.cruise != Vector3.ZERO or other.get_parent() == self
		if not is_traffic and not other.crashed:
			continue    # parked where it belongs, off the road
		if other.global_position.distance_squared_to(target.global_position) > 700.0 * 700.0:
			continue
		var rc := _road_coords(other.global_position, int(other.get_meta("road_i", -1)))
		other.set_meta("road_i", rc[2])
		if absf(rc[1]) < 7.0:
			hazards.append([rc[0], rc[1], other])

	var slot := 0
	for c: Array in _cars:
		slot += 1
		var car: KnockableCar = c[0]
		var d: float = c[1]
		if car.crashed:
			# Left where the crash put it until the player has driven on.
			if car.global_position.distance_to(target.global_position) < 130.0:
				continue
			d = -1.0
		if d < 0.0 or d < me - 160.0 or d > me + 2600.0:
			# Back into the queue, well out of sight ahead and spaced from the others.
			d = me + 320.0 + 420.0 * slot + _rng.randf_range(0.0, 260.0)
			if _near_first:
				d = me + 20.0 + 45.0 * slot   # --traffic-near: for looking at them in a screenshot
			c[3] = _rng.randf_range(16.0, 24.0)
			c[2] = c[3]
			c[4] = -LANE
			c[5] = 0.0
			car.visual.set_paint(PAINTS[_rng.randi() % PAINTS.size()])
			car.restore(car.global_transform)
		var speed: float = c[2]
		var lat: float = c[4]
		if car.live:
			# A real body for the moment: read back where physics has put it.
			var rc := _road_coords(car.global_position, int(d / track.spacing))
			d = rc[0]
			lat = rc[1]

		# Look ahead (this car travels towards smaller distances). Pick the first of its own lane,
		# the other lane and the shoulder that is clear; if none is, stop short of the blockage.
		var look := 30.0 + speed * 3.5
		var want_lat := -LANE
		var gap := INF
		var found := false
		for h: Array in hazards:
			# Anything directly in front, moving or not, is something to stop for.
			var ahead: float = d - float(h[0])
			if h[2] != car and ahead > 3.0 and ahead < look and absf(float(h[1]) - lat) < 2.0:
				gap = minf(gap, ahead)
		for choice: float in [-LANE, LANE * 0.85, -LANE - 2.3]:
			var blocked := false
			for h: Array in hazards:
				var other := h[2] as KnockableCar
				if h[2] == car or (other != null and not other.crashed):
					continue    # other drivers keep moving: queue behind them, do not go round
				var ahead: float = d - float(h[0])
				if ahead < -5.0 or ahead > (look * 2.2 if h[2] == target else look):   # the player closes fast
					continue
				if absf(float(h[1]) - choice) < 2.15:
					blocked = true
			if not blocked:
				want_lat = choice
				found = true
				break
		var want_speed: float = c[3]
		if not found:
			want_lat = lat
		if absf(want_lat - lat) > 0.3 or want_lat != -LANE:
			want_speed *= 0.6           # ease off while going round something
		if gap < INF:
			# Not round it yet: be able to stop 7 m short.
			want_speed = minf(want_speed, sqrt(maxf(2.0 * 5.0 * (gap - 7.0), 0.0)))
		speed = move_toward(speed, want_speed, (8.0 if want_speed < speed else 2.5) * dt)
		# Sideways speed comes from pointing the car across the road, so it is limited by how fast
		# the car is going, builds up and dies away gradually, and is zero at a standstill.
		var want_slide := clampf((want_lat - lat) * 0.9, -1.0, 1.0) * minf(1.9, speed * 0.16)
		var slide: float = move_toward(float(c[5]), want_slide, 2.2 * dt)
		c[5] = slide
		lat += slide * dt
		d -= speed * dt
		c[1] = d
		c[2] = speed
		c[4] = lat

		var on_road := d > 30.0 and d < end - 30.0
		if not on_road:
			if car.visible:
				_park(car)
			continue
		var f := d / track.spacing
		var i := clampi(int(f), 1, track.points.size() - 3)
		var frac := clampf(f - i, 0.0, 1.0)
		var t := track.tangent(i).lerp(track.tangent(i + 1), frac).normalized()
		var right := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		car.cruise = -t * maxf(speed, 0.05) + right * slide
		# The nose points where the car is going, so it turns into a lane change front first.
		var heading := (-t * maxf(speed, 2.0) + right * slide).normalized()
		var bank := lerpf(track.bank[i], track.bank[i + 1], frac)
		var basis := Basis.looking_at(heading, Vector3.UP).rotated(t, -bank)
		car.visual.set_lights(dark)
		car.visual.set_braking(want_speed < speed - 0.5)
		var spin := speed * dt / _def.wheel_radius
		for s in car.visual.wheel_spinners:
			s.rotate_x(-spin)
		var p := track.points[i].lerp(track.points[i + 1], frac)
		var pos := p + right * lat + Vector3.UP * (lat * tan(bank))
		if car.live:
			# Physics is moving it and it holds the velocity set here, which also keeps it just
			# clear of the road surface.
			car.cruise.y += (pos.y + 0.04 - car.global_position.y) * 6.0
			var now := car.global_transform.basis
			var err := (now.z.cross(basis.z) + now.x.cross(basis.x) + now.y.cross(basis.y)) * 0.5
			car.turn = err * 8.0
			continue
		var first := not car.visible
		car.visible = true
		(car.get_child(1) as CollisionShape3D).disabled = false
		car.global_transform = Transform3D(basis, pos)
		if first:
			car.reset_physics_interpolation()