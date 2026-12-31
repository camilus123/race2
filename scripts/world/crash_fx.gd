class_name CrashFx
extends Node3D
## What a crash throws off: sparks, bits of trim, paint and glass that bounce and lie on the road for
## a while, a crunch, dents pressed into both cars and cracked glass.

const FAR_OFF := 250.0          # metres from the player beyond which a knock between others is left out
const DEBRIS := 180
const SPARKS := 140

static var instance: CrashFx

var wind: Wind                 # what the Wind setting adds to the weather's own carries bits and sparks off
var _debris: MultiMesh
var _sparks: MultiMesh
var _d_pos := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_axis := PackedVector3Array()
var _d_life := PackedFloat32Array()
var _d_size := PackedVector3Array()
var _d_deep := PackedFloat32Array()     # a bit that has fallen this low has missed the ground: it goes
var _d_up := PackedVector3Array()       # which way the ground faces under a bit that lies still, zero while it flies
var _d_angle := PackedFloat32Array()
var _d_next := 0
var _s_pos := PackedVector3Array()
var _s_vel := PackedVector3Array()
var _s_life := PackedFloat32Array()
var _s_next := 0
var _look := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, Breakables.GROUND)
var _players: Array[AudioStreamPlayer3D] = []
var _scraper: AudioStreamPlayer3D
var _scraping := 0.0           # seconds the scrape goes on sounding after the last report of one
var scrapes := 0              # for the tests
var _rng := RandomNumberGenerator.new()
var _busy := false
var hits := 0                 # how many crashes it has shown, for the tests
var walls := 0                  # and how many of them against something that does not move


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_rng.seed = 4242
	var chunk := BoxMesh.new()
	chunk.size = Vector3.ONE
	var chunk_mat := StandardMaterial3D.new()
	chunk_mat.vertex_color_use_as_albedo = true
	chunk_mat.roughness = 0.5
	chunk.material = chunk_mat
	_debris = _multi(chunk, DEBRIS, true)
	var streak := BoxMesh.new()
	streak.size = Vector3(0.018, 0.018, 1.0)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = Color(0, 0, 0)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.62, 0.2)
	spark_mat.emission_energy_multiplier = 9.0
	streak.material = spark_mat
	_sparks = _multi(streak, SPARKS, false)
	for arr: PackedVector3Array in [_d_pos, _d_vel, _d_axis, _d_size, _d_up]:
		arr.resize(DEBRIS)
	_d_life.resize(DEBRIS)
	_d_deep.resize(DEBRIS)
	_d_angle.resize(DEBRIS)
	_s_pos.resize(SPARKS)
	_s_vel.resize(SPARKS)
	_s_life.resize(SPARKS)
	for k in 5:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 14.0
		p.max_distance = 300.0
		p.bus = "Effects"
		add_child(p)
		_players.append(p)
	_scraper = AudioStreamPlayer3D.new()
	_scraper.stream = Sounds.stream("scrape", true)
	_scraper.unit_size = 10.0
	_scraper.max_distance = 200.0
	_scraper.bus = "Effects"
	add_child(_scraper)
	set_process(false)


