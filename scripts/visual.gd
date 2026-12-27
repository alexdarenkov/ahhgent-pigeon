extends Node3D

const Arms := preload("res://scripts/sidearms.gd")
const OUTLINE := preload("res://scripts/outline.gdshader")
var highlighted := false
var saved_materials := []
var player: AnimationPlayer
var playback: AnimationNodeStateMachinePlayback
var last_clip := ""
var motion := preload("res://scripts/motion.gd").new()
var rest := {}
@onready var skin_rest: Transform3D = $Skin.transform
var aim_weight := 0.0
var switch_time := 0.0
var draw_time := 0.0
var reach_weight := 0.0
var current_weapon := -1
var pistol: Node3D
var kick := 0.0
var recoil_tween: Tween

func _ready() -> void:
	$Body.visible = $Skin.get_child_count() == 0
	if not $Body.visible:
		player = $Skin.find_child("*AnimationPlayer*", true, false) as AnimationPlayer
		var tree := $Skin.find_child("*AnimationTree*", true, false) as AnimationTree
		if tree and tree.tree_root is AnimationNodeStateMachine:
			tree.active = true
			playback = tree.get("parameters/playback")
	for child in $Body.get_children():
		rest[child] = child.transform

func set_outline(enabled: bool) -> void:
	if enabled == highlighted:
		return
	highlighted = enabled
	if not enabled:
		for saved in saved_materials:
			if saved[1] < 0:
				saved[0].material_override = saved[2]
			else:
				saved[0].set_surface_override_material(saved[1], saved[2])
		saved_materials.clear()
		return
	var border := ShaderMaterial.new()
	border.shader = OUTLINE
	for part in find_children("*", "MeshInstance3D", true, false):
		if not part.is_visible_in_tree() or not part.mesh:
			continue
		if part.material_override:
			saved_materials.append([part, -1, part.material_override])
			var replacement: Material = part.material_override.duplicate()
			replacement.next_pass = border
			part.material_override = replacement
			continue
		for i in part.mesh.get_surface_count():
			var base: Material = part.get_active_material(i)
			var override: Material = base.duplicate() if base else StandardMaterial3D.new()
			override.next_pass = border
			saved_materials.append([part, i, part.get_surface_override_material(i)])
			part.set_surface_override_material(i, override)

func equip(id: int, armed: bool) -> void:
	if armed and current_weapon != id:
		# Restore materials before retiring an outlined weapon.
		set_outline(false)
		if pistol:
			$WeaponMount.remove_child(pistol)
			pistol.queue_free()
		pistol = Arms.SCENES[id].instantiate()
		current_weapon = id
		$WeaponMount.add_child(pistol)
		kick = 0.0
	if $WeaponMount.visible != armed:
		set_outline(false)
		$WeaponMount.visible = armed
		$Grip.visible = armed and $Body.visible
		$Body/RightWing.visible = not armed
		$Body/LeftWing.visible = true

func recoil(id: int) -> void:
	# An early authoritative shot interrupts the flourish, never the input.
	equip(id, true)
	draw_time = 1.0
	switch_time = 0.0
	if recoil_tween:
		recoil_tween.kill()
	kick = 1.0
	recoil_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	recoil_tween.tween_property(self, "kick", 0.0, 0.17)

func reset_pose() -> void:
	set_outline(false)
	scale = Vector3.ONE
	for part in rest:
		part.transform = rest[part]
		for index in part.get_blend_shape_count():
			part.set_blend_shape_value(index, 0.0)
	$Skin.transform = skin_rest
	if recoil_tween:
		recoil_tween.kill()
	equip(current_weapon, false)
	draw_time = 0.0
	reach_weight = 0.0
	aim_weight = 0.0
	switch_time = 0.0
	kick = 0.0
	motion = preload("res://scripts/motion.gd").new()
	last_clip = ""

