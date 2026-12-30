class_name TrackData
extends RefCounted
## One track = one folder under data/tracks/<id>/ written by tools/trackbuilder.

var id := ""
var display_name := ""
var folder := ""
var info: Dictionary = {}

var points := PackedVector3Array()
var bank := PackedFloat32Array()        # radians, + = left turn (left edge lower)
var curvature := PackedFloat32Array()   # 1/m, unsigned
var spacing := 2.0
var road_width := 9.0
var start_dist := 0.0
var finish_dist := 0.0
var length := 0.0
var checkpoints: Array = []
var bridges: Array = []
var near: TerrainRaster
var far: TerrainRaster

# The road's shape beside the lanes. A track names what differs under "edges".
var shoulder := 3.0             # gravel beside the lanes, almost level
var shoulder_drop := 0.10
var verge := 4.0                # gentle ramp down into the terrain so there is never a lip
var verge_drop := 1.1
var skirt := 1.2                # hidden strip below the verge edge so no gap can open under it
var skirt_drop := 1.0
var widths := PackedFloat32Array()       # of the road at each point; empty = road_width everywhere
var room := [PackedFloat32Array(), PackedFloat32Array()]    # how far the ground to the left and right belongs to a point; empty = no limit
var walled := [PackedByteArray(), PackedByteArray()]        # 1 where a wall holds the road up on the left and right, see Walls.plan
var joined := [PackedByteArray(), PackedByteArray()]        # 1 where a car park opens onto the road on the left and right, see Places
var stacked := false            # legs of the road lie above each other: a place is told by its height too
var surfaces: Array = []        # [name, from, to] in metres, where the road is not asphalt

const CELL := 16.0              # metres, of the grid that finds a place on a stacked road
var _cells := {}                # Vector2i -> PackedInt32Array of points


static func load_track(track_id: String) -> TrackData:
	var t := TrackData.new()
	t.id = track_id
	t.folder = "tracks/%s" % track_id
	t.info = Data.load_json(t.folder.path_join("track.json"))
	if t.info.is_empty():
		return null
	t.display_name = t.info.get("name", track_id)
	t.road_width = t.info.get("road_width", 9.0)
	t.start_dist = t.info.get("start_dist", 0.0)
	t.finish_dist = t.info.get("finish_dist", 0.0)
	t.length = t.info.get("length_m", t.finish_dist - t.start_dist)
	t.checkpoints = t.info.get("checkpoints", [])
	t.bridges = t.info.get("bridges", [])

	var c := Data.load_json(t.folder.path_join(String(t.info.get("centerline", "centerline.json"))))
	for part: String in ["x", "y", "z", "bank_deg"]:
		if not c.has(part):
			push_error("Track '%s': its centreline has no '%s'" % [track_id, part])
			return null
	if not t.info.has("terrain_near") or not t.info.has("terrain_far"):
		push_error("Track '%s': track.json names no terrain" % track_id)
		return null
	t.spacing = c.get("spacing", 2.0)
	var xs: Array = c["x"]
	var ys: Array = c["y"]
	var zs: Array = c["z"]
	var bs: Array = c["bank_deg"]
	var n := xs.size()
	t.points.resize(n)
	t.bank.resize(n)
	t.curvature.resize(n)
	for i in n:
		t.points[i] = Vector3(xs[i], ys[i], zs[i])
		t.bank[i] = deg_to_rad(bs[i])
	for i in n:
		var a := t.points[maxi(i - 4, 0)]
		var b := t.points[i]
		var d := t.points[mini(i + 4, n - 1)]
		var v1 := Vector2(b.x - a.x, b.z - a.z)
		var v2 := Vector2(d.x - b.x, d.z - b.z)
		var seg := maxf((v1.length() + v2.length()) * 0.5, 0.01)
		t.curvature[i] = absf(v1.angle_to(v2)) / seg

	var e: Dictionary = t.info.get("edges", {})
	t.shoulder = e.get("shoulder", t.shoulder)
	t.shoulder_drop = e.get("shoulder_drop", t.shoulder_drop)
	t.verge = e.get("verge", t.verge)
	t.verge_drop = e.get("verge_drop", t.verge_drop)
	t.skirt = e.get("skirt", t.skirt)
	t.skirt_drop = e.get("skirt_drop", t.skirt_drop)
	t.surfaces = t.info.get("surfaces", [])
	t.widths = PackedFloat32Array(c.get("width", []))
	t.room = [PackedFloat32Array(c.get("room_left", [])), PackedFloat32Array(c.get("room_right", []))]
	t.stacked = t.info.get("stacked", false)
	if t.stacked:
		for i in n:
			var key := Vector2i((Vector2(t.points[i].x, t.points[i].z) / CELL).floor())
			if not t._cells.has(key):
				t._cells[key] = PackedInt32Array()
			t._cells[key].append(i)

	t.near = TerrainRaster.load_raster(t.folder, t.info["terrain_near"])
	t.far = TerrainRaster.load_raster(t.folder, t.info["terrain_far"])
	return t


