class_name KnockableCar
extends RigidBody3D
## A car that is not the player's: parked, or driven along the road by Traffic. Far from the player
## it is frozen and costs nothing. When the player comes close it becomes a real rigid body, so a
## hit pushes it, spins it and takes speed off both cars the way a crash should.

const WAKE_AT := 16.0       # metres from the player at which it becomes a real body
const SLEEP_AT := 70.0
const PARKED_TO := 250.0    # metres from the player up to which other racers wake one that is parked: only there is the ground beside the road solid
const SNOW_EVERY := 60       # physics steps between two looks at the snow on it
const SIMPLE_FROM := FleetVisual.FAR + 8.0      # from the player and the camera both: a little more than where only the far version shows

# What a knock may do to it at most. The engine alone lets a corner that digs into the road fling a car into the air.
const MOST_SPIN := 6.5      # radians a second about its own upright axis
const MOST_TUMBLE := 3.5    # and over its side or its nose
const MOST_UP := 2.2        # metres a second away from the road: about a quarter of a metre high
const BELLY_DOWN := 0.9     # metres a second at which the body of one just hit reaches down again

const RESTS_FROM := 150.0   # metres from the player from which on it looks about itself only every eighth step
static var all: Array[KnockableCar] = []
static var _eye_at := Vector3.ZERO
static var _eye_when := -1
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
var _unseen_by: Node3D
var _racer := INF                # metres to the nearest of the other racers
static var wide_road := true      # whether there is room for all of them; set with the track
static var _narrow: Array = []
static var _variants: Array = []
static var _by_name := {}        # all that are listed, those too that only drive where a track asks for them (share 0)
static var _next_variant := 0
var _belly := 0.0               # metres its body ends higher up while it drives; see raise_belly
var _belly_now := 0.0           # and how much of that there is at the moment
var _stood_on := Vector3.UP     # which way was up from the road when it was hit
var _rests := 0                  # physics steps until it looks again
var _snow_in := -1               # physics steps until the snow on it is looked at again; below zero: never, it is parked
var _snowed := false             # it has got its first snow
var _held := Vector3.ZERO       # the velocity it was last told to hold


## All the cars on the road or beside it but the player's: these and those of the computer drivers.
static func everyone() -> Array:
	if Car.rivals.is_empty():
		return all
	var out: Array = []
	out.append_array(all)
	out.append_array(Car.rivals)
	return out


## The vehicles listed in data/traffic/vehicles.json, each as often as its share says: {name, style, def, paints,
## black_bumpers, wide_only, parks}. wide: whether to count in those that only fit a two-lane road.
static func variants(wide := true) -> Array:
	if _variants.is_empty():
		_read_variants()
	return _variants if wide else _narrow


static func _read_variants() -> void:
	var listed: Array = Data.load_json("traffic/vehicles.json").get("vehicles", [])
	if listed.is_empty():
		listed = [{"style": "saloon", "base": "saloon_t4"}]
	for v: Dictionary in listed:
		var d := CarDefinition.load_car(String(v.get("base", "saloon_t4")))
		if d == null:
			continue
		if v.has("model"):
			d.model = "traffic/%s/body.glb" % v["model"]
			if CarModel.read(Data.resolve(d.model)) == null:
				d.model = ""
		if d.model != "":
			_measure(d, CarModel.read(Data.resolve(d.model)).facts)
		d.collision_size.z = float(v.get("length", d.collision_size.z))
		d.collision_size.x = float(v.get("width", d.collision_size.x))
		d.collision_size.y = float(v.get("height", d.collision_size.y))
		d.front_z = float(v.get("front_z", d.front_z))
		d.rear_z = float(v.get("rear_z", d.rear_z))
		d.mass = float(v.get("mass", d.mass))
		var paints: Array[Color] = []
		for c: String in v.get("paints", []):
			paints.append(Color.html(c))
		var kind := {"name": String(v.get("model", v.get("style", "saloon"))), "style": String(v.get("style", "saloon")), "def": d,
				"paints": paints, "black_bumpers": float(v.get("black_bumpers", 0.0)), "wide_only": v.get("wide_only", false) == true, "parks": v.get("parks", true) == true}
		if not _by_name.has(kind["name"]):
			_by_name[kind["name"]] = kind
		for k in int(v.get("share", 1)):
			_variants.append(kind)
			if not kind["wide_only"]:
				_narrow.append(kind)


