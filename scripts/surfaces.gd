extends RefCounted

# Share the identical noise maps across paving, walls, roofs and benches.
static var normal: NoiseTexture2D
static var diffuse: NoiseTexture2D

static func make_textures() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.055
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.63
	normal = NoiseTexture2D.new()
	normal.width = 256
	normal.height = 256
	normal.noise = noise
	normal.seamless = true
	normal.as_normal_map = true
	normal.bump_strength = 2.5
	diffuse = NoiseTexture2D.new()
	diffuse.noise = noise
	diffuse.width = 256
	diffuse.height = 256
	diffuse.seamless = true
	diffuse.color_ramp = Gradient.new()
	diffuse.color_ramp.colors = PackedColorArray([Color(0.48,0.46,0.44), Color.WHITE])

static func stone(color: Color, roughness: float, scale: float, grit: float) -> StandardMaterial3D:
	if not normal:
		make_textures()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = diffuse
	mat.roughness = roughness
	mat.metallic = 0
	mat.normal_enabled = true
	mat.normal_texture = normal
	mat.normal_scale = grit
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * scale
	return mat

static func apply(region: Node) -> void:
	var concrete := stone(Color("b3a28d"), 0.91, 0.7, 0.52)
	var cap := stone(Color("b4ae9e"), 0.72, 0.75, 0.45)
	var wood := stone(Color("935534"), 0.64, 0.6, 0.36)
	wood.uv1_scale = Vector3(0.2, 2, 2)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("304448")
	steel.metallic = 0.82
	steel.roughness = 0.37
	for block in region.find_children("*","CSGBox3D",true,false):
		var id := String(block.name)
		if id == "Floor":
			block.material = stone(Color("64656a"), 0.93, 1.8, 0.74)
		elif id in ["Roof","Parapet","Border"] or id.begins_with("Planter"):
			block.material = concrete
		elif id in ["Cap","RoofTop"]:
			block.material = cap
		elif id == "Seat" or id.begins_with("Back"):
			block.material = wood
		elif id.begins_with("Post") or id.begins_with("Foot"):
			block.material = steel
