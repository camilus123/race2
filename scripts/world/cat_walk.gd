class_name CatWalk
extends RefCounted
## How the CAT walks: where it goes, when it sets down which paw, and how its legs bend to reach them.
## A paw on the ground stays where it is while the body moves over it. In a walk the paws follow one another as a cat's
## do: hind left, front left, hind right, front right, and two or three of them always carry it.
## Where it may go is a map of free ground in data/cat/places.json (made by tests/cat_find.gd, --cat-find=walk): every
## stroll is tried out on it beforehand, with head and tail, and only taken if all of it stays on free ground.

const WALK := 1.0               # metres a second: for something this big a leisurely walk
const SPIN := 0.27              # radians a second it turns at most
const DUTY := 0.68              # share of a round for which a paw is on the ground
const LATE := [0.75, 0.25, 0.5, 0.0]       # when in a round each paw lifts: front right, front left, hind right, hind left
const LIFT := [2.6, 2.6, 2.2, 2.2]         # how high it swings, cm
const HOME := [Vector3(3.1, 0, -14.9), Vector3(-3.1, 0, -14.9), Vector3(3.5, 0, 10.4), Vector3(-3.5, 0, 10.4)]      # below its body in a walk
const BALL := Vector3(0, 0, -1.3)          # of the paw, before its middle: it rolls off over this
const ROUND := 28.0              # metres from its place that it strays at most
const LONG := [-3.2, -1.6, 0.0, 1.6, 3.2]      # metres along its body, nose to tail, that need free ground
const TICK := 0.1               # seconds between the places of a stroll worked out beforehand
const PORTION := 40             # of them in one frame

var at := Vector2.ZERO          # where its middle is, x and z
var yaw := 0.0
var high := 0.0                 # of the ground below it
var speed := 0.0
var spin := 0.0
var going := 0.0                # 0 standing, 1 walking, softly
var phase := 0.0
var strolling := false
var rest := 4.0                 # seconds until it sets off again
var sits := false               # it wants to sit
var down := 0.0                 # how far it has sat down, evenly in time
var may := true                 # it goes by itself
var slope := 0.0                # of the ground along it, radians, up ahead
var paws: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var ways := [0.0, 0.0, 0.0, 0.0]           # which way each points
var air := [-1.0, -1.0, -1.0, -1.0]        # how far through its swing, or -1 on the ground
var roll := [0.0, 0.0, 0.0, 0.0]           # how far each is rolled over its toes, radians
var strolls := 0
var land: Callable              # height of the ground at x, z

var _from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _from_way := [0.0, 0.0, 0.0, 0.0]
var _from_roll := [0.0, 0.0, 0.0, 0.0]
var _dice := RandomNumberGenerator.new()
var _rows: PackedStringArray
var _corner := Vector2.ZERO
var _cell := 1.0
var _spots: Array[Vector2] = []
var _way: PackedVector3Array = []          # the stroll it is on: x, z and the way it faces, every TICK
var _when := 0.0                # how far along it is, in TICKs
var _flow := 0.0                # 1 it goes as planned, 0 it has stopped on the way, softly
var _try: PackedVector3Array = []          # the one being worked out
var _try_to := Vector2.ZERO
var _try_pace := Vector2.ZERO
var _ready_way: PackedVector3Array = []


func begin(where: Vector2, turn: float, ground: Callable) -> void:
	at = where
	yaw = turn
	land = ground
	_dice.randomize()
	speed = 0.0
	spin = 0.0
	going = 0.0
	phase = 0.0
	strolling = false
	sits = false
	down = 0.0
	rest = 4.0
	_way.clear()
	_try.clear()
	_ready_way.clear()
	air.fill(-1.0)
	roll.fill(0.0)
	for k in 4:
		paws[k] = _below(Cat.PAWS[k], at, yaw)
		ways[k] = yaw
	_level(1.0)


func take_map(map: Dictionary) -> void:
	_rows = PackedStringArray(map.get("rows", []))
	_corner = Vector2(float(map.get("x", 0.0)), float(map.get("z", 0.0)))
	_cell = float(map.get("cell", 1.0))
	_spots.clear()
	for j in _rows.size():
		for i in _rows[j].length():
			var p := _corner + Vector2(i + 0.5, j + 0.5) * _cell
			if _rows[j][i] == "#" and p.distance_to(at) < ROUND and _roomy(p):
				_spots.append(p)
	if _spots.is_empty() or _roomy(at):
		return
	# Where it was put it has no room to turn: it starts from the nearest place where it has.
	var best := _spots[0]
	for p in _spots:
		if p.distance_squared_to(at) < best.distance_squared_to(at):
			best = p
	begin(best, yaw, land)


