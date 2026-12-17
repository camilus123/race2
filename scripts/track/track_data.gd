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


## Transform sitting on the road at a distance, -Z along the direction of travel.
func frame_at(dist: float, lift := 0.0) -> Transform3D:
	var i := index_at(dist)
	var t := tangent(i)
	var flat := Vector3(t.x, 0.0, t.z).normalized()
	var b := Basis.looking_at(flat, Vector3.UP)
	return Transform3D(b, points[i] + Vector3.UP * lift)


## Closest centreline index to a position. Pass the previous result as hint for a fast local search.
func nearest_index(pos: Vector3, hint := -1) -> int:
	var n := points.size()
	var lo := 0
	var hi := n - 1
	var step := 8
	if hint >= 0:
		lo = maxi(hint - 150, 0)
		hi = mini(hint + 150, n - 1)
		step = 1
	var best := lo
	var best_d := INF
	var i := lo
	while i <= hi:
		var d := Vector2(points[i].x - pos.x, points[i].z - pos.z).length_squared()
		if d < best_d:
			best_d = d
			best = i
		i += step
	if step > 1:
		return nearest_index(pos, best)
	return best


## Distance along the road for a position, finer than the point spacing.
func distance_at(pos: Vector3, index: int) -> float:
	return index * spacing + (pos - points[index]).dot(tangent(index))


func is_bridge(i: int) -> bool:
	var d := i * spacing
	for b: Array in bridges:
		if d >= float(b[0]) and d <= float(b[1]):
			return true
	return false
