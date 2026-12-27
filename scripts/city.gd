extends Node3D

# All decoration is deterministic and outside the navigation bake.
var rng := RandomNumberGenerator.new()
const Surfaces := preload("res://scripts/surfaces.gd")
var batches := [[], [], [], [], [], [], []]
var side := Transform3D.IDENTITY

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Surfaces.apply($"../Region")
	rng.seed = 3817
	paving()
	kiosks()
	for i in 4:
		side = Transform3D(Basis(Vector3.UP, i * PI / 2.0), Vector3.ZERO)
		for j in 6:
			facade(-18.75 + 7.5 * j, j)
		for x in [-12.0, 12.0]:
			tree(x, -14)
		for x in [-7.0, 7.0]:
			lantern(x)
	side = Transform3D.IDENTITY
	for marker in $"../Crumbs".get_children():
		for j in 9:
			var offset := Vector3(randn(0.34), 0.066, randn(0.34))
			box(marker.position + offset, Vector3(0.13, 0.12, 0.15), "e29131" if j % 3 else "ffce60", randn(2))
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 9
	sphere.rings = 5
	var cylinder := CylinderMesh.new()
	cylinder.height = 1.0
	cylinder.top_radius = 0.5
	cylinder.bottom_radius = 0.5
	cylinder.radial_segments = 10
	flush(0, BoxMesh.new())
	flush(1, sphere)
	flush(2, cylinder)
	flush(3, BoxMesh.new())
	flush(4, BoxMesh.new())
	flush(5, SphereMesh.new())
	flush(6, BoxMesh.new())
	batches.clear()

func randn(amount: float) -> float:
	return rng.randf_range(-amount, amount)

func pick(items: Array) -> String:
	return items[rng.randi_range(0, items.size() - 1)]

func box(pos: Vector3, size: Vector3, color: String, yaw := 0.0, kind := 0) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(size)
	batches[kind].append([side * Transform3D(basis, pos), Color(color).darkened(0.18)])

func flush(index: int, mesh: PrimitiveMesh) -> void:
	var mat := StandardMaterial3D.new()
	if index in [0, 3]:
		mat = Surfaces.stone(Color.WHITE, 0.78, 1.45 if index == 3 else 0.61, 0.3)
	elif index == 4:
		mat.metallic = 0.62
		mat.roughness = 0.24
	elif index == 6:
		mat.emission_enabled = true
		mat.emission = Color("ffbe75")
		mat.emission_energy_multiplier = 2.1
	elif index == 5:
		mesh.radial_segments = 5
		mesh.rings = 2
		mat.backlight_enabled = true
		mat.backlight = Color(0.18, 0.23, 0.08)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true

	mesh.material = mat
	# A world-sized MultiMesh renders all four blocks even when the camera
	# only sees one. Give each neighbourhood its own culling bounds.
	var cells := {}
	for item in batches[index]:
		var p: Vector3 = item[0].origin
		var key := Vector2i(floori(p.x / 12.0), floori(p.z / 12.0))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(item)
	for items in cells.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = mesh
		batch.instance_count = items.size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, items[i][0])
			batch.set_instance_color(i, items[i][1])
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		# The ground and tree crowns already cast the broad shadows.
		if index in [3, 5, 6]:
			group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if index == 5:
			group.add_to_group("leaf_detail")
		add_child(group)

func paving() -> void:
	# Dark asphalt strip outside the staggered granite courses.
	for row in range(-40, 40):
		for col in range(-18, 18):
			var x := col + 0.5 + 0.5 * (row & 1)
			if abs(x) > 17.5:
				continue
			var color := pick(["b4aea3","bdb8af","bbb6a8","c2bdb2","c9c4ba"])
			if abs(row + 0.5) in [20.5, 21.5] or abs(x) in [10.0, 10.5, 11.0]:
				color = "8b8780"
			box(Vector3(x,-0.02,row*0.45+0.225),Vector3(0.988,0.052,0.439),color,0,3)
	for i in 4:
		side = Transform3D(Basis(Vector3.UP, i * PI/2), Vector3.ZERO)
		for j in range(-18,18):
			box(Vector3(j+0.5,0,-18.1),Vector3(0.983,0.078,0.24),"cbc0a9",0,3)
	side = Transform3D.IDENTITY
	for i in 180:
		box(Vector3(randn(19), 0.008, randn(19)), Vector3(0.087, 0.009, 0.16), pick(["bd6941","eca137","edb747"]), randn(3))
	for x in range(-4, 4):
		for z in 4:
			box(Vector3(x+0.5, 0.974, 10+z), Vector3(0.985, 0.02, 0.98), pick(["b0ada1","aba594","c4baa1"]),0,3)
	for i in 7:
		box(Vector3(0.22 + randn(0.3), 1.013, 11.61 + randn(0.22)), Vector3(0.066, 0.059, 0.077), "da8322", randn(3))

