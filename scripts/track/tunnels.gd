class_name Tunnels
extends Node3D
## The tunnels of a track that lists them ("tunnels" in track.json): closed tubes with walls, ceiling, lamps and
## front walls. Whoever has to know whether a place is inside asks Tunnels.depth_at().

const DEEP := 25.0              # metres from a mouth to where no daylight is left
const LAMP_EVERY := 12.0
const LAMP_COLOUR := Color(1.0, 0.92, 0.79)
const WARM := Color(1.0, 0.74, 0.40)       # old lamps along the walls of an underpass
const LAYER := 1 << 4           # what the lamps' real lights leave out: the walls work their light out themselves
const PIECE := 40               # metres of tube in one mesh
const WALK := 0.16              # the raised edge beside the carriageway
const FACE := 0.35              # how far a front wall stands above the ground behind it

static var _all: Array = []     # {at: Array of Vector3 along the floor, right, half, middle, height, box, open_ends}
static var roofs: Array = []    # where nothing falls: {at: middle of the floor, way: along it, long, wide, high: half of each, bridge}
static var here := 0.0          # how deep the camera is just now, for shaders and the weather

var track: TrackData
var _wall_mat: ShaderMaterial
var _front_mat: Material
var _night_lamps: Node3D
var _faces := PackedVector3Array()
var _ends := PackedVector3Array()      # the plates where a tube is not built any further


## How deep in a tunnel a place is: 0 in the open, 1 from 25 m inside.
static func depth_at(pos: Vector3) -> float:
	for t: Dictionary in _all:
		if not (t["box"] as AABB).has_point(pos):
			continue
		var at: PackedVector3Array = t["at"]
		var best := 0
		var least := INF
		for i in range(0, at.size(), 8):
			var d := Vector2(at[i].x - pos.x, at[i].z - pos.z).length_squared()
			if d < least:
				least = d
				best = i
		for i in range(maxi(best - 8, 0), mini(best + 9, at.size())):
			var d := Vector2(at[i].x - pos.x, at[i].z - pos.z).length_squared()
			if d < least:
				least = d
				best = i
		var way := (at[mini(best + 1, at.size() - 1)] - at[maxi(best - 1, 0)]).normalized()
		var off := pos - at[best]
		var along := best + off.dot(way)
		if along < 0.0 or along > at.size() - 1:
			continue
		if absf(off.x * -way.z + off.z * way.x) > float(t["half"]) + 0.5 or off.y < -2.0 or off.y > float(t["height"]) + 0.8:
			continue
		var from_end := minf(along, at.size() - 1 - along) if t["ours"] else along
		return clampf(from_end / DEEP, 0.0, 1.0)
	return 0.0


## How dry a place is under a tunnel's or a bridge's roof: 0 where it rains and snows, 1 well under one.
static func shelter(pos: Vector3) -> float:
	var most := depth_at(pos)
	for r: Dictionary in roofs:
		if not r["bridge"]:
			continue
		var off := pos - (r["at"] as Vector3)
		var way: Vector3 = r["way"]
		var along := absf(off.x * way.x + off.z * way.z)
		if along < r["long"] and absf(off.x * -way.z + off.z * way.x) < r["wide"] and absf(off.y - float(r["high"])) < float(r["high"]) + 1.0:
			most = maxf(most, clampf((float(r["long"]) - along) / 3.0, 0.0, 1.0))
	return most


## The boxes of air under roofs: bridges over the road, and the first stretch of every tunnel. The weather keeps its
## drops and flakes out of them.
static func _find_roofs(track_data: TrackData) -> void:
	for q: Array in track_data.info.get("covered", []):
		var a := track_data.frame_at(float(q[0]), 0.0).origin
		var b := track_data.frame_at(float(q[1]), 0.0).origin
		var high := 5.0
		for l: Array in track_data.info.get("bridge_lamps", []):
			var lamp := Vector3(l[0], l[1], l[2])
			if lamp.distance_to((a + b) * 0.5) < a.distance_to(b) * 0.5 + 5.0:
				high = maxf(lamp.y - (a.y + b.y) * 0.5 + (0.9 if l.size() > 5 else 0.0), 3.0)        # lamps on walls hang lower, and drops shall end inside the deck, not below it
				break
		_roof(a, b, 26.0, high + 0.6, true)


static func _roof(a: Vector3, b: Vector3, wide: float, high: float, bridge: bool) -> void:
	roofs.append({"at": (a + b) * 0.5, "way": Vector3(b.x - a.x, 0.0, b.z - a.z).normalized(), "long": a.distance_to(b) * 0.5, "wide": wide, "high": high * 0.5, "bridge": bridge})


