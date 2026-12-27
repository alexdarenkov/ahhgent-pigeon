extends SceneTree

const VISUAL := preload("res://scenes/PigeonVisual.tscn")
const STEP := 1.0 / 60.0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func run() -> void:
	var v = VISUAL.instantiate()
	root.add_child(v)
	var wing: MeshInstance3D = v.get_node("Body/RightWing")
	var mount: Node3D = v.get_node("WeaponMount")
	var face: MeshInstance3D = v.get_node("Body/Head")
	var leg: MeshInstance3D = v.get_node("Body/LeftLeg")
	var phases := []
	for rate in [30, 60, 120]:
		v.reset_pose()
		for frame in rate:
			# A 120 Hz renderer sees a stationary sample between physics ticks.
			var travel := Vector3.FORWARD * 2.8 / mini(rate, 60)
			if rate == 120 and frame % 2:
				travel = Vector3.ZERO
			v.animate(1.0/rate, "WALK", 0, false, false, 0, 0, 0, travel)
		phases.append(v.motion.phase)
		check(is_equal_approx(v.motion.stride, 1.0), "Full stride at %d Hz" % rate)
	check(is_equal_approx(phases[0], phases[1]) and is_equal_approx(phases[1], phases[2]),
		"Phase follows distance across render rates")
	v.reset_pose()
	v.animate(0.04, "AIMING", 0, true, false)
	check(wing.visible and wing.get_blend_shape_value(1) > 0 and not mount.visible,
		"Wing reaches before the weapon appears")
	v.animate(0.08, "IDLE", 0, false, false)
	check(wing.visible and not mount.visible and is_zero_approx(v.reach_weight), "Cancel early draw")
	for id in [0, 1]:
		v.reset_pose()
		var min_tip := 10.0
		for frame in 24:
			var y: float = v.animate(STEP, "AIMING", 0, true, false, id, -0.15, 0, Vector3.RIGHT * STEP * 2.8)
			if mount.visible:
				var tip: Vector3 = mount.transform * (Vector3.FORWARD * v.Arms.LENGTHS[id])
				min_tip = minf(min_tip, tip.y + 0.42 + y)
		check(v.aim_weight == 1.0 and mount.visible and min_tip > 0.03, "Raised muzzle %d" % id)
		check(absf(leg.get_blend_shape_value(1)) > 0.05, "Side step while aiming")
		for frame in 14:
			v.animate(STEP, "IDLE", 0, false, false, id)
		check(wing.visible and not mount.visible and is_zero_approx(v.reach_weight), "Holster %d" % id)
	v.recoil(0)
	v.animate(STEP, "AIMING", 0, true, false)
	check(mount.visible and v.aim_weight == 1.0 and v.kick > 0, "Shot overrides draw immediately")
	for side in [-1.0, 1.0]:
		for frame in 25:
			v.animate(STEP, "COVER", 0, false, false, 0, 0, 0, Vector3.ZERO, side)
		check(v.motion.cover == 1.0 and v.motion.look * side > 0.1, "Look away from cover")
		for frame in 13:
			v.animate(STEP, "ROLL", 0.4 - frame * STEP, false, false, 0, 0, 0, Vector3.ZERO, side)
		check(v.get_node("Body").position.x * side > 0.08 and face.get_blend_shape_value(2) > 0.99,
			"Mirrored shoulder and tucked neck")
		var phase: float = v.motion.roll
		v.animate(STEP, "ROLL", 0.32, false, false)
		check(v.motion.roll >= phase, "Old time sample cannot rewind a roll")
		v.animate(STEP, "IDLE", 0, false, false)
		check(v.motion.landing > 0 and is_zero_approx(face.get_blend_shape_value(2)), "Unfold into landing")
		for frame in 24:
			v.animate(STEP, "IDLE", 0, false, false)
		check(is_zero_approx(v.motion.landing) and v.get_node("Body").transform.is_finite(), "Recovery")
	v.reset_pose()
	v.animate(STEP, "FLIGHT", 4.1, false, false, 0, 0, 0, Vector3.ZERO, 1, 0, false, 0, -0.08)
	check(v.motion.air.push > 0.85 and v.motion.spread < 0.1, "Anticipation before takeoff")
	var max_beat := -2.0
	var min_beat := 2.0
	for frame in 240:
		var t := frame * STEP
		v.animate(STEP, "FLIGHT", 4.0 - t, false, false, 0, 0, 0, Vector3.FORWARD * 0.1, 1, 0.6, false, 0, t)
		if frame in range(15, 45):
			max_beat = maxf(v.motion.air.beat, max_beat)
			min_beat = minf(v.motion.air.beat, min_beat)
		if frame == 60:
			check(wing.get_blend_shape_value(2) > 0.98 and v.motion.air.feet > 0.95, "Open primaries, feet tucked")
		if frame == 155:
			check(v.motion.air.power < 0.32, "Gliding between powered strokes")
	check(max_beat - min_beat > 1.0, "Full beat amplitude")
	check(v.motion.air.feet < 0.1 and v.motion.air.brake > 0.9, "Flare and extend feet")
	for frame in 20:
		v.animate(STEP, "PECK", 1.5 - frame * STEP, false, false)
	check(is_zero_approx(wing.get_blend_shape_value(2)) and is_zero_approx(v.motion.air.lift) and v.motion.dip > 0.95, "Fold wings before pecking")
	v.free()
	print("FAILURES ", failures)
	quit(int(failures > 0))
