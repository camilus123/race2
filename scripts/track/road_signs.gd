class_name RoadSigns
extends RefCounted
## European roadside signs and marker posts, for tracks whose places.json lists them. All faces lie in one
## picture (signs.png in the track's folder, drawn by tools/signbuilder/build_signs.py), so every sign has the
## same material. They fold and knock over like the coast's (see Breakables).

const OUT := 1.45               # metres beyond the lane edge
const POST_EVERY := 50.0        # metres between marker posts, half of that in bends
const SEEN_TO := 420.0

const FACE := """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D faces : source_color, filter_linear_mipmap_anisotropic;
void fragment() {
	vec4 c = texture(faces, UV);
	if (c.a < 0.5) {
		discard;
	}
	ALBEDO = FRONT_FACING ? c.rgb * 0.9 : vec3(0.33, 0.34, 0.35);
	ROUGHNESS = 0.5;
	METALLIC = FRONT_FACING ? 0.0 : 0.4;
}
"""


static func build(track: TrackData, root: Node3D) -> void:
	var places := Data.load_json(track.folder.path_join(String(track.info.get("places", ""))))
	var faces: Dictionary = places.get("faces", {})
	if faces.is_empty():
		return
	var mat := ShaderMaterial.new()
	var size := Vector2.ONE
	var path := Data.resolve(track.folder.path_join("signs.png"))
	var img := Image.load_from_file(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path)
	if img == null:
		push_error("RoadSigns: cannot read %s" % path)
		return
	size = img.get_size()
	if DisplayServer.get_name() != "headless":
		img.generate_mipmaps()
		mat.shader = Shader.new()
		mat.shader.code = FACE
		mat.set_shader_parameter("faces", ImageTexture.create_from_image(img))
	var steel := RoadFurniture._mat(Color(0.5, 0.52, 0.52), 0.5, 0.6)
	var made := {}
	var last: Node3D = null
	var last_at := -100.0
	for s: Array in places.get("signs", []):
		var back: bool = String(s[s.size() - 1]) == "back"
		var words: Array = [s[0], s[2]]
		if s.size() > 3 and not String(s[3]) in ["", "back"]:
			words.append(s[3])
		var stacked := 0.0
		if last != null and absf(float(s[1]) - last_at) < 0.5 and not back:
			stacked = 0.68          # two on one post
		last = _sign(track, root, faces, size, mat, steel, made, "|".join(words), float(s[1]), back, stacked)
		last_at = float(s[1])
	# A board with its number and height stands ahead of every numbered hairpin, on the right.
	for h: Array in places.get("hairpins", []):
		_sign(track, root, faces, size, mat, steel, made, "hairpin|%d|%d m" % [int(h[0]), int(h[2])], float(h[1]) - 26.0, false, 0.0)