static func open(track_data: TrackData) -> Tunnels:
	_all.clear()
	roofs.clear()
	here = 0.0
	_find_roofs(track_data)
	var list: Array = track_data.info.get("tunnels", [])
	if list.is_empty():
		return null
	var t := Tunnels.new()
	t.name = "Tunnels"
	t.track = track_data
	t._make(list)
	return t


func _exit_tree() -> void:
	_all.clear()
	roofs.clear()
	here = 0.0


func _make(list: Array) -> void:
	_wall_mat = ShaderMaterial.new()
	_wall_mat.shader = load("res://shaders/tunnel.gdshader")
	_wall_mat.set_shader_parameter("lamp_every", LAMP_EVERY)
	_wall_mat.set_shader_parameter("lamp_colour", LAMP_COLOUR)
	Tex.bind(_wall_mat, {"concrete_d": "concrete_wall_008_diff", "concrete_n": "concrete_wall_008_nor"})
	_front_mat = RoadBuilder.concrete_material()
	var lamps: Array[Transform3D] = []
	for q: Dictionary in list:
		var mat := _wall_mat.duplicate() as ShaderMaterial
		var height := float(q["height"])
		var box := String(q["shape"]) == "box"
		var way := _line(q)
		var at: PackedVector3Array = way[0]
		var right: PackedVector3Array = way[1]
		var half: PackedFloat32Array = way[2]
		var widest := 0.0
		for h in half:
			widest = maxf(widest, h)
		var bounds := AABB(at[0], Vector3.ZERO)
		for p in at:
			bounds = bounds.expand(p)
		_all.append({"at": at, "ours": q["ours"], "half": widest, "height": height, "box": bounds.grow(widest + 2.0)})
		for from: int in [0, 30]:
			var to := mini(from + 30, at.size() - 1)
			if from < to:
				# Into the ground at both sides, as the tube may bend: a drop beside the wall would show inside.
				_roof(at[from], at[to], widest + 3.0, height + 2.0, false)
				if q["ours"]:
					_roof(at[at.size() - 1 - from], at[at.size() - 1 - to], widest + 3.0, height + 2.0, false)
		mat.set_shader_parameter("lamp_at", Vector2(minf(2.3, half[0] * 0.4), height - 0.5 if box else height - 0.62))
		var cells := []
		var edge := []              # where our own carriageway ends, where it does not follow from the tube's width
		if box:
			var wall := float(q["wall"])
			var axis := float(q["axis"])
			# Two carriageways beside each other with a wall between them.
			cells = [[-wall + 0.3 - axis, widest, false], [-widest, -wall - 0.3 - axis, true]]
			edge = [-axis - track.width_at(int(q["from"]) + 20) * 0.5, -axis + track.width_at(int(q["from"]) + 20) * 0.5]
		else:
			cells = [[0.0, 0.0, not q["ours"]]]
		for c: Array in cells:
			c.append_array(edge)
			for from in range(0, at.size() - 1, PIECE):
				_piece(q, at, right, half, from, mini(from + PIECE, at.size() - 1), c, height, box, mat)
			var mid := (float(c[0]) + float(c[1])) * 0.5 if box else 0.0
			for i in range(6, at.size() - 3, int(LAMP_EVERY)):
				var up := Vector3.UP
				var ahead := up.cross(right[i]).normalized()
				for s: float in [-1.0, 1.0]:
					lamps.append(Transform3D(Basis(right[i], up, right[i].cross(up)), at[i] + right[i] * (mid + s * minf(2.3, half[i] * 0.4)) + up * (height - 0.42 - (0.0 if box else 0.12))))
				if q["ours"] and not c[2]:
					_light(at[i] + right[i] * mid + up * (height - 1.0))
		if box:
			_front_of_wall(at, right, float(q["wall"]) + float(q["axis"]), height)
		for k in (q["mouths"] as Array).size():
			_front(q, q["mouths"][k], String((q["front"] as Array)[k]), height, box)
		_floor(q)
		if q["ours"]:
			_probes(at, right, widest, height)
		else:
			_end(at, right, half, height, mat)
	_lamps(lamps)
	_under_bridges(track.info.get("bridge_lamps", []))
	# Beside the legs of a bridge a car slides along a smooth unseen wall, or it would wind itself round one of them.
	for line: Array in track.info.get("bridge_guards", []):
		for k in line.size() - 1:
			var a := Vector3(line[k][0], line[k][1] - 0.6, line[k][2])
			var b := Vector3(line[k + 1][0], line[k + 1][1] - 0.6, line[k + 1][2])
			var up := Vector3.UP * 3.4
			_faces.append_array([a, b, b + up, a, b + up, a + up])
	var body := StaticBody3D.new()
	body.collision_layer = 1 | Breakables.GROUND
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
	_faces = PackedVector3Array()
	if not _ends.is_empty():
		var stop := StaticBody3D.new()
		stop.add_to_group("tunnel_end")
		var plate := ConcavePolygonShape3D.new()
		plate.backface_collision = true
		plate.set_faces(_ends)
		var ps := CollisionShape3D.new()
		ps.shape = plate
		stop.add_child(ps)
		add_child(stop)
		_ends = PackedVector3Array()


