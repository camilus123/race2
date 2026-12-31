extends Node
## Lists places beside the track where the CAT could stand: level ground, off every road, no tree, house or thing in
## the way, and seen from the road well before one is there. Headless: -- --track=vrsic --cat-find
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
