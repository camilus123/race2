class_name CarDefinition
extends RefCounted
## One car = one folder under data/cars/<id>/ with a car.json. All tuning lives there.

var id := ""
var display_name := ""
var folder := ""
var model := ""                      # a model that is not in that folder: what the other vehicles on the road look like
var paint := Color("b01e24")
var paint_metal := -1.0             # how much metal is in that paint, 0 to 1; below zero: greys are silver, colours are not

var mass := 1300.0
var center_of_mass := Vector3(0, 0.42, 0)
var collision_size := Vector3(1.7, 0.95, 4.4)
var collision_center := Vector3(0, 0.72, 0)
var angular_damp := 0.3
var yaw_damping := 0.0
var max_angular_speed := 3.5

var wheel_radius := 0.31
var wheel_radius_rear := 0.31    # the same as in front unless the car says otherwise
var drive_radius := 0.31         # of the driven wheels
var wheel_width := 0.21
var half_track := 0.74
var front_z := -1.3
var rear_z := 1.3
var mount_height := 0.49

var susp_travel := 0.25
var spring_front := 45000.0
var spring_rear := 45000.0
var damper_bump := 3600.0
var damper_rebound := 4400.0
var force_height := 0.2

var grip_front := 1.3
var grip_rear := 1.3
var lateral_response := 0.55
var slide_grip := 0.82
var slide_falloff_speed := 5.0
var combined_slip := 0.7
var handbrake_grip := 0.55
var rolling_resistance := 0.015
var traction := 1.0              # share of the grip that can be put down when pulling away
var traction_damp := 0.0         # a road that is only damp takes as much of it as one with this part of the grip gone
var traction_wet := 0.0          # how much further that share falls, for each part of the grip the weather takes
var combined_slip_front := 0.7   # combined_slip for the front wheels alone; the same unless the car says otherwise
var combined_slip_front_wet := -1.0          # and that on a wet road; below 0: the same as on a dry one
var overrun_fade := 0.0          # seconds that loss lasts, and as long again in which it dies away; 0: it stays while the throttle is shut
var brake_wet := 0.0             # share of the weather's loss of grip that the brakes feel too, for brakes weaker than the tyres
var slide_damping := 0.0         # holds back how quickly a slide grows or swings over, in Nm for each radian a second
var overrun_slip := 0.0          # share of the rear wheels' side grip lost when the throttle shuts in a bend

var idle_rpm := 900.0
var launch_rpm := 4000.0
var redline_rpm := 6500.0
var torque_curve: Array = [[900, 150], [6500, 250]]
var engine_brake := 50.0
var efficiency := 0.9
var inertia := 0.0               # kg m2 of what turns with the engine: in low gears it takes much of the pull
var boost_share := 0.0           # share of the torque that only comes once the turbo has spun up
var boost_lag := 0.0             # seconds it takes for that
var boost_from_rpm := 2000.0     # engine speed at which there is any boost, and full boost
var boost_full_rpm := 3500.0
var electric := false            # no gear changes, no clutch: pulls from a standstill, and shows power instead of revs
var regen := 0.0                 # Nm the motors hold the car back with when the throttle is shut

var gear_ratios: Array = [3.4, 2.0, 1.4, 1.0, 0.8]
var reverse_ratio := 3.5
var final_drive := 3.9
var shift_up_rpm := 6200.0
var shift_down_rpm := 2700.0
var shift_time := 0.18
var front_drive_share := 0.4

var brake_force := 15000.0
var brake_front_bias := 0.62
var handbrake_force := 9000.0

var steer_max_deg := 32.0
var steer_min_deg := 6.5
var steer_speed_ref := 55.0
var steer_rate_deg := 140.0
var counter_steer := 0.0         # extra lock when steering into a slide, as a share of the angle of the slide

var drag_cda := 0.62
var downforce_cla := 0.55