static func ahead(turn: float) -> Vector2:
	return Vector2(-sin(turn), -cos(turn))


func is_free(p: Vector2) -> bool:
	var c := (p - _corner) / _cell
	return c.y >= 0.0 and c.y < _rows.size() and c.x >= 0.0 and c.x < _rows[int(c.y)].length() and _rows[int(c.y)][int(c.x)] == "#"


## Is there room for all of it, standing there and turned so?
func fits(p: Vector2, turn: float) -> bool:
	var f := ahead(turn)
	for z: float in LONG:
		if not is_free(p - f * z):
			return false
	return true


## Is there room for it to turn all the way round? Only such places are worth going to: from any other it might not get away.
func _roomy(p: Vector2) -> bool:
	for k in 20:
		var d := Vector2.from_angle(TAU * k / 20.0)
		if not is_free(p + d * LONG[-1]) or k % 2 == 0 and not is_free(p + d * LONG[-1] * 0.5):
			return false
	return is_free(p)


func _below(home: Vector3, p: Vector2, turn: float) -> Vector3:
	var o := Basis(Vector3.UP, turn) * (home * Cat.SCALE)
	var x := p.x + o.x
	var z := p.y + o.z
	return Vector3(x, land.call(x, z), z)


# ---------------------------------------------------------------- where to
## What it does about its goal: [speed, turning, arrived], for a time dt further on.
static func _steer(p: Vector2, turn: float, v: float, w: float, to: Vector2, dt: float) -> Array:
	var left := to - p
	var far := left.length()
	var off := wrapf(atan2(-left.x, -left.y) - turn, -PI, PI)
	var there := far < 0.5 or (far < 2.5 and absf(off) > 1.1)
	var fast := 0.0 if there else WALK * clampf(1.3 - absf(off) * 1.2, 0.0, 1.0) * clampf(far / 2.0, 0.3, 1.0)
	var round := 0.0 if there else clampf(off * 0.9, -SPIN, SPIN)
	return [move_toward(v, fast, dt * 0.4), move_toward(w, round, dt * 0.25), there]


## Works a stroll out, a portion a frame, from where it stands now. When one fails on ground that is not free, the next
## time another is tried.
func _plan() -> void:
	if _spots.is_empty() or not _ready_way.is_empty():
		return
	if _try.is_empty():
		_try_to = _spots[_dice.randi() % _spots.size()]
		if _try_to.distance_to(at) < 5.0:
			return
		_try_pace = Vector2.ZERO
		_try.append(Vector3(at.x, at.y, yaw))
	var p := _try[-1]
	for k in PORTION:
		var s := _steer(Vector2(p.x, p.y), p.z, _try_pace.x, _try_pace.y, _try_to, TICK)
		_try_pace = Vector2(s[0], s[1])
		p.z += _try_pace.y * TICK
		var on := ahead(p.z) * _try_pace.x * TICK
		p += Vector3(on.x, on.y, 0.0)
		_try.append(p)
		if not fits(Vector2(p.x, p.y), p.z) or _try.size() > 1200:
			_try.clear()
			return
		if s[2] and _try_pace == Vector2.ZERO:
			if fits(Vector2(p.x, p.y), p.z):
				_ready_way = _try.duplicate()
			_try.clear()
			return


