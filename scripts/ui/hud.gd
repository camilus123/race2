class_name Hud
extends Control
## Driving HUD drawn in code: speedometer with rev arc and gear, race clock, split delta,
## best time, progress bar with checkpoints, countdown. Stays inside a centred safe area on ultrawide.

const AMBER := Color(1.0, 0.72, 0.15)
const GOOD := Color(0.3, 0.95, 0.4)
const BAD := Color(1.0, 0.35, 0.3)
const DIM := Color(1, 1, 1, 0.25)

var car: Car
var race: RaceSession
var track: TrackData
var camera_name := ""
var banner := ""            # big centre text (countdown, FINISH)
var banner_age := 0.0
var notice := ""            # a few quiet words under the clock ("Rain starting")
var notice_age := 99.0
var board_name := ""        # which leaderboard the best time is from, when not the dry one
var show_help := false
var glare := 0.0             # 0..1, how white the land behind the writing is
var wind_push := 0.0       # how hard the wind is shoving the car, m/s2, + = to the right
var ghost: GhostCar
var opponents: Opponents
var standings: Array = []    # in a race against others: how it stands, as Opponents.standings() has it
var corner := {}            # the next corner, as last worked out: {dist, right, radius}
var _font: Font
var _at := -1               # the car's place along the road
var _was_at := Vector3.INF     # where the car was when the map was last drawn
var _power := 0.0           # of an electric car, as shown
var _turn := PackedFloat32Array()    # signed curvature of the road, + = to the right
var _turn_for: TrackData


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func set_banner(text: String) -> void:
	banner = text
	banner_age = 0.0


func set_notice(text: String) -> void:
	notice = text
	notice_age = 0.0


func _process(dt: float) -> void:
	banner_age += dt
	notice_age += dt
	queue_redraw()