## A floor to drive on where a tube goes on further than it is built ("floor": points along its middle). Nobody sees it.
func _floor(q: Dictionary) -> void:
	var line: Array = q.get("floor", [])
	var half := float(q["half"]) if q.has("half") else 0.0
	var before := []
	for k in line.size():
		var p := Vector3(line[k][0], line[k][1], line[k][2])
		var a: Array = line[maxi(k - 1, 0)]
		var b: Array = line[mini(k + 1, line.size() - 1)]
		var side := Vector3(float(b[0]) - float(a[0]), 0.0, float(b[2]) - float(a[2])).cross(Vector3.UP).normalized() * half
		var row := [p - side, p + side]
		if k > 0:
			_faces.append_array([before[0], row[0], row[1], before[0], row[1], before[1]])
		before = row


## The middle of a tube's floor every metre, which way is right there, and half its width.
func _line(q: Dictionary) -> Array:
	var at := PackedVector3Array()
	var right := PackedVector3Array()
	var half := PackedFloat32Array()
	if q["ours"]:
		var axis := float(q.get("axis", 0.0))
		for i in range(int(q["from"]), int(q["to"]) + 1):
			var r := track.tangent(i).cross(Vector3.UP).normalized()
			at.append(track.points[i] + r * axis + Vector3.UP * axis * tan(track.bank[i]))
			right.append(r)
			half.append(float(q["half"]) if q.has("half") else track.width_at(i) * 0.5 + 0.9)
	else:
		var pts: Array = q["line"]
		for k in pts.size() - 1:
			var a := Vector3(pts[k][0], pts[k][1], pts[k][2])
			var b := Vector3(pts[k + 1][0], pts[k + 1][1], pts[k + 1][2])
			for j in 3:
				at.append(a.lerp(b, j / 3.0))
				right.append((b - a).cross(Vector3.UP).normalized())
				half.append(float(q["half"]))
	return [at, right, half]


## Height of the vault above the floor, so far from the middle.
static func _vault(x: float, half: float, height: float) -> float:
	return 3.0 + (height - 3.0) * sqrt(maxf(1.0 - x * x / (half * half), 0.0))


## The outline of a tube at one place: [right of the middle, above the floor], going round from left to right.
func _outline(half: float, height: float, cell: Array, box: bool, road: float) -> Array:
	var out := []
	if box:
		var l := float(cell[0])
		var r := float(cell[1])
		var a := l + 0.9 if cell[2] else float(cell[3])
		var b := r - 0.5 if cell[2] else float(cell[4])        # narrow beside the middle wall: the inner lane runs close to it
		out = [Vector2(a, -0.5), Vector2(a, WALK), Vector2(l, WALK), Vector2(l, 3.0), Vector2(l, height), Vector2((l + r) * 0.5, height), Vector2(r, height), Vector2(r, 3.0), Vector2(r, WALK), Vector2(b, WALK), Vector2(b, -0.5)]
	else:
		out = [Vector2(-road, -0.5), Vector2(-road, WALK), Vector2(-half, WALK)]
		for k in 17:
			var a := PI * (1.0 - k / 16.0)
			out.append(Vector2(cos(a) * half, 3.0 + sin(a) * (height - 3.0)))
		out.append_array([Vector2(half, WALK), Vector2(road, WALK), Vector2(road, -0.5)])
	if cell[2]:
		out[-1] = Vector2((out[-1] as Vector2).x, 0.0)
		out[0] = Vector2((out[0] as Vector2).x, 0.0)
		out.append(out[0])       # the floor of the other carriageway belongs to the tube
	return out


