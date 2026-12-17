extends Node
## Frame-rate benchmark: add --bench=<seconds> to --drive-test in a window (not headless).
## Prints the average and the slowest 1 % of frames, then quits.

var seconds := 60.0
var _times := PackedFloat32Array()
var _elapsed := 0.0


func _process(dt: float) -> void:
	_elapsed += dt
	if _elapsed < 4.0:   # let loading settle
		return
	_times.append(dt)
	if _elapsed >= seconds + 4.0:
		_times.sort()
		var total := 0.0
		for t in _times:
			total += t
		var worst := _times.slice(int(_times.size() * 0.99))
		var worst_total := 0.0
		for t in worst:
			worst_total += t
		print("BENCH frames %d  avg %.0f fps  1%% low %.0f fps  slowest frame %.1f ms" % [
			_times.size(), _times.size() / total, worst.size() / worst_total, _times[-1] * 1000.0])
		get_tree().quit()