func _multi(mesh: Mesh, count: int, colours: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colours
	mm.mesh = mesh
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	return mm


## Draws the things a crash shows for the first time (cracked glass, the smoke puff) and one of the other
## vehicles once, small and under the car, so that the graphics card prepares them now and not in the middle of a crash.
## coat: the snow on parked cars, if there can be any. Without it they stayed away for a second when snow first lay.
func warm_up(visual: CarVisual, extra: Array[Material] = [], coat: Material = null) -> void:
	if DisplayServer.get_name() == "headless" or visual == null:
		return
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = visual.global_position + Vector3(0, 0.3, 0)
	var mats: Array[Material] = [visual.cracked_glass()]
	mats.append_array(extra)
	for m in mats:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p: Vector3 in [Vector3(0, 0, 0), Vector3(0.01, 0, 0), Vector3(0, 0, 0.01)]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = m
		holder.add_child(mi)
	# One of the other vehicles with everything it can show: whole and dark, and lit with broken windows.
	for kind: Dictionary in KnockableCar.variants():
		if FleetVisual.has_model(kind["def"]):
			for k in (2 if coat == null else 3):
				var other := FleetVisual.new()
				holder.add_child(other)
				other.build(kind["def"])
				other.scale = Vector3.ONE * 0.01
				other.beams_allowed = false
				other.set_lights(k == 1)
				other.set_cracked(k == 1)
				if k == 2:
					for it: MeshInstance3D in other.find_children("*", "MeshInstance3D", true, false):
						it.material_overlay = coat
			break
	for k in 6:
		await get_tree().process_frame
	holder.queue_free()


## A hard knock between two cars at a point, or of one car against something solid (b is null).
## `knock` is the speed it took off or put on, in m/s.
func hit(at: Vector3, knock: float, a: RigidBody3D, b: RigidBody3D) -> void:
	if _out_of_sight(at):
		return
	hits += 1
	walls += int(b == null)
	var colours: Array[Color] = [Color(0.03, 0.03, 0.035), Color(0.03, 0.03, 0.035), Color(0.55, 0.62, 0.62), Color(0.6, 0.6, 0.62)]
	var mean := Vector3.ZERO
	var bodies: Array[RigidBody3D] = [a]
	if b != null:
		bodies.append(b)
	for body: RigidBody3D in bodies:
		mean += body.linear_velocity * 0.5
		var visual := body.get("visual") as CarVisual
		if visual == null:
			continue
		colours.append(visual.paint_material.albedo_color)
		colours.append(visual.paint_material.albedo_color)
		var local := visual.global_transform.affine_inverse() * at
		var inward := Vector3(-local.x, 0.0, -local.z * 0.35)
		if inward.length() < 0.05:
			inward = Vector3(0, 0, 1)
		visual.dent(local, inward.normalized() + Vector3(0, -0.15, 0), clampf(knock * 0.05, 0.06, 0.38))
		if knock > 4.5:
			visual.set_cracked(true)
	var amount := clampi(int(knock * 5.0), 8, 46)
	for k in amount:
		var i := _d_next
		_d_next = (_d_next + 1) % DEBRIS
		var out := Vector3(_rng.randfn(), 0.0, _rng.randfn()).normalized()
		_d_pos[i] = at + out * 0.15 + Vector3.UP * _rng.randf_range(-0.2, 0.3)
		_d_vel[i] = mean * 0.6 + out * _rng.randf_range(1.0, 2.5 + knock * 0.6) + Vector3.UP * _rng.randf_range(1.5, 4.5)
		_d_axis[i] = Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		_d_angle[i] = _rng.randf() * TAU
		_d_life[i] = _rng.randf_range(9.0, 16.0)
		var glass := k % 3 == 0
		_d_size[i] = Vector3.ONE * _rng.randf_range(0.015, 0.035) if glass else Vector3(_rng.randf_range(0.03, 0.16), _rng.randf_range(0.01, 0.03), _rng.randf_range(0.03, 0.09))
		_d_deep[i] = at.y - 80.0
		_d_up[i] = Vector3.ZERO
		_debris.set_instance_color(i, Color(0.5, 0.6, 0.6) if glass else colours[_rng.randi() % colours.size()])
	_burst(at, mean, clampi(int(knock * 6.0), 10, 60), 3.0 + knock)
	_play(Sounds.stream("crash_%d" % (1 + hits % 3)), at, clampf(-16.0 + knock * 2.2, -14.0, 3.0), _rng.randf_range(0.88, 1.12))
	if knock > 3.0:
		_play(Sounds.stream("glass"), at, clampf(-16.0 + knock * 1.6, -14.0, 0.0), _rng.randf_range(0.9, 1.2))
	set_process(true)


## The computer drivers have their knocks wherever they are; those far from the player nobody sees or hears.
func _out_of_sight(at: Vector3) -> bool:
	return not Car.rivals.is_empty() and is_instance_valid(KnockableCar.player) and KnockableCar.player.global_position.distance_squared_to(at) > FAR_OFF * FAR_OFF


## A sign or post snapping off: a short knock, no sparks and no damage.
func clatter(at: Vector3, speed: float) -> void:
	_play(Sounds.stream("crash_1"), at, clampf(-22.0 + speed * 0.25, -22.0, -10.0), _rng.randf_range(1.5, 1.9))


## Metal dragging on metal: a few sparks, nothing else.
func scrape(at: Vector3, velocity: Vector3) -> void:
	if _out_of_sight(at):
		return
	_burst(at, velocity * 0.5, 3, 2.5)
	scrapes += 1
	# One grinding sound for as long as the reports keep coming, louder and higher with speed.
	var speed := velocity.length()
	if _scraper.stream != null and speed > 1.5:
		_scraping = 0.14
		_scraper.global_position = at
		_scraper.volume_db = lerpf(-22.0, -6.0, clampf(speed / 30.0, 0.0, 1.0))
		_scraper.pitch_scale = lerpf(0.75, 1.2, clampf(speed / 40.0, 0.0, 1.0))
		if not _scraper.playing:
			_scraper.play(_rng.randf() * _scraper.stream.get_length())
	set_process(true)


func _burst(at: Vector3, carry: Vector3, count: int, speed: float) -> void:
	for k in count:
		var i := _s_next
		_s_next = (_s_next + 1) % SPARKS
		_s_pos[i] = at
		_s_vel[i] = carry + Vector3(_rng.randfn(), absf(_rng.randfn()) * 0.8 + 0.2, _rng.randfn()).normalized() * _rng.randf_range(0.4, 1.0) * speed
		_s_life[i] = _rng.randf_range(0.25, 0.7)


func _play(stream: AudioStream, at: Vector3, db: float, pitch: float) -> void:
	if stream == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.global_position = at
			p.volume_db = db
			p.pitch_scale = pitch
			p.play()
			return


## Sweeps the road clean, for the start of a run.
func clear() -> void:
	for i in DEBRIS:
		_d_life[i] = 0.0
		_debris.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	for i in SPARKS:
		_s_life[i] = 0.0
		_sparks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))


