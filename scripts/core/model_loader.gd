class_name ModelLoader
extends RefCounted
## Loads glTF (.glb) models at run time, so models dropped into mods/ work without an import step.


static func load_scene(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_warning("ModelLoader: cannot read %s" % path)
		return null
	return doc.generate_scene(state) as Node3D


## The first mesh found in a model, for props that are instanced many times.
static func first_mesh(path: String) -> Mesh:
	var scene := load_scene(path)
	if scene == null:
		return null
	var mesh := _find_mesh(scene)
	scene.free()
	return mesh


static func _find_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var m := _find_mesh(child)
		if m != null:
			return m
	return null