func _piece(q: Dictionary, at: PackedVector3Array, right: PackedVector3Array, half: PackedFloat32Array, from: int, to: int, cell: Array, height: float, box: bool, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := []
	for i in range(from, to + 1, 4) if (to - from) % 4 == 0 else range(from, to + 1):
		rows.append(i)
	var n := 0
	var count := at.size() - 1
	for j in rows.size() - 1:
		var a: int = rows[j]
		var b: int = rows[j + 1]
		var oa := _outline(half[a], height, cell, box, half[a] - 0.9)
		var ob := _outline(half[b], height, cell, box, half[b] - 0.9)
		var s := 0.0
		for k in oa.size() - 1:
			var p: Array = [oa[k], oa[k + 1], ob[k + 1], ob[k]]
			var len := (oa[k + 1] as Vector2).distance_to(oa[k])
			var flat: Vector2 = ((oa[k + 1] as Vector2) - (oa[k] as Vector2)).orthogonal().normalized()
			if flat.dot(Vector2((float(cell[0]) + float(cell[1])) * 0.5, height * 0.5) - (oa[k] as Vector2)) < 0.0:
				flat = -flat
			var floor_part: bool = k == oa.size() - 2 and cell[2]
			var edge_part: bool = not floor_part and maxf((oa[k] as Vector2).y, (oa[k + 1] as Vector2).y) <= WALK + 0.01
			for v in 4:
				var i := a if v < 2 else b
				var o: Vector2 = p[v]
				var m := flat
				if not box and o.y >= 3.0:
					m = -Vector2(o.x / (half[i] * half[i]), (o.y - 3.0) / ((height - 3.0) * (height - 3.0))).normalized()
				st.set_normal((right[i] * m.x + Vector3.UP * m.y).normalized())
				st.set_tangent(Plane(right[i].cross(Vector3.UP).normalized() * -1.0, 1.0))
				st.set_uv(Vector2(s + (len if v == 1 or v == 2 else 0.0), float(i)))
				st.set_uv2(o)
				var inside := float(i) if not q["ours"] else minf(i, count - i)
				st.set_color(Color(1.0 if floor_part else 0.0, 1.0 if edge_part else 0.0, clampf(inside / 6.0, 0.35, 1.0)))
				st.add_vertex(at[i] + right[i] * o.x + Vector3.UP * o.y)
			for v: int in [0, 1, 2, 0, 2, 3]:
				st.add_index(n + v)
				var i := a if v < 2 else b
				var o: Vector2 = p[v]
				_faces.append(at[i] + right[i] * o.x + Vector3.UP * o.y)
			n += 4
			s += len
	# The walks end in a face at both mouths, or one would look into them.
	for i: int in ([0] if from == 0 else []) + ([count] if to == count else []):
		var o := _outline(half[i], height, cell, box, half[i] - 0.9)
		var r := o.size() - (4 if cell[2] else 3)
		for w: Array in [[o[2], o[1]], [o[r + 1], o[r]]]:
			var l := minf((w[0] as Vector2).x, (w[1] as Vector2).x)
			var e := maxf((w[0] as Vector2).x, (w[1] as Vector2).x)
			var p := [Vector2(l, -0.5), Vector2(l, WALK), Vector2(e, WALK), Vector2(e, -0.5)]
			for v: Vector2 in p:
				st.set_normal((right[i].cross(Vector3.UP) * (1.0 if i == 0 else -1.0)).normalized())
				st.set_tangent(Plane(right[i], 1.0))
				st.set_uv(Vector2(v.x, float(i)))
				st.set_uv2(v)
				st.set_color(Color(0.0, 1.0, 0.35))
				st.add_vertex(at[i] + right[i] * v.x + Vector3.UP * v.y)
			for v: int in [0, 1, 2, 0, 2, 3]:
				st.add_index(n + v)
			n += 4
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = LAYER
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(mi)


## Real light for the road and what drives on it.
func _light(place: Vector3, under: Node3D = self, colour := LAMP_COLOUR) -> void:
	var l := OmniLight3D.new()
	l.position = place
	l.omni_range = 15.0
	l.omni_attenuation = 1.1
	l.light_color = colour
	l.light_energy = 3.6
	l.light_specular = 0.25
	l.light_cull_mask = 0xFFFFF & ~LAYER
	l.distance_fade_enabled = true
	l.distance_fade_begin = 110.0
	l.distance_fade_length = 50.0
	l.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	under.add_child(l)


## Lamps under the bridges over the road ("bridge_lamps": pairs of [x, y, z, way of the road x, z]), lit with the street lamps.
## A sixth number 1 stands for yellowish ones along the walls that burn by day too.
func _under_bridges(list: Array) -> void:
	if list.is_empty():
		return
	_night_lamps = Node3D.new()
	_night_lamps.visible = false
	add_child(_night_lamps)
	var where: Array[Transform3D] = []
	var on_walls: Array[Transform3D] = []
	for k in list.size():
		var p := Vector3(list[k][0], list[k][1], list[k][2])
		var way := Vector3(list[k][3], 0.0, list[k][4]).normalized()
		var there := Transform3D(Basis(way.cross(Vector3.UP), Vector3.UP, -way), p)
		if (list[k] as Array).size() > 5:
			on_walls.append(there)
			if k % 2 == 1:
				# One light for a pair: it reaches both walls.
				var mid := p.lerp(Vector3(list[k - 1][0], list[k - 1][1], list[k - 1][2]), 0.5)
				_light(mid - Vector3.UP * 0.4, self, WARM)
			continue
		where.append(there)
		if k % 2 == 1:
			_light(p.lerp(Vector3(list[k - 1][0], list[k - 1][1], list[k - 1][2]), 0.5) - Vector3.UP * 0.5, _night_lamps)
	_lamps(where, _night_lamps)
	if not on_walls.is_empty():
		_lamps(on_walls, self, Vector3(0.24, 0.20, 0.42), WARM)


## 0 by day, 1 at night.
func set_night(amount: float) -> void:
	if _night_lamps != null:
		_night_lamps.visible = amount > 0.45


func _lamps(where: Array[Transform3D], under: Node3D = self, size := Vector3(0.34, 0.12, 1.5), colour := LAMP_COLOUR) -> void:
	var box := BoxMesh.new()
	box.size = size
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.2, 0.2, 0.2)
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 7.0
	box.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = where.size()
	for k in where.size():
		mm.set_instance_transform(k, where[k])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	under.add_child(mi)


