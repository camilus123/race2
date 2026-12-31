class_name RoughGround
extends GroundBlocks
## Ground with real bumps, gullies and small steps beside the road, where a coast track asks for it in its
## "close_look" block. The near terrain has a height every 4 m, which leaves its slopes smooth; here they are worked
## out every half metre when the track is loaded, and drawn, driven on and grown over like any finer ground.

const CELLS := 4                # of the near terrain along a block: 16 m
const REACH := 42.0             # metres from the middle of the road
const LANE := 0.6               # metres beyond the verge that stay as they are


static var current: RoughGround


## Working it all out takes minutes, so the game ships the result: "rough_ground" names the file. --bake-rough writes it
## anew, which has to be done whenever the terrain, the road, the houses or anything in here changes.
static func make(track: TrackData, look: CloseLook) -> RoughGround:
	current = null
	if look == null or not look.info.get("rough_ground", false):
		return null
	var g := RoughGround.new()
	g.name = "RoughGround"
	# Each version is seen up to that far from the middle of its batch, whose corners are up to 50 m nearer. By then its
	# points have long sunk into the shape of the next one.
	g.full_to = 150.0
	g.levels = [[1, 150.0, 0.7], [2, 260.0, 2.0], [4, 460.0, 3.0], [8, 1250.0, 6.0]]
	g.melts = PackedVector2Array([Vector2(45.0, 95.0), Vector2(120.0, 205.0), Vector2(240.0, 400.0)])
	g._raster = track.near
	var known := [] if baking() else _read(_path(track, look))
	if known.is_empty():
		known = _work_out(track, look)
		current = g
	g._take(track.near, known[0], known[1], known[2])
	return g


static func baking() -> bool:
	return OS.get_cmdline_user_args().has("--bake-rough")


static func _path(track: TrackData, look: CloseLook) -> String:
	return Data.resolve(track.folder.path_join(String(look.info["rough_ground"])))


static func _read(path: String) -> Array:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "RUFF" or f.get_32() != 1:
		push_error("RoughGround: cannot read %s, so it is worked out now" % path)
		return []
	var n := f.get_32()
	var ids := f.get_buffer(f.get_32()).decompress(n * 8, FileAccess.COMPRESSION_ZSTD)
	var heights := f.get_buffer(f.get_32()).decompress(n * 33 * 33 * 4, FileAccess.COMPRESSION_ZSTD)
	var looks := f.get_buffer(f.get_32()).decompress(n * 33 * 33 * 4, FileAccess.COMPRESSION_ZSTD)
	if ids.size() != n * 8 or heights.size() != n * 33 * 33 * 4 or looks.size() != heights.size():
		push_error("RoughGround: %s is damaged" % path)
		return []
	return [ids.to_int32_array(), heights.to_float32_array(), looks]


## What is there now, with the level places under the houses. Before the ground is put up.
func bake(track: TrackData, look: CloseLook) -> void:
	var ids := PackedInt32Array()
	ids.resize(count * 2)
	for k in _raster.fine_index.size():
		if _raster.fine_index[k] >= 0:
			ids[_raster.fine_index[k] * 2] = k % _raster.fine_cols
			ids[_raster.fine_index[k] * 2 + 1] = k / _raster.fine_cols
	for k in _raster.fine.size():
		_raster.fine[k] = roundf(_raster.fine[k] * 64.0) / 64.0            # rounded, so that the file is a third smaller
	for k in _looks.size():
		_looks[k] = mini((_looks[k] + 2) / 4 * 4, 255)
	var f := FileAccess.open(ProjectSettings.globalize_path(_path(track, look)), FileAccess.WRITE)
	f.store_buffer("RUFF".to_ascii_buffer())
	f.store_32(1)
	f.store_32(count)
	for part: PackedByteArray in [ids.to_byte_array(), _raster.fine.to_byte_array(), _looks]:
		var small := part.compress(FileAccess.COMPRESSION_ZSTD)
		f.store_32(small.size())
		f.store_buffer(small)
	print("BAKED %d blocks, %.1f MB" % [count, f.get_position() / 1e6])
	f.close()


