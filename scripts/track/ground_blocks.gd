class_name GroundBlocks
extends Node3D
## The ground beside the road of a track that ships it every half metre (ground.bin, written by
## tools/trackbuilder/build_ground.py): blocks of 16 m, laid into holes in the near terrain. The graphics card
## reads their heights from a texture, so they cost nothing to load while driving; what a car stands on is
## made from the same numbers.

const TILE := 4                 # blocks along the side of a batch
# Points between two that are drawn, metres to which that is, metres its edges hang down over the cracks.
const LEVELS := [[1, 95.0, 0.7], [2, 300.0, 2.5], [8, 1250.0, 6.0]]

var count := 0
var block := 32                 # quads along the side of a block
var step := 0.5                 # metres between points
var full_to: float = LEVELS[0][1]   # metres to which every point is drawn
var levels: Array = LEVELS
var melts := PackedVector2Array()   # for each version but the last: metres over which its points sink into the shape of the next one, so that nobody sees it take over
var _raster: TerrainRaster
var _looks := PackedByteArray() # slope east, slope south, how far a point goes down in the coarsest version
var _tiles := {}                # Vector2i -> Array of [index, x, z]


static func open(track: TrackData) -> GroundBlocks:
	var where: Dictionary = track.info.get("ground", {})
	if where.is_empty():
		return null
	var path := Data.resolve(track.folder.path_join(String(where["file"])))
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "GRND" or f.get_32() != 1:
		push_error("GroundBlocks: cannot read %s" % path)
		return null
	var g := GroundBlocks.new()
	g.name = "GroundBlocks"
	g._raster = track.near
	g.count = f.get_32()
	g.block = f.get_32()
	g.step = f.get_float()
	var points := (g.block + 1) * (g.block + 1)
	var ids := f.get_buffer(f.get_32()).decompress(g.count * 4, FileAccess.COMPRESSION_DEFLATE)
	var heights := f.get_buffer(f.get_32()).decompress(g.count * points * 4, FileAccess.COMPRESSION_DEFLATE)
	g._looks = f.get_buffer(f.get_32()).decompress(g.count * points * 4, FileAccess.COMPRESSION_DEFLATE)
	if heights.size() != g.count * points * 4 or g._looks.size() != heights.size():
		push_error("GroundBlocks: %s is damaged" % path)
		g.free()
		return null
	var r := track.near
	r.fine_cells = int(round(g.block * g.step / r.res))
	r.fine_side = g.block + 1
	r.fine_step = g.step
	r.fine_cols = (r.cols - 1) / r.fine_cells
	r.fine_index.resize(r.fine_cols * ((r.rows - 1) / r.fine_cells))
	r.fine_index.fill(-1)
	r.fine = heights.to_float32_array()
	for k in g.count:
		var bz := ids.decode_u16(k * 4)
		var bx := ids.decode_u16(k * 4 + 2)
		r.fine_index[bz * r.fine_cols + bx] = k
		var tile := Vector2i(bx / TILE, bz / TILE)
		if not g._tiles.has(tile):
			g._tiles[tile] = []
		(g._tiles[tile] as Array).append([k, r.x + (bx + 0.5) * g.block * g.step, r.z + (bz + 0.5) * g.block * g.step])
	return g


## Puts all of them up. `material` gives the settings every terrain material has.
func show_with(material: ShaderMaterial) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var side := block + 1
	var heights := Image.create_from_data(side * side, count, false, Image.FORMAT_RF, _raster.fine.to_byte_array())
	material.set_shader_parameter("block_heights", ImageTexture.create_from_image(heights))
	material.set_shader_parameter("block_looks", ImageTexture.create_from_image(Image.create_from_data(side * side, count, false, Image.FORMAT_RGBA8, _looks)))
	material.set_shader_parameter("block_side", side)
	material.set_shader_parameter("block_step", step)
	if not melts.is_empty():
		for k in 3:
			material.set_shader_parameter("melt_%d" % k, melts[k])
	var meshes: Array[ArrayMesh] = []
	for level: Array in levels:
		meshes.append(_sheet(int(level[0]), float(level[2]), material))
	var reach := TILE * block * step
	for tile: Vector2i in _tiles:
		var own: Array = _tiles[tile]
		var middle := Vector3(_raster.x + (tile.x + 0.5) * reach, 0.0, _raster.z + (tile.y + 0.5) * reach)
		var lo := INF
		var hi := -INF
		for b: Array in own:
			for k in range(int(b[0]) * side * side, (int(b[0]) + 1) * side * side, 37):
				lo = minf(lo, _raster.fine[k])
				hi = maxf(hi, _raster.fine[k])
		middle.y = (lo + hi) * 0.5
		# All versions have the same box, so that one starts to show in the very frame the other stops.
		var box := AABB(Vector3(-reach * 0.5, lo - middle.y - 9.0, -reach * 0.5), Vector3(reach, hi - lo + 18.0, reach))
		var from := 0.0
		for v in levels.size():
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = meshes[v]
			mm.instance_count = own.size()
			for k in own.size():
				mm.set_instance_transform(k, Transform3D(Basis.IDENTITY, Vector3(own[k][1], 0.0, own[k][2]) - middle))
				mm.set_instance_custom_data(k, Color(own[k][0], 0, 0, 0))
			mm.custom_aabb = box
			var mi := MultiMeshInstance3D.new()
			mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mi.multimesh = mm
			mi.custom_aabb = box
			mi.position = middle
			mi.visibility_range_begin = from
			mi.visibility_range_end = full_to if v == 0 else float(levels[v][1])
			from = mi.visibility_range_end
			if v == levels.size() - 1:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
	_looks = PackedByteArray()


