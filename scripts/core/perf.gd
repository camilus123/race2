class_name Perf
## Where the time of a frame goes, for the benchmark. Costs nothing unless switched on.
##   var t := Perf.begin()
##   ...work...
##   Perf.end("terrain", t)

static var on := false
static var frame := {}        # label -> microseconds spent since the last reset


static func begin() -> int:
	return Time.get_ticks_usec() if on else 0


static func end(label: String, started: int) -> void:
	if on:
		frame[label] = int(frame.get(label, 0)) + Time.get_ticks_usec() - started