## How the extra wind speeds up something light that moves at `v`, in metres a second squared.
func _blown(v: Vector3, light: float) -> Vector3:
	var extra := wind.extra() if wind != null else 0.0
	if extra <= 0.0:
		return Vector3.ZERO
	var short := wind.dir3() * extra - v
	return Vector3(short.x, 0.0, short.z) * light * minf(extra / 20.0, 1.0)


## Moves one bit through the air. It looks for the ground along its own way, because on a hill the
## ground where a bit comes down is higher or lower than under the crash.
func _fly(i: int, dt: float) -> void:
	var half := _d_size[i].y * 0.5
	var v := _d_vel[i] + Vector3.DOWN * 9.81 * dt + _blown(_d_vel[i], 0.35) * dt
	var p := _d_pos[i] + v * dt
	_look.from = _d_pos[i] + Vector3.UP * 0.1
	_look.to = p + Vector3.DOWN * half
	var ground := get_world_3d().direct_space_state.intersect_ray(_look)
	if not ground.is_empty():
		var n: Vector3 = ground.normal
		# Straight up from where it touches: out along the slope would carry a bit at the road's edge past that edge.
		p = ground.position + (Vector3.UP * (half / n.y) if n.y > 0.4 else n * half)
		var into := v.dot(n)
		var along := v - n * into
		v = along * 0.55 - n * (into * 0.28 if into < -1.0 else 0.0)
		if v.length_squared() < 0.09 and n.y > 0.4:
			v = Vector3.ZERO
			_d_up[i] = n
	_d_angle[i] += v.length() * 3.0 * dt
	_d_pos[i] = p
	_d_vel[i] = v


## Where the bits are that have not faded yet, for the tests.
func bits() -> PackedVector3Array:
	var found := PackedVector3Array()
	for i in DEBRIS:
		if _d_life[i] > 1.0:
			found.append(_d_pos[i])
	return found


func _process(dt: float) -> void:
	var active := false
	if _scraping > 0.0:
		_scraping -= dt
		active = true
		if _scraping <= 0.0:
			_scraper.stop()
	for i in DEBRIS:
		if _d_life[i] <= 0.0:
			continue
		active = true
		_d_life[i] -= dt
		var p := _d_pos[i]
		var still := _d_up[i] != Vector3.ZERO
		if not still:
			_fly(i, dt)
			p = _d_pos[i]
			if p.y < _d_deep[i]:
				_d_life[i] = 0.0
		elif _d_life[i] > 1.0:
			continue    # lying still: nothing to update
		var size := _d_size[i] * clampf(_d_life[i], 0.0, 1.0)
		var up := _d_up[i]
		var basis := Basis(_d_axis[i], _d_angle[i])
		if up != Vector3.ZERO:
			basis = Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, _d_angle[i])
		_debris.set_instance_transform(i, Transform3D(basis.scaled_local(size), p))
	for i in SPARKS:
		if _s_life[i] <= 0.0:
			continue
		active = true
		_s_life[i] -= dt
		var v := _s_vel[i]
		v += _blown(v, 1.2) * dt
		v.y -= 9.81 * dt
		_s_vel[i] = v
		_s_pos[i] += v * dt
		if _s_life[i] <= 0.0 or v.length_squared() < 0.01:
			_sparks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var dir := v.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		var basis := Basis.looking_at(dir, up).scaled_local(Vector3(1, 1, clampf(v.length() * 0.035, 0.05, 0.4)))
		_sparks.set_instance_transform(i, Transform3D(basis, _s_pos[i]))
	if not active:
		set_process(false)
