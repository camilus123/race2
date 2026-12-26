class_name KnockableCar
extends RigidBody3D
## A car that is not the player's: parked, or driven along the road by Traffic. Far from the player
## it is frozen and costs nothing. When the player comes close it becomes a real rigid body, so a
## hit pushes it, spins it and takes speed off both cars the way a crash should.

const WAKE_AT := 16.0       # metres from the player at which it becomes a real body
const SLEEP_AT := 70.0

static var all: Array[KnockableCar] = []
static var player: Node3D        # the car that wakes them

var visual: CarVisual
var cruise := Vector3.ZERO      # velocity while being driven by Traffic; zero when parked
var turn := Vector3.ZERO        # rate of turn while being driven, so it keeps facing where it goes
var crashed := false            # true once something has hit it
var live := false               # true while it is a real rigid body
var home := Transform3D.IDENTITY

var def: CarDefinition
var _grip := PhysicsMaterial.new()
var _hit_wait := 0.0
var _unseen := 0                 # steps left to wait for the contact of a knock that has shown in its speed
var _unseen_knock := 0.0
static var _variants: Array = []
static var _next_variant := 0
var _held := Vector3.ZERO       # the velocity it was last told to hold


## The body shapes listed in data/traffic/vehicles.json, as [{style, def, share}].
static func variants() -> Array:
	if not _variants.is_empty():
		return _variants
	var listed: Array = Data.load_json("traffic/vehicles.json").get("vehicles", [])
	if listed.is_empty():
		listed = [{"style": "saloon", "base": "saloon_t4"}]
	for v: Dictionary in listed:
		var d := CarDefinition.load_car(String(v.get("base", "saloon_t4")))
		if d == null:
			continue
		d.collision_size.z = float(v.get("length", d.collision_size.z))
		d.collision_size.x = float(v.get("width", d.collision_size.x))
		d.front_z = float(v.get("front_z", d.front_z))
		d.rear_z = float(v.get("rear_z", d.rear_z))
		d.mass = float(v.get("mass", d.mass))
		for k in maxi(int(v.get("share", 1)), 1):
			_variants.append({"style": String(v.get("style", "saloon")), "def": d})
	return _variants


## The next body shape in a fixed, mixed-up order.
static func next_variant() -> Dictionary:
	var list := variants()
	_next_variant += 1
	return list[(_next_variant * 7) % list.size()] if not list.is_empty() else {}


static func create(def: CarDefinition, paint: Color, moving: bool, style := "saloon") -> KnockableCar:
	var car := KnockableCar.new()
	car.def = def
	car.mass = def.mass
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0, 0.32, 0)
	car.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC if moving else RigidBody3D.FREEZE_MODE_STATIC
	car.freeze = true
	car.continuous_cd = true
	car.contact_monitor = true
	car.max_contacts_reported = 4
	car.linear_damp = 0.15
	car.angular_damp = 1.2
	car._grip.friction = 0.7
	car._grip.bounce = 0.05
	car.physics_material_override = car._grip
	car.visual = CarVisual.new()
	car.visual.style = style
	car.add_child(car.visual)
	car.visual.build(def)
	if moving:
		car.visual.single_beam()
	else:
		car.visual.drop_beams()
	# Wheels where the suspension rests, as the player's car would sit.
	var rest := def.mount_height - def.susp_travel * 0.55
	car.visual.position.y = def.wheel_radius - rest
	for k in 4:
		var x := -def.half_track if k % 2 == 0 else def.half_track
		car.visual.wheel_nodes[k].position = Vector3(x, rest, def.front_z if k < 2 else def.rear_z)
	car.visual.set_paint(paint)
	var shape := BoxShape3D.new()
	shape.size = Vector3(def.collision_size.x, 1.2, def.collision_size.z)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.62
	car.add_child(cs)
	car.body_entered.connect(car._on_hit)
	return car


func _enter_tree() -> void:
	all.append(self)


func _ready() -> void:
	home = global_transform


func _exit_tree() -> void:
	all.erase(self)


## Puts every car back where it started, for the start of a run.
static func reset_all() -> void:
	for car in all:
		if car.cruise == Vector3.ZERO and car.crashed:
			car.restore(car.home)
		car.visual.repair()


