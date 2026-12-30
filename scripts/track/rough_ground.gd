class_name RoughGround
extends GroundBlocks
## Ground with real bumps, gullies and small steps beside the road, for the stretch that a coast track names in its
## "close_look" block. The near terrain has a height every 4 m, which leaves its slopes smooth; here they are worked
## out every half metre when the track is loaded, and drawn, driven on and grown over like any finer ground.

const CELLS := 4                # of the near terrain along a block: 16 m
const REACH := 46.0             # metres from the middle of the road
const LANE := 0.6               # metres beyond the verge that stay as they are


static func make(track: TrackData, look: CloseLook) -> RoughGround:
	if look == null or not look.info.get("rough_ground", false):
		return null
	var g := RoughGround.new()
	g.name = "RoughGround"
	g.full_to = 60.0
	g._raster = track.near
	var kept := track.kept("rough", [track.info["terrain_near"]["file"]], [RoughGround, RoadBuilder, CloseLook], look.info)
	var known: Variant = TrackData.load_kept(kept)
	if not known is Array:
		known = _work_out(track, look)
		TrackData.keep(kept, known)
	g._take(track.near, known[0], known[1], known[2])
	return g


func _take(r: TerrainRaster, ids: PackedInt32Array, heights: PackedFloat32Array, looks: PackedByteArray) -> void:
	count = ids.size() / 2
	_looks = looks
	r.fine_cells = CELLS
	r.fine_side = block + 1
	r.fine_step = step
	r.fine_cols = (r.cols - 1) / CELLS
	r.fine_index.resize(r.fine_cols * ((r.rows - 1) / CELLS))
	r.fine_index.fill(-1)
	r.fine = heights
	for k in count:
		var b := Vector2i(ids[k * 2], ids[k * 2 + 1])
		r.fine_index[b.y * r.fine_cols + b.x] = k
		var tile := Vector2i(b.x / TILE, b.y / TILE)
		if not _tiles.has(tile):
			_tiles[tile] = []
		(_tiles[tile] as Array).append([k, r.x + (b.x + 0.5) * block * step, r.z + (b.y + 0.5) * block * step])


static func _work_out(track: TrackData, look: CloseLook) -> Array:
	var r := track.near
	var side := CELLS * r.res
	var found := {}
	for i in range(track.index_at(look.from), track.index_at(look.to) + 1, track.steps(4.0)):
		var p := track.points[i]
		var c := Vector2i(floori((p.x - r.x) / side), floori((p.z - r.z) / side))
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var b := c + Vector2i(dx, dz)
				var at := Vector2(r.x + (b.x + 0.5) * side, r.z + (b.y + 0.5) * side)
				if at.distance_to(Vector2(p.x, p.z)) < REACH + side * 0.75:
					found[b] = mini(int(found.get(b, i)), i)
	var blocks: Array = found.keys()
	var ids := PackedInt32Array()
	for b: Vector2i in blocks:
		ids.append_array([b.x, b.y])
	var made: Array = []
	made.resize(blocks.size())
	var job := WorkerThreadPool.add_group_task(func(k: int) -> void: made[k] = _block(track, look, blocks[k]), blocks.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(job)
	var heights := PackedFloat32Array()
	var looks := PackedByteArray()
	for one: Array in made:
		heights.append_array(one[0])
		looks.append_array(one[1])
	return [ids, heights, looks]


static func _cubic(a: float, b: float, c: float, d: float, t: float) -> float:
	return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))