# ---------------------------------------------------------------- a moment further on
func step(dt: float, wait: bool) -> void:
	if dt <= 0.0:
		return
	_flow = move_toward(_flow, 1.0 if strolling and may and not wait else 0.0, dt * 0.6)
	if strolling:
		if _flow > 0.0:
			_when += dt / TICK * _flow
			var k := mini(int(_when), _way.size() - 2)
			var a := _way[k]
			var b := _way[k + 1]
			var p := a.lerp(b, minf(_when - k, 1.0))
			at = Vector2(p.x, p.y)
			yaw = wrapf(p.z, -PI, PI)
			speed = Vector2(b.x - a.x, b.y - a.y).length() / TICK * _flow
			spin = (b.z - a.z) / TICK * _flow
			if _when >= _way.size() - 1:
				strolling = false
				rest = _dice.randf_range(5.0, 9.0)
				sits = _dice.randf() < 0.55
				if sits:
					rest += _dice.randf_range(8.0, 18.0)
		if _flow == 0.0 or not strolling:
			speed = 0.0
			spin = 0.0
	elif may:
		_plan()
		rest -= dt
		if rest < 2.2:
			sits = false
		if rest <= 0.0 and down == 0.0 and not wait and not _ready_way.is_empty():
			_way = _ready_way.duplicate()
			_ready_way.clear()
			_when = 0.0
			_flow = 1.0
			strolling = true
			strolls += 1
	var moves := speed > 0.01 or absf(spin) > 0.01
	var round := lerpf(3.0, 2.35, clampf(maxf(speed / WALK, absf(spin) / SPIN), 0.0, 1.0))        # seconds
	if moves or not _settled():
		var was := phase
		phase = fposmod(phase + dt / round, 1.0)
		for k in 4:
			_pace(k, was, round, moves)
	going = move_toward(going, clampf(maxf(speed / WALK, absf(spin) / SPIN * 0.5), 0.0, 1.0), dt * 1.2)
	for k in 4:
		if air[k] < 0.0:
			var u := (fposmod(phase - LATE[k], 1.0) - (1.0 - DUTY)) / DUTY
			var want := smoothstep(0.70, 1.0, u) * 0.62 * clampf(speed / WALK, 0.0, 1.0) if moves else 0.0
			roll[k] = move_toward(roll[k], want, dt * 2.4)
	# It sits down once its paws are where they belong for that, and gets up a little quicker.
	if sits and not moves:
		var deep := 1.0 if _settled() else maxf(down, 0.38)        # it begins to sink while the hind paws still step forward
		down = minf(down + dt / 1.9, deep)
	elif not sits:
		down = maxf(down - dt / 1.5, 0.0)
	_level(1.0 - exp(-dt * 3.0))


## How far it has sat down, softly begun and ended.
func sat() -> float:
	return smoothstep(0.0, 1.0, down)


## Where a paw belongs when it stands; to sit it puts the hind ones further forward.
func _stand(k: int) -> Vector3:
	return (Cat.PAWS[k] as Vector3) + (Vector3(1.9 * signf((Cat.PAWS[k] as Vector3).x), 0, 0.2 - (Cat.PAWS[k] as Vector3).z) if sits and k >= 2 else Vector3.ZERO)


func _settled() -> bool:
	for k in 4:
		if air[k] >= 0.0 or _astray(k) > 0.09:
			return false
	return true


func _astray(k: int) -> float:
	var h := _below(_stand(k), at, yaw)
	return Vector2(h.x - paws[k].x, h.z - paws[k].z).length() + absf(wrapf(yaw - ways[k], -PI, PI)) * 0.2


func _pace(k: int, was: float, round: float, moves: bool) -> void:
	var u := fposmod(phase - LATE[k], 1.0)
	if air[k] < 0.0:
		if u < fposmod(was - LATE[k], 1.0) and (moves or _astray(k) > 0.09):        # its turn has come: it lifts
			air[k] = 0.0
			_from[k] = paws[k]
			_from_way[k] = ways[k]
			_from_roll[k] = roll[k]
		else:
			return
	var s := u / (1.0 - DUTY)
	var left := maxf(1.0 - s, 0.0) * (1.0 - DUTY) * round
	# It comes down ahead of where it will carry, by half of the way the body makes over it.
	var soon := left + (0.5 * DUTY * round if moves else 0.0)
	var turn := yaw + spin * soon
	var mid := at + ahead(yaw + spin * soon * 0.5) * speed * soon
	var home: Vector3 = _stand(k).lerp(HOME[k], clampf(maxf(speed / WALK * 1.6, absf(spin) / SPIN), 0.0, 1.0))
	var to := _below(home, mid, turn)
	if s >= 1.0:
		air[k] = -1.0
		paws[k] = to
		ways[k] = turn
		roll[k] = 0.0
		return
	air[k] = s
	var e := s * s * (3.0 - 2.0 * s)
	paws[k] = _from[k].lerp(to, e)
	var far := Vector2(to.x - _from[k].x, to.z - _from[k].z).length()
	paws[k].y += LIFT[k] * Cat.SCALE * clampf(far / 1.0, 0.35, 1.0) * sin(PI * pow(s, 0.85))
	paws[k].y = maxf(paws[k].y, land.call(paws[k].x, paws[k].z))
	ways[k] = lerp_angle(_from_way[k], turn, e)
	var most: float = (1.05 if k < 2 else 0.80) * clampf(far / 1.4, 0.15, 1.0)
	roll[k] = lerpf(_from_roll[k], most, smoothstep(0.0, 0.32, s)) * (1.0 - smoothstep(0.45, 0.93, s))