## What a vehicle's model says about its size and wheels.
static func _measure(d: CarDefinition, said: Dictionary) -> void:
	var nose := float(said.get("nose", -2.2))
	var tail := float(said.get("tail", 2.2))
	d.collision_size = Vector3(2.0 * float(said.get("half_width", 0.86)), float(said.get("height", 1.4)), 2.0 * maxf(-nose, tail))
	var w: Dictionary = said.get("wheels", {})
	d.wheel_radius = float(w.get("radius", d.wheel_radius))
	d.half_track = float(w.get("half_track", d.half_track))
	d.front_z = float(w.get("front_z", d.front_z))
	d.rear_z = float(w.get("rear_z", d.rear_z))
	d.mount_height = d.wheel_radius + d.susp_travel * 0.55      # so that it stands on its wheels


## The one of that name, or the first there is.
static func named(what: String) -> Dictionary:
	var usual: Dictionary = variants()[0]
	return _by_name.get(what, usual)


## The next vehicle to stand by the road, in a fixed, mixed-up order.
static func next_variant() -> Dictionary:
	var list := variants(wide_road).filter(func(k: Dictionary) -> bool: return k["parks"])
	_next_variant += 1
	return list[(_next_variant * 7) % list.size()] if not list.is_empty() else {}


## One of the vehicles from the list. `dice`, any whole number, decides on its colour, wheels and bumpers;
## usual: colours for those that have none of their own.
static func of_kind(kind: Dictionary, moving: bool, dice: int, usual: Array) -> KnockableCar:
	var luck := hash(dice)
	return create(kind["def"], paint_for(kind, dice, usual), moving, kind["style"], luck % 2, (luck / 2) % 100 < float(kind.get("black_bumpers", 0.0)) * 100.0)


static func paint_for(kind: Dictionary, dice: int, usual: Array) -> Color:
	var own: Array = kind.get("paints", [])
	return own[dice % own.size()] if not own.is_empty() else usual[dice % usual.size()]


static func create(def: CarDefinition, paint: Color, moving: bool, style := "saloon", wheels := 0, black_bumpers := false) -> KnockableCar:
	var car := KnockableCar.new()
	car.def = def
	car.mass = def.mass
	# Low, as in the player's car: what is knocked about should land on its wheels. A tall one leans over a little sooner.
	var tall := maxf(def.collision_size.y - 1.5, 0.0) if def.model != "" else 0.0
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0, 0.32 + 0.25 * tall, 0)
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
	if FleetVisual.has_model(def):
		var fleet := FleetVisual.new()
		fleet.driven = moving
		car._snow_in = 0 if moving else -1
		fleet.wheels = wheels
		fleet.black_bumpers = black_bumpers
		car.visual = fleet
	else:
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
	shape.size = Vector3(def.collision_size.x, 1.2 + tall, def.collision_size.z)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.62 + tall * 0.5
	car.add_child(cs)
	car.body_entered.connect(car._on_hit)
	return car


## For one that is driven: its body ends this much higher up, clear of a road that twists and bulges under it. Its
## height is held for it then. Once something has hit it, it stands on that body, which reaches all the way down again.
func raise_belly(by: float) -> void:
	_belly = by
	_set_belly(by)


func _set_belly(up: float) -> void:
	var by := up - _belly_now
	if by == 0.0:
		return
	_belly_now = up
	var body := get_child(1) as CollisionShape3D
	(body.shape as BoxShape3D).size.y -= by
	body.position.y += by * 0.5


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
	_rests = 0
	freeze = true
	live = false
	crashed = false
	_set_belly(_belly)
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
		elif stood and _body is Car:
			# Struck while it stood. The first touch can be a mere scrape, or it is already pushed along as fast as
			# the other: then its own speed, once a scrape no longer hides the knock, tells how hard it was.
			_unseen = 9
			_unseen_knock = 0.0
			_unseen_by = _body as Node3D


func _wreck() -> void:
	if not crashed:
		_stood_on = global_transform.basis.y
	crashed = true
	gravity_scale = 1.0
	visual.set_blink(true, true)    # hazard lights


## Reports hard knocks from other cars, with where they landed, for sparks, dents and noise.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not live:
		return
	if crashed:
		_hold_down(state)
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


