extends Node
## Lists places beside the track where the CAT could stand: level ground, off every road, no tree, house or thing in
## the way, and seen from the road well before one is there. Headless: -- --track=vrsic --cat-find
## --cat-find=walk instead draws the map of where it may walk round the place it has in data/cat/places.json, a letter
## for each metre, and writes it there: # is free for a body 3 m wide, and joined to where it stands.
var main: Node
const HALF := Vector2(2.6, 5.4)     # of what it needs, metres


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var world: TrackWorld = main.track_world
	var t := world.track
	var trees := {}
	var many := 0
	if world.forest != null:
		world.forest._wait()
		for k in world.forest._nx * world.forest._nz:       # all of them: by itself it knows only those near the start
			world.forest.trees_of(Vector2i(k % world.forest._nx, k / world.forest._nx))
		for piece in world.forest._trees:
			var b: PackedFloat32Array = world.forest._trees[piece]
			for i in range(0, b.size(), 16):
				var c := Vector2i(int(floorf(b[i + 3] / 8.0)), int(floorf(b[i + 11] / 8.0)))
				if not trees.has(c):
					trees[c] = []
				trees[c].append(Vector2(b[i + 3], b[i + 11]))
				many += 1
	print("FIND trees known: %d" % many)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := main.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	var box := BoxShape3D.new()
	box.size = Vector3(HALF.x * 2.0, 5.0, HALF.y * 2.0)
	if String(main._args["cat-find"]) == "walk":
		_map(trees, space)
		return
	var found := []
	for i in range(t.steps(200.0), t.count() - t.steps(200.0), t.steps(8.0)):
		var at := i * t.spacing
		var f := t.frame_at(at)
		for side: float in [-1.0, 1.0]:
			for off: float in [8.0, 10.0, 12.0, 15.0, 18.0, 22.0]:
				var o := f.origin + f.basis.x * side * (off + t.width_at(i) * 0.5)
				var n := t.nearest_index(Vector3(o.x, t.near.height_at(o.x, o.z), o.z))
				if Vector2(t.points[n].x - o.x, t.points[n].z - o.z).length() < t.width_at(n) * 0.5 + 6.5:
					continue
				var low := INF
				var high := -INF
				for x: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
					for z: float in [-1.0, -0.5, 0.0, 0.5, 1.0]:
						var p := o + f.basis.x * x * HALF.x + f.basis.z * z * HALF.y
						var h := t.near.height_at(p.x, p.z)
						low = minf(low, h)
						high = maxf(high, h)
				if high - low > 1.3 or absf((high + low) * 0.5 - f.origin.y) > 3.5 or low < float(t.info.get("sea_level", -999.0)) + 1.5:
					continue
				var tree := 99.0
				var c := Vector2i(int(floorf(o.x / 8.0)), int(floorf(o.z / 8.0)))
				for x in range(-2, 3):
					for z in range(-2, 3):
						for q: Vector2 in trees.get(c + Vector2i(x, z), []):
							tree = minf(tree, q.distance_to(Vector2(o.x, o.z)))
				if tree < 8.5:
					continue
				if world.scatter.stands_near(o.x, o.z, 6.0):
					continue
				var ask := PhysicsShapeQueryParameters3D.new()
				ask.shape = box
				ask.transform = Transform3D(f.basis, Vector3(o.x, high + 3.2, o.z))
				if not space.intersect_shape(ask, 1).is_empty():
					continue
				# Trees and ground on the line from the road up to 220 m before it.
				var seen := 0
				var eyes := 0
				for back in range(20, 240, 20):
					var j := i - t.steps(back)
					if j < 0:
						break
					eyes += 1
					var from := t.points[j] + Vector3.UP * 1.6
					var to := Vector3(o.x, high + 3.5, o.z)
					var free := true
					var len := Vector2(to.x - from.x, to.z - from.z).length()
					for s in range(4, int(len) - 6, 4):
						var p := from.lerp(to, s / len)
						if t.near.height_at(p.x, p.z) > p.y:
							free = false
							break
						for q: Vector2 in trees.get(Vector2i(int(floorf(p.x / 8.0)), int(floorf(p.z / 8.0))), []):
							if q.distance_to(Vector2(p.x, p.z)) < 3.0:
								free = false
						if not free:
							break
					if free:
						var ray := PhysicsRayQueryParameters3D.create(from, to)
						free = space.intersect_ray(ray).is_empty()
					seen += int(free)
				found.append([seen * 1.0 - off * 0.05 - (high - low) + minf(tree, 15.0) * 0.05, at, side * (off + t.width_at(i) * 0.5), seen, eyes, high - low, tree, f.origin.y - (high + low) * 0.5])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var shown := []
	for a: Array in found:
		if shown.any(func(at: float) -> bool: return absf(at - float(a[1])) < 150.0):
			continue
		shown.append(a[1])
		print("FIND at %6.0f side %5.1f  seen from %d of %d, uneven %.2f m, nearest tree %.0f m, below the road %.1f m" % a.slice(1))
		if shown.size() >= 28:
			break
	get_tree().quit()


