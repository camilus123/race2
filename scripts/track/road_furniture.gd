class_name RoadFurniture
extends RefCounted
## The things that make a road look used: reflector posts, kilometre boards, bend warnings and
## chevrons, speed signs, telephone poles with wires, timber fences, viewpoints with parked cars and
## a car outside some houses. Everything is placed from the track and terrain, the same every run.

const POST_EVERY := 50.0        # metres between reflector posts
const POLE_EVERY := 23          # centreline points between telephone poles (46 m)
const POLE_HEIGHT := 9.0
const SIGN_LATERAL := 3.4       # metres beyond the lane edge
const BEND := 1.0 / 130.0       # curvature that earns a warning sign
const SHARP := 1.0 / 75.0       # curvature that earns chevron boards
const PAINTS := [Color(0.80, 0.80, 0.78), Color(0.12, 0.20, 0.36), Color(0.45, 0.07, 0.07), Color(0.16, 0.30, 0.20),
	Color(0.10, 0.10, 0.11), Color(0.70, 0.62, 0.40), Color(0.55, 0.57, 0.60)]


static var breakable: Array = []     # signs and posts a car can knock down, for Breakables


static func build(track: TrackData, scatter: Scatter, house_spots: Array) -> Node3D:
	breakable = []
	var root := Node3D.new()
	root.name = "RoadFurniture"
	var rng := RandomNumberGenerator.new()
	rng.seed = 60606
	# Which of these stand beside a road is the track's to say; the coast has them all.
	var kinds: Array = track.scenery("furniture", ["posts", "km_boards", "bend_signs", "speed_signs", "poles", "fences", "viewpoints", "house_cars"])
	if kinds.has("posts"):
		_reflector_posts(track, root)
	if kinds.has("marker_posts"):
		RoadSigns.marker_posts(track, root)
	if kinds.has("signs"):
		RoadSigns.build(track, root)
	if kinds.has("km_boards"):
		_km_boards(track, root)
	if kinds.has("bend_signs"):
		_bend_signs(track, root)
	if kinds.has("speed_signs"):
		_speed_signs(track, root)
	if kinds.has("poles"):
		_poles(track, root)
	if kinds.has("fences"):
		_fences(track, root, rng)
	if kinds.has("viewpoints"):
		_viewpoints(track, root, scatter, rng)
	if kinds.has("fences"):
		_wire_fences(track, root, scatter)
	if kinds.has("house_cars"):
		_house_cars(track, root, house_spots, rng)
	return root


# ---------------------------------------------------------------- helpers
static func _right(track: TrackData, i: int, side: float) -> Vector3:
	return track.tangent(i).cross(Vector3.UP).normalized() * side


## A point on the road structure `lateral` metres from the centreline (follows banking and the
## shoulder and verge slopes).
static func _on_road(track: TrackData, i: int, side: float, lateral: float) -> Vector3:
	var hw := track.width_at(i) * 0.5
	var y := track.points[i].y + side * minf(lateral, hw) * tan(track.bank[i])
	var beyond := lateral - hw
	if beyond > 0.0:
		y -= track.shoulder_drop * minf(beyond / track.shoulder, 1.0)
		y -= track.verge_drop * clampf((beyond - track.shoulder) / track.verge, 0.0, 1.0)
	var p := track.points[i] + _right(track, i, side) * lateral
	return Vector3(p.x, y, p.z)


static func _edge(track: TrackData) -> float:
	return track.road_width * 0.5 + track.shoulder + track.verge


static func _mat(color: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m


static func _wood() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = Tex.get_tex("pine_bark_diff")
	m.albedo_color = Color(0.62, 0.52, 0.42)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.8, 0.8, 0.8)
	m.roughness = 0.95
	return m


## A box in a SurfaceTool: `size` is (along, up, across) about `centre`.
static func _box(st: SurfaceTool, centre: Vector3, along: Vector3, across: Vector3, size: Vector3, up := Vector3.UP) -> void:
	var a := along.normalized() * size.x * 0.5
	var u := up * size.y * 0.5
	var c := across.normalized() * size.z * 0.5
	var q: Array[Vector3] = [centre - a - u - c, centre + a - u - c, centre + a + u - c, centre - a + u - c,
		centre - a - u + c, centre + a - u + c, centre + a + u + c, centre - a + u + c]
	for f: Array in [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]:
		for k: int in [0, 1, 2, 0, 2, 3]:
			st.add_vertex(q[f[k]])


static func _commit(st: SurfaceTool, mat: Material, onto: ArrayMesh = null) -> ArrayMesh:
	st.generate_normals()
	var mesh := st.commit(onto)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


