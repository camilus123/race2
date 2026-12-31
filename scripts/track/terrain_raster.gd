class_name TerrainRaster
extends RefCounted
## A grid of 16-bit heights (.r16, little endian, row 0 = north = smallest Z).
## Sample (row, col) sits at world (x + col * res, z + row * res).

var bytes: PackedByteArray
var rows := 0
var cols := 0
var res := 4.0
var x := 0.0
var z := 0.0
var offset := -20.0
var scale := 0.02
var chunk_cells := 64

# Beside the road some tracks have the ground much finer, in blocks (see GroundBlocks).
var fine := PackedFloat32Array()        # heights, block after block
var fine_index := PackedInt32Array()    # which block lies where, -1 = none
var fine_cols := 0                      # blocks from west to east
var fine_cells := 8                     # cells of this grid along a block
var fine_side := 33                     # points along a block, both edges counted
var fine_step := 0.5


static func load_raster(folder: String, meta: Dictionary) -> TerrainRaster:
	var r := TerrainRaster.new()
	r.rows = int(meta["rows"])
	r.cols = int(meta["cols"])
	r.res = float(meta["res"])
	r.x = float(meta["x"])
	r.z = float(meta["z"])
	r.offset = float(meta["height_offset"])
	r.scale = float(meta["height_scale"])
	r.chunk_cells = int(meta.get("chunk_cells", 64))
	r.bytes = FileAccess.get_file_as_bytes(Data.resolve(folder.path_join(String(meta["file"]))))
	if r.bytes.size() != r.rows * r.cols * 2:
		push_error("TerrainRaster: %s has the wrong size" % meta["file"])
	return r


func h(row: int, col: int) -> float:
	row = clampi(row, 0, rows - 1)
	col = clampi(col, 0, cols - 1)
	return bytes.decode_u16((row * cols + col) * 2) * scale + offset


func height_at(wx: float, wz: float) -> float:
	var fc := clampf((wx - x) / res, 0.0, cols - 1.001)
	var fr := clampf((wz - z) / res, 0.0, rows - 1.001)
	var c := int(fc)
	var r := int(fr)
	if fine_cols > 0:
		var b := fine_index[r / fine_cells * fine_cols + c / fine_cells]
		if b >= 0:
			fc = (fc - c / fine_cells * fine_cells) * res / fine_step
			fr = (fr - r / fine_cells * fine_cells) * res / fine_step
			c = mini(int(fc), fine_side - 2)
			r = mini(int(fr), fine_side - 2)
			var k := b * fine_side * fine_side + r * fine_side + c
			# On the very triangle that is drawn and driven on.
			var u := fc - c
			var v := fr - r
			var east := fine[k + 1]
			var south := fine[k + fine_side]
			if u + v <= 1.0:
				return fine[k] + (east - fine[k]) * u + (south - fine[k]) * v
			var far := fine[k + fine_side + 1]
			return far + (south - far) * (1.0 - u) + (east - far) * (1.0 - v)
	var tc := fc - c
	var tr := fr - r
	return lerpf(lerpf(h(r, c), h(r, c + 1), tc), lerpf(h(r + 1, c), h(r + 1, c + 1), tc), tr)


## The same without the finer blocks: the plain ground between the samples.
func plain_at(wx: float, wz: float) -> float:
	var fc := clampf((wx - x) / res, 0.0, cols - 1.001)
	var fr := clampf((wz - z) / res, 0.0, rows - 1.001)
	var c := int(fc)
	var r := int(fr)
	return lerpf(lerpf(h(r, c), h(r, c + 1), fc - c), lerpf(h(r + 1, c), h(r + 1, c + 1), fc - c), fr - r)


## Whether the ground of a cell comes from a block.
func is_fine(row: int, col: int) -> bool:
	if fine_cols == 0 or row < 0 or col < 0 or row >= rows - 1 or col >= cols - 1:
		return false
	return fine_index[row / fine_cells * fine_cols + col / fine_cells] >= 0


## Lower one sample to at most `y` (used to tuck the ground under the road's edges).
func lower_to(row: int, col: int, y: float) -> void:
	if row < 0 or col < 0 or row >= rows or col >= cols:
		return
	var k := (row * cols + col) * 2
	var v := clampi(int(floor((y - offset) / scale)), 0, 65535)
	if v < bytes.decode_u16(k):
		bytes.encode_u16(k, v)