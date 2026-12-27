extends SceneTree

func _initialize() -> void:
	for key in ["Pigeon", "Glock18", "USP", "Fold"]:
		var file := "res://art/%s.glb" % key
		if not FileAccess.file_exists(file):
			continue
		var doc := GLTFDocument.new()
		var data := GLTFState.new()
		assert(doc.append_from_file(file, data) == OK)
		var imported := doc.generate_scene(data)
		var root_node := Node3D.new()
		root_node.name = "Bird" if key == "Pigeon" else key
		for n in imported.find_children("*", "MeshInstance3D", true, false):
			var part := MeshInstance3D.new()
			part.name = String(n.name).trim_suffix("_001")
			part.transform = n.transform
			var path := "res://models/%s_%s.res" % [key, n.name]
			var mesh: ArrayMesh = n.mesh
			assert(ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) == OK)
			part.mesh = load(path)
			root_node.add_child(part)
			part.owner = root_node
			print(part.name, " ", part.transform.origin, " ", part.get_aabb())
		if key == "Fold":
			imported.free()
			root_node.free()
			continue
		var packed := PackedScene.new()
		assert(packed.pack(root_node) == OK)
		assert(ResourceSaver.save(packed, "res://scenes/%s.tscn" % root_node.name) == OK)
		root_node.free()
		imported.free()
	quit()