static func _new_tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func _instance(root: Node3D, mesh: Mesh, range_m := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if range_m > 0.0:
		mi.visibility_range_end = range_m
		mi.visibility_range_end_margin = 20.0
	root.add_child(mi)
	return mi


## Instances in track order, split into sections that are only drawn within `range_m` of the camera.
static func _multimesh(root: Node3D, mesh: Mesh, xfs: Array[Transform3D], per_section: int, range_m: float, shadows: bool, knock_height := 0.0) -> void:
	var k := 0
	while k < xfs.size():
		var count := mini(per_section, xfs.size() - k)
		var origin := xfs[k + count / 2].origin
		var reach := 0.0
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = count
		for j in count:
			var xf := xfs[k + j]
			reach = maxf(reach, xf.origin.distance_to(origin))
			mm.set_instance_transform(j, Transform3D(xf.basis, xf.origin - origin))
			if knock_height > 0.0:
				breakable.append({"mm": mm, "index": j, "local": Transform3D(xf.basis, xf.origin - origin), "xf": xf, "mesh": mesh, "h": knock_height})
		var mi := MultiMeshInstance3D.new()
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		mi.multimesh = mm
		mi.position = origin
		mi.visibility_range_end = range_m + reach
		mi.visibility_range_end_margin = 20.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		k += count


# ---------------------------------------------------------------- sign faces
static func _seg(img: Image, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var lo := a.min(b) - Vector2(width, width)
	var hi := a.max(b) + Vector2(width, width)
	for y in range(maxi(int(lo.y), 0), mini(int(hi.y) + 1, img.get_height())):
		for x in range(maxi(int(lo.x), 0), mini(int(hi.x) + 1, img.get_width())):
			var p := Vector2(x + 0.5, y + 0.5)
			var t := clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 0.001), 0.0, 1.0)
			if p.distance_to(a.lerp(b, t)) <= width * 0.5:
				img.set_pixel(x, y, col)


static func _face(img: Image) -> StandardMaterial3D:
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.55
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## Yellow warning face with a bent arrow; `left` mirrors it.
static func _bend_face(left: bool) -> StandardMaterial3D:
	const N := 128
	var img := Image.create(N, N, false, Image.FORMAT_RGB8)
	img.fill(Color(0.02, 0.02, 0.02))
	for y in N:
		for x in N:
			if x >= 5 and y >= 5 and x < N - 5 and y < N - 5:
				img.set_pixel(x, y, Color(0.95, 0.72, 0.05))
	# The face is used turned 45 degrees, so the arrow is drawn along the diagonal.
	var black := Color(0.03, 0.03, 0.03)
	var s := -1.0 if left else 1.0
	var pts: Array[Vector2] = [Vector2(-22, 34), Vector2(-22, 2), Vector2(4, -24), Vector2(4, -24)]
	var rot := Transform2D(deg_to_rad(-45.0), Vector2(N * 0.5, N * 0.5))
	var stem: Array[Vector2] = [Vector2(0, 40), Vector2(0, 4), Vector2(s * 20, -22)]
	for k in stem.size() - 1:
		_seg(img, rot * stem[k], rot * stem[k + 1], 13.0, black)
	var tip := Vector2(s * 30, -36)
	_seg(img, rot * tip, rot * (tip + Vector2(-s * 26, 4)), 11.0, black)
	_seg(img, rot * tip, rot * (tip + Vector2(-s * 2, 28)), 11.0, black)
	return _face(img)


## Black board with a yellow arrowhead pointing right; `left` mirrors it.
static func _chevron_face(left: bool) -> StandardMaterial3D:
	var img := Image.create(96, 128, false, Image.FORMAT_RGB8)
	img.fill(Color(0.03, 0.03, 0.03))
	var s := -1.0 if left else 1.0
	var yellow := Color(0.95, 0.72, 0.05)
	_seg(img, Vector2(48 - s * 22, 20), Vector2(48 + s * 22, 64), 20.0, yellow)
	_seg(img, Vector2(48 + s * 22, 64), Vector2(48 - s * 22, 108), 20.0, yellow)
	return _face(img)


## A flat sign plate with a face on the side that meets oncoming drivers and a grey back.
static func _plate(size: Vector2, face: Material, diamond := false) -> ArrayMesh:
	var q := QuadMesh.new()
	q.size = size
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, q.get_mesh_arrays())
	mesh.surface_set_material(0, face)
	var back := _new_tool()
	_box(back, Vector3(0, 0, -0.012), Vector3.RIGHT, Vector3.BACK, Vector3(size.x, size.y, 0.02))
	_commit(back, _mat(Color(0.55, 0.56, 0.57), 0.5, 0.5), mesh)
	if diamond:
		var turned := ArrayMesh.new()
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var b := Basis(Vector3.BACK, PI * 0.25)
			for k in verts.size():
				verts[k] = b * verts[k]
				normals[k] = b * normals[k]
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			turned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			turned.surface_set_material(s, mesh.surface_get_material(s))
		return turned
	return mesh


## Stands a sign on a steel post beside the road at point `i`, facing drivers coming along the track.
static func _stand(track: TrackData, root: Node3D, i: int, side: float, lateral: float, plate: Mesh, height: float, post: Mesh) -> Node3D:
	var base := _on_road(track, i, side, lateral)
	var t := track.tangent(i)
	var flat := Vector3(t.x, 0, t.z).normalized()
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis.looking_at(flat, Vector3.UP), base)   # +Z faces oncoming drivers
	var p := MeshInstance3D.new()
	p.mesh = post
	holder.add_child(p)
	var s := MeshInstance3D.new()
	s.mesh = plate
	s.position = Vector3(0, height, 0.05)
	holder.add_child(s)
	for mi: MeshInstance3D in [p, s]:
		mi.visibility_range_end = 420.0
	root.add_child(holder)
	breakable.append({"node": holder, "h": height + 0.4})
	return holder