var sound := {}                  # which engine it sounds like, see CarAudio
var figures := {}                # what the real car does, for the tests (and to show)
var measured := {}               # what it does in the game, for the menu to show; see MODDING.md
var colours: Array[Color] = []   # the paints the menu offers for it; none: the usual ones
var character: Array = []        # how it is meant to behave at the limit, for the tests


static func load_car(car_id: String) -> CarDefinition:
	var d := Data.car(car_id)
	if d.is_empty():
		push_error("There is no car %s that can be driven" % car_id)
	var c := CarDefinition.new()
	c.id = car_id
	c.folder = "cars/%s" % car_id
	c.display_name = d.get("name", car_id)
	c.paint = Color(String(d.get("paint", "#b01e24")))
	c.paint_metal = d.get("paint_metal", c.paint_metal)

	var b: Dictionary = d.get("body", {})
	c.mass = b.get("mass", c.mass)
	c.center_of_mass = Data.vec3(b.get("center_of_mass"), c.center_of_mass)
	c.collision_size = Data.vec3(b.get("collision_size"), c.collision_size)
	c.collision_center = Data.vec3(b.get("collision_center"), c.collision_center)
	c.angular_damp = b.get("angular_damp", c.angular_damp)
	c.yaw_damping = b.get("yaw_damping", c.yaw_damping)
	c.max_angular_speed = b.get("max_angular_speed", c.max_angular_speed)

	var w: Dictionary = d.get("wheels", {})
	c.wheel_radius = w.get("radius", c.wheel_radius)
	c.wheel_radius_rear = w.get("radius_rear", c.wheel_radius)
	c.wheel_width = w.get("width", c.wheel_width)
	c.half_track = w.get("half_track", c.half_track)
	c.front_z = w.get("front_z", c.front_z)
	c.rear_z = w.get("rear_z", c.rear_z)
	c.mount_height = w.get("mount_height", c.mount_height)

	var s: Dictionary = d.get("suspension", {})
	c.susp_travel = s.get("travel", c.susp_travel)
	c.spring_front = s.get("spring_front", c.spring_front)
	c.spring_rear = s.get("spring_rear", c.spring_rear)
	c.damper_bump = s.get("damper_bump", c.damper_bump)
	c.damper_rebound = s.get("damper_rebound", c.damper_rebound)
	c.force_height = s.get("force_height", c.force_height)

	var t: Dictionary = d.get("tyres", {})
	c.grip_front = t.get("grip_front", c.grip_front)
	c.grip_rear = t.get("grip_rear", c.grip_rear)
	c.lateral_response = t.get("lateral_response", c.lateral_response)
	c.slide_grip = t.get("slide_grip", c.slide_grip)
	c.slide_falloff_speed = t.get("slide_falloff_speed", c.slide_falloff_speed)
	c.combined_slip = t.get("combined_slip", c.combined_slip)
	c.handbrake_grip = t.get("handbrake_grip", c.handbrake_grip)
	c.rolling_resistance = t.get("rolling_resistance", c.rolling_resistance)
	c.traction = t.get("traction", c.traction)
	c.traction_damp = t.get("traction_damp", c.traction_damp)
	c.traction_wet = t.get("traction_wet", c.traction_wet)
	c.combined_slip_front = t.get("combined_slip_front", c.combined_slip)
	c.combined_slip_front_wet = t.get("combined_slip_front_wet", c.combined_slip_front_wet)
	c.overrun_slip = t.get("overrun_slip", c.overrun_slip)
	c.overrun_fade = t.get("overrun_fade", c.overrun_fade)
	c.slide_damping = t.get("slide_damping", c.slide_damping)

	var e: Dictionary = d.get("engine", {})
	c.idle_rpm = e.get("idle_rpm", c.idle_rpm)
	c.launch_rpm = e.get("launch_rpm", c.launch_rpm)
	c.redline_rpm = e.get("redline_rpm", c.redline_rpm)
	c.torque_curve = e.get("torque_curve", c.torque_curve)
	c.engine_brake = e.get("engine_brake", c.engine_brake)
	c.efficiency = e.get("efficiency", c.efficiency)
	c.inertia = e.get("inertia", c.inertia)
	c.boost_share = e.get("boost_share", c.boost_share)
	c.boost_lag = e.get("boost_lag", c.boost_lag)
	c.boost_from_rpm = e.get("boost_from_rpm", c.boost_from_rpm)
	c.boost_full_rpm = e.get("boost_full_rpm", c.boost_full_rpm)
	c.electric = e.get("electric", c.electric)
	c.regen = e.get("regen", c.regen)

	var g: Dictionary = d.get("gearbox", {})
	c.gear_ratios = g.get("ratios", c.gear_ratios)
	c.reverse_ratio = g.get("reverse", c.reverse_ratio)
	c.final_drive = g.get("final_drive", c.final_drive)
	c.shift_up_rpm = g.get("shift_up_rpm", c.shift_up_rpm)
	c.shift_down_rpm = g.get("shift_down_rpm", c.shift_down_rpm)
	c.shift_time = g.get("shift_time", c.shift_time)
	c.front_drive_share = g.get("front_drive_share", c.front_drive_share)
	c.drive_radius = lerpf(c.wheel_radius_rear, c.wheel_radius, c.front_drive_share)

	var br: Dictionary = d.get("brakes", {})
	c.brake_force = br.get("force", c.brake_force)
	c.brake_front_bias = br.get("front_bias", c.brake_front_bias)
	c.brake_wet = br.get("wet", c.brake_wet)
	c.handbrake_force = br.get("handbrake_force", c.handbrake_force)

	var st: Dictionary = d.get("steering", {})
	c.steer_max_deg = st.get("max_deg", c.steer_max_deg)
	c.steer_min_deg = st.get("min_deg", c.steer_min_deg)
	c.steer_speed_ref = st.get("speed_ref", c.steer_speed_ref)
	c.steer_rate_deg = st.get("rate_deg", c.steer_rate_deg)
	c.counter_steer = st.get("counter_steer", c.counter_steer)

	var a: Dictionary = d.get("aero", {})
	c.drag_cda = a.get("drag_cda", c.drag_cda)
	c.downforce_cla = a.get("downforce_cla", c.downforce_cla)
	c.sound = d.get("sound", {})
	c.figures = d.get("figures", {})
	c.character = d.get("character", [])
	c.measured = d.get("measured", {})
	if d.get("colours") is Array:
		for hex: Variant in d["colours"]:
			if Color.html_is_valid(str(hex)):
				c.colours.append(Color(str(hex)))
	return c


## The most power, in metric horsepower, that comes of a torque curve.
static func most_power(curve: Array) -> float:
	var most := 0.0
	for i in curve.size() - 1:
		for k in 21:
			var rpm := lerpf(curve[i][0], curve[i + 1][0], k / 20.0)
			most = maxf(most, lerpf(curve[i][1], curve[i + 1][1], k / 20.0) * rpm * TAU / 60.0 / 735.5)
	return most


## Signed overall ratio for a gear (-1 = reverse, 1..n forward).
func ratio(gear: int) -> float:
	if gear < 0:
		return -reverse_ratio * final_drive
	if gear == 0:
		return 0.0
	return float(gear_ratios[clampi(gear, 1, gear_ratios.size()) - 1]) * final_drive


func torque_at(rpm: float) -> float:
	var n := torque_curve.size()
	if rpm <= float(torque_curve[0][0]):
		return float(torque_curve[0][1])
	for i in range(1, n):
		var r1 := float(torque_curve[i][0])
		if rpm <= r1:
			var r0 := float(torque_curve[i - 1][0])
			return lerpf(float(torque_curve[i - 1][1]), float(torque_curve[i][1]), (rpm - r0) / (r1 - r0))
	return float(torque_curve[n - 1][1])
