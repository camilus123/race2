class_name Car
extends RigidBody3D
## Arcade car: rigid body on four raycast wheels. Every number comes from a CarDefinition.
## Car origin sits on the ground under the middle of the car; forward is -Z.

const GRAVITY := 9.81
const AIR_DENSITY := 1.2


class Wheel:
	var origin: Vector3          # local ray origin = wheel centre at full compression
	var front := false
	var node: Node3D             # steers
	var spinner: Node3D          # spins
	var grounded := false
	var length := 0.0            # origin to wheel centre
	var prev_compression := 0.0
	var normal_force := 0.0
	var slip := 0.0
	var skid := 0.0              # how hard it is marking the road: sliding, locked or spinning
	var contact := Vector3.ZERO  # where it touches the ground
	var below := false           # there is ground within its reach in this step: where, and how it slopes
	var ground := Vector3.ZERO
	var slope := Vector3.UP
	var turn := 0.0              # radians it rolls on in this step


static var rivals: Array[Car] = []      # the cars of the computer drivers, while they are on the road

var def: CarDefinition
var controls: CarInput
var visual: CarVisual
var wheels: Array[Wheel] = []

var gear := 1
var rpm := 900.0
var forward_speed := 0.0
var steer_angle := 0.0
var slip_intensity := 0.0
var impact := 0.0
var grounded_wheels := 0
var surface_grip := 1.0       # the weather's share: 1 on a dry road, less in the wet
var surface_slide := 1.0      # how much more grip is lost once sliding on a wet road
var snow: SnowBed             # the snow on the road, where there can be any
var even_snow := Vector3(0.0, 0.0, 1.0)      # for a car that `snow` is not kept for: what it does to a tyre on average, as SnowBed.grasp() has it
# What the others on the road have too, see KnockableCar.everyone():
var live := true
var crashed := false
var cruise: Vector3:
	get: return linear_velocity
var manual := false           # the driver changes gear (the Gearbox setting)
var boost := 0.0              # how far the turbo has spun up, in a car with turbo lag
var power_now := 0.0          # of the engine, as a share of its most; below 0 it is holding the car back
var throttle_now := 0.0       # how far the engine's throttle is open, whichever pedal that is
var shifting := false         # between gears: the drive is cut for a moment
var refused := 0.0            # seconds since a change was refused because it would over-rev the engine

# One step of the car is three parts, so that the middle one can be done on another core, see Opponents: feel() asks the
# engine how the car moves and where the ground is, sums() works out everything else and touches nothing but this car's
# own numbers, act() hands the forces to the engine and moves the wheels one sees.
var _xf := Transform3D.IDENTITY
var _going := Vector3.ZERO    # its speed, and how it turns
var _turning := Vector3.ZERO
var _weight := 0.0
var _com := Vector3.ZERO
var _ray: PhysicsRayQueryParameters3D
var _pushes := PackedVector3Array()          # force and place, one after the other
var _drag := PackedVector3Array()            # forces on the middle of the car
var _twists := PackedVector3Array()
var _spin := Vector3.INF                     # turned too fast: what to bring it down to

var _shift_timer := 0.0
var _overrun_for := 0.0       # seconds since the throttle shut
var _slide := 0.0             # radians the car points away from where it is going, and how fast that grows
var _slide_rate := 0.0
var _overrun := 0.0           # 0..1, the throttle has shut and the weight has moved off the rear wheels
var _most_power := 0.0
var _shape: CollisionShape3D
var _hit_wait := 0.0
var _last_velocity := Vector3.ZERO


const BODY_FRICTION := 0.3     # bodywork against things while the car is on its wheels
const ROOF_FRICTION := 0.85    # and against the ground once it is over on its side or roof
const TUMBLE_DAMP := 1.4       # extra damping of the turning while it is over
const TUMBLE_SPIN := 7.0       # radians a second: the fastest it may turn over
const CRUMPLE_DRAG := 2.5      # metres a second squared lost to the body folding while it scrapes along
var tumbling := 0.0            # 0 on its wheels .. 1 on its side or roof