static func _post_mesh(height: float) -> ArrayMesh:
	var st := _new_tool()
	_box(st, Vector3(0, height * 0.5 - 0.6, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.07, height + 1.2, 0.07))
	return _commit(st, _mat(Color(0.5, 0.52, 0.52), 0.5, 0.6))


# ---------------------------------------------------------------- reflector posts
static func _reflector_posts(track: TrackData, root: Node3D) -> void:
	var st := _new_tool()
	_box(st, Vector3(0, 0.45, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.11, 1.3, 0.035))
	var mesh := _commit(st, _mat(Color(0.9, 0.9, 0.88), 0.6))
	var band := _new_tool()
	_box(band, Vector3(0, 0.86, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.115, 0.22, 0.04))
	_commit(band, _mat(Color(0.05, 0.05, 0.05), 0.6), mesh)
	var eye := _new_tool()
	_box(eye, Vector3(0, 0.86, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.07, 0.12, 0.05))
	var glow := _mat(Color(1.0, 0.75, 0.3), 0.3)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.6, 0.15)
	glow.emission_energy_multiplier = 0.6
	_commit(eye, glow, mesh)
	var xfs: Array[Transform3D] = []
	var out := minf(1.7, track.shoulder + track.verge * 0.35)
	var every := track.steps(POST_EVERY)
	for i in range(every, track.count() - 5, every):
		if track.is_bridge(i):
			continue
		var t := track.tangent(i)
		var b := Basis.looking_at(Vector3(t.x, 0, t.z).normalized(), Vector3.UP)
		for side: float in [-1.0, 1.0]:
			var lateral := track.width_at(i) * 0.5 + out
			if track.edges_at(i, side).y >= lateral:
				xfs.append(Transform3D(b, _on_road(track, i, side, lateral)))
	_multimesh(root, mesh, xfs, 16, 320.0, false, 1.1)


# ---------------------------------------------------------------- kilometre boards
static func _km_boards(track: TrackData, root: Node3D) -> void:
	var board := _plate(Vector2(0.5, 0.75), _mat(Color(0.06, 0.30, 0.16), 0.6))
	var post := _post_mesh(1.4)
	var km := 1
	while track.start_dist + km * 1000.0 < track.finish_dist - 100.0:
		var i := track.index_at(track.start_dist + km * 1000.0)
		if not track.is_bridge(i):
			var holder := _stand(track, root, i, 1.0, track.road_width * 0.5 + SIGN_LATERAL, board, 1.25, post)
			_label(holder, "KM\n%d" % km, Vector3(0, 1.25, 0.07), 0.22, Color.WHITE)
		km += 1