func count() -> int:
	return points.size()


func index_at(dist: float) -> int:
	return clampi(roundi(dist / spacing), 0, points.size() - 1)


func tangent(i: int) -> Vector3:
	var a := points[maxi(i - 1, 0)]
	var b := points[mini(i + 1, points.size() - 1)]
	return (b - a).normalized()


## Centreline points in so many metres, at least one.
func steps(metres: float) -> int:
	return maxi(roundi(metres / spacing), 1)


func width_at(i: int) -> float:
	return road_width if widths.is_empty() else widths[i]


## Metres from the centreline to the outer edges of the shoulder, the verge and the skirt on one side
## (-1 left, 1 right). On the inside of a hairpin, and between two legs, they stop where the ground
## belongs to another part of the road.
func edges_at(i: int, side: float) -> Vector3:
	var hw := width_at(i) * 0.5
	var out := Vector3(hw + shoulder, hw + shoulder + verge, hw + shoulder + verge + skirt)
	var limit: PackedFloat32Array = room[0 if side < 0.0 else 1]
	if not limit.is_empty():
		var most := limit[i]
		out = Vector3(minf(out.x, most - 0.35), minf(out.y, most - 0.15), minf(out.z, most - 0.05))
	var walls: PackedByteArray = walled[0 if side < 0.0 else 1]
	if not walls.is_empty() and walls[i] == 1:
		out.z = out.y + 0.02        # nothing hangs over the wall
	return out


## Whether a car park opens onto the road there.
func joins(i: int, side: float) -> bool:
	var open: PackedByteArray = joined[0 if side < 0.0 else 1]
	return not open.is_empty() and open[i] == 1


## What the scenery block of the track says about a thing, or `fallback` where it says nothing.
func scenery(what: String, fallback: Variant) -> Variant:
	return (info.get("scenery", {}) as Dictionary).get(what, fallback)


func surface_at(i: int) -> String:
	var d := i * spacing
	for s: Array in surfaces:
		if d >= float(s[1]) and d <= float(s[2]):
			return s[0]
	return "asphalt"


## Transform sitting on the road at a distance, -Z along the direction of travel.
func frame_at(dist: float, lift := 0.0) -> Transform3D:
	var i := index_at(dist)
	var t := tangent(i)
	var flat := Vector3(t.x, 0.0, t.z).normalized()
	var b := Basis.looking_at(flat, Vector3.UP)
	return Transform3D(b, points[i] + Vector3.UP * lift)


## Closest centreline index to a position. Pass the previous result as hint for a fast local search.
## Where legs of the road lie above each other the height counts too, and from a hint the search goes
## step by step along the road, so it stays on the leg it was on until that is really left.
func nearest_index(pos: Vector3, hint := -1) -> int:
	if stacked:
		return _nearest_stacked(pos, hint)
	# Every eighth point first, then the ones around the nearest of those: several scripts ask in every frame.
	var x := pos.x
	var z := pos.z
	var last := points.size() - 1
	var lo := maxi(hint - 150, 0) if hint >= 0 else 0
	var hi := mini(hint + 150, last) if hint >= 0 else last
	var best := lo
	var best_d := INF
	for i in range(lo, hi + 1, 8):
		var p := points[i]
		var d := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
		if d < best_d:
			best_d = d
			best = i
	lo = maxi(best - 8, lo)
	hi = mini(best + 8, hi)
	for i in range(lo, hi + 1):
		var p := points[i]
		var d := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
		if d < best_d:
			best_d = d
			best = i
	return best


func _apart(i: int, pos: Vector3) -> float:
	var d := points[i] - pos
	return d.x * d.x + d.z * d.z + d.y * d.y * 4.0


const NEAR_BY := 12.0           # metres along the road looked at from a hint
const LEFT_AT := 9.0            # metres from the road beyond which the whole road is searched again

