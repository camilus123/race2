extends LaneTraffic
## The lane traffic with a clock at its parts, for --traffic-test --part=cost.

var spent := {}
var inner := 0


func _took(what: String, from: int) -> void:
	spent[what] = spent.get(what, 0) + Time.get_ticks_usec() - from


func _add_thing(who: Node3D, size: Vector3, velocity: Vector3, needs := 0.0) -> void:
	var t0 := Time.get_ticks_usec()
	super(who, size, velocity, needs)
	_took("things", t0)


func _look(dr: LaneDriver, order: Array, place: int, look: float) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, order, place, look)
	_took("  look", t0)


func _mind_crossings(dr: LaneDriver, all: Array) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, all)
	_took("  crossings", t0)


func _consider(dr: LaneDriver, order: Array, want: float) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, order, want)
	_took("  consider", t0)


func _go_round(dr: LaneDriver, order: Array) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, order)
	_took("  go round", t0)


func _drive(dr: LaneDriver, order: Array, place: int, all: Array, since: float) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, order, place, all, since)
	_took("drive", t0)
	spent["drives"] = spent.get("drives", 0) + 1


func _pose_car(dr: LaneDriver, dark: bool, dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, dark, dt)
	_took("pose", t0)


func _roll(dr: LaneDriver, dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	super(dr, dt)
	_took("roll", t0)
	spent["rolls"] = spent.get("rolls", 0) + 1


func _enter(dr: LaneDriver, me: Array, my_speed: float, fill: bool, some := false) -> bool:
	var t0 := Time.get_ticks_usec()
	var ok := super(dr, me, my_speed, fill, some)
	_took("enter", t0)
	return ok


func _park(car: KnockableCar) -> void:
	var t0 := Time.get_ticks_usec()
	super(car)
	_took("park", t0)