static func _label(parent: Node3D, text: String, at: Vector3, height: float, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 96
	l.pixel_size = height / 96.0
	l.outline_size = 0
	l.modulate = color
	l.line_spacing = -18.0
	l.double_sided = false
	l.position = at
	l.visibility_range_end = 150.0
	parent.add_child(l)


# ---------------------------------------------------------------- bends
static func _turns_left(track: TrackData, i: int) -> bool:
	var a := track.tangent(maxi(i - 4, 0))
	var b := track.tangent(mini(i + 4, track.count() - 1))
	return a.cross(b).y > 0.0


static func _bend_signs(track: TrackData, root: Node3D) -> void:
	var warn := [_plate(Vector2(0.85, 0.85), _bend_face(false), true), _plate(Vector2(0.85, 0.85), _bend_face(true), true)]
	var chevron := [_plate(Vector2(0.6, 0.8), _chevron_face(false)), _plate(Vector2(0.6, 0.8), _chevron_face(true))]
	var post := _post_mesh(2.5)
	var short_post := _post_mesh(1.6)
	var n := track.count()
	var hw := track.road_width * 0.5
	var i := 40
	var last_warn := -1000
	while i < n - 40:
		if track.curvature[i] < BEND:
			i += 1
			continue
		var j := i
		var peak := 0.0
		while j + 1 < n - 40 and track.curvature[j + 1] >= BEND * 0.8:
			j += 1
			peak = maxf(peak, track.curvature[j])
		var left := _turns_left(track, (i + j) / 2)
		if j - i >= 8 and i - last_warn > 110:
			# Warning 70 m before the bend, on the right like every other sign.
			var w := maxi(i - 35, 5)
			if not track.is_bridge(w):
				_stand(track, root, w, 1.0, hw + SIGN_LATERAL, warn[1 if left else 0], 2.3, post)
				if OS.get_cmdline_user_args().has("--list-houses"):
					print("BEND SIGN at %d m, sharp %s" % [w * track.spacing, peak >= SHARP])
				last_warn = i
		if peak >= SHARP:
			# Chevron boards round the outside of a sharp bend.
			var outer := 1.0 if left else -1.0
			for k in range(i, j + 1, 7):
				if track.curvature[k] >= SHARP * 0.8 and not track.is_bridge(k):
					_stand(track, root, k, outer, _edge(track) - 1.6, chevron[1 if left else 0], 1.5, short_post)
		i = j + 1


static func _speed_signs(track: TrackData, root: Node3D) -> void:
	var img := Image.create(96, 120, false, Image.FORMAT_RGB8)
	img.fill(Color(0.04, 0.04, 0.04))
	for y in range(4, 116):
		for x in range(4, 92):
			img.set_pixel(x, y, Color(0.93, 0.93, 0.9))
	var plate := _plate(Vector2(0.6, 0.75), _face(img))
	var post := _post_mesh(2.5)
	var d := track.start_dist + 260.0
	while d < track.finish_dist - 300.0:
		var i := track.index_at(d)
		if not track.is_bridge(i) and track.curvature[i] < BEND:
			var holder := _stand(track, root, i, 1.0, track.road_width * 0.5 + SIGN_LATERAL, plate, 2.3, post)
			_label(holder, "SPEED\nLIMIT", Vector3(0, 2.50, 0.07), 0.12, Color(0.03, 0.03, 0.03))
			_label(holder, "55", Vector3(0, 2.15, 0.07), 0.34, Color(0.03, 0.03, 0.03))
		d += 3100.0


# ---------------------------------------------------------------- telephone poles
static func _poles(track: TrackData, root: Node3D) -> void:
	var st := _new_tool()
	var sides := 8
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		for v: Vector3 in [d0 * 0.16 - Vector3.UP * 1.5, d0 * 0.11 + Vector3.UP * POLE_HEIGHT, d1 * 0.11 + Vector3.UP * POLE_HEIGHT,
				d0 * 0.16 - Vector3.UP * 1.5, d1 * 0.11 + Vector3.UP * POLE_HEIGHT, d1 * 0.16 - Vector3.UP * 1.5]:
			st.add_vertex(v)
	_box(st, Vector3(0, POLE_HEIGHT - 0.7, 0), Vector3.RIGHT, Vector3.BACK, Vector3(2.3, 0.12, 0.14))
	var mesh := _commit(st, _wood())
	var caps := _new_tool()
	for x: float in [-1.0, 0.0, 1.0]:
		_box(caps, Vector3(x, POLE_HEIGHT - 0.56, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.08, 0.16, 0.08))
	_commit(caps, _mat(Color(0.75, 0.78, 0.76), 0.3), mesh)

	var lateral := _edge(track) + 2.5
	var n := track.count()
	var wire_mat := ShaderMaterial.new()
	wire_mat.shader = load("res://shaders/wires.gdshader")
	var side := 1.0
	var i := 60
	var count := 0
	var line: Array = []             # each pole: where it stands, the point of the road it belongs to, whether wires lead to it from the one before
	var joined := false
	var first_side := 0.0
	while i < n - 60:
		if count % 10 == 0:
			# Every ten poles choose the side whose ground stays closest to the road's own height.
			var cost := {-1.0: 0.0, 1.0: 0.0}
			for s: float in [-1.0, 1.0]:
				for k in range(i, mini(i + POLE_EVERY * 10, n - 60), POLE_EVERY):
					var q := track.points[k] + _right(track, k, s) * lateral
					cost[s] += minf(absf(track.near.plain_at(q.x, q.z) - track.points[k].y), 12.0)
			side = -1.0 if cost[-1.0] < cost[1.0] else 1.0
			if first_side == 0.0:
				first_side = side
		count += 1
		var xf: Variant = _pole_at(track, i, side, lateral)
		if xf == null:
			joined = false
		else:
			line.append([xf, i, joined])
			joined = true
		i += POLE_EVERY
	_string(root, mesh, wire_mat, line, false)
	if line.is_empty():
		return
	# A line does not begin at the start of the road: it comes from somewhere and goes on behind the finish.
	var beyond: Dictionary = track.scenery("poles_beyond", {})
	if int(line[0][1]) == 60:
		_string(root, mesh, wire_mat, _beyond(track, line[0], -1, first_side, lateral, beyond), true)
	if int(line[-1][1]) == i - POLE_EVERY:
		_string(root, mesh, wire_mat, _beyond(track, line[-1], 1, side, lateral, beyond), true)


## A pole beside point `i` of the road, or null where none can stand.
static func _pole_at(track: TrackData, i: int, side: float, lateral: float) -> Variant:
	var p := track.points[i] + _right(track, i, side) * lateral
	var g := track.near.height_at(p.x, p.z)
	if track.is_bridge(i) or absf(track.near.plain_at(p.x, p.z) - track.points[i].y) > 7.0 or _near_other_road(track, p, i):
		return null
	var t := track.tangent(i)
	return Transform3D(Basis.looking_at(Vector3(t.x, 0, t.z).normalized(), Vector3.UP), Vector3(p.x, g, p.z))


## The line from the last pole at one end of the road on to that end and then across the land, straight on or turned to
## the right by `start_deg` or `finish_deg` of "poles_beyond" in track.json, for `metres`: farther than one sees a pole.
## `way`: 1 onwards from the finish, -1 backwards from the start.
static func _beyond(track: TrackData, from: Array, way: int, side: float, lateral: float, how: Dictionary) -> Array:
	var line: Array = [[from[0], from[1], false]]
	var i := int(from[1]) + way * POLE_EVERY
	while i >= 0 and i < track.count():
		var xf: Variant = _pole_at(track, i, side, lateral)
		if xf == null:
			return line
		line.append([xf, i, true])
		i += way * POLE_EVERY
	var last := 0 if way < 0 else track.count() - 1
	var out := track.tangent(last) * way
	out = Vector3(out.x, 0.0, out.z).normalized()
	var corner := track.points[last] + _right(track, last, side) * lateral
	out = out.rotated(Vector3.UP, -deg_to_rad(float(how.get("start_deg" if way < 0 else "finish_deg", 0.0))))
	var facing := Basis.looking_at(out * way, Vector3.UP)
	var r := track.near
	var away := absi(i - last) * track.spacing
	while away < float(how.get("metres", 900.0)):
		var p := corner + out * away
		if p.x < r.x or p.z < r.z or p.x > r.x + (r.cols - 1) * r.res or p.z > r.z + (r.rows - 1) * r.res:
			break
		p.y = r.height_at(p.x, p.z)
		if p.y < float(track.info.get("sea_level", -1000.0)) + 1.0:
			break
		line.append([Transform3D(facing, p), i, true])
		i += way * POLE_EVERY
		away += POLE_EVERY * track.spacing
	return line


## Puts up the poles of a line and the wires between them. `stands`: its first pole is there already.
static func _string(root: Node3D, mesh: Mesh, wire_mat: Material, line: Array, stands: bool) -> void:
	var xfs: Array[Transform3D] = []
	var body := StaticBody3D.new()
	var wires := _new_tool()
	var wire_origin := Vector3.ZERO
	var wire_spans := 0
	for n in line.size():
		var xf: Transform3D = line[n][0]
		if n > 0 or not stands:
			xfs.append(xf)
			var shape := CylinderShape3D.new()
			shape.radius = 0.2
			shape.height = POLE_HEIGHT
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position = xf.origin + Vector3.UP * POLE_HEIGHT * 0.5
			body.add_child(cs)
		if line[n][2] and (line[n - 1][0] as Transform3D).origin.distance_to(xf.origin) < 90.0:
			var prev: Transform3D = line[n - 1][0]
			if wire_spans == 0:
				wire_origin = xf.origin
			wire_spans += 1
			for x: float in [-1.0, 0.0, 1.0]:
				var a := prev * Vector3(x, POLE_HEIGHT - 0.46, 0) - wire_origin
				var b := xf * Vector3(x, POLE_HEIGHT - 0.46, 0) - wire_origin
				var last := a
				var way := (b - a).normalized()
				var hang := 0.0           # how far the wire hangs at the end of the last piece, as a share of the most
				for k in range(1, 9):
					var f := k / 8.0
					var q := a.lerp(b, f) - Vector3.UP * 1.1 * (4.0 * f * (1.0 - f))
					var along := q - last
					var wide := along.cross(Vector3.UP).normalized() * 0.022
					var tall := Vector3.UP * 0.022
					var hangs := 4.0 * f * (1.0 - f)
					# For the shader: which way the span runs, and how low each corner hangs.
					wires.set_color(Color(way.x * 0.5 + 0.5, way.z * 0.5 + 0.5, fposmod(int(line[n][1]) * 0.37 + x * 0.09, 1.0)))
					for w: Vector3 in [wide, tall]:
						var corners: Array[Vector3] = [last - w, q - w, q + w, last - w, q + w, last + w]
						for c in 6:
							wires.set_uv(Vector2(hang if c in [0, 3, 5] else hangs, 0.0))
							wires.add_vertex(corners[c])
					last = q
					hang = hangs
		if wire_spans >= 8:
			_wire_section(root, wires, wire_mat, wire_origin)
			wires = _new_tool()
			wire_spans = 0
	_multimesh(root, mesh, xfs, 8, 650.0, true)
	if wire_spans > 0:
		_wire_section(root, wires, wire_mat, wire_origin)
	root.add_child(body)


static func _wire_section(root: Node3D, wires: SurfaceTool, mat: Material, origin: Vector3) -> void:
	var wi := _instance(root, _commit(wires, mat), 900.0)
	wi.position = origin
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## True when `p` is close to a part of the road other than the stretch around index `i` (hairpins).
static func _near_other_road(track: TrackData, p: Vector3, i: int) -> bool:
	var near := track.nearest_index(p)
	return absi(near - i) > 40 and Vector2(track.points[near].x - p.x, track.points[near].z - p.z).length() < 16.0


# ---------------------------------------------------------------- fences
static var fenced := {}         # squares of 8 m a timber fence runs through


static func _fences(track: TrackData, root: Node3D, rng: RandomNumberGenerator) -> void:
	fenced = {}
	var wood := _wood()
	var lateral := _edge(track) + 1.6
	var d := 700.0
	while d < track.length - 500.0:
		var i0 := track.index_at(d)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var want := rng.randi_range(35, 80)
		d += rng.randf_range(900.0, 1500.0)
		# Keep going while the ground beside the road is close to the road's own level.
		var pts: Array[Vector3] = []
		for i in range(i0, mini(i0 + want * 2, track.count() - 30)):
			if (i - i0) % 2 == 1:
				continue
			var p := track.points[i] + _right(track, i, side) * lateral
			if track.is_bridge(i) or absf(track.near.plain_at(p.x, p.z) - _on_road(track, i, side, _edge(track)).y) > 1.4 or _near_other_road(track, p, i):
				break
			pts.append(Vector3(p.x, track.near.height_at(p.x, p.z), p.z))
		if pts.size() < 12:
			continue
		for p in pts:
			fenced[Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))] = true
		var st := _new_tool()
		var faces := PackedVector3Array()
		for k in pts.size():
			var along := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var across := along.cross(Vector3.UP).normalized()
			_box(st, pts[k] + Vector3.UP * 0.45, along, across, Vector3(0.13, 1.5, 0.13))
			if k == 0:
				continue
			var a := pts[k - 1]
			var b := pts[k]
			var span := b - a
			for hgt: float in [0.55, 1.0]:
				_box(st, (a + b) * 0.5 + Vector3.UP * hgt, span, across, Vector3(span.length() + 0.1, 0.11, 0.045), span.normalized().cross(across).normalized() * -1.0)
			faces.append_array([a, b, b + Vector3.UP * 1.2, a, b + Vector3.UP * 1.2, a + Vector3.UP * 1.2])
		var body := StaticBody3D.new()
		var mi := _instance(body, _commit(st, wood), 0.0)
		mi.visibility_range_end = 600.0
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)