func draw_pose(delta: float, armed: bool, id: int, pitch: float, yaw: float, interrupt: bool) -> float:
	var replacing: bool = armed and current_weapon != id and $WeaponMount.visible
	if interrupt:
		draw_time = 0.0
		switch_time = 0.0
	elif replacing:
		switch_time += delta
		if switch_time >= 0.07:
			equip(id, true)
			draw_time = 0.34
			switch_time = 0.0
	else:
		switch_time = 0.0
		draw_time = move_toward(draw_time, float(armed), delta / (0.34 if armed else 0.113))
	# Keep the folded wing for the first beat. On reversal reuse the same arc.
	var reveal := draw_time >= 0.215
	if not replacing or interrupt:
		equip(id, reveal)
	if interrupt:
		reach_weight = 0.0
	elif reveal:
		reach_weight = 1.0
	elif armed:
		reach_weight = maxf(reach_weight, smoothstep(0.0, 0.215, draw_time))
	else:
		reach_weight = move_toward(reach_weight, 0.0, delta * 10.0)
	var raise_weight := smoothstep(0.215, 0.90, draw_time)
	aim_weight = raise_weight * (1.0 - 0.78 * smoothstep(0, 0.07, switch_time))
	var wind := sin(PI * smoothstep(0.0, 0.62, draw_time))
	var guard: float = smoothstep(0.0, 1.0, motion.wall.guard) * (1.0 - kick)
	if $WeaponMount.visible:
		var left := guard > 0.5 and motion.cover_side < 0
		if $Body/LeftWing.visible == left:
			set_outline(false)
			$Body/LeftWing.visible = not left
			$Body/RightWing.visible = left
		var low := 1.0 - aim_weight
		var snap := sin(PI * smoothstep(0.61, 1.0, draw_time))
		var swivel := Basis(Vector3.UP, lerp_angle(yaw, 0.0, guard))
		var shoulder := Vector3(0.213, 0.185, -0.104)
		var sweep := Basis(Vector3.UP, -1.16 * low) * Basis(Vector3.BACK, -0.29 * low)
		var reach := Transform3D(swivel * sweep, swivel * (shoulder - sweep * shoulder))
		reach.origin += swivel * Vector3(0, -0.055 * low + 0.028 * snap, kick * 0.026)
		var elevation := Arms.elevation(pitch) * aim_weight + kick * 0.15 - 0.25 * low + 0.087 * snap
		# Raise the barrel beside the cheek, pivoting at the hand. The pistol
		# itself stays right-handed geometrically when the grip is mirrored.
		if guard > 0.0:
			reach.origin += swivel * Vector3(-0.025, 0.134, 0.062) * guard
			elevation = lerpf(elevation, 1.37, guard)
		var mirror := Transform3D(Basis.FLIP_X, Vector3.ZERO)
		var mount := reach * Arms.mount(elevation)
		if motion.cover_side < 0 and guard > 0.0:
			# Carry the weapon in front of the chest during a hand-off.
			# Interpolate only right-handed transforms, never a negative scale.
			var transfer := mount.interpolate_with(mirror * mount * mirror, guard)
			transfer.origin.z -= 0.18 * sin(PI * guard)
			var hold := mirror * mount * mirror if left else mount
			var grip := mirror * reach if left else reach
			$Grip.transform = transfer * hold.affine_inverse() * grip
			$WeaponMount.transform = transfer
		else:
			$WeaponMount.transform = mount
			$Grip.transform = reach
		pistol.get_node("Slide").position.z = kick * 0.063
	return wind

func animate(delta: float, clip: String, remaining: float, armed: bool, exposed: bool,
		weapon_id := 0, pitch := -0.2, yaw_offset := 0.0, travel := Vector3.ZERO,
		side := 1.0, yaw_rate := 0.0, edge := false, ready := 0.0,
		flight_stamp := -1.0, clearance := 9.0) -> float:
	motion.advance(delta, clip, remaining, travel, side, yaw_rate, armed, edge, ready, flight_stamp, clearance)
	var wind := draw_pose(delta, armed, weapon_id, pitch, yaw_offset, clip in ["ROLL", "PECK"])
	set_outline(exposed)
	if last_clip != clip:
		last_clip = clip
		if playback:
			playback.travel(clip)
		elif player and player.has_animation(clip):
			player.play(clip, 0.1)
	if not $Body.visible:
		return 0.0
	var height: float = motion.pose(self, rest, aim_weight, kick, wind)
	var wing: MeshInstance3D = $Body/RightWing
	if wing.visible:
		var base: Transform3D = rest[wing]
		wing.position = base.origin
		var reaching := reach_weight if not $Grip.visible else 0.0
		wing.set_blend_shape_value(1, reaching)
		if reaching > 0.0:
			# Reach is authored in model space, while the shoulder bobs with Body.
			var target := Transform3D(Basis(Vector3.UP, yaw_offset), Vector3.ZERO) * base
			wing.transform = wing.transform.interpolate_with($Body.transform.affine_inverse() * target, reaching)
	return height
