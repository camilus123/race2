extends Node
## Walks the whole track and looks at what lies beside it:
##   godot --headless --path . --fixed-fps 120 -- --track=vrsic --terrain-test
## Every piece of ground shows one of its meshes, never none and never both; the ground or a wall meets
## the road's edge everywhere; no tree stands on the road; and no car fits across the inside of a hairpin
## that has boundary stones.

const EVERY := 40.0             # metres between the places looked at
const BODY := 0.80              # metres, half a narrow car's width

var main: Node
var _failures := 0
var _lines := PackedStringArray()       # the ways found through hairpins


func _ready() -> void:
	_run.call_deferred()


func _check(name: String, ok: bool, detail: String) -> void:
	print("  [%s] %s: %s" % ["ok" if ok else "FAIL", name, detail])
	if not ok:
		_failures += 1


func _run() -> void:
	var w: TrackWorld = main.track_world
	var t := w.track
	main.controls.scripted = true
	main.controls.handbrake = true
	w.set_process(false)
	var bad := 0
	var both := 0
	var looks := 0
	var pairs := 0
	var where := ""
	var cuts := {}               # start of a hairpin -> metres saved by the best way through that a car fits
	var hairpins := _hairpins(t)
	var next := 0
	var d := 0.0
	while d < (t.count() - 1) * t.spacing:
		var eye := t.frame_at(d, 1.5).origin
		w.streamer.prime(eye)
		for body: Node3D in w.streamer._chunks.values():
			var shown := 0
			var meshes := 0
			for c in body.get_children():
				if c is MeshInstance3D and (c as MeshInstance3D).mesh is ArrayMesh:
					meshes += 1
					var mi := c as MeshInstance3D
					# As the engine does it: from the viewer to the middle of the mesh's box.
					var box: AABB = mi.custom_aabb if mi.custom_aabb.size != Vector3.ZERO else mi.get_aabb()
					var far := eye.distance_to(mi.global_transform * box.get_center())
					if far >= mi.visibility_range_begin and (mi.visibility_range_end <= 0.0 or far < mi.visibility_range_end):
						shown += 1
			looks += 1
			pairs += 1 if meshes > 1 else 0
			if shown == 0:
				bad += 1
				where = "%d m" % d
			elif shown > 1:
				both += 1
		await get_tree().physics_frame
		while next < hairpins.size() and hairpins[next].y * t.spacing < d + EVERY:
			await get_tree().physics_frame
			var saved := _way_through(t, hairpins[next])
			if saved > 0.0:
				cuts[int(hairpins[next].x * t.spacing)] = saved
			next += 1
		w.streamer._process(0.0)
		d += EVERY
	_check("ground always drawn", bad == 0 and both == 0, "%d looks at pieces, %d of them with two meshes; none shown %d times%s, both %d times" % [looks, pairs, bad, (" (last at %s)" % where) if where != "" else "", both])

	if t.stacked:
		var open := PackedStringArray()
		var worst := 0.0
		var walled := 0
		for i in range(0, t.count(), t.steps(1.0)):
			if t.is_bridge(i):
				continue
			for k in 2:
				var side := -1.0 if k == 0 else 1.0
				var held: PackedByteArray = t.walled[k]
				if not held.is_empty() and held[i] == 1:
					walled += 1
					continue
				var e := t.edges_at(i, side)
				var q := t.points[i] + t.tangent(i).cross(Vector3.UP).normalized() * side * e.z
				var foot := q.y + t.width_at(i) * 0.5 * tan(t.bank[i]) * side - t.shoulder_drop - t.verge_drop - t.skirt_drop
				var gap := foot - t.near.height_at(q.x, q.z)
				if gap > 0.0:
					worst = maxf(worst, gap)
					if open.size() < 12:
						open.append("%d %s" % [int(i * t.spacing), "left" if k == 0 else "right"])
		_check("ground or wall at the road's edge", open.is_empty(), "%d m of wall; open below the road's edge at: %s, %.2f m at most" % [walled, ", ".join(open) if not open.is_empty() else "nowhere", worst])

	if w.scatter.trunks.size() > 0:
		var on := 0
		var least := INF
		for p in w.scatter.trunks:
			var i := t.nearest_index(p)
			var gap := Vector2(p.x - t.points[i].x, p.z - t.points[i].z).length() - t.width_at(i) * 0.5
			least = minf(least, gap)
			on += 1 if gap < 0.8 else 0
		_check("trees keep off the road", on == 0, "%d trunks looked at, the nearest %.1f m from the asphalt" % [w.scatter.trunks.size(), least])
	if t.scenery("hairpin_stones", false):
		_check("no way across the inside of a hairpin", cuts.is_empty(), "%d hairpins, a way through %d of them" % [hairpins.size(), cuts.size()])
	for line in _lines:
		print("    ", line)
	print("TERRAIN TEST %s" % ("PASSED" if _failures == 0 else "FAILED: %d" % _failures))
	get_tree().quit(0 if _failures == 0 else 1)