## Also makes another car of it, in place: everything that holds on to the player's car keeps doing so. `look` is
## the car's body if it has been put together before; the one before it is only taken off, whoever made it keeps it.
func setup(definition: CarDefinition, input: CarInput, look: CarVisual = null) -> void:
	def = definition
	controls = input
	mass = def.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = def.center_of_mass
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 6
	continuous_cd = true
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = def.angular_damp
	var pm := PhysicsMaterial.new()
	pm.friction = BODY_FRICTION
	pm.bounce = 0.05
	physics_material_override = pm

	if _shape == null:
		_shape = CollisionShape3D.new()
		add_child(_shape)
	var box := BoxShape3D.new()
	box.size = def.collision_size
	_shape.shape = box
	_shape.position = def.collision_center

	if visual != null:
		remove_child(visual)
	visual = look
	if visual == null:
		visual = CarVisual.new()
		visual.modelled = true
	add_child(visual)
	if look == null:
		visual.build(def)

	wheels.clear()
	_xf = Transform3D.IDENTITY           # nothing of the last step of the car before it
	_going = Vector3.ZERO
	_turning = Vector3.ZERO
	_weight = 0.0
	_com = Vector3.ZERO
	_pushes.clear()
	_drag.clear()
	_twists.clear()
	_spin = Vector3.INF
	_most_power = 0.0
	power_now = 0.0
	throttle_now = 0.0
	for i in 4:
		var w := Wheel.new()
		w.front = i < 2
		var x := -def.half_track if i % 2 == 0 else def.half_track
		w.origin = Vector3(x, def.mount_height + (0.0 if w.front else def.wheel_radius_rear - def.wheel_radius), def.front_z if w.front else def.rear_z)
		w.length = def.susp_travel
		w.node = visual.wheel_nodes[i]
		w.spinner = visual.wheel_spinners[i]
		wheels.append(w)
	rpm = def.idle_rpm


## Knocks against things that do not move (walls, rails, houses, poles, rock faces) dent the car
## and throw sparks, and so do those of two racers into each other. The cars of the traffic report their own knocks,
## and the ground under the car is not one.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if tumbling > 0.02 and state.get_contact_count() > 0:
		# Over on its side or roof and touching the ground: the shell digs in, folds and scrapes,
		# which takes speed off faster than sliding metal alone.
		var v := state.linear_velocity
		var scrub := CRUMPLE_DRAG * tumbling * state.step
		state.linear_velocity = v.normalized() * maxf(v.length() - scrub, 0.0) if v.length() > 0.01 else v
	var change := (state.linear_velocity - _last_velocity).length()
	_last_velocity = state.linear_velocity
	_hit_wait -= state.step
	if _hit_wait > 0.0 or CrashFx.instance == null:
		return
	for k in state.get_contact_count():
		var other := state.get_contact_collider_object(k)
		if other == null or (other is RigidBody3D and (not other is Car or other.get_instance_id() < get_instance_id())):
			continue         # of two racers one reports it
		if absf(state.get_contact_local_normal(k).y) > 0.6:
			continue
		# Only what this contact itself did: a loose sign bouncing off at the same moment must not
		# be counted against the wall.
		var knock := state.get_contact_impulse(k).length() / mass
		if other is Car:
			knock = maxf(knock, ((other as Car).linear_velocity - state.linear_velocity).length() * 0.35)
		elif knock < 0.05:
			knock = change
		if knock < 0.15:
			continue
		var at := state.get_contact_local_position(k)
		if knock < 1.2:
			CrashFx.instance.scrape(at, state.linear_velocity)
			_hit_wait = 0.06
		else:
			CrashFx.instance.hit(at, knock, self, other as Car)
			_hit_wait = 0.25
		return