## The height of the ground below it and how it slopes, softly.
func _level(quick: float) -> void:
	var f := _below(HOME[0], at, yaw).y * 0.5 + _below(HOME[1], at, yaw).y * 0.5
	var b := _below(HOME[2], at, yaw).y * 0.5 + _below(HOME[3], at, yaw).y * 0.5
	high = lerpf(high, (f + b) * 0.5, quick)
	slope = lerpf(slope, atan2(f - b, 25.3 * Cat.SCALE), quick)


func place() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, high, at.y))


# ---------------------------------------------------------------- the legs
## Bends the legs so that they reach from the body to the paws: fills in the bones from 18 on. All in the CAT's own cm.
func bend(bones: Array[Transform3D], joints: PackedVector3Array) -> void:
	var into := place().affine_inverse()
	for k in 4:
		var j := 18 + k * 4
		var carrier := bones[0] if k < 2 else bones[17]
		var turned := Basis(Vector3.UP, wrapf(ways[k] - yaw, -PI, PI))
		var mid := into * paws[k] / Cat.SCALE - Vector3(0, 0.30, 0)
		var b := turned * Basis(Vector3.RIGHT, -roll[k])
		var paw := Transform3D(b, mid + turned * BALL - b * ((Cat.PAWS[k] as Vector3) + BALL))
		var ankle := paw * joints[j + 3]
		var usual := carrier * joints[j + 3]
		var back := ankle.z - usual.z                # how far behind its place
		# A cat's shoulder blades glide along its ribs: much of a front leg's reach comes from there.
		var glide: float = clampf(back * (0.36 if k < 2 else 0.12), -2.6, 2.6)
		var rise: float = clampf((ankle.y - usual.y) * (0.30 if k < 2 else 0.08), -0.5, 1.6)
		var hip := carrier * (joints[j] + Vector3(0, rise, glide))
		var lean: float = -0.75 * atan2(back - glide, 17.0) - roll[k] * (0.75 if k < 2 else 0.35)
		if k >= 2:              # sitting, its heels lie on the ground
			lean = lerpf(lean, 1.22, sat())
			glide *= 1.0 - sat()
			hip = carrier * (joints[j] + Vector3(0, rise * (1.0 - sat()), glide))
		var shin := Basis(Vector3.RIGHT, lean) * (joints[j + 2] - joints[j + 3])
		var heel := ankle + shin
		var l1 := joints[j].distance_to(joints[j + 1])
		var l2 := joints[j + 1].distance_to(joints[j + 2])
		var way := heel - hip
		var d := clampf(way.length(), absf(l1 - l2) + 0.5, l1 + l2 - 0.001)
		way = way.normalized()
		var along := (joints[j + 2] - joints[j]).normalized()
		var pole := joints[j + 1] - joints[j]
		pole = (carrier.basis * (pole - along * pole.dot(along))).normalized()
		if k >= 2:              # and its knees point forward and a little out, along the belly
			pole = pole.lerp(Vector3(0.22 * signf(joints[j].x), -0.38, -0.90), smoothstep(0.0, 0.5, sat()))
		pole = (pole - way * pole.dot(way)).normalized()
		var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
		var out := sqrt(maxf(l1 * l1 - a * a, 0.0))
		var knee := hip + way * (a * hip.distance_to(heel) / d) + pole * out
		bones[j] = _bone(joints[j], joints[j + 1], hip, knee)
		bones[j + 1] = _bone(joints[j + 1], joints[j + 2], knee, heel)
		bones[j + 2] = _bone(joints[j + 2], joints[j + 3], heel, ankle)
		bones[j + 3] = paw


## What brings the line from a to b onto that from p to q.
static func _bone(a: Vector3, b: Vector3, p: Vector3, q: Vector3) -> Transform3D:
	var d := (b - a).normalized()
	var longer := p.distance_to(q) / a.distance_to(b) - 1.0
	var r := Basis(Quaternion(d, (q - p).normalized()))
	var m := r * Basis(Vector3.RIGHT + d * longer * d.x, Vector3.UP + d * longer * d.y, Vector3.BACK + d * longer * d.z)
	return Transform3D(m, p - m * a)