func _text(pos: Vector2, text: String, size: int, color := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	color.a = lerpf(color.a, 1.0, glare * smoothstep(0.4, 0.6, color.a))
	draw_string_outline(_font, pos, text, align, width, size, maxi(size / 6, 3 + int(glare * 3.0)), Color(0, 0, 0, lerpf(0.75, 0.95, glare)))
	draw_string(_font, pos, text, align, width, size, color)


func _draw() -> void:
	if car == null or car.def == null:
		return
	var view := size
	var safe_w := minf(view.x, view.y * 2.1)
	var left := (view.x - safe_w) * 0.5
	var right := left + safe_w
	var cx := view.x * 0.5

	# --- Speedometer, bottom right.
	var centre := Vector2(right - 190.0, view.y - 170.0)
	var radius := 130.0
	var a0 := deg_to_rad(135.0)
	var a1 := deg_to_rad(405.0)
	var red := car.def.redline_rpm
	var max_rpm := red * 1.08
	if glare > 0.0:
		draw_circle(centre, radius + 8.0, Color(0, 0, 0, 0.42 * glare), true, -1.0, true)
	draw_arc(centre, radius, a0, a1, 64, Color(0, 0, 0, 0.45), 16.0, true)
	var marks := int(max_rpm / 1000.0)
	var apart := 1000.0 / max_rpm        # of the arc, from one number to the next
	var first := 0
	if car.def.electric:
		# Motors with one gear have nothing to tell by their revs. The arc shows how much of their power
		# is in use instead, in tenths, and to the left of nought how hard they hold the car back.
		first = -2
		marks = 10
		apart = 1.0 / 12.0
		_power = lerpf(_power, clampf(car.power_now, -0.2, 1.0), 0.25)
		var nought := lerpf(a0, a1, 2.0 * apart)
		draw_arc(centre, radius, a0, nought, 16, Color(GOOD, 0.35), 16.0, true)
		var now := lerpf(a0, a1, (_power * 10.0 + 2.0) * apart)
		if absf(now - nought) > 0.01:
			draw_arc(centre, radius, minf(now, nought), maxf(now, nought), 64, AMBER if _power > 0.0 else GOOD, 10.0, true)
	else:
		draw_arc(centre, radius, lerpf(a0, a1, red * 0.93 / max_rpm), a1, 16, Color(0.9, 0.15, 0.1, 0.8), 16.0, true)
		var frac := clampf(car.rpm / max_rpm, 0.0, 1.0)
		draw_arc(centre, radius, a0, lerpf(a0, a1, frac), 64, AMBER if car.rpm < red * 0.93 else BAD, 10.0, true)
	for k in range(first, marks + 1):
		var ang := lerpf(a0, a1, (k - first) * apart)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(centre + dir * (radius - 22.0), centre + dir * (radius - 10.0), Color(1, 1, 1, 0.8), 2.0, true)
		_text(centre + dir * (radius - 40.0) - Vector2(30, -7), str(k) if k >= 0 else "", 18, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 60)
	var mph: bool = Save.settings["units_mph"]
	var speed := car.speed_kmh() * (0.621371 if mph else 1.0)
	_text(centre + Vector2(-110, 20), "%d" % roundi(speed), 76, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 220)
	_text(centre + Vector2(-110, 52), "mph" if mph else "km/h", 22, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 220)
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	if car.def.electric and car.gear > 0:
		gear = "D"
	_text(centre + Vector2(-110, 112), gear, 48, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 220)

	# --- Race clock, delta, best, progress: top centre.
	if race != null and track != null and race.state != RaceSession.State.IDLE:
		_text(Vector2(cx - 300, 78), Save.format_time(maxf(race.time, 0.001)) if race.state != RaceSession.State.COUNTDOWN else "0:00.000",
				56, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 600)
		if not is_nan(race.last_delta) and race.last_delta_age < 5.0:
			var d := race.last_delta
			_text(Vector2(cx - 300, 122), "%s%.3f" % ["+" if d >= 0.0 else "-", absf(d)], 34,
					BAD if d > 0.0 else GOOD, HORIZONTAL_ALIGNMENT_CENTER, 600)
		elif race.state == RaceSession.State.RACING and ghost != null and ghost.playing and _at >= 0 and race.last_delta_age >= 5.0:
			# Running gap to the best run: when the ghost was where the car is now.
			var then := ghost.time_at(track.distance_at(car.global_position, _at))
			if then >= 0.0:
				var d := race.time - then
				_text(Vector2(cx - 300, 118), "ghost %s%.2f" % ["+" if d >= 0.0 else "-", absf(d)], 28,
						BAD if d > 0.0 else GOOD, HORIZONTAL_ALIGNMENT_CENTER, 600)
		elif race.last_delta_age < 3.0 and not race.splits.is_empty():
			_text(Vector2(cx - 300, 122), "split %d  %s" % [race.splits.size(), Save.format_time(race.splits[-1])], 28,
					Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER, 600)

		var bar_w := minf(safe_w * 0.42, 900.0)
		var bar := Rect2(cx - bar_w * 0.5, 22.0, bar_w, 8.0)
		draw_rect(bar, Color(0, 0, 0, 0.5))
		draw_rect(Rect2(bar.position, Vector2(bar_w * race.progress(), bar.size.y)), AMBER)
		for i in track.checkpoints.size():
			var x := bar.position.x + bar_w * (float(track.checkpoints[i]) - track.start_dist) / track.length
			draw_line(Vector2(x, bar.position.y - 4), Vector2(x, bar.end.y + 4),
					Color.WHITE if i >= race.splits.size() else GOOD, 2.0)
		_text(Vector2(bar.end.x + 14, 34), "%.1f / %.1f km" % [race.progress() * track.length / 1000.0, track.length / 1000.0], 20)

		_text(Vector2(left + 36, 50), track.display_name, 26)
		if not standings.is_empty():
			_draw_standings(Vector2(left + 36, 80))
		else:
			_text(Vector2(left + 36, 80), "Best  %s%s" % [Save.format_time(race.reference_time), "" if board_name == "" else "   ·   %s" % board_name.to_lower()], 22, Color(1, 1, 1, 0.8))
	elif track == null:
		_text(Vector2(left + 36, 50), "Test plane", 26)

	_text(Vector2(right - 420, 50), "%s   %d fps" % [camera_name, Engine.get_frames_per_second()], 18, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT, 384)

	if track != null and bool(Save.settings.get("minimap", true)):
		_draw_map(Vector2(left + 170.0, view.y - 215.0), 125.0)

	# --- Weather turning: small, below the clock and its split line, gone after a few seconds.
	if notice != "" and notice_age < 5.0:
		var fade := clampf(minf(notice_age * 3.0, 5.0 - notice_age), 0.0, 1.0)
		_text(Vector2(cx - 300, 158), notice, 24, Color(1, 1, 1, 0.8 * fade), HORIZONTAL_ALIGNMENT_CENTER, 600)

	# --- Crosswind: chevrons pointing the way the gust is shoving the car, stronger = more of them.
	if absf(wind_push) > 0.3:
		var n := clampi(int(absf(wind_push) / 0.45) + 1, 1, 3)
		var mark := ("\u203a" if wind_push > 0.0 else "\u2039").repeat(n)
		var alpha_w := clampf((absf(wind_push) - 0.3) * 2.5, 0.0, 0.9)
		_text(Vector2(cx - 300, view.y - 150), ("WIND " + mark) if wind_push > 0.0 else (mark + " WIND"), 26, Color(AMBER.r, AMBER.g, AMBER.b, alpha_w), HORIZONTAL_ALIGNMENT_CENTER, 600)

	# --- Centre banner.
	if banner != "" and banner_age < 1.6:
		var alpha := clampf(1.6 - banner_age, 0.0, 1.0)
		var grow := 150 + int(30.0 * minf(banner_age * 4.0, 1.0))
		_text(Vector2(cx - 600, view.y * 0.36), banner, grow, Color(AMBER.r, AMBER.g, AMBER.b, alpha), HORIZONTAL_ALIGNMENT_CENTER, 1200)

	if race != null and race.state == RaceSession.State.RACING and race.off_course:
		_text(Vector2(cx - 600, view.y * 0.24), "OFF COURSE", 54, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 1200)
		_text(Vector2(cx - 600, view.y * 0.24 + 44), "Part of the road was skipped. Go back to where you left it, or press X on the pad or T" if race.cut else "Drive back to the road, or press X on the pad or T to return", 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1200)

	if show_help:
		_text(Vector2(left + 36, view.y - 62), InputSetup.help_line(true), 16, Color(1, 1, 1, 0.75))
		_text(Vector2(left + 36, view.y - 38), InputSetup.help_line(false) + ", F11 window, F12 screenshot", 16, Color(1, 1, 1, 0.75))



static func ordinal(n: int) -> String:
	return "%d%s" % [n, "th" if n % 100 in [11, 12, 13] else {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]


## The place in the race, and below it everybody in order with how far apart they are in seconds: ahead of the
## player with a minus, behind with a plus.
func _draw_standings(at: Vector2) -> void:
	var me: Opponents.Standing = null
	for s: Opponents.Standing in standings:
		if s.driver == null:
			me = s
	if me == null:
		return
	_text(at + Vector2(0, 42), str(me.place), 60, AMBER)
	_text(at + Vector2(44, 42), "of %d" % standings.size(), 26, Color(1, 1, 1, 0.8))
	draw_style_box(_sign_ground(), Rect2(at.x - 8.0, at.y + 60.0, 286.0, 28.0 * standings.size() + 12.0))
	var y := at.y + 86.0
	for s: Opponents.Standing in standings:
		var mine := s.driver == null
		_text(Vector2(at.x, y), str(s.place), 20, AMBER if mine else Color(1, 1, 1, 0.7))
		draw_rect(Rect2(at.x + 24.0, y - 15.0, 6.0, 18.0), s.paint)
		_text(Vector2(at.x + 40.0, y), s.name, 20, AMBER if mine else Color.WHITE)
		if not mine:
			var gap := "in" if s.time >= 0.0 else ("" if is_nan(s.gap) else "%s%.1f" % ["+" if s.gap >= 0.0 else "-", absf(s.gap)])
			_text(Vector2(at.x + 170.0, y), gap, 20, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_RIGHT, 96)
		y += 28.0


## Signed curvature of the whole road, worked out once per track.
func _prepare_turns() -> void:
	_turn_for = track
	_at = -1
	var n := track.count()
	_turn.resize(n)
	for i in n:
		var a := track.points[maxi(i - 4, 0)]
		var b := track.points[i]
		var c := track.points[mini(i + 4, n - 1)]
		var v1 := Vector2(b.x - a.x, b.z - a.z)
		var v2 := Vector2(c.x - b.x, c.z - b.z)
		var seg := maxf((v1.length() + v2.length()) * 0.5, 0.01)
		_turn[i] = v1.angle_to(v2) / seg


## How many chevrons a corner gets: 3 for the tightest. The track may set its own limits.
func tightness_of(which: Dictionary) -> int:
	var own: Dictionary = track.info.get("corners", {})
	if which["radius"] < float(own.get("hairpin_radius_m", 50.0)):
		return 3
	return 2 if which["radius"] < float(own.get("sharp_radius_m", 85.0)) else 1


## The next real corner within 450 m: {dist, right, radius}, or empty on a straight. A road that is all
## bends says in its "corners" block which ones to warn of, and is told of the next one while still in this.
func next_corner() -> Dictionary:
	var n := track.count()
	var own: Dictionary = track.info.get("corners", {})
	var ahead := int(float(own.get("within_m", 450.0)) / track.spacing)
	var least := 1.0 / float(own.get("up_to_radius_m", 130.0))
	var j := _at
	if not own.is_empty():
		var now := signf(_turn[j])
		while j < n - 1 and _turn[j] * now > least * 0.6:
			j += 1
	while j < mini(_at + ahead, n - 1) and absf(_turn[j]) < least:
		j += 1
	if j >= mini(_at + ahead, n - 1):
		return {}
	# How tight it gets before the road straightens again, or turns the other way.
	var tight := absf(_turn[j])
	var side := signf(_turn[j])
	var k := j
	while k < n - 1 and k < j + int(160.0 / track.spacing) and _turn[k] * side > 1.0 / 260.0:
		tight = maxf(tight, absf(_turn[k]))
		k += 1
	return {"dist": (j - _at) * track.spacing, "right": side > 0.0, "radius": 1.0 / tight}


static var _ground: StyleBoxFlat


static func _sign_ground() -> StyleBoxFlat:
	if _ground == null:
		_ground = StyleBoxFlat.new()
		_ground.bg_color = Color(0, 0, 0, 0.55)
		_ground.set_corner_radius_all(10)
	return _ground


## A round map that turns with the car: the road ahead and behind, the gates, other cars, the
## ghost, and above it a warning for the next corner.
func _draw_map(centre: Vector2, radius: float) -> void:
	if _turn_for != track:
		_prepare_turns()
	# After a jump, such as a new start, the place is looked for on the whole road, and now and then far from it.
	if car.global_position.distance_to(_was_at) > 30.0 or (_at >= 0 and Engine.get_process_frames() % 60 == 0
			and car.global_position.distance_to(track.points[_at]) > 60.0):
		_at = -1
	_was_at = car.global_position
	_at = track.nearest_index(car.global_position, _at)
	var own: Dictionary = track.info.get("corners", {})
	var reach := float(own.get("map_reach_m", 420.0))   # metres from the car to the top edge
	var scale_px := radius * 1.5 / reach
	var me := centre + Vector2(0, radius * 0.5)      # the car sits below the middle: more road ahead
	var fwd := -car.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var side := fwd.cross(Vector3.UP)
	var origin := car.global_position
	var to_map := func(p: Vector3) -> Vector2:
		var rel := p - origin
		return me + Vector2(rel.dot(side), -rel.dot(fwd)) * scale_px
	draw_circle(centre, radius, Color(0, 0, 0, 0.42))
	draw_arc(centre, radius, 0.0, TAU, 64, Color(1, 1, 1, 0.35), 2.0, true)

	var step := maxi(int(8.0 / track.spacing), 1)
	var from := maxi(_at - int(260.0 / track.spacing), 0)
	var to := mini(_at + int(700.0 / track.spacing), track.count() - 1)
	var line := PackedVector2Array()
	var inside := radius - 3.0
	var i := from
	while i <= to:
		var p: Vector2 = to_map.call(track.points[i])
		if p.distance_to(centre) <= inside:
			line.append(p)
		else:
			if line.size() >= 2:
				draw_polyline(line, Color(0.92, 0.92, 0.9, 0.95), 6.0, true)
			line.clear()
		i += step
	if line.size() >= 2:
		draw_polyline(line, Color(0.92, 0.92, 0.9, 0.95), 6.0, true)

	# Start, checkpoints and finish across the road.
	var gates: Array = [[track.start_dist, GOOD], [track.finish_dist, BAD]]
	for d: float in track.checkpoints:
		gates.append([d, AMBER])
	for g: Array in gates:
		var gi := track.index_at(float(g[0]))
		if gi < from or gi > to:
			continue
		var gp: Vector2 = to_map.call(track.points[gi])
		if gp.distance_to(centre) > inside - 8.0:
			continue
		var across := track.tangent(gi).cross(Vector3.UP).normalized() * 26.0
		var q: Vector2 = to_map.call(track.points[gi] + across)
		draw_line(gp - (q - gp), q, g[1], 4.0, true)

	for other in KnockableCar.all:
		if not other.visible or (other.cruise == Vector3.ZERO and not other.crashed):
			continue
		var op: Vector2 = to_map.call(other.global_position)
		if op.distance_to(centre) < inside - 4.0:
			draw_circle(op, 4.5, BAD if other.crashed else Color(1, 1, 1, 0.95))
	if opponents != null and opponents.racing:
		for dr in opponents.drivers:
			var rp: Vector2 = to_map.call(dr.car.global_position)
			if rp.distance_to(centre) < inside - 5.0:
				draw_circle(rp, 7.0, Color.WHITE)
				draw_circle(rp, 5.0, dr.car.visual.paint_material.albedo_color)
	if ghost != null and ghost.playing:
		var gpos: Vector2 = to_map.call(ghost.global_position)
		if gpos.distance_to(centre) < inside - 4.0:
			draw_circle(gpos, 5.5, Color(0.45, 0.8, 1.0))
	draw_colored_polygon(PackedVector2Array([me + Vector2(0, -11), me + Vector2(7.5, 8), me + Vector2(0, 4), me + Vector2(-7.5, 8)]), AMBER)

	# The next corner: which way, how tight (one to three chevrons) and how far.
	corner = next_corner()
	if corner.is_empty():
		return
	var tightness := tightness_of(corner)
	var colour: Color = [Color.WHITE, AMBER, BAD][tightness - 1]
	var dir := 1.0 if corner["right"] else -1.0
	var top := centre + Vector2(0, -radius - 34.0)
	var width := 14.0 * tightness
	if not own.is_empty():      # against a bright mountain side the sign needs a ground of its own
		draw_style_box(_sign_ground(), Rect2(top.x - 84.0, top.y - 21.0, 168.0, 42.0))
	for c in tightness:
		var x := top.x + dir * (c * 14.0 - width * 0.5) - dir * 34.0
		var pts := PackedVector2Array([Vector2(x, top.y - 13), Vector2(x + dir * 11, top.y), Vector2(x, top.y + 13)])
		draw_polyline(pts, Color(0, 0, 0, 0.7), 9.0, true)
		draw_polyline(pts, colour, 5.0, true)
	var metres := int(roundf(float(corner["dist"]) / 10.0)) * 10
	var mph: bool = Save.settings["units_mph"]
	var label := ("%d yd" % (int(roundf(metres * 1.0936 / 10.0)) * 10)) if mph else ("%d m" % metres)
	_text(Vector2(top.x - 6.0 if dir > 0.0 else top.x - 74.0, top.y + 8.0), label if metres > 0 else "now", 22, colour, HORIZONTAL_ALIGNMENT_LEFT if dir > 0.0 else HORIZONTAL_ALIGNMENT_RIGHT, 80)