static func _block(track: TrackData, look: CloseLook, b: Vector2i) -> Array:
	var r := track.near
	var n := 33
	var wide := n + 2                                      # one more all round, for the slopes
	var x0 := r.x + b.x * 16.0
	var z0 := r.z + b.y * 16.0
	var h := PackedFloat32Array()
	h.resize(wide * wide)
	var bare := PackedFloat32Array()
	bare.resize(wide * wide)
	# The nearest point of the road, found once for the middle and followed from there.
	var near := 0
	var least := INF
	for i in range(track.index_at(look.from - 80.0), track.index_at(look.to + 80.0)):
		var d := Vector2(track.points[i].x - x0 - 8.0, track.points[i].z - z0 - 8.0).length_squared()
		if d < least:
			least = d
			near = i
	for row in wide:
		for col in wide:
			var x := x0 + (col - 1) * 0.5
			var z := z0 + (row - 1) * 0.5
			var i := near
			for turn in 2:
				var t := track.tangent(i)
				i = clampi(i + roundi(((x - track.points[i].x) * t.x + (z - track.points[i].z) * t.z) / track.spacing), 0, track.count() - 1)
			var p := track.points[i]
			var t := track.tangent(i)
			var along := i * track.spacing + (x - p.x) * t.x + (z - p.z) * t.z
			var off := Vector2(x - p.x, z - p.z).length()
			var clear := track.width_at(i) * 0.5 + track.shoulder + track.verge + LANE
			var on := smoothstep(clear, clear + 2.5, off) * (1.0 - smoothstep(REACH - 12.0, REACH - 1.0, off))
			on *= smoothstep(look.from, look.from + 25.0, along) * (1.0 - smoothstep(look.to - 25.0, look.to, along))
			if track.is_bridge(i):
				on = 0.0
			var fc := (x - r.x) / r.res
			var fr := (z - r.z) / r.res
			var c0 := floori(fc)
			var r0 := floori(fr)
			var u := fc - c0
			var v := fr - r0
			var y := lerpf(lerpf(r.h(r0, c0), r.h(r0, c0 + 1), u), lerpf(r.h(r0 + 1, c0), r.h(r0 + 1, c0 + 1), u), v)
			var k := row * wide + col
			if on > 0.0:
				var rows := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
				for q in 4:
					rows[q] = _cubic(r.h(r0 + q - 1, c0 - 1), r.h(r0 + q - 1, c0), r.h(r0 + q - 1, c0 + 1), r.h(r0 + q - 1, c0 + 2), u)
				var smooth := _cubic(rows[0], rows[1], rows[2], rows[3], v)
				var gx := (r.h(r0, c0 + 2) - r.h(r0, c0 - 1)) / (3.0 * r.res)
				var gz := (r.h(r0 + 2, c0) - r.h(r0 - 1, c0)) / (3.0 * r.res)
				var steep := smoothstep(0.12, 0.55, sqrt(gx * gx + gz * gz))
				var side := 1.0 if (x - p.x) * -t.z + (z - p.z) * t.x > 0.0 else 0.0
				var further := smoothstep(clear, clear + 11.0, off)
				# Clods and hummocks, larger away from the road.
				var bumps := (OpenLand.fbm2(x * 0.19, z * 0.19) - 0.5) * lerpf(0.50, 1.5, further)
				bumps += (OpenLand.noise(x * 0.62 + 40.0, z * 0.62) - 0.5) * lerpf(0.24, 0.42, further)
				bumps += (OpenLand.noise(x * 1.7, z * 1.7 + 9.0) - 0.5) * 0.10
				# Gullies run down the slope, so across the road; they wander and split a little on the way.
				var line := along + (OpenLand.noise(off * 0.16, side * 7.0) - 0.5) * 5.0
				var big := 1.0 - absf(2.0 * OpenLand.noise(line * 0.085, side * 31.0 + 3.5) - 1.0)
				var small := 1.0 - absf(2.0 * OpenLand.noise(line * 0.31 + (OpenLand.noise(off * 0.4, line * 0.1) - 0.5) * 0.8, side * 17.0 + 8.5) - 1.0)
				var gully := smoothstep(0.66, 0.98, big)
				var rill := smoothstep(0.70, 1.0, small)
				var cut := steep * (gully * lerpf(0.5, 1.7, further) + rill * lerpf(0.20, 0.45, further))
				# Small steps where the slope has slipped.
				var steps := smooth * 0.75 + OpenLand.noise(x * 0.12, z * 0.12 + 70.0) * 2.2
				var part := steps - floorf(steps)
				var slip := steep * (smoothstep(0.30, 0.70, part) - part) * 0.55
				y += ((smooth - y) + bumps - cut + slip) * on
				bare[k] = on * clampf(steep * (gully * 0.95 + rill * 0.65 + smoothstep(0.35, 0.5, part) * (1.0 - smoothstep(0.5, 0.75, part)) * 0.7) + smoothstep(0.16, 0.30, -bumps) * 0.45, 0.0, 1.0)
			h[k] = y
	var heights := PackedFloat32Array()
	var looks := PackedByteArray()
	heights.resize(n * n)
	looks.resize(n * n * 4)
	for row in n:
		for col in n:
			var k := (row + 1) * wide + col + 1
			var up := Vector3(h[k - 1] - h[k + 1], 1.0, h[k - wide] - h[k + wide]).normalized()
			var o := row * n + col
			heights[o] = h[k]
			looks[o * 4] = roundi(up.x * 127.0 + 128.0)
			looks[o * 4 + 1] = roundi(up.z * 127.0 + 128.0)
			looks[o * 4 + 3] = roundi(bare[k] * 255.0)
	return [heights, looks]