func tree(x: float, z: float) -> void:
	for i in 11:
		var size := 1.57 + randn(0.4)
		var p := Vector3(x + randn(1.36), 4.15 + randn(0.89), z + randn(1.2))
		box(p, Vector3(size, size * 1.16, size), pick(["375231","748240","344c27","586d33","3b6338"]), randn(3), 1)
		for j in 58:
			var normal := Vector3(randn(1), randn(1), randn(1)).normalized()
			var tip := p + normal * size * rng.randf_range(0.46,0.78)
			box(tip, Vector3(0.5,0.34,0.62), pick(["294d26","7c923c","637c35","3c632b","5a723a"]), randn(3), 5)
	for i in 20:
		box(Vector3(x + randn(1.25), 1.29, z + randn(1.25)), Vector3(0.64, 0.52, 0.71), pick(["627e3c","7eaa37","639144"]), randn(3), 1)

func lantern(x: float) -> void:
	var dark := "24394a"
	box(Vector3(x, 2.1, -19.76), Vector3(0.129, 4.2, 0.129), dark, 0, 2)
	box(Vector3(x, 4.37, -19.76), Vector3(0.43, 0.68, 0.43), "ffe9ad",0,6)
	for a in [-1,1]:
		for b in [-1,1]:
			box(Vector3(x+0.214*a,4.37,-19.76+0.214*b),Vector3(0.04,0.74,0.04),dark,0,4)
	for h in [1.4,1.6,3.8]:
		box(Vector3(x,h,-19.76),Vector3(0.28,0.12,0.28),dark,0,2)
	for y in [4.0, 4.77]:
		box(Vector3(x, y, -19.76), Vector3(0.61, 0.112, 0.61), dark)
	box(Vector3(x, 4.91, -19.76), Vector3(0.28, 0.23, 0.28), dark, 0, 2)