## The hairpins as [first, last] points.
func _hairpins(t: TrackData) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var i := 0
	while i < t.count():
		var side := Walls.inside_of(t, i)
		var j := i
		while side != 0.0 and j + 1 < t.count() and Walls.inside_of(t, j + 1) == side:
			j += 1
		var turned := absf(t.tangent(i).signed_angle_to(t.tangent(j), Vector3.UP))
		if side != 0.0 and (turned > 1.6 or j - i > t.steps(30.0)):
			out.append(Vector2i(i, j))
		i = j + 1
	return out


## Metres saved by the best straight line across the inside that a car could take, 0 if there is none.
func _way_through(t: TrackData, h: Vector2i) -> float:
	var space: PhysicsDirectSpaceState3D = main.car.get_world_3d().direct_space_state
	var hull := CylinderShape3D.new()
	hull.radius = BODY
	hull.height = 0.6
	var ask := PhysicsShapeQueryParameters3D.new()
	ask.shape = hull
	ask.collision_mask = 1
	ask.exclude = [main.car.get_rid()]
	var best := 0.0
	var line := ""
	var around := t.steps(14.0)
	for a in range(maxi(h.x - around, 0), h.y, t.steps(2.0)):
		for b in range(a + t.steps(10.0), mini(h.y + around, t.count() - 1), t.steps(2.0)):
			var p := t.points[a]
			var q := t.points[b]
			var saved := (b - a) * t.spacing - p.distance_to(q)
			if saved <= maxf(best, 2.5):
				continue
			# Only lines that leave the asphalt with the whole car, over ground a car can climb.
			var off := false
			var free := true
			var steps := int(p.distance_to(q) / 0.5)
			var last := p.y
			var before := []
			for k in range(1, steps):
				var m := p.lerp(q, float(k) / steps)
				var least := INF
				var wide := 0.0
				for c in range(a, b + 1, 2):
					var apart := Vector2(t.points[c].x - m.x, t.points[c].z - m.z).length()
					if apart < least:
						least = apart
						wide = t.width_at(c)
				off = off or least > wide * 0.5 + BODY
				var ray := PhysicsRayQueryParameters3D.create(m + Vector3.UP * 4.0, m - Vector3.UP * 6.0, Breakables.GROUND)
				var ground := space.intersect_ray(ray)
				if ground.is_empty() or absf((ground["position"] as Vector3).y - last) > 0.55:
					free = false
					break
				last = (ground["position"] as Vector3).y
				# A bridge's side is part of the road, so it is looked for along the way.
				var on := (ground["position"] as Vector3) + Vector3.UP * 0.6
				if not before.is_empty() and not space.intersect_ray(PhysicsRayQueryParameters3D.create(before[0], on, Breakables.GROUND)).is_empty():
					free = false
					break
				before = [on]
				ask.transform = Transform3D(Basis.IDENTITY, (ground["position"] as Vector3) + Vector3.UP * 0.65)
				for hit: Dictionary in space.intersect_shape(ask, 8):
					if hit["collider"] is StaticBody3D and (hit["collider"] as StaticBody3D).collision_layer & Breakables.GROUND == 0:
						free = false
						break
				if not free:
					break
			if off and free:
				best = saved
				line = "from %d straight to %d, %.1f m shorter" % [a * t.spacing, b * t.spacing, saved]
	if best > 0.0:
		_lines.append("hairpin %d to %d: %s" % [h.x * t.spacing, h.y * t.spacing, line])
	return best
