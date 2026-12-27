extends SceneTree

func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var scene := load("res://scenes/Main.tscn") as PackedScene
	var main := scene.instantiate()
	var region := main.get_node("Region") as NavigationRegion3D
	main.remove_child(region)
	main.free()
	root.add_child(region)
	await physics_frame
	await physics_frame
	region.bake_navigation_mesh(false)
	var mesh := region.navigation_mesh
	var vertices := mesh.vertices
	var floor_polygons: Array[PackedInt32Array] = []
	for i in mesh.get_polygon_count():
		var poly := mesh.get_polygon(i)
		if vertices[poly[0]].y < 0.4:
			floor_polygons.append(poly)
	if floor_polygons.is_empty():
		push_error("No walkable floor")
		quit(1)
		return
	# Only the largest connected island is reachable without jumping.
	var largest: Array[PackedInt32Array] = []
	while not floor_polygons.is_empty():
		var island: Array[PackedInt32Array] = [floor_polygons.pop_back()]
		var index := 0
		while index < island.size():
			var triangle := island[index]
			index += 1
			for other in floor_polygons.duplicate():
				var shared := 0
				for vertex in other:
					if triangle.has(vertex):
						shared += 1
				if shared >= 2:
					island.append(other)
					floor_polygons.erase(other)
		if island.size() > largest.size():
			largest = island
	mesh.clear_polygons()
	for i in vertices.size():
		vertices[i].y = 0.0
	mesh.vertices = vertices
	for poly in largest:
		mesh.add_polygon(poly)
	print("Walkable polygons: ", mesh.get_polygon_count())
	quit(ResourceSaver.save(mesh, "res://world/plaza.tres"))