func reset_to(xf: Transform3D) -> void:
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_last_velocity = Vector3.ZERO
	_hit_wait = 0.3
	gear = 1
	steer_angle = 0.0
	boost = 0.0
	_overrun = 0.0
	_overrun_for = 0.0
	_slide = 0.0
	_slide_rate = 0.0
	_shift_timer = 0.0
	shifting = false
	for w in wheels:
		w.grounded = false
		w.prev_compression = 0.0
	reset_physics_interpolation()


## Stands it on level ground as it comes to rest there by itself, sunk into its springs, so that it does not drop
## and rock. `ground` is the place on the ground under its middle.
func settle_at(ground: Transform3D) -> void:
	var share := clampf((center_of_mass.z - def.front_z) / (def.rear_z - def.front_z), 0.0, 1.0)      # of the weight on the rear axle
	var high: Array[float] = []       # of the car's own middle over the ground, by the front wheels and by the rear ones
	for front: bool in [true, false]:
		var load := mass * GRAVITY * 0.5 * ((1.0 - share) if front else share)
		var w := wheels[0 if front else 2]
		w.length = clampf(def.susp_travel - load / (def.spring_front if front else def.spring_rear), 0.0, def.susp_travel)
		wheels[1 if front else 3].length = w.length
		high.append(w.length + (def.wheel_radius if front else def.wheel_radius_rear) - w.origin.y)
	var lean := atan((high[1] - high[0]) / (def.rear_z - def.front_z))
	var xf := ground.translated_local(Vector3.UP * lerpf(high[0], high[1], -def.front_z / (def.rear_z - def.front_z)))
	reset_to(xf.rotated_local(Vector3.RIGHT, -lean))
	for w in wheels:
		w.node.position = w.origin - Vector3.UP * w.length
		w.node.rotation.y = 0.0


func speed_kmh() -> float:
	return absf(forward_speed) * 3.6


func _physics_process(dt: float) -> void:
	var t0 := Perf.begin()
	_step(dt)
	Perf.end("the player's car" if snow != null or rivals.is_empty() or not rivals.has(self) else "the other racers' cars", t0)


func _step(dt: float) -> void:
	if def == null:
		return
	feel()
	sums(dt)
	act()


func feel() -> void:
	_xf = global_transform
	_going = linear_velocity
	_turning = angular_velocity
	_weight = mass
	_com = _xf * center_of_mass
	var space := get_world_3d().direct_space_state
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
		_ray.exclude = [get_rid()]
		_ray.collision_mask = 0xFFFFFFFF & ~Breakables.LOOSE   # a wheel does not ride up on a knocked-off post or sign
	for w in wheels:
		var from := _xf * w.origin
		_ray.from = from
		_ray.to = from - _xf.basis.y * (def.susp_travel + (def.wheel_radius if w.front else def.wheel_radius_rear))
		var hit := space.intersect_ray(_ray)
		w.below = not hit.is_empty()
		if w.below:
			w.ground = hit.position
			w.slope = hit.normal


