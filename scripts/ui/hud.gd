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
var show_help := false
var _font: Font


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func set_banner(text: String) -> void:
	banner = text
	banner_age = 0.0


func _process(dt: float) -> void:
	banner_age += dt
	queue_redraw()


func _text(pos: Vector2, text: String, size: int, color := Color.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string_outline(_font, pos, text, align, width, size, maxi(size / 6, 3), Color(0, 0, 0, 0.75))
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
	draw_arc(centre, radius, a0, a1, 64, Color(0, 0, 0, 0.45), 16.0, true)
	draw_arc(centre, radius, lerpf(a0, a1, red * 0.93 / max_rpm), a1, 16, Color(0.9, 0.15, 0.1, 0.8), 16.0, true)
	var frac := clampf(car.rpm / max_rpm, 0.0, 1.0)
	draw_arc(centre, radius, a0, lerpf(a0, a1, frac), 64, AMBER if car.rpm < red * 0.93 else BAD, 10.0, true)
	for k in range(0, int(max_rpm / 1000.0) + 1):
		var ang := lerpf(a0, a1, k * 1000.0 / max_rpm)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(centre + dir * (radius - 22.0), centre + dir * (radius - 10.0), Color(1, 1, 1, 0.8), 2.0, true)
		_text(centre + dir * (radius - 40.0) - Vector2(30, -7), str(k), 18, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 60)
	var mph: bool = Save.settings["units_mph"]
	var speed := car.speed_kmh() * (0.621371 if mph else 1.0)
	_text(centre + Vector2(-110, 20), "%d" % roundi(speed), 76, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 220)
	_text(centre + Vector2(-110, 52), "mph" if mph else "km/h", 22, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER, 220)
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	_text(centre + Vector2(-110, 112), gear, 48, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 220)

	# --- Race clock, delta, best, progress: top centre.
	if race != null and track != null and race.state != RaceSession.State.IDLE:
		_text(Vector2(cx - 300, 78), Save.format_time(maxf(race.time, 0.001)) if race.state != RaceSession.State.COUNTDOWN else "0:00.000",
				56, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 600)
		if not is_nan(race.last_delta) and race.last_delta_age < 5.0:
			var d := race.last_delta
			_text(Vector2(cx - 300, 122), "%s%.3f" % ["+" if d >= 0.0 else "-", absf(d)], 34,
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
		_text(Vector2(left + 36, 80), "Best  %s" % Save.format_time(race.reference_time), 22, Color(1, 1, 1, 0.8))
	elif track == null:
		_text(Vector2(left + 36, 50), "Test plane", 26)

	_text(Vector2(right - 420, 50), "%s   %d fps" % [camera_name, Engine.get_frames_per_second()], 18, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT, 384)

	# --- Centre banner.
	if banner != "" and banner_age < 1.6:
		var alpha := clampf(1.6 - banner_age, 0.0, 1.0)
		var grow := 150 + int(30.0 * minf(banner_age * 4.0, 1.0))
		_text(Vector2(cx - 600, view.y * 0.36), banner, grow, Color(AMBER.r, AMBER.g, AMBER.b, alpha), HORIZONTAL_ALIGNMENT_CENTER, 1200)

	if race != null and race.state == RaceSession.State.RACING and race.off_course:
		_text(Vector2(cx - 600, view.y * 0.24), "OFF COURSE", 54, AMBER, HORIZONTAL_ALIGNMENT_CENTER, 1200)
		_text(Vector2(cx - 600, view.y * 0.24 + 44), "Drive back to the road, or press X on the pad or T to return", 22, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 1200)

	if show_help:
		_text(Vector2(left + 36, view.y - 62), "Pad: stick steer, RT throttle, LT brake/reverse, A handbrake, B look back, Y camera, X back to road, Start pause, Back restart", 16, Color(1, 1, 1, 0.75))
		_text(Vector2(left + 36, view.y - 38), "Keys: W/S/A/D, Space handbrake, B look back, C camera, T back to road, R restart, Esc pause, F11 window, F12 screenshot", 16, Color(1, 1, 1, 0.75))