## Keeps a wreck from whirling and from taking off; how far it is pushed along is left alone.
func _hold_down(state: PhysicsDirectBodyState3D) -> void:
	var own_up := state.transform.basis.y
	var whirl := state.angular_velocity.dot(own_up)
	var tumble := state.angular_velocity - own_up * whirl
	if absf(whirl) > MOST_SPIN or tumble.length() > MOST_TUMBLE:
		state.angular_velocity = own_up * clampf(whirl, -MOST_SPIN, MOST_SPIN) + tumble.limit_length(MOST_TUMBLE)
	var rises := state.linear_velocity.dot(_stood_on)
	if rises > MOST_UP:
		state.linear_velocity -= _stood_on * (rises - MOST_UP)


## Where the camera is.
func _eye() -> Vector3:
	var now := Engine.get_physics_frames()
	if now != _eye_when:
		_eye_when = now
		var cam := get_viewport().get_camera_3d()
		_eye_at = cam.global_position if cam != null else player.global_position
	return _eye_at


func _physics_process(dt: float) -> void:
	if _rests > 0:
		_rests -= 1
		return
	var t0 := Perf.begin()
	_step(dt)
	Perf.end("other cars", t0)


## For the start of a drive: all that are driven have their first snow again, for the weather as it is now.
static func snow_anew() -> void:
	for car in all:
		if car._snow_in >= 0:
			car._snowed = false
			car._snow_in = 0


## The snow on one that is driven, looked at twice a second. It comes onto the road with some on it already.
func _carry_snow(dt: float) -> void:
	_snow_in = SNOW_EVERY - 1
	if not _snowed:
		_snowed = true
		var dice := posmod(hash(get_instance_id()), 1000)
		visual.set_snow(CarVisual.most_snow() * (0.55 + 0.45 * dice / 1000.0))
		_snow_in = dice % SNOW_EVERY
	elif CarVisual.snow_falls > 0.0 or CarVisual.snow_lies > 0.0 or visual.snow_on > 0.0:
		visual.gather_snow(dt * SNOW_EVERY, Tunnels.depth_at(global_position))


## How far the nearest of the other racers is, looked at every third step; `own` is how far the player is.
func _nearest_racer(own: float) -> float:
	if (Engine.get_physics_frames() + get_instance_id()) % 3 == 0:
		_racer = INF
		if cruise != Vector3.ZERO or crashed or own < PARKED_TO:
			var here := global_position
			for car in Car.rivals:
				_racer = minf(_racer, here.distance_squared_to(car.global_position))
			_racer = sqrt(_racer)
	return _racer


## The racer that is next to it.
func _hit_by() -> Node3D:
	var by := player
	for car in Car.rivals:
		if global_position.distance_squared_to(car.global_position) < global_position.distance_squared_to(by.global_position):
			by = car
	return by


func _step(_dt: float) -> void:
	if crashed and _belly_now > 0.0:
		# Little by little: all at once it would reach into the car that hit it, and the two would be flung apart.
		_set_belly(maxf(_belly_now - BELLY_DOWN * _dt, 0.0))
	if player == null or not is_instance_valid(player):
		return
	var d := global_position.distance_to(player.global_position)
	if visual is FleetVisual and visible:
		(visual as FleetVisual).set_simple(d > SIMPLE_FROM and global_position.distance_squared_to(_eye()) > SIMPLE_FROM * SIMPLE_FROM)
	if _snow_in > 0:
		_snow_in -= 1
	elif _snow_in == 0:
		_carry_snow(_dt)
	if _unseen > 0:
		# A glancing crash can be over within one step, and then the engine reports no contact at all:
		# without this it had no sparks and left no dents.
		_unseen -= 1
		if cruise == Vector3.ZERO:
			_unseen_knock = maxf(_unseen_knock, linear_velocity.length())
		if _unseen == 0 and _hit_wait <= 0.0 and _unseen_knock > 1.5 and CrashFx.instance != null:
			_hit_wait = 0.25
			var by := _unseen_by if is_instance_valid(_unseen_by) else player
			CrashFx.instance.hit(global_position.lerp(by.global_position, 0.5) + Vector3.UP * 0.55, _unseen_knock, self, by)
	if not Car.rivals.is_empty():
		d = minf(d, _nearest_racer(d))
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
		elif d > RESTS_FROM and not crashed and _unseen == 0:
			_rests = 7
			_snow_in = maxi(_snow_in - 7, 0) if _snow_in > 0 else _snow_in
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
				_unseen_by = _hit_by()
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