const AROUND := 46              # metres of the map each way
const WIDE := 1.5               # half of what its body needs, metres
const SOFT := [5, 6, 7, 12, 13]            # lawn, rough, field, park and wood among the kinds of ground of a town (build_streets.py)


func _map(trees: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	var t: TrackData = main.track_world.track
	var file := "res://data/cat/places.json"
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	var place: Dictionary = all[t.id]
	var f := t.frame_at(float(place["at"]))
	var mid := f.origin + f.basis.x * float(place["side"])
	var corner := Vector2(floorf(mid.x) - AROUND, floorf(mid.z) - AROUND)
	var kinds: Image = null
	var kinds_file := "res://data/tracks/%s/kinds.png" % t.id
	if t.id == "ljubljana":
		kinds = Image.new()
		kinds.load_png_from_buffer(FileAccess.get_file_as_bytes(kinds_file))
	var ball := SphereShape3D.new()
	ball.radius = WIDE
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.shape = ball
	var mine := Cat.here._body if Cat.here != null else null
	if mine != null:
		ask.exclude = [mine.get_rid()]
	var rows: Array[PackedByteArray] = []
	var why := {}
	for j in AROUND * 2:
		var row := PackedByteArray()
		for i in AROUND * 2:
			row.append(_mark(corner + Vector2(i + 0.5, j + 0.5), t, kinds, trees, space, ask))
			why[char(row[-1])] = int(why.get(char(row[-1]), 0)) + 1
		rows.append(row)
	# Only what is joined to the place where it stands.
	var open: Array[Vector2i] = [Vector2i(int(mid.x - corner.x), int(mid.z - corner.y))]
	if rows[open[0].y][open[0].x] != 46:
		print("MAP the place itself is not free: %s" % char(rows[open[0].y][open[0].x]))
	while not open.is_empty():
		var c: Vector2i = open.pop_back()
		if c.x < 0 or c.y < 0 or c.x >= AROUND * 2 or c.y >= AROUND * 2 or rows[c.y][c.x] != 46:
			continue
		rows[c.y][c.x] = 35
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			open.append(c + d)
	var text: Array[String] = []
	var many := 0
	for row in rows:
		var line := row.get_string_from_ascii()
		many += line.count("#")
		print("MAP " + line)
		for other in "rstokpb.":
			line = line.replace(other, "-")
		text.append(line)
	place["walk"] = {"x": corner.x, "z": corner.y, "cell": 1, "rows": text}
	print("MAP %s: %d square metres free, %s" % [t.id, many, why])
	var out := FileAccess.open(String(main._args.get("into", file)), FileAccess.WRITE)
	out.store_string(JSON.stringify({t.id: place}, "\t") + "\n")
	out.close()
	get_tree().quit()


## What is in the way there: r a road, s too steep, t a tree, k a street or pavement, b something built, p something solid, . nothing
func _mark(at: Vector2, t: TrackData, kinds: Image, trees: Dictionary, space: PhysicsDirectSpaceState3D, ask: PhysicsShapeQueryParameters3D) -> int:
	var y := t.near.height_at(at.x, at.y)
	var n := t.nearest_index(Vector3(at.x, y, at.y))
	if Vector2(t.points[n].x - at.x, t.points[n].z - at.y).length() < t.width_at(n) * 0.5 + 4.5:
		return 114
	var low := y
	var high := y
	for k in 8:
		var p := at + Vector2.from_angle(TAU * k / 8.0) * WIDE
		var h := t.near.height_at(p.x, p.y)
		low = minf(low, h)
		high = maxf(high, h)
		if kinds != null:
			var c := Vector2i(int((p.x - t.near.x) / t.near.res * kinds.get_width() / t.near.cols), int((p.y - t.near.z) / t.near.res * kinds.get_height() / t.near.rows))
			if not SOFT.has(int(roundf(kinds.get_pixelv(c).r * 255.0))):
				return 107
	if high - low > 0.85:
		return 115
	var c := Vector2i(int(floorf(at.x / 8.0)), int(floorf(at.y / 8.0)))
	for x in range(-1, 2):
		for z in range(-1, 2):
			for q: Vector2 in trees.get(c + Vector2i(x, z), []):
				if q.distance_to(at) < 3.4:
					return 116
	if main.track_world.scatter.stands_near(at.x, at.y, WIDE):
		return 98
	ask.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, high + WIDE + 0.25, at.y))
	if not space.intersect_shape(ask, 1).is_empty():
		return 112
	return 46
