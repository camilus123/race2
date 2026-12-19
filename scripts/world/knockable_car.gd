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
var crashed := false            # true once something has hit it
var live := false               # true while it is a real rigid body
var home := Transform3D.IDENTITY

var _grip := PhysicsMaterial.new()


static func create(def: CarDefinition, paint: Color, moving: bool) -> KnockableCar:
	var car := KnockableCar.new()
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
	car.add_child(car.visual)
	car.visual.build(def)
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


## Back to being scenery at a given place.
func restore(xf: Transform3D) -> void:
	freeze = true
	live = false
	crashed = false
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = xf
	reset_physics_interpolation()


func _on_hit(_body: Node) -> void:
	if live and (_body is RigidBody3D):
		crashed = true


func _physics_process(_dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var d := global_position.distance_to(player.global_position)
	if not live:
		if d < WAKE_AT:
			live = true
			freeze = false
			linear_velocity = cruise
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
		var flat := Vector3(linear_velocity.x, 0, linear_velocity.z)
		if flat.distance_to(Vector3(cruise.x, 0, cruise.z)) > 1.5:
			crashed = true
			return
		linear_velocity = Vector3(cruise.x, linear_velocity.y, cruise.z)
		angular_velocity = Vector3.ZERO
	if d > WAKE_AT + 6.0:
		freeze = true
		live = false
