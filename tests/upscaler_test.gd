extends Node
## Checks the upscaler setting, what takes FSR 4's place where it cannot run, and that MSAA is off
## exactly while FSR 4 runs:
##   godot --headless --path . --fixed-fps 120 -- --upscaler-test
## Without a window AMD's library cannot start, so this run is the "not available" case. In a window
## (without --headless) the same checks run with FSR 4 itself.

var main: Node
var _failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(what: String, ok: bool, detail: Variant) -> void:
	if not ok:
		_failures += 1
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", what, detail])


func _run() -> void:
	for k in 10:
		await get_tree().process_frame
	var fsr2 := Viewport.SCALING_3D_MODE_FSR2
	var plain := Viewport.SCALING_3D_MODE_BILINEAR
	var table := [   # setting, scale, available -> mode
		[Save.UPSCALER_FSR4, 0.65, true, Save.SCALING_3D_MODE_FSR4], [Save.UPSCALER_FSR4, 1.0, true, Save.SCALING_3D_MODE_FSR4],
		[Save.UPSCALER_FSR4, 0.65, false, fsr2], [Save.UPSCALER_FSR4, 1.0, false, plain],
		[Save.UPSCALER_FSR2, 0.65, true, fsr2], [Save.UPSCALER_FSR2, 1.0, true, plain],
		[Save.UPSCALER_OFF, 0.65, true, plain], [Save.UPSCALER_OFF, 1.0, true, plain]]
	var wrong := []
	for row: Array in table:
		if Save.scaling_mode(row[0], row[1], row[2]) != row[3]:
			wrong.append(row)
	_check("each choice gives the right mode", wrong.is_empty(), wrong)
	_check("a new player starts with FSR 4", int(Save.DEFAULTS["upscaler"]) == Save.UPSCALER_FSR4, Save.DEFAULTS["upscaler"])

	var here := Save.fsr4_available()
	print("  FSR 4 available in this run: %s (AMD library: '%s')" % [here, Save.amd_version()])
	var vp := get_viewport()
	var menu: GameMenu = main.menu
	Save.settings["gfx_msaa"] = 2
	Save.settings["render_scale"] = 0.65
	for choice in 3:
		Save.set_setting("upscaler", choice)
		menu._refresh_gfx()
		var on := choice == Save.UPSCALER_FSR4 and here
		var mode := Save.scaling_mode(choice, 0.65, here)
		_check("choice %d: the view gets its mode and MSAA is %s" % [choice, "off" if on else "4x"],
			int(vp.scaling_3d_mode) == mode and vp.msaa_3d == (Viewport.MSAA_DISABLED if on else Viewport.MSAA_4X),
			"mode %d, msaa %d" % [vp.scaling_3d_mode, vp.msaa_3d])
		_check("choice %d: materials are prepared for the MSAA level in use" % choice,
			int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d")) == vp.msaa_3d, ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d"))
		_check("choice %d: the menu says what runs" % choice, (menu._gfx["gfx_msaa"] as OptionButton).disabled == on and (menu._gfx["gfx_msaa"] as OptionButton).text == ("By FSR 4" if on else "4x") and menu._upscaler_note.text == Save.upscaler_text(), menu._upscaler_note.text)
	_check("the player's MSAA choice is kept", int(Save.settings["gfx_msaa"]) == 2, Save.settings["gfx_msaa"])
	_check("FSR 4 can be picked only where it runs", menu._upscaler.is_item_disabled(Save.UPSCALER_FSR4) == not here, menu._upscaler.is_item_disabled(Save.UPSCALER_FSR4))

	# A settings file from before this option keeps everything else and gets FSR 4.
	var old: Dictionary = Save.settings.duplicate(true)
	old.erase("upscaler")
	old["render_scale"] = 0.8
	Save._write_json(Save.dir + "settings.json", old)
	Save.settings = Save.DEFAULTS.duplicate(true)
	Save.load_all()
	_check("an older settings file loads", int(Save.settings["upscaler"]) == Save.UPSCALER_FSR4 and is_equal_approx(float(Save.settings["render_scale"]), 0.8), "upscaler %s, scale %s" % [Save.settings["upscaler"], Save.settings["render_scale"]])
	print("UPSCALER TEST %s (%d failed)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	get_tree().quit(0 if _failures == 0 else 1)
