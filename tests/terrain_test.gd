extends Node
## Walks the whole track and looks at what lies beside it:
##   godot --headless --path . --fixed-fps 120 -- --track=vrsic --terrain-test
## Every piece of ground shows one of its meshes, never none and never both, and is either in the near
## terrain or in a finer block beside the road; what cars stand on lies where the ground is drawn; the ground
## or a wall meets the road's edge everywhere, and nowhere does the ground stand up beside it like teeth; no tree stands on the road or with its foot in the air; and no car fits across the inside of a hairpin
## that has boundary stones.

const EVERY := 40.0             # metres between the places looked at
const BODY := 0.80              # metres, half a narrow car's width

var main: Node
var _failures := 0
var _seen := {}
var _lines := PackedStringArray()       # the ways found through hairpins


func _ready() -> void:
	_run.call_deferred()


## Trunks end 0.03 of their height below the tree's own place, 0.0165 of its width from the middle.
func _feet(w: TrackWorld) -> void:
	var t := w.track
	var looked := 0
	var open := PackedStringArray()
	var worst := -INF
	var seen := {}
	for i in range(0, t.count(), t.steps(10.0)):
		var mid := Vector2i((Vector2(t.points[i].x, t.points[i].z) / Forest.PIECE).floor())
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				seen[mid + Vector2i(dx, dz)] = true
	var origin := w.forest._origin
	var pieces := {}
	for k: Vector2i in seen:
		pieces[Vector2i(((Vector2(k) + Vector2(0.5, 0.5)) * Forest.PIECE - origin).floor() / Forest.PIECE)] = true
	for piece: Vector2i in pieces:
		var a := w.forest.trees_of(piece)
		for i in range(0, a.size(), 16):
			var at := Vector3(a[i + 3], a[i + 7], a[i + 11])
			if not w.forest._beside.has(Vector2i(floori(at.x / 16.0), floori(at.z / 16.0))):
				continue
			var n := t.nearest_index(at)
			if Vector2(at.x - t.points[n].x, at.z - t.points[n].z).length() > t.width_at(n) * 0.5 + 20.0:
				continue
			looked += 1
			var r := 0.0165 * Vector2(a[i], a[i + 2]).length()
			var gap := -INF
			for k in 12:
				gap = maxf(gap, at.y - 0.03 * a[i + 5] - t.near.height_at(at.x + cos(TAU * k / 12.0) * r, at.z + sin(TAU * k / 12.0) * r))
			worst = maxf(worst, gap)
			if gap > 0.0:
				open.append("%d m" % int(n * t.spacing))
	_check("trees stand in the ground", looked > 0 and open.is_empty(), "%d trees within 20 m of the road; the foot in the air under %d%s, at its highest %.2f m %s the ground" % [looked,
			open.size(), " (%s)" % ", ".join(open.slice(0, 8)) if not open.is_empty() else "", absf(worst), "above" if worst > 0.0 else "below"])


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
	var rays := 0
	var off := 0
	var on_grid := 0
	var most_off := 0.0
	var holes := 0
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
			if t.near.fine_cols > 0:
				holes += _uncovered(w, body)
			looks += 1
			pairs += 1 if meshes > 1 else 0
			if shown == 0:
				bad += 1
				where = "%d m" % d
			elif shown > 1:
				both += 1
		await get_tree().physics_frame
		if t.stacked:
			for i in range(t.index_at(d), mini(t.index_at(d + EVERY), t.count() - 1), t.steps(4.0)):
				for side: float in [-1.0, 1.0]:
					for out: float in [0.7, 2.2, 4.1, 6.3, 9.4]:
						var q := t.points[i] + t.tangent(i).cross(Vector3.UP).normalized() * side * (t.edges_at(i, side).z + out)
						q.y = t.near.height_at(q.x, q.z)
						var ray := PhysicsRayQueryParameters3D.create(q + Vector3.UP * 0.3, q - Vector3.UP * 1.0, Breakables.GROUND)
						ray.hit_back_faces = false
						var hit: Dictionary = main.car.get_world_3d().direct_space_state.intersect_ray(ray)
						rays += 1
						# Something paved may lie on the ground, but nothing under it.
						var low := 1.0 if hit.is_empty() else q.y - (hit["position"] as Vector3).y
						most_off = maxf(most_off, low)
						# On the 2 m grid farther out a height is taken from between four points, but a car stands on
						# one of two triangles: a twisted cell makes up to a quarter of its twist of difference.
						var fine := t.near.is_fine(int((q.z - t.near.z) / t.near.res), int((q.x - t.near.x) / t.near.res))
						on_grid += 0 if fine else 1
						var most := 0.06 if fine else 0.15
						off += 1 if low > most else 0
						if low > most and off <= 5:
							print("    %.0f m, %.1f m out on the %s: %.2f m too low, at %s" % [i * t.spacing, out, "right" if side > 0.0 else "left", low, q])
		while next < hairpins.size() and hairpins[next].y * t.spacing < d + EVERY:
			await get_tree().physics_frame
			var saved := _way_through(t, hairpins[next])
			if saved > 0.0:
				cuts[int(hairpins[next].x * t.spacing)] = saved
			next += 1
		w.streamer._process(0.0)
		d += EVERY
	_check("ground always drawn", bad == 0 and both == 0, "%d looks at pieces, %d of them with two meshes; none shown %d times%s, both %d times" % [looks, pairs, bad, (" (last at %s)" % where) if where != "" else "", both])

	if t.near.fine_cols > 0:
		_check("near terrain and finer ground fit together", holes == 0, "%d cells in neither or in both" % holes)
	if t.stacked:
		_check("cars stand on the ground that is seen", off == 0, "%d places tried, %d of them on the 2 m grid, %d too low, %.2f m at most" % [rays, on_grid, off, most_off])
		var close := _teeth(t, [0.3, 0.6, 1.2, 1.8], 0.5, 2)
		var wide := _teeth(t, [2.5, 3.5, 4.5, 5.5], 0.8, 3)
		_check("no teeth beside the road", close.is_empty() and wide.is_empty(), "%d m walked on both sides; within 2 m of the verge %d%s, out to 5.5 m %d%s" % [int(t.count() * t.spacing),
				close.size(), " (%s)" % ", ".join(close.slice(0, 8)) if not close.is_empty() else "", wide.size(), " (%s)" % ", ".join(wide.slice(0, 8)) if not wide.is_empty() else ""])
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
		var over := 0
		var tubes: Array = (t.info.get("tunnels", []) as Array).filter(func(q: Dictionary) -> bool: return q.has("from") and q.get("ours", true))
		for p in w.scatter.trunks:
			var i := t.nearest_index(p)
			if tubes.any(func(q: Dictionary) -> bool: return i >= int(q["from"]) and i <= int(q["to"]) and p.y > t.points[i].y + float(q["height"])):
				over += 1           # on the hill above a tunnel
				continue
			var gap := Vector2(p.x - t.points[i].x, p.z - t.points[i].z).length() - t.width_at(i) * 0.5
			least = minf(least, gap)
			on += 1 if gap < 0.8 else 0
		_check("trees keep off the road", on == 0, "%d trunks looked at, the nearest %.1f m from the asphalt, %d more above a tunnel" % [w.scatter.trunks.size() - over, least, over])
	if w.forest != null:
		_feet(w)
	if t.scenery("hairpin_stones", false):
		_check("no way across the inside of a hairpin", cuts.is_empty(), "%d hairpins, a way through %d of them" % [hairpins.size(), cuts.size()])
	for line in _lines:
		print("    ", line)
	print("TERRAIN TEST %s" % ("PASSED" if _failures == 0 else "FAILED: %d" % _failures))
	get_tree().quit(0 if _failures == 0 else 1)