## Takes the bumps out again round a place that something stands on. Has to come before the ground is put up.
static func settle(at: Vector2, radius: float) -> void:
	if current == null:
		return
	var r := current._raster
	var side := CELLS * r.res
	var n := r.fine_side
	var out := radius + 4.0
	var touched: Array[Vector3i] = []
	for bz in range(floori((at.y - out - r.z) / side), floori((at.y + out - r.z) / side) + 1):
		for bx in range(floori((at.x - out - r.x) / side), floori((at.x + out - r.x) / side) + 1):
			var k := r.fine_index[bz * r.fine_cols + bx]
			if k < 0:
				continue
			touched.append(Vector3i(bx, bz, k))
			for row in n:
				for col in n:
					var x := r.x + bx * side + col * r.fine_step
					var z := r.z + bz * side + row * r.fine_step
					var far := at.distance_to(Vector2(x, z))
					if far < out:
						var o := k * n * n + row * n + col
						var rough := smoothstep(radius, out, far)
						r.fine[o] = lerpf(r.plain_at(x, z), r.fine[o], rough)
						current._looks[o * 4 + 3] = roundi(current._looks[o * 4 + 3] * rough)
	for t in touched:
		for row in n:
			for col in n:
				var x := r.x + t.x * side + col * r.fine_step
				var z := r.z + t.y * side + row * r.fine_step
				if at.distance_to(Vector2(x, z)) > out + 1.0:
					continue
				var up := Vector3(r.height_at(x - 0.5, z) - r.height_at(x + 0.5, z), 1.0, r.height_at(x, z - 0.5) - r.height_at(x, z + 0.5)).normalized()
				var o := (t.z * n * n + row * n + col) * 4
				current._looks[o] = roundi(up.x * 127.0 + 128.0)
				current._looks[o + 1] = roundi(up.z * 127.0 + 128.0)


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
	var found := {}                                        # block -> its nearest point on each leg of the road: [point, how far, the last one looked at]
	# Metres from the nearest bridge or end, up to which the ground stays as it is and then turns rough.
	var free := PackedFloat32Array()
	free.resize(track.count())
	for i in track.count():
		var d := i * track.spacing
		free[i] = minf(d - look.from, look.to - d)
		for b: Array in track.bridges:
			free[i] = minf(free[i], maxf(float(b[0]) - d, d - float(b[1])))
	for i in range(track.index_at(look.from), track.index_at(look.to) + 1, track.steps(4.0)):
		var p := track.points[i]
		var c := Vector2i(floori((p.x - r.x) / side), floori((p.z - r.z) / side))
		for dz in range(-4, 5):
			for dx in range(-4, 5):
				var b := c + Vector2i(dx, dz)
				var at := Vector2(r.x + (b.x + 0.5) * side, r.z + (b.y + 0.5) * side)
				var far := at.distance_to(Vector2(p.x, p.z))
				if far > REACH + side * 0.75:
					continue
				if not found.has(b):
					found[b] = []
				var legs: Array = found[b]
				if legs.is_empty() or (i - int(legs[-1][2])) * track.spacing > 60.0:
					legs.append([i, far, i])
				elif far < float(legs[-1][1]):
					legs[-1][0] = i
					legs[-1][1] = far
				legs[-1][2] = i
	var blocks: Array = found.keys()
	var ids := PackedInt32Array()
	for b: Vector2i in blocks:
		ids.append_array([b.x, b.y])
	var made: Array = []
	made.resize(blocks.size())
	var job := WorkerThreadPool.add_group_task(func(k: int) -> void: made[k] = _block(track, free, blocks[k], found[blocks[k]]), blocks.size(), -1, true)
	WorkerThreadPool.wait_for_group_task_completion(job)
	var heights := PackedFloat32Array()
	var looks := PackedByteArray()
	for one: Array in made:
		heights.append_array(one[0])
		looks.append_array(one[1])
	return [ids, heights, looks]


static func _cubic(a: float, b: float, c: float, d: float, t: float) -> float:
	return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))


static func _block(track: TrackData, free: PackedFloat32Array, b: Vector2i, legs: Array) -> Array:
	var r := track.near
	var n := 33
	var wide := n + 2                                      # one more all round, for the slopes
	var x0 := r.x + b.x * 16.0
	var z0 := r.z + b.y * 16.0
	var h := PackedFloat32Array()
	h.resize(wide * wide)
	var bare := PackedFloat32Array()
	bare.resize(wide * wide)
	var sea := float(track.info.get("sea_level", 0.0))
	for row in wide:
		for col in wide:
			var x := x0 + (col - 1) * 0.5
			var z := z0 + (row - 1) * 0.5
			# The nearest point of the road, followed from the one that is nearest to the middle of the block.
			var i := 0
			var least := INF
			var second := INF
			for leg: Array in legs:
				var j: int = leg[0]
				for turn in 2:
					var t := track.tangent(j)
					j = clampi(j + roundi(((x - track.points[j].x) * t.x + (z - track.points[j].z) * t.z) / track.spacing), 0, track.count() - 1)
				var far := Vector2(x - track.points[j].x, z - track.points[j].z).length()
				if far < least:
					second = least
					least = far
					i = j
				else:
					second = minf(second, far)
			var p := track.points[i]
			var t := track.tangent(i)
			var along := i * track.spacing + (x - p.x) * t.x + (z - p.z) * t.z
			var off := least
			var clear := track.width_at(i) * 0.5 + track.shoulder + track.verge + LANE
			var on := smoothstep(clear, clear + 2.5, off) * (1.0 - smoothstep(REACH - 12.0, REACH - 1.0, off))
			on *= smoothstep(0.0, 25.0, free[i]) * smoothstep(0.0, 10.0, second - least)       # none halfway to another leg either
			var fc := (x - r.x) / r.res
			var fr := (z - r.z) / r.res
			var c0 := floori(fc)
			var r0 := floori(fr)
			var u := fc - c0
			var v := fr - r0
			var y := lerpf(lerpf(r.h(r0, c0), r.h(r0, c0 + 1), u), lerpf(r.h(r0 + 1, c0), r.h(r0 + 1, c0 + 1), u), v)
			var k := row * wide + col
			on *= smoothstep(2.0, 7.0, y - sea)                      # the beach is smooth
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