func _nearest_stacked(pos: Vector3, hint: int) -> int:
	if hint >= 0 and hint < points.size():
		var k := steps(NEAR_BY)
		var i := hint
		var best_d := _apart(hint, pos)
		for j in range(maxi(hint - k, 0), mini(hint + k, points.size() - 1) + 1):
			var d := _apart(j, pos)
			if d < best_d:
				best_d = d
				i = j
		if best_d < LEFT_AT * LEFT_AT:
			return i
	# The cells around the place, and further out until one has road in it.
	var c := Vector2i((Vector2(pos.x, pos.z) / CELL).floor())
	var best := -1
	var least := INF
	for ring in 8:
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring or not _cells.has(c + Vector2i(x, y)):
					continue
				for j: int in _cells[c + Vector2i(x, y)]:
					var d := _apart(j, pos)
					if d < least:
						least = d
						best = j
		# Nothing in the rings still to come can be nearer than this.
		if best >= 0 and least <= (ring * CELL) * (ring * CELL):
			return best
	if best >= 0:
		return best
	for j in points.size():
		var d := _apart(j, pos)
		if d < least:
			least = d
			best = j
	return best


## Distance along the road for a position, finer than the point spacing.
func distance_at(pos: Vector3, index: int) -> float:
	return index * spacing + (pos - points[index]).dot(tangent(index))


## The same without a leap where the nearest point changes from one to the next: the place on the road's
## line itself, on whichever of the two pieces at `index` is nearer.
func distance_between(pos: Vector3, index: int) -> float:
	var best := index * spacing
	var least := INF
	for i: int in [index - 1, index]:
		if i < 0 or i + 1 >= points.size():
			continue
		var way := points[i + 1] - points[i]
		var part := clampf((pos - points[i]).dot(way) / maxf(way.length_squared(), 1e-6), 0.0, 1.0)
		var apart := (points[i] + way * part).distance_squared_to(pos)
		if apart < least:
			least = apart
			best = (i + part) * spacing
	return best


func is_bridge(i: int) -> bool:
	var d := i * spacing
	for b: Array in bridges:
		if d >= float(b[0]) and d <= float(b[1]):
			return true
	return false


## What was worked out from the track's files is kept from one start to the next in user://cache. This is the
## place of such a file and a key that changes with the files it came from and with the code that made it.
## `more`: anything else it was made from.
func kept(what: String, files: Array, scripts: Array, more: Variant = null) -> Array:
	var parts: Array = [str(more).hash(), str(info.get("fit", {})), str(info.get("edges", {})), points.size(), road_width]
	for file: String in files + ["track.json", String(info.get("centerline", "centerline.json"))]:
		var path := Data.resolve(folder.path_join(file))
		parts.append([file, FileAccess.get_modified_time(path), FileAccess.get_size(path)])
	for script: Script in scripts:
		parts.append(script.source_code.hash())
	if not OS.has_feature("editor"):       # the packaged game's scripts have no text, so there it is the whole game's file
		var game := OS.get_executable_path().get_basename() + ".pck"
		parts.append([FileAccess.get_modified_time(game), FileAccess.get_size(game)])
	return ["user://cache/%s_%s" % [id, what], str(parts).md5_text()]


static func load_kept(place: Array) -> Variant:
	if OS.get_cmdline_user_args().has("--no-cache") or not FileAccess.file_exists(place[0]):
		return null
	var f := FileAccess.open(place[0], FileAccess.READ)
	if f == null or f.get_pascal_string() != place[1]:
		return null
	# A file that was cut short or damaged is as good as none.
	var sum := f.get_32()
	var body := f.get_buffer(f.get_length() - f.get_position())
	return bytes_to_var(body) if not body.is_empty() and hash(body) == sum else null


## Written beside the old one and then put in its place, so that a game that is closed meanwhile leaves no half file.
static func keep(place: Array, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://cache"))
	var beside := "%s.%d" % [place[0], OS.get_process_id()]
	var f := FileAccess.open(beside, FileAccess.WRITE)
	if f == null:
		return
	f.store_pascal_string(place[1])
	var body := var_to_bytes(value)
	f.store_32(hash(body))
	var whole := f.store_buffer(body)
	f.close()
	if not whole or DirAccess.rename_absolute(ProjectSettings.globalize_path(beside), ProjectSettings.globalize_path(place[0])) != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(beside))