## Cells of a piece of near terrain that are drawn both there and in a finer block, or in neither.
func _uncovered(w: TrackWorld, body: Node3D) -> int:
	if _seen.has(body.get_instance_id()):
		return 0
	_seen[body.get_instance_id()] = true
	var r := w.track.near
	var row0 := roundi((body.position.z - r.z) / r.res)
	var col0 := roundi((body.position.x - r.x) / r.res)
	var drawn := {}
	for c in body.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is ArrayMesh and (c as MeshInstance3D).visibility_range_begin <= 0.0:
			var mesh := (c as MeshInstance3D).mesh as ArrayMesh
			if mesh.get_surface_count() == 0:
				continue
			var arrays := mesh.surface_get_arrays(0)
			var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var ix: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for k in range(0, ix.size(), 3):
				var m := (at[ix[k]] + at[ix[k + 1]] + at[ix[k + 2]]) / 3.0
				# A hem hangs straight down: all its points lie in one line.
				var a := at[ix[k + 1]] - at[ix[k]]
				var b := at[ix[k + 2]] - at[ix[k]]
				if absf(a.x * b.z - a.z * b.x) > 0.1:
					drawn[Vector2i(floori(m.x / r.res), floori(m.z / r.res))] = true
	var wrong := 0
	for row in r.chunk_cells:
		for col in r.chunk_cells:
			wrong += 1 if drawn.has(Vector2i(col, row)) == r.is_fine(row0 + row, col0 + col) else 0
	return wrong


## Where the ground beside the road rises and falls again within two metres, several times in a row: what a
## grid does that is too coarse for the edge of a wall or a cutting. `outs` are metres beyond the verge.
func _teeth(t: TrackData, outs: Array, high: float, in_a_row: int) -> PackedStringArray:
	var found := PackedStringArray()
	var step := t.steps(1.0)
	for side: float in [-1.0, 1.0]:
		for out: float in outs:
			var peaks: Array[float] = []
			for i in range(3 * step, t.count() - 3 * step, step):
				if t.is_bridge(i):
					continue
				var e := t.edges_at(i, side).y + out
				var h: Array[float] = []
				for q in range(-2, 3):
					var p := t.points[i + q * step] + t.tangent(i + q * step).cross(Vector3.UP).normalized() * side * e
					h.append(t.near.height_at(p.x, p.z))
				if h[2] - maxf(minf(h[0], h[1]), minf(h[3], h[4])) < high:
					continue
				if peaks.is_empty() or i * t.spacing - peaks[-1] > 2.5:
					peaks.append(i * t.spacing)
					if peaks.size() >= in_a_row and peaks[-1] - peaks[-in_a_row] <= 7.0 * (in_a_row - 1):
						found.append("%d %s" % [int(peaks[-1]), "left" if side < 0.0 else "right"])
	return found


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
	# Some that carry a number are wider than what counts as a hairpin here: those too.
	if main != null and main.track_world.places != null:
		for board: Array in main.track_world.places.info.get("hairpins", []):
			var at := t.index_at(board[1])
			if not out.any(func(h: Vector2i) -> bool: return h.x - t.steps(25.0) < at and h.y + t.steps(25.0) > at):
				out.append(Vector2i(maxi(at - t.steps(25.0), 0), mini(at + t.steps(25.0), t.count() - 1)))
		out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x)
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