## Asks the engine for nothing and tells it nothing: this may run on any core.
func sums(dt: float) -> void:
	_pushes.clear()
	_drag.clear()
	_twists.clear()
	_spin = Vector3.INF
	var xf := _xf
	var up := xf.basis.y
	var fwd := -xf.basis.z
	forward_speed = _going.dot(fwd)

	# In reverse the brake input drives and the throttle input brakes.
	var raw_t := controls.throttle
	var raw_b := controls.brake
	refused += dt
	if manual:
		# The driver's own gearbox: up and down through the gears, and reverse below first when
		# all but standing still. The pedals stay what they are.
		var ask := controls.take_shift()
		if ask != 0 and _shift_timer <= 0.0:
			_manual_shift(ask)
	elif gear >= 1 and raw_b > 0.1 and raw_t < 0.1 and forward_speed < 0.5:
		gear = -1
	elif gear == -1 and raw_t > 0.1 and forward_speed > -0.5:
		gear = 1
	var throttle := raw_t if gear >= 1 or manual else raw_b
	var brake := raw_b if gear >= 1 or manual else raw_t
	throttle_now = throttle

	_update_gearbox(dt, throttle)
	var drive := _drive_force(dt, throttle)

	var max_steer := deg_to_rad(lerpf(def.steer_max_deg, def.steer_min_deg,
			pow(clampf(absf(forward_speed) / def.steer_speed_ref, 0.0, 1.0), 0.6)))
	if def.counter_steer > 0.0 and forward_speed > 4.0:
		# Into a slide there is more lock, so that a pad can catch it; the other way nothing changes.
		var sliding := atan2(_going.dot(xf.basis.x), forward_speed)
		if sliding * controls.steer > 0.0:
			max_steer = clampf(max_steer + absf(sliding) * def.counter_steer, max_steer, maxf(deg_to_rad(def.steer_max_deg), max_steer))
	if def.overrun_slip > 0.0:
		_overrun = move_toward(_overrun, 1.0 if throttle < 0.1 and forward_speed > 8.0 else 0.0, dt * (4.0 if throttle < 0.1 else 2.5))
		_overrun_for = _overrun_for + dt if throttle < 0.1 else (0.0 if _overrun == 0.0 else _overrun_for)
	if def.slide_damping > 0.0:
		var slide := atan2(_going.dot(xf.basis.x), forward_speed) if _going.length() > 3.0 else 0.0
		_slide_rate = lerpf(_slide_rate, wrapf(slide - _slide, -PI, PI) / dt, 1.0 - exp(-dt * 30.0))
		_slide = slide
	steer_angle = move_toward(steer_angle, controls.steer * max_steer, deg_to_rad(def.steer_rate_deg) * dt)

	grounded_wheels = 0
	var slip_sum := 0.0
	for w in wheels:
		_update_wheel(w, dt, xf, up, drive, brake)
		if w.grounded:
			grounded_wheels += 1
		slip_sum += w.slip
	slip_intensity = lerpf(slip_intensity, slip_sum * 0.25, 1.0 - exp(-dt * 10.0))
	impact = maxf(0.0, impact - dt * 3.0)

	# Aerodynamics and yaw stability.
	var v := _going
	var speed := v.length()
	if speed > 0.1:
		_drag.append(-v.normalized() * 0.5 * AIR_DENSITY * def.drag_cda * speed * speed)
	_drag.append(-up * 0.5 * AIR_DENSITY * def.downforce_cla * forward_speed * forward_speed)
	if grounded_wheels >= 2 and def.yaw_damping > 0.0:
		_twists.append(-up * _turning.dot(up) * def.yaw_damping)
	if grounded_wheels >= 2 and def.slide_damping > 0.0 and not controls.handbrake:
		_twists.append(-up * _slide_rate * def.slide_damping * smoothstep(0.05, 0.2, absf(_slide) + absf(_slide_rate) * 0.2)
				* smoothstep(3.0, 8.0, forward_speed))        # backwards there is no such angle, and at a walk it leaps about
	# Off its wheels (on its side, on its roof, or turning over in the air) a car sheds its energy
	# quickly: bodywork grips the ground far more than it slides, and the tumbling is damped. None of
	# this applies on its wheels: it comes in only as the car goes over, and goes as it comes back.
	var over := smoothstep(0.72, 0.3, up.y)
	if grounded_wheels >= 3:
		over = 0.0
	tumbling = lerpf(tumbling, over, 1.0 - exp(-dt * 10.0))
	if tumbling < 0.001:
		tumbling = 0.0
	# Arcade safety net: never let a knock turn into a wild tumble.
	var most_spin := lerpf(def.max_angular_speed, minf(def.max_angular_speed, TUMBLE_SPIN), tumbling)
	if _turning.length() > most_spin:
		_spin = _turning.normalized() * most_spin