## Fences of posts and four wires that a track names in its "close_look" block, each as [from, to, side], in metres along
## the road: weathered posts that lean a little, every fifth a thick one, and none where the ground falls away.
static func _wire_fences(track: TrackData, root: Node3D, scatter: Scatter) -> void:
	if CloseLook.instance == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 612
	var wire := _mat(Color(0.34, 0.31, 0.28), 0.55, 0.5)
	for f: Array in CloseLook.instance.info.get("wire_fences", []):
		var side := float(f[2])
		var lateral := _edge(track) + 1.1
		var posts := _new_tool()
		var wires := _new_tool()
		var faces := PackedVector3Array()
		var last: Variant = null
		var n := 0
		var d := float(f[0])
		while d < float(f[1]):
			var i := track.index_at(d)
			d += 2.8 + rng.randf() * 0.3
			var p := track.points[i] + _right(track, i, side) * (lateral + sin(d * 0.05) * 0.25)
			var g := track.near.height_at(p.x, p.z)
			var other: bool = fenced.has(Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))) or scatter.stands_near(p.x, p.z, 10.0) or (scatter.land != null and scatter.land.railed(i, side))
			if other or track.is_bridge(i) or absf(g - _on_road(track, i, side, _edge(track)).y) > 2.2 or _near_other_road(track, p, i):
				last = null
				continue
			var foot := Vector3(p.x, g, p.z)
			var along := track.tangent(i)
			var thick := 0.15 if n % 5 == 0 or last == null else 0.085
			var up := Vector3(rng.randf_range(-0.07, 0.07), 1.0, rng.randf_range(-0.07, 0.07)).normalized()
			var across := along.cross(up).normalized()
			_box(posts, foot + up * 0.42, up.cross(across).normalized(), across, Vector3(thick, 1.62 + (thick - 0.085) * 2.0, thick), up)
			n += 1
			if last != null:
				var a: Array = last
				for high: float in [0.35, 0.62, 0.88, 1.12]:
					var q: Vector3 = a[0] + a[1] * high
					var r: Vector3 = foot + up * high
					var way := r - q
					var over := way.cross(Vector3.UP).normalized()
					var top := over.cross(way).normalized()
					for k in 3:                        # three thin sides
						var u := (over * cos(k * TAU / 3.0) + top * sin(k * TAU / 3.0)) * 0.006
						var v := (over * cos((k + 1) * TAU / 3.0) + top * sin((k + 1) * TAU / 3.0)) * 0.006
						wires.set_normal((u + v).normalized())
						for c: Vector3 in [q + u, r + v, r + u, q + u, q + v, r + v]:
							wires.set_uv(Vector2.ZERO)
							wires.add_vertex(c)
				var b := foot
				faces.append_array([a[0], b, b + Vector3.UP * 1.2, a[0], b + Vector3.UP * 1.2, a[0] + Vector3.UP * 1.2])
			last = [foot, up]
			if n % 20 == 0:                                # in pieces, so that far ones need not be drawn
				_fence_part(root, posts, wires, wire, faces)
				posts = _new_tool()
				wires = _new_tool()
				faces = PackedVector3Array()
		_fence_part(root, posts, wires, wire, faces)