## Back to being scenery at a given place.
func restore(xf: Transform3D) -> void:
	freeze = true
	live = false
	crashed = false
	visual.set_blink(false, false)
	gravity_scale = 1.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = xf
	reset_physics_interpolation()


func _on_hit(_body: Node) -> void:
	if live and (_body is RigidBody3D):
		var stood := not crashed and cruise == Vector3.ZERO
		_wreck()
		# Normally the contact itself reports the knock (below); this covers the ones it misses.
		var other := _body as RigidBody3D
		var closing := (other.linear_velocity - linear_velocity).length()
		if _hit_wait <= 0.0 and closing > 3.0 and CrashFx.instance != null:
			_hit_wait = 0.25
			CrashFx.instance.hit(global_position.lerp(other.global_position, 0.5) + Vector3.UP * 0.55, closing * 0.4, self, other)
		elif stood and _body == player:
			# Struck while it stood. The first touch can be a mere scrape, or it is already pushed along as fast as
			# the other: then its own speed, once a scrape no longer hides the knock, tells how hard it was.
			_unseen = 9
			_unseen_knock = 0.0


func _wreck() -> void:
	crashed = true
	gravity_scale = 1.0
	visual.set_blink(true, true)    # hazard lights


## Reports hard knocks from other cars, with where they landed, for sparks, dents and noise.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not live:
		return
	_hit_wait -= state.step
	if _hit_wait > 0.0 or CrashFx.instance == null:
		return
	for k in state.get_contact_count():
		var other := state.get_contact_collider_object(k)
		if not (other is Car or other is KnockableCar):
			continue    # walls, and signs that have been knocked off
		if other is KnockableCar and other.get_instance_id() < get_instance_id():
			continue    # the other one reports it
		# How hard: the speed the contact took off or put on, or failing that (a car that is being
		# held at its speed reports very little) a share of the speed the two met at.
		var meeting := ((other as RigidBody3D).linear_velocity - state.linear_velocity).length()
		var knock := maxf(state.get_contact_impulse(k).length() / mass, meeting * 0.35)
		if knock < 0.15:
			continue
		var at := state.get_contact_collider_position(k)
		if knock < 0.8:
			CrashFx.instance.scrape(at, linear_velocity)
			_hit_wait = 0.06
		else:
			CrashFx.instance.hit(at, knock, self, other as RigidBody3D)
			_hit_wait = 0.25
		return


func _physics_process(_dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var d := global_position.distance_to(player.global_position)
	if _unseen > 0:
		# A glancing crash can be over within one step, and then the engine reports no contact at all:
		# without this it had no sparks and left no dents.
		_unseen -= 1
		if cruise == Vector3.ZERO:
			_unseen_knock = maxf(_unseen_knock, linear_velocity.length())
		if _unseen == 0 and _hit_wait <= 0.0 and _unseen_knock > 1.5 and CrashFx.instance != null:
			_hit_wait = 0.25
			CrashFx.instance.hit(global_position.lerp(player.global_position, 0.5) + Vector3.UP * 0.55, _unseen_knock, self, player)
	if not live:
		if d < WAKE_AT:
			live = true
			freeze = false
			linear_velocity = cruise
			_held = cruise
			gravity_scale = 0.0 if cruise != Vector3.ZERO else 1.0   # a driven car is carried just above the road
			angular_velocity = Vector3.ZERO
			if cruise == Vector3.ZERO:
				sleeping = true
		return
	if crashed:
		if d > SLEEP_AT and cruise == Vector3.ZERO:
			freeze = true    # stays where it ended up
			live = false
		return
	if cruise != Vector3.ZERO:
		# Still driving: hold its speed so the road's friction does not slow it. A hit shows up as
		# a sudden change in speed that it did not ask for.
		if linear_velocity.distance_to(_held) > 1.5:
			_wreck()
			if d < 6.0:
				_unseen = 3
				_unseen_knock = linear_velocity.distance_to(_held)
			return
		linear_velocity = cruise
		_held = cruise
		angular_velocity = turn
	if d > WAKE_AT + 6.0:
		freeze = true
		live = false
		gravity_scale = 1.0