static func _sign(track: TrackData, root: Node3D, faces: Dictionary, sheet: Vector2, mat: Material, steel: Material, made: Dictionary, name: String, d: float, back: bool, up: float) -> Node3D:
	if not faces.has(name):
		push_error("RoadSigns: no face '%s'" % name)
		return null
	var f: Array = faces[name]
	var wide := float(f[4])
	var tall := float(f[5])
	var side := -1.0 if back else 1.0
	# On open ground beside the road: not on a bridge or across the way into a car park.
	var i := track.index_at(d)
	for k in 40:
		if not track.is_bridge(i) and not track.joins(i, side):
			break
		i = clampi(i + (1 if back else -1), 0, track.count() - 1)
	var height := 1.95 + tall * 0.5 if not name.begins_with("hairpin") else 1.75
	height += up
	if not made.has(name):
		var mesh := ArrayMesh.new()
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		var w := wide * 0.5
		var h := tall * 0.5
		var uv := Rect2(Vector2(f[0], f[1]) / sheet, Vector2(f[2], f[3]) / sheet)
		a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-w, -h, 0), Vector3(-w, h, 0), Vector3(w, h, 0), Vector3(w, -h, 0)])
		a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
		a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(uv.position.x, uv.end.y), uv.position, Vector2(uv.end.x, uv.position.y), uv.end])
		a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(0, mat)
		var st := RoadFurniture._new_tool()
		var posts: Array = [0.0] if wide < 1.5 else [-w * 0.7, w * 0.7]
		for x: float in posts:
			RoadFurniture._box(st, Vector3(x, (tall * 0.4 - height - 1.0) * 0.5, -0.045), Vector3.RIGHT, Vector3.BACK, Vector3(0.06, tall * 0.4 + height + 1.0, 0.06))
		made[name] = RoadFurniture._commit(st, steel, mesh)
	var e := track.edges_at(i, side)
	var lateral := maxf(minf(track.width_at(i) * 0.5 + OUT, e.y - 0.12), track.width_at(i) * 0.5 + 0.35)
	var t := track.tangent(i) * (-1.0 if back else 1.0)
	var holder := Node3D.new()
	# +Z looks at the drivers it is for; turned a little towards the road.
	holder.transform = Transform3D(Basis.looking_at(Vector3(t.x, 0, t.z).normalized(), Vector3.UP) * Basis(Vector3.UP, -0.08), RoadFurniture._on_road(track, i, side, lateral))
	var mi := MeshInstance3D.new()
	mi.mesh = made[name]
	mi.position = Vector3(0, height, 0)
	mi.visibility_range_end = SEEN_TO
	holder.add_child(mi)
	root.add_child(holder)
	RoadFurniture.breakable.append({"node": holder, "h": height + tall * 0.5})
	return holder


## White posts with a slanting black band. The eye a driver sees is red on the right and white on the left, so
## each post has one of each and the ones on the left are turned about.
static func marker_posts(track: TrackData, root: Node3D) -> void:
	var st := RoadFurniture._new_tool()
	RoadFurniture._box(st, Vector3(0, 0.45, 0), Vector3.RIGHT, Vector3.BACK, Vector3(0.12, 1.2, 0.07))
	var mesh := RoadFurniture._commit(st, RoadFurniture._mat(Color(0.88, 0.88, 0.86), 0.6))
	var band := RoadFurniture._new_tool()
	RoadFurniture._box(band, Vector3(0, 0.83, 0), Vector3(1, 0.35, 0), Vector3.BACK, Vector3(0.125, 0.24, 0.076))
	RoadFurniture._commit(band, RoadFurniture._mat(Color(0.03, 0.03, 0.03), 0.6), mesh)
	for z: float in [1.0, -1.0]:
		var eye := RoadFurniture._new_tool()
		RoadFurniture._box(eye, Vector3(0, 0.83, 0.036 * z), Vector3.RIGHT, Vector3.BACK, Vector3(0.05, 0.17, 0.012))
		var col := Color(0.85, 0.05, 0.03) if z > 0.0 else Color(0.9, 0.9, 0.86)
		var glow := RoadFurniture._mat(col, 0.3)
		glow.emission_enabled = true
		glow.emission = col
		glow.emission_energy_multiplier = 0.35
		RoadFurniture._commit(eye, glow, mesh)
	var xfs: Array[Transform3D] = []
	var step := track.steps(POST_EVERY * 0.5)
	for k in range(1, track.count() / step):
		var i := k * step
		if i >= track.count() - 5 or track.is_bridge(i) or (k % 2 == 1 and track.curvature[i] < 1.0 / 90.0):
			continue
		var t := track.tangent(i)
		for side: float in [-1.0, 1.0]:
			var e := track.edges_at(i, side)
			var lateral := track.width_at(i) * 0.5 + 1.1
			if e.y >= lateral and not track.joins(i, side) and Walls.inside_of(track, i) != side:
				xfs.append(Transform3D(Basis.looking_at(Vector3(t.x, 0, t.z).normalized() * side, Vector3.UP), RoadFurniture._on_road(track, i, side, lateral)))
	RoadFurniture._multimesh(root, mesh, xfs, 16, 320.0, false, 1.05)