static func _fence_part(root: Node3D, posts: SurfaceTool, wires: SurfaceTool, wire: Material, faces: PackedVector3Array) -> void:
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	_instance(body, _commit(posts, _wood()), 420.0)
	_instance(body, _commit(wires, wire), 160.0).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var holds := CollisionShape3D.new()
	holds.shape = shape
	body.add_child(holds)
	root.add_child(body)


# ---------------------------------------------------------------- viewpoints
static func _viewpoints(track: TrackData, root: Node3D, scatter: Scatter, rng: RandomNumberGenerator) -> void:
	const LENGTH := 34.0
	const DEPTH := 11.0
	var sea := float(track.info.get("sea_level", 0.0))
	var gravel := StandardMaterial3D.new()
	gravel.albedo_texture = Tex.get_tex("gravel_floor_02_diff")
	gravel.albedo_color = Color(0.62, 0.57, 0.5)
	gravel.normal_enabled = true
	gravel.normal_texture = Tex.get_tex("gravel_floor_02_nor")
	gravel.uv1_triplanar = true
	gravel.uv1_scale = Vector3(0.45, 0.45, 0.45)
	gravel.roughness = 0.95
	var wood := _wood()
	var board_mat := _mat(Color(0.30, 0.19, 0.10), 0.8)
	var made := 0
	var d := 1500.0
	while d < track.length - 800.0 and made < 7:
		var found := false
		for attempt in 14:
			var i := track.index_at(d + rng.randf_range(-500.0, 500.0))
			if track.is_bridge(i) or track.is_bridge(i - 20) or track.is_bridge(i + 20) or track.curvature[i] > BEND:
				continue
			# The seaward side is the one that falls away further out.
			var side := 1.0
			var out_r := track.points[i] + _right(track, i, 1.0) * 120.0
			var out_l := track.points[i] + _right(track, i, -1.0) * 120.0
			if track.near.plain_at(out_l.x, out_l.z) < track.near.plain_at(out_r.x, out_r.z):
				side = -1.0
			var t := track.tangent(i)
			var flat := Vector3(t.x, 0, t.z).normalized()
			var right := flat.cross(Vector3.UP).normalized() * side
			var edge_p := _on_road(track, i, side, _edge(track))
			var centre := edge_p + right * (DEPTH * 0.5 - 0.3)
			var lo := INF
			var hi := -INF
			for a: float in [-0.5, -0.25, 0.0, 0.25, 0.5]:
				for c: float in [-0.5, 0.0, 0.5]:
					var q := centre + flat * (a * LENGTH) + right * (c * DEPTH)
					var g := track.near.plain_at(q.x, q.z)
					lo = minf(lo, g)
					hi = maxf(hi, g)
			# The pad is level with the road's edge, so the ground under it must be close to that.
			if hi > edge_p.y + 1.6 or lo < edge_p.y - 3.2 or lo - sea < 6.0 or _near_other_road(track, centre, i):
				continue
			# Cut the ground down to just under the pad so none of it pokes through.
			var r := track.near
			var a_steps := int(LENGTH + 6.0)
			for ai in a_steps + 1:
				for ci in int(DEPTH + 5.0) + 1:
					var q := centre + flat * (ai - a_steps * 0.5) + right * (ci - DEPTH * 0.5 - 2.5)
					var col := int(round((q.x - r.x) / r.res))
					var row := int(round((q.z - r.z) / r.res))
					if col >= 0 and row >= 0 and col < r.cols and row < r.rows:
						r.lower_to(row, col, edge_p.y - 0.35)
			for along: float in [-0.33, 0.0, 0.33]:
				RoughGround.settle(Vector2(centre.x, centre.z) + Vector2(flat.x, flat.z) * along * LENGTH, 10.5)
			var spot := StaticBody3D.new()
			spot.transform = Transform3D(Basis(flat, Vector3.UP, right), Vector3(centre.x, edge_p.y - 0.12, centre.z))
			# Local axes: X along the road, Y up, Z away from the road.
			var pad := BoxMesh.new()
			pad.size = Vector3(LENGTH, 4.0, DEPTH)
			var pm := MeshInstance3D.new()
			pm.mesh = pad
			pm.material_override = gravel
			pm.position.y = -2.0
			spot.add_child(pm)
			var shape := BoxShape3D.new()
			shape.size = pad.size
			var cs := CollisionShape3D.new()
			cs.shape = shape
			cs.position.y = -2.0
			spot.add_child(cs)
			# Timber rail along the far edge and both ends, a bench, and a board naming the place.
			var st := _new_tool()
			var z_far := DEPTH * 0.5 - 0.35
			var x := -LENGTH * 0.5 + 0.4
			while x <= LENGTH * 0.5 - 0.3:
				_box(st, Vector3(x, 0.4, z_far), Vector3.RIGHT, Vector3.BACK, Vector3(0.16, 1.0, 0.16))
				x += 2.4
			for hgt: float in [0.42, 0.8]:
				_box(st, Vector3(0, hgt, z_far), Vector3.RIGHT, Vector3.BACK, Vector3(LENGTH - 0.6, 0.12, 0.06))
			_box(st, Vector3(-6.0, 0.45, z_far - 1.4), Vector3.RIGHT, Vector3.BACK, Vector3(1.9, 0.07, 0.45))
			_box(st, Vector3(-6.0, 0.75, z_far - 1.17), Vector3.RIGHT, Vector3.BACK, Vector3(1.9, 0.4, 0.06))
			for bx: float in [-6.8, -5.2]:
				_box(st, Vector3(bx, 0.22, z_far - 1.4), Vector3.RIGHT, Vector3.BACK, Vector3(0.08, 0.45, 0.4))
			for bx: float in [5.0, 6.6]:
				_box(st, Vector3(bx, 0.7, z_far - 0.5), Vector3.RIGHT, Vector3.BACK, Vector3(0.12, 1.5, 0.12))
			var furniture := _instance(spot, _commit(st, wood))
			furniture.visibility_range_end = 500.0
			var board := _new_tool()
			_box(board, Vector3(5.8, 1.1, z_far - 0.5), Vector3.RIGHT, Vector3.BACK, Vector3(1.9, 0.75, 0.06))
			_instance(spot, _commit(board, board_mat)).visibility_range_end = 500.0
			var holder := Node3D.new()
			holder.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(5.8, 0, z_far - 0.54))
			spot.add_child(holder)
			_label(holder, "VISTA POINT", Vector3(0, 1.1, 0), 0.2, Color(0.95, 0.9, 0.75))
			var rail_shape := BoxShape3D.new()
			rail_shape.size = Vector3(LENGTH, 1.0, 0.3)
			var rc := CollisionShape3D.new()
			rc.shape = rail_shape
			rc.position = Vector3(0, 0.5, z_far)
			spot.add_child(rc)
			root.add_child(spot)
			# Gravel apron over the verge, joining the pad to the shoulder so you can drive in.
			var apron := _new_tool()
			var half := int(LENGTH * 0.5 / track.spacing) - 1
			var hw := track.road_width * 0.5
			var lats := [hw + 0.7, hw + track.shoulder, _edge(track), _edge(track) + 0.3]
			var lift := Vector3.UP * 0.06
			for k in range(i - half, i + half):
				for s in lats.size() - 1:
					var a0 := _on_road(track, k, side, lats[s]) + lift
					var a1 := _on_road(track, k, side, lats[s + 1]) + lift
					var b0 := _on_road(track, k + 1, side, lats[s]) + lift
					var b1 := _on_road(track, k + 1, side, lats[s + 1]) + lift
					var quad: Array[Vector3] = [a0, b0, b1, a0, b1, a1]
					if (b0 - a0).cross(b1 - a0).y > 0.0:   # keep the visible face on top
						quad = [a0, b1, b0, a0, a1, b1]
					for v in quad:
						apron.add_vertex(v)
			_instance(root, _commit(apron, gravel)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# One to three parked cars, nose towards the view.
			var slots := [-11.0, -1.5, 2.0, 11.5]
			for sx: float in slots:
				if rng.randf() < 0.5:
					_parked_car(spot, Transform3D(Basis(Vector3.UP, PI + rng.randf_range(-0.06, 0.06)), Vector3(sx, 0.0, 0.6)), rng)
			scatter.block(centre.x, centre.z, int(ceil(LENGTH * 0.6 / scatter.raster.res)))
			if OS.get_cmdline_user_args().has("--list-houses"):
				print("VIEWPOINT at %d m, side %d" % [i * track.spacing, side])
			made += 1
			found = true
			break
		d += 2600.0 if found else 900.0


# ---------------------------------------------------------------- parked cars
static func _parked_car(parent: Node3D, xf: Transform3D, rng: RandomNumberGenerator) -> KnockableCar:
	var kind := KnockableCar.next_variant()
	if kind.is_empty():
		return null
	var body := KnockableCar.of_kind(kind, false, rng.randi(), PAINTS)
	body.transform = xf
	body.visual.limit_range(450.0)      # none of its parts need drawing from far away
	parent.add_child(body)
	return body


## Something that stands level at a place, stood on its four wheels on the ground there.
static func _on_slope(track: TrackData, at: Transform3D) -> Transform3D:
	const HALF := Vector2(0.72, 1.25)
	var under: Array[Vector3] = []
	for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var q := at * Vector3(k.x * HALF.x, 0.0, k.y * HALF.y)
		under.append(Vector3(q.x, track.near.height_at(q.x, q.z), q.z))
	var back := (under[2] + under[3] - under[0] - under[1]).normalized()
	var up := back.cross(under[1] + under[2] - under[0] - under[3]).normalized()
	return Transform3D(Basis(up.cross(back), up, back), (under[0] + under[1] + under[2] + under[3]) * 0.25)


static func _house_cars(track: TrackData, root: Node3D, house_spots: Array, rng: RandomNumberGenerator) -> void:
	for spot: Array in house_spots:
		if rng.randf() > 0.6:
			continue
		var xf: Transform3D = spot[0]
		var size: Vector3 = spot[1]
		# In front of the house, to one side of the door, parked across the front.
		var p := xf * Vector3((-1.0 if rng.randf() < 0.5 else 1.0) * size.x * 0.22, 0, size.z * 0.5 + 4.2)
		var g := track.near.height_at(p.x, p.z)
		if absf(g - xf.origin.y) > 0.45:
			continue   # the ground in front is too uneven to park on
		var holder := Node3D.new()
		holder.transform = _on_slope(track, Transform3D(xf.basis * Basis(Vector3.UP, PI * 0.5 + rng.randf_range(-0.2, 0.2)), Vector3(p.x, g, p.z)))
		root.add_child(holder)
		_parked_car(holder, Transform3D.IDENTITY, rng)