func act() -> void:
	for k in range(0, _pushes.size(), 2):
		apply_force(_pushes[k], _pushes[k + 1])
	for f in _drag:
		apply_central_force(f)
	for f in _twists:
		apply_torque(f)
	visual.set_grounded(grounded_wheels > 0)
	physics_material_override.friction = lerpf(BODY_FRICTION, ROOF_FRICTION, tumbling)
	angular_damp = def.angular_damp + TUMBLE_DAMP * tumbling
	if _spin != Vector3.INF:
		angular_velocity = _spin
	for w in wheels:
		w.node.position = w.origin - Vector3.UP * w.length
		w.node.rotation.y = -steer_angle if w.front else 0.0
		if w.turn != 0.0:
			w.spinner.rotate_x(w.turn)


## A change asked for by the driver: +1 up, -1 down. Refused if it would spin the engine past its limit.
func _manual_shift(way: int) -> void:
	var to := gear + way
	if gear == 1 and way < 0:
		to = -1
	elif gear == -1 and way > 0:
		to = 1
	elif gear == -1:
		return
	if to > def.gear_ratios.size():
		return
	if to == -1 and forward_speed > 1.5:
		refused = 0.0
		return
	if to >= 1 and gear == -1 and forward_speed < -1.5:
		refused = 0.0
		return
	var wheel_rpm := absf(forward_speed) / (TAU * def.drive_radius) * 60.0
	if way < 0 and to >= 1 and wheel_rpm * def.ratio(to) > def.redline_rpm * 1.04:
		refused = 0.0
		return
	gear = to
	_shift_timer = def.shift_time


func _update_gearbox(dt: float, throttle: float) -> void:
	shifting = _shift_timer > 0.0
	if _shift_timer > 0.0:
		_shift_timer -= dt
		return
	if manual or gear < 1 or grounded_wheels < 2:
		return
	var wheel_rpm := forward_speed / (TAU * def.drive_radius) * 60.0
	var now := wheel_rpm * def.ratio(gear)
	if now > def.shift_up_rpm and gear < def.gear_ratios.size():
		gear += 1
		_shift_timer = def.shift_time
	elif gear > 1:
		var lower := wheel_rpm * def.ratio(gear - 1)
		if now < def.shift_down_rpm or (throttle > 0.8 and lower < def.shift_up_rpm * 0.88):
			gear -= 1
			_shift_timer = def.shift_time


func _drive_force(dt: float, throttle: float) -> float:
	var ratio := def.ratio(gear)
	var wheel_rpm := forward_speed / (TAU * def.drive_radius) * 60.0
	var wheel_side := absf(wheel_rpm * ratio)
	var target := maxf(wheel_side, lerpf(def.idle_rpm, def.launch_rpm, throttle))
	if def.electric:
		target = wheel_side          # tied to the wheels, and still when they are
	target = minf(target, def.redline_rpm)
	rpm = lerpf(rpm, target, 1.0 - exp(-dt * 14.0))
	if _shift_timer > 0.0 or ratio == 0.0:
		if def.boost_share > 0.0:
			boost = move_toward(boost, 0.0, dt * 0.5)     # the turbo keeps most of its speed through a change
		return 0.0
	var torque := def.torque_at(rpm) * throttle
	if def.boost_share > 0.0:
		torque *= _boosted(dt, throttle)
	if wheel_side >= def.redline_rpm:
		torque = 0.0
	# Engine braking only while rolling in the gear's direction.
	var rolling := clampf(forward_speed * signf(ratio) / 3.0, 0.0, 1.0)
	torque -= def.engine_brake * (rpm / def.redline_rpm) * (1.0 - throttle) * rolling
	if def.regen > 0.0:
		torque -= def.regen * (1.0 - throttle) * rolling
	if def.electric:
		power_now = torque * rpm / _peak_power()
	var force := torque * ratio * def.efficiency / def.drive_radius
	if def.inertia > 0.0:
		# The engine and what turns with it has to be sped up too: in first gear that is like a good part of
		# the car's own weight again.
		var extra := def.inertia * pow(ratio / def.drive_radius, 2.0)
		force *= _weight / (_weight + extra)
	return force