## A level square of `block` points a side, every `every`th of them, with a hem. UV: how far a point hangs.
func _sheet(every: int, hem: float, material: Material) -> ArrayMesh:
	var n := block / every + 1
	var verts := PackedVector3Array()
	var hang := PackedVector2Array()
	var normals := PackedVector3Array()
	var ix := PackedInt32Array()
	var half := block * step * 0.5
	for row in n:
		for col in n:
			verts.append(Vector3(col * every * step - half, 0, row * every * step - half))
			hang.append(Vector2(1.0 if every == 8 else 0.0, 0.0))
	for row in n - 1:
		for col in n - 1:
			var a := row * n + col
			# Cut from the north-east corner to the south-west one, as the physics engine cuts its height maps.
			ix.append_array([a, a + 1, a + n, a + 1, a + n + 1, a + n])
	for edge in 4:
		for j in n:
			verts.append(verts[TerrainStreamer.edge_point(edge, j, n)])
			hang.append(Vector2(1.0 if every == 8 else 0.0, hem))
		for j in n - 1:
			var a := TerrainStreamer.edge_point(edge, j, n)
			var b := TerrainStreamer.edge_point(edge, j + 1, n)
			var c := n * n + edge * n + j
			ix.append_array([a, b, c + 1, a, c + 1, c, a, c + 1, b, a, c, c + 1])
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var apart := PackedVector2Array()
	apart.resize(verts.size())
	apart.fill(Vector2(every, 0.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = hang
	if not melts.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = apart
	arrays[Mesh.ARRAY_INDEX] = ix
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh


## What cars drive on in a piece of near terrain: [middle, heights] for every batch in it, points without
## ground left out. Runs on a worker thread.
func solids(piece: Vector2i, cells: int, _at_once := false) -> Array:
	var out := []
	var across := cells / _raster.fine_cells / TILE
	var side := block + 1
	var none := PackedFloat32Array()
	none.resize(side)
	none.fill(NAN)
	for tz in range(piece.y * across, (piece.y + 1) * across):
		for tx in range(piece.x * across, (piece.x + 1) * across):
			if not _tiles.has(Vector2i(tx, tz)):
				continue
			var data := PackedFloat32Array()
			for row in TILE * block + 1:
				var bz := mini(row / block, TILE - 1)
				var in_row := row - bz * block
				for bx in TILE:
					var i := _raster.fine_index[(tz * TILE + bz) * _raster.fine_cols + tx * TILE + bx]
					var last := bx == TILE - 1
					if i < 0:
						# The edge of a block next to a gap is still ground.
						var part := none.slice(0, side if last else block)
						if bx > 0:
							var l := _raster.fine_index[(tz * TILE + bz) * _raster.fine_cols + tx * TILE + bx - 1]
							if l >= 0:
								part[0] = _raster.fine[l * side * side + in_row * side + block]
						data.append_array(part)
					else:
						var a := i * side * side + in_row * side
						data.append_array(_raster.fine.slice(a, a + (side if last else block)))
			# The same at the lower edge of a block above a gap.
			for bz in range(1, TILE):
				for bx in TILE:
					if _raster.fine_index[(tz * TILE + bz) * _raster.fine_cols + tx * TILE + bx] < 0:
						var above := _raster.fine_index[(tz * TILE + bz - 1) * _raster.fine_cols + tx * TILE + bx]
						if above >= 0:
							for k in side:
								data[bz * block * (TILE * block + 1) + bx * block + k] = _raster.fine[(above + 1) * side * side - side + k]
			var reach := TILE * block * step
			# In four parts, for a frame each.
			var whole := TILE * block + 1
			var half := TILE * block / 2
			for pz in 2:
				for px in 2:
					var part := PackedFloat32Array()
					for row in half + 1:
						var a := (pz * half + row) * whole + px * half
						part.append_array(data.slice(a, a + half + 1))
					out.append([Vector3(_raster.x + (tx + 0.25 + 0.5 * px) * reach, 0.0, _raster.z + (tz + 0.25 + 0.5 * pz) * reach), part])
	return out


func solid(made: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	body.collision_layer = 1 | Breakables.GROUND
	var shape := HeightMapShape3D.new()
	shape.map_width = TILE * block / 2 + 1
	shape.map_depth = TILE * block / 2 + 1
	shape.map_data = made[1]
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(step, 1.0, step)
	body.add_child(cs)
	body.position = made[0]
	return body