## Inside, the sky's light is replaced by the glow of the lit walls.
func _probes(at: PackedVector3Array, right: PackedVector3Array, half: float, height: float) -> void:
	const LONG := 44.0
	var n := maxi(roundi((at.size() - 8.0) / 38.0), 1)
	for k in n:
		var i := int((k + 0.5) / n * (at.size() - 1))
		var p := ReflectionProbe.new()
		p.size = Vector3(half * 2.0 + 5.0, height + 4.0, maxf(LONG, (at.size() - 1.0) / n + 6.0))
		p.origin_offset = Vector3(0.0, 0.0, 0.0)
		p.blend_distance = 1.5
		p.interior = true
		p.box_projection = false
		p.enable_shadows = false
		p.update_mode = ReflectionProbe.UPDATE_ONCE
		p.max_distance = 60.0
		p.cull_mask = LAYER
		p.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		p.ambient_color = LAMP_COLOUR
		p.ambient_color_energy = 0.2
		p.transform = Transform3D(Basis(right[i], Vector3.UP, right[i].cross(Vector3.UP)), at[i] + Vector3.UP * (height * 0.5 - 1.0))
		add_child(p)


## The other carriageway's tubes are only as long as one can look into them.
func _end(at: PackedVector3Array, right: PackedVector3Array, half: PackedFloat32Array, height: float, _mat: Material) -> void:
	var i := at.size() - 1
	var quad := QuadMesh.new()
	quad.size = Vector2(half[i] * 2.2, height * 1.2)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.045, 0.04)
	m.emission_enabled = true
	m.emission = Color(0.05, 0.04, 0.03)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.transform = Transform3D(Basis(right[i], Vector3.UP, right[i].cross(Vector3.UP)), at[i] + Vector3.UP * height * 0.5)
	for f: Vector3 in quad.get_faces():       # and closed to whoever drives in there; the traffic goes through
		_ends.append(mi.transform * f)
	add_child(mi)


func _front_of_wall(at: PackedVector3Array, right: PackedVector3Array, off: float, height: float) -> void:
	for i: int in [0, at.size() - 1]:
		_box(Transform3D(Basis(right[i], Vector3.UP, right[i].cross(Vector3.UP)), at[i] + right[i] * -off + Vector3.UP * (height * 0.5 - 0.3)), Vector3(0.62, height + 0.6, 0.5))