func facade(x: float, index: int) -> void:
	var height := 9.25 + rng.randi_range(0, 2) * 3
	var color: String = ["b38971","cbaf8c","ab8574","d6bd97","8f9d99","b28369"][index]
	var trim := "dfd3bf"
	var glass := "263748"
	var awning := pick(["b74737","236969","bd4b32"])
	box(Vector3(x, height/2, -25), Vector3(7.49, height, 6), color)
	for y in [3.45, height - 0.4, height]:
		box(Vector3(x, y, -24.9), Vector3(7.53, 0.22, 6.57), trim)
	# Metal roof, dormers and rainwater pipe.
	var roof := Basis(Vector3.RIGHT, 0.61) * Basis.from_scale(Vector3(7.48,0.2,3.86))
	batches[4].append([side * Transform3D(roof, Vector3(x,height+1.02,-23.42)), Color("414a53")])
	box(Vector3(x,height+0.71,-25),Vector3(7.48,1.44,3.45),"41434a")
	box(Vector3(x,height+2.08,-25),Vector3(7.5,0.13,0.23),"242e38",0,4)
	box(Vector3(x-3.57,height/2,-21.69),Vector3(0.12,height,0.12),"34404b",0,2)
	for dx in [-2.33, 0.0, 2.33]:
		box(Vector3(x+dx,height+0.72,-22.7),Vector3(1.04,1.22,1.28),trim)
		box(Vector3(x+dx,height+1.34,-22.7),Vector3(1.27,0.12,1.58),"434e5c",0,4)
		box(Vector3(x+dx,height+0.73,-22.03),Vector3(0.78,0.97,0.09),glass,0,4)
		box(Vector3(x+dx,height+0.73,-21.98),Vector3(0.05,0.97,0.05),trim)
	# Storefront glazing and metal mullions.
	for k in range(-6,7):
		box(Vector3(x+k*0.571,1.4,-21.64),Vector3(0.063,2.8,0.084),"203635",0,4)
	box(Vector3(x,2.12,-21.61),Vector3(6.98,0.076,0.095),"283e3a",0,4)
	box(Vector3(x,3.74,-21.66),Vector3(6.87,0.56,0.14),"263735",0,4)
	var signboard := Label3D.new()
	signboard.text = ["P Â T I S S E R I E","B I S T R O","F L E U R S","C A F É","L I B R A I R I E","H Ô T E L"][index]
	signboard.font_size = 64
	signboard.pixel_size = 0.0068
	signboard.outline_size = 0
	signboard.modulate = Color("ffe4b4")
	signboard.transform = side * Transform3D(Basis.IDENTITY, Vector3(x,3.74,-21.53))
	add_child(signboard)
	box(Vector3(x - 2, height + 1, -24), Vector3(0.78, 1.85, 0.73), color)
	box(Vector3(x - 2, height + 1.94, -24), Vector3(0.95, 0.23, 0.96), "a25546")
	for j in 3:
		var wx := x + (j - 1) * 2.34
		box(Vector3(wx, 1.58, -21.91), Vector3(1.98, 3.16, 0.21), glass)
		for level in range(5, int(height), 3):
			var y := float(level) + 0.1
			box(Vector3(wx, y, -21.97), Vector3(1.52, 2.16, 0.21), trim)
			box(Vector3(wx, y, -21.83), Vector3(1.26, 1.91, 0.12), pick([glass,"44535e","384550"]),0,4)
			box(Vector3(wx, y + 0.3, -21.74), Vector3(1.32, 0.082, 0.076), trim)
			box(Vector3(wx, y, -21.74), Vector3(0.08, 1.93, 0.075), trim)
			box(Vector3(wx, y - 1.03, -21.73), Vector3(1.82, 0.19, 0.56), trim)
			if (level + index + j) % 6 == 1:
				for pane in [-1,1]:
					box(Vector3(wx+pane*0.317,y-0.32,-21.766),Vector3(0.535,1.077,0.025),"ffc275",0,6)
			if level == 5:
				box(Vector3(wx, y - 1, -21.43), Vector3(1.91,0.18,1.14), trim)
				for k in 10:
					box(Vector3(wx - 0.86 + k*0.19, y-0.45,-20.93), Vector3(0.038,1.01,0.038),"22282c",0,4)
				box(Vector3(wx,y+0.05,-20.93),Vector3(1.84,0.063,0.067),"27262d",0,4)
			if rng.randf() < 0.35:
				box(Vector3(wx, y - 0.84, -21.52), Vector3(1.28, 0.28, 0.33), "a14c3a")
				box(Vector3(wx, y - 0.62, -21.52), Vector3(1.29, 0.23, 0.36), "628347")
	for j in 13:
		var stripe: String = awning if j % 2 == 0 else trim
		box(Vector3(x + (j-6)*0.53, 3.12, -21.33), Vector3(0.53, 0.22, 1.61), stripe)
		box(Vector3(x + (j-6)*0.53, 2.89, -20.56), Vector3(0.53, 0.35, 0.07), stripe)

func kiosks() -> void:
	for sign_x in [-1,1]:
		var x: float = 8.4 * sign_x
		var z: float = 5.8 * sign_x
		var paint := "254641"
		for i in [-1,1]:
			for j in [-1,1]:
				box(Vector3(x+1.47*i,1.5,z+1.0*j),Vector3(0.18,3,0.18),paint,0,4)
			box(Vector3(x,1.76,z+1.018*i), Vector3(2.83,1.48,0.05),"35454c",0,4)
			box(Vector3(x+1.5*i,1.76,z), Vector3(0.05,1.48,1.94),"283c45",0,4)
			for bar in range(-4,5):
				box(Vector3(x+0.29*bar,1.76,z+1.06*i),Vector3(0.031,1.49,0.035),paint,0,4)
			for h in [0.16,1.04,2.41,2.84]:
				box(Vector3(x,h,z),Vector3(3.15,0.097,2.21),"a0895c",0,4)
			var sign_label := Label3D.new()
			sign_label.text = "P R E S S E"
			sign_label.font_size = 64
			sign_label.outline_size = 0
			sign_label.pixel_size = 0.005
			sign_label.modulate = Color("eed39f")
			sign_label.position = Vector3(x,2.62,z+1.04*i)
			sign_label.rotation.y = PI if i < 0 else 0.0
			add_child(sign_label)
		for j in range(-7,8):
			box(Vector3(x+0.2*j,0.56,z),Vector3(0.045,0.81,2.065),paint,0,4)