## How much of its torque a turbocharged engine has just now, against what it has once the turbo turns.
func _boosted(dt: float, throttle: float) -> float:
	var ready := smoothstep(def.boost_from_rpm, def.boost_full_rpm, rpm)
	var want := ready * throttle
	# It spins up faster the more exhaust there is, and slows down by itself.
	var rate := lerpf(0.6, 1.4, clampf(rpm / def.redline_rpm, 0.0, 1.0)) / maxf(def.boost_lag, 0.01)
	boost = move_toward(boost, want, dt * (rate if want > boost else 1.8))
	if want < 0.01:
		return 1.0
	return 1.0 - def.boost_share * ready * (1.0 - clampf(boost / want, 0.0, 1.0))


func _peak_power() -> float:
	if _most_power <= 0.0:
		for k in range(1, 41):
			var at := def.redline_rpm * k / 40.0
			_most_power = maxf(_most_power, def.torque_at(at) * at)
	return maxf(_most_power, 1.0)


func _update_wheel(w: Wheel, dt: float, xf: Transform3D, up: Vector3, drive: float, brake: float) -> void:
	var r := def.wheel_radius if w.front else def.wheel_radius_rear
	var max_len := def.susp_travel
	var from := xf * w.origin

	var handbrake := controls.handbrake and not w.front
	var v_long := forward_speed
	w.turn = 0.0
	if not w.below:
		w.grounded = false
		w.length = move_toward(w.length, max_len, dt * 2.0)
		w.prev_compression = 0.0
		w.normal_force = 0.0
		w.slip = 0.0
		w.skid = 0.0
	else:
		var hit_pos := w.ground
		var n := w.slope
		var dist := from.distance_to(hit_pos)
		w.length = clampf(dist - r, 0.0, max_len)
		var comp := max_len - w.length
		var rate := (comp - w.prev_compression) / dt
		if not w.grounded:
			rate = 0.0
			impact = maxf(impact, comp * 10.0)
		w.prev_compression = comp
		w.grounded = true
		var k := def.spring_front if w.front else def.spring_rear
		var damper := def.damper_bump if rate > 0.0 else def.damper_rebound
		var n_force := maxf(0.0, k * comp + damper * rate)
		if dist < r:
			n_force += k * 6.0 * (r - dist)   # bump stop
		w.normal_force = n_force
		_pushes.append(up * n_force)
		_pushes.append(hit_pos - xf.origin)

		# Tyre frame on the ground plane.
		var steer := steer_angle if w.front else 0.0
		var wf := (xf.basis * Basis(Vector3.UP, -steer)) * Vector3.FORWARD
		wf = wf - n * wf.dot(n)
		if wf.length_squared() < 1e-6:
			return
		wf = wf.normalized()
		var ws := wf.cross(n)
		var vel := _going + _turning.cross(hit_pos - _com)
		v_long = vel.dot(wf)
		var v_lat := vel.dot(ws)
		var m_eff := n_force / GRAVITY

		# In a tunnel and under a bridge the road is dry whatever the weather.
		var grip := surface_grip
		var sliding := surface_slide
		var in_snow := even_snow
		if grip < 1.0:
			var dry := Tunnels.shelter(hit_pos)
			in_snow = in_snow.lerp(Vector3(0.0, 0.0, 1.0), dry)
			grip = lerpf(grip, 1.0, dry)
			sliding = lerpf(sliding, 1.0, dry)
		# Loose snow lies in the way of the tyre, and the sides of a rut push it back into the rut.
		if snow != null and snow.depth > 0.0:
			in_snow = snow.grasp(hit_pos, def.wheel_width, v_long)

		# Longitudinal: drive share plus brakes that can also hold the car still.
		var share := def.front_drive_share if w.front else 1.0 - def.front_drive_share
		var fx := drive * share * 0.5
		var brake_f := brake * def.brake_force * (1.0 - def.brake_wet * (1.0 - grip)) * 0.5 * (def.brake_front_bias if w.front else 1.0 - def.brake_front_bias)
		if handbrake:
			brake_f += def.handbrake_force * 0.5
		brake_f += def.rolling_resistance * n_force
		fx -= clampf(v_long * m_eff / dt, -brake_f, brake_f)

		# Lateral: cancel side slip up to the grip limit, lose some grip when sliding.
		var mu := (def.grip_front if w.front else def.grip_rear) * grip * in_snow.z
		var limit := mu * n_force
		var spinning := absf(fx) > limit * 1.3 and absf(v_long) > 2.0 and absf(v_long) < 18.0
		var lost := maxf(1.0 - grip, def.traction_damp * clampf((1.0 - grip) / 0.04, 0.0, 1.0))
		var traction := def.traction * maxf(1.0 - def.traction_wet * lost, 0.0)
		fx = clampf(fx, -limit, limit * (traction if drive > 0.0 else 1.0))
		var takes := def.combined_slip
		if w.front and gear != -1:
			takes = def.combined_slip_front
			if def.combined_slip_front_wet >= 0.0:
				takes = lerpf(takes, def.combined_slip_front_wet, clampf((1.0 - grip) / 0.16, 0.0, 1.0))
		var lat_limit := sqrt(maxf(limit * limit - pow(fx * takes, 2.0), 0.0))
		if _overrun > 0.0 and not w.front:
			lat_limit *= 1.0 - def.overrun_slip * _overrun * (smoothstep(2.0, 1.0, _overrun_for / def.overrun_fade) if def.overrun_fade > 0.0 else 1.0)
		if handbrake:   # locked wheels still brake hard but give up most of their side grip
			lat_limit = minf(lat_limit, limit * def.handbrake_grip)
		var fy := -v_lat * m_eff / dt * def.lateral_response
		w.slip = 0.0
		if absf(fy) > lat_limit:
			var slide := clampf((absf(v_lat) - 0.3) / def.slide_falloff_speed, 0.0, 1.0)
			fy = signf(fy) * lat_limit * lerpf(1.0, def.slide_grip * sliding, slide)
			w.slip = clampf(absf(v_lat) / 2.5, 0.0, 1.0)
		w.contact = hit_pos
		# Marks and smoke need a real slide: the tyre pointing well away from where it is going.
		var angle := atan(absf(v_lat) / maxf(absf(v_long), 5.0)) if w.slip > 0.0 else 0.0
		w.skid = maxf(clampf((angle - 0.10) / 0.15, 0.0, 1.0), 1.0 if (handbrake and absf(v_long) > 2.0) else (0.5 if spinning else 0.0))
		if in_snow.x != 0.0 or in_snow.y != 0.0:
			# Ploughing through it is no matter of grip. It never does more than bring the wheel to rest.
			fx -= clampf(v_long * m_eff / dt * 0.25, -in_snow.x * n_force, in_snow.x * n_force)
			if snow != null:
				fy -= clampf(v_lat * m_eff / dt * 0.25, -in_snow.x * snow.sideways * n_force, in_snow.x * snow.sideways * n_force)
				fy += in_snow.y * n_force * smoothstep(0.5, 4.0, absf(v_long)) * signf(ws.dot(snow.right_of_road()))
		_pushes.append(wf * fx + ws * fy)
		_pushes.append(hit_pos + up * def.force_height - xf.origin)
	if not handbrake:
		w.turn = -v_long / r * dt
