extends RefCounted

const SOUND := preload("res://audio/shot.res")

static func shot(world: Node3D, origin: Vector3, end: Vector3, result: int, suppressed := false) -> void:
	var fx := Node3D.new()
	world.add_child(fx)
	fx.add_to_group("shot_effects")
	fx.global_position = origin
	var sound := AudioStreamPlayer3D.new()
	sound.name = "Audio"
	sound.stream = SOUND
	sound.unit_size = 7.0
	sound.max_distance = 27.0 if suppressed else 48.0
	sound.volume_db = -10.0 if suppressed else -3.0
	sound.pitch_scale = randf_range(0.94, 1.06)
	fx.add_child(sound)
	sound.play()
	var flash := OmniLight3D.new()
	flash.light_color = Color("ff9e4f")
	flash.omni_range = 2.8
	flash.light_energy = 1.7 if suppressed else 6.0
	fx.add_child(flash)
	var fade := fx.create_tween()
	fade.tween_property(flash, "light_energy", 0, 0.085)
	fade.tween_interval(1.9)
	fade.tween_callback(fx.queue_free)
	var direction := origin.direction_to(end)
	if direction.is_zero_approx():
		direction = Vector3.FORWARD
	burst(fx, Vector3.ZERO, direction, false)
	eject(fx, direction, suppressed)
	if result == 1:
		burst(fx, end - origin, Vector3.UP, true)

static func burst(parent: Node3D, offset: Vector3, direction: Vector3, feathers: bool) -> void:
	var emitter := GPUParticles3D.new()
	emitter.emitting = false
	emitter.one_shot = true
	if feathers:
		emitter.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	emitter.amount = 42 if feathers else 18
	emitter.lifetime = 1.55 if feathers else 0.4
	emitter.explosiveness = 0.94
	emitter.position = offset
	emitter.visibility_aabb = AABB(Vector3(-5,-5,-5), Vector3(10,10,10))
	var settings := ParticleProcessMaterial.new()
	settings.direction = direction
	settings.spread = 83 if feathers else 17
	settings.initial_velocity_min = 1.0
	settings.initial_velocity_max = 3.6
	settings.angular_velocity_min = -400
	settings.angular_velocity_max = 400
	settings.gravity = Vector3(0, -4.5 if feathers else 0.85, 0)
	settings.scale_min = 0.5
	settings.scale_max = 1.3
	settings.particle_flag_rotate_y = true
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.colors = PackedColorArray([Color(1,1,1,1 if feathers else 0.36),Color(0.67,0.72,0.85,0)])
	settings.color_ramp = ramp
	emitter.process_material = settings
	var shape := SphereMesh.new()
	shape.radial_segments = 8
	shape.rings = 4
	shape.radius = 0.028 if feathers else 0.076
	shape.height = 0.23 if feathers else 0.14
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.84
	shape.material = mat
	emitter.draw_pass_1 = shape
	parent.add_child(emitter)
	emitter.emitting = true

static func eject(parent: Node3D, direction: Vector3, suppressed: bool) -> void:
	var casing := GPUParticles3D.new()
	casing.emitting = false
	casing.one_shot = true
	casing.amount = 1
	casing.lifetime = 0.49
	casing.position = -direction * (0.8 if suppressed else 0.36)
	var motion := ParticleProcessMaterial.new()
	motion.direction = (direction.cross(Vector3.UP) + 0.62 * Vector3.UP).normalized()
	motion.spread = 9
	motion.initial_velocity_min = 1.65
	motion.initial_velocity_max = 2.35
	motion.gravity = Vector3.DOWN * 10.5
	casing.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	casing.process_material = motion
	var brass := StandardMaterial3D.new()
	brass.metallic = 0.86
	brass.roughness = 0.25
	brass.albedo_color = Color("f0b34e")
	var shell := CylinderMesh.new()
	shell.top_radius = 0.015
	shell.bottom_radius = 0.017
	shell.height = 0.069
	shell.radial_segments = 10
	shell.material = brass
	casing.draw_pass_1 = shell
	parent.add_child(casing)
	casing.emitting = true
