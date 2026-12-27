class_name Wind
extends RefCounted
## The wind: how hard it blows, where from, and the gusts that travel with it over the land.
## The weather sets `speed`; everything else is read from "wind" in data/weather/weather.json.
## Gusts are a fixed pattern carried along by the wind, so the same place at the same moment of a
## run always has the same gust: the plants (in their shader), the rain and the push on the cars
## all use the one pattern below.

const AIR := 1.2                 # kg per cubic metre

const MOST := 3.0                # the Wind setting goes from 0 to this (300 %)
const PUSH_MORE := 0.5           # at 300 % the push on cars may reach this much above the ordinary limit, per doubling of the wind

var base := 3.0                  # metres a second the weather asks for, the steady part
## The player's Wind setting: 0 = no wind at all, 1 = as the weather has it, MOST = as hard as it ever blows (`strongest`),
## under a clear sky as well.
var strength := 1.0
## Metres a second, the steady part, after the setting. Setting it sets what the weather asks for.
var speed: float:
	get:
		return speed_for(base)
	set(v):
		base = v
var strongest := 42.0            # metres a second at the far end of the setting, in any weather: twice the gale of heavy rain
var from_deg := 250.0            # compass bearing it comes from (270 = from the west)
var gustiness := 0.45            # gusts reach this much above and fall this much below the steady speed
var travel := 0.0                # metres the gust pattern has moved so far
var push_from := 14.0            # below this many metres a second cars feel nothing
var push_full := 21.0            # from here the whole force is felt
var push := 0.6                  # how much of the real force on a flat plate the size of the car's side
var push_limit := 1.4            # the sideways push never exceeds this, in metres a second squared
var push_ahead := 0.45           # metres ahead of the car's middle that the push acts
var terrain: TerrainRaster       # for shelter behind hills; none = always exposed


func configure(d: Dictionary) -> void:
	from_deg = float(d.get("from_deg", from_deg))
	gustiness = clampf(float(d.get("gust", gustiness)), 0.0, 0.9)
	strongest = maxf(float(d.get("strongest", strongest)), 0.0)
	push_from = float(d.get("push_from", push_from))
	push_full = maxf(float(d.get("push_full", push_full)), push_from + 0.1)
	push = float(d.get("push", push))
	push_limit = float(d.get("push_limit", push_limit))
	push_ahead = float(d.get("push_ahead", push_ahead))


## What the setting makes of a weather that asks for so many metres a second.
func speed_for(asked: float) -> float:
	var s := clampf(strength, 0.0, MOST)
	return asked * s if s <= 1.0 else lerpf(asked, _end(asked), (s - 1.0) / (MOST - 1.0))


func _end(asked: float) -> float:
	return maxf(strongest, asked * 2.0)


## Metres a second that the setting adds to the weather's own wind; 0 at 100 % and below.
func extra() -> float:
	return maxf(speed - base, 0.0)


## Whether the setting has the cars pushed harder, at the height of a gust, than a weather that asks for so many metres
## a second does by itself. Such a run is not to be measured against the others.
func harder_on_cars(asked: float) -> bool:
	return strength > 1.001 and speed_for(asked) * (1.0 + gustiness) > push_from


## The strongest wind whose push grows with its square: half of the strongest there is, the gale of heavy rain.
func _full() -> float:
	return maxf(_end(base) * 0.5, 0.1)


## How far the wind is above that, as a factor: 1 up to there, 2 at 300 %, in any weather.
func beyond() -> float:
	return maxf(speed / _full(), 1.0)


## The most a car is ever pushed sideways, in metres a second squared, at the present setting.
func push_cap() -> float:
	return push_limit * (1.0 + PUSH_MORE * (beyond() - 1.0))


## The way it blows, on the map (x east, y south).
func dir() -> Vector2:
	var a := deg_to_rad(from_deg)
	return Vector2(-sin(a), cos(a))


func dir3() -> Vector3:
	var d := dir()
	return Vector3(d.x, 0.0, d.y)


## Puts the gust pattern back to where a run starts. `phase` comes from the weather's seed.
func restart(phase: float) -> void:
	travel = phase


func advance(dt: float) -> void:
	travel += speed * 0.8 * dt


## 0 in a lull .. 1 at the height of a gust, at a place. The same sum is in the plants' shader.
func gust(pos: Vector3) -> float:
	var d := dir()
	var s := travel - (pos.x * d.x + pos.z * d.y)
	var across := -pos.x * d.y + pos.z * d.x
	return 0.5 + 0.25 * sin(s * 0.021 + 1.3 + sin(across * 0.013) * 1.7) + 0.15 * sin(s * 0.057 + 4.1 + across * 0.02) + 0.10 * sin(s * 0.13 + 0.7)


## Metres a second at a place right now, gusts included.
func speed_at(pos: Vector3) -> float:
	return speed * _gusty(pos)


func _gusty(pos: Vector3) -> float:
	return 1.0 + gustiness * (2.0 * gust(pos) - 1.0)


## 1 in the open .. 0 in the lee of ground that stands higher upwind.
func exposure(pos: Vector3) -> float:
	if terrain == null:
		return 1.0
	var d := dir()
	var near := terrain.height_at(pos.x - d.x * 35.0, pos.z - d.y * 35.0) - pos.y
	var far := (terrain.height_at(pos.x - d.x * 110.0, pos.z - d.y * 110.0) - pos.y) * 0.6
	return 1.0 - smoothstep(2.0, 11.0, maxf(near, far))


## Sideways push on a car, in metres a second squared along its `right` (negative = to its left).
## Nothing in ordinary wind; in a gale it grows with the square of the wind and with the car's side
## area, is less for a heavy car, less in shelter and less at low speed (a parked car is not moved).
func side_push(pos: Vector3, right: Vector3, side_area: float, mass: float, car_speed: float) -> float:
	# Beyond the gale of heavy rain the push does not grow with the square of the wind, which would pin it at
	# the limit all the time: the gusts keep their shape and the whole is scaled up, to push_cap() at most.
	var more := beyond()
	var v := minf(speed, _full()) * _gusty(pos)
	var felt := v * smoothstep(push_from, push_full, v) * exposure(pos)
	if felt <= 0.0:
		return 0.0
	var moving := 0.3 * smoothstep(1.0, 5.0, car_speed) + 0.7 * smoothstep(1.0, 30.0, car_speed)
	var force := 0.5 * AIR * side_area * push * felt * felt * moving
	var along := right.dot(dir3())
	return clampf(force / maxf(mass, 1.0), 0.0, push_limit) * (1.0 + PUSH_MORE * (more - 1.0)) * along