func _box(where: Transform3D, size: Vector3, solid := true) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _front_mat
	mi.transform = where
	add_child(mi)
	if solid:
		for f: Vector3 in mesh.get_faces():
			_faces.append(where * f)


## The wall a tube opens in: from the opening up to a little above the ground behind it.
func _front(q: Dictionary, m: Dictionary, kind: String, height: float, box: bool) -> void:
	var place := Vector3(m["place"][0], m["place"][1], m["place"][2])
	var way := Vector3(m["way"][0], 0.0, m["way"][1]).normalized()
	var side := way.cross(Vector3.UP).normalized()
	var half := float(m["half"])
	var tops: Array = m["top"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xs: Array[float] = []
	for t: Array in tops:
		xs.append(float(t[0]))
	for k in 25:
		xs.append(-half + 2.0 * half * k / 24.0)
	xs.append_array([-half - 0.001, half + 0.001])
	xs.sort()
	var thick := 0.5
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
		for p: Vector3 in [a, b, c, a, c, d]:
			st.add_vertex(p)
			_faces.append(p)
	var last := []
	for x in xs:
		var j := clampi(int(x - float(tops[0][0])), 0, tops.size() - 2)
		var f := clampf(x - float(tops[j][0]), 0.0, 1.0)
		var behind := lerpf(float(tops[j][1]), float(tops[j + 1][1]), f)
		var before := lerpf(float(tops[j][2]), float(tops[j + 1][2]), f)
		var top := behind + lerpf(-0.4, FACE, smoothstep(0.3, 1.2, behind - before))      # it ends in the ground where the two meet
		var low := before - 0.6
		if absf(x) <= half:
			low = place.y + (height if box else _vault(x, half, height))
		top = maxf(top, low + 0.05)
		var p := place + side * x - way * thick
		var now := [Vector3(p.x, low, p.z), Vector3(p.x, top, p.z)]
		if not last.is_empty():
			quad.call(last[0], last[1], now[1], now[0])
			quad.call(last[1], last[1] + way * thick * 1.2, now[1] + way * thick * 1.2, now[1])
			quad.call(last[1] + way * thick * 1.2, last[1] + way * thick * 1.2 - Vector3.UP * 1.0, now[1] + way * thick * 1.2 - Vector3.UP * 1.0, now[1] + way * thick * 1.2)
			quad.call(last[0], now[0], now[0] + way * (thick + 0.2), last[0] + way * (thick + 0.2))
		last = now
	for s: float in [-1.0, 1.0]:       # the sides of the opening, through the wall's thickness
		var p := place + side * s * half
		var h := height if box else 3.0
		quad.call(p - way * thick, p - way * thick + Vector3.UP * h, p + way * 0.2 + Vector3.UP * h, p + way * 0.2)
	if kind == "collar":
		# A ring of concrete stands out from the wall round the opening.
		var prev := []
		for k in 33:
			var a := PI * (1.0 - k / 32.0)
			var row := []
			for r: Array in [[0.0, 0.0], [0.0, 1.3], [0.55, 1.3], [0.55, 0.0]]:
				var o := Vector2(cos(a) * (half + float(r[0])), 3.0 + sin(a) * (height - 3.0 + float(r[0])))
				row.append(place + side * o.x + Vector3.UP * o.y - way * (thick + float(r[1])))
			if k == 0 or k == 32:
				var foot := row.map(func(v: Vector3) -> Vector3: return Vector3(v.x, place.y - 0.8, v.z))
				if k == 0:
					for e in 3:
						quad.call(foot[e], foot[e + 1], row[e + 1], row[e])
				else:
					for e in 3:
						quad.call(row[e], row[e + 1], foot[e + 1], foot[e])
			if not prev.is_empty():
				for e in 3:
					quad.call(prev[e], prev[e + 1], row[e + 1], row[e])
			prev = row
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := (_front_mat as BaseMaterial3D).duplicate() as BaseMaterial3D
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(mi)
	if kind == "beams":
		# Beams across the cut before the tunnel take the eye down from daylight.
		for k in 6:
			var p := place - way * (1.8 + k * 2.3)
			var b := Basis(side, Vector3.UP, side.cross(Vector3.UP))
			_box(Transform3D(b, p + Vector3.UP * (height + 0.4)), Vector3(half * 2.0 + 1.8, 0.9, 0.7))
			for s: float in [-1.0, 1.0]:
				_box(Transform3D(b, p + side * s * (half + 0.5) + Vector3.UP * (height * 0.5 - 0.5)), Vector3(0.7, height + 1.0, 0.7))
