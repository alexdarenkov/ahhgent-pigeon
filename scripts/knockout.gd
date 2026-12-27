extends RefCounted

const RESPAWN := 3.0
const GRAVITY := 18.0
const LAUNCH := 9.5
const FORWARD_SPEED := 7.3
const REST_TIME := 1.72
const FADE_AT := 2.18
const HIDE_AT := 2.60

# Only the server moves the capsule. Collision mask 1 keeps scenery solid
# even though the victim is no longer on the weapon's target layer.
static func launch(bird: CharacterBody3D, direction: Vector3) -> void:
	var away := direction.slide(Vector3.UP).normalized()
	if away.is_zero_approx():
		away = bird.basis.z
	bird.rotation.y = atan2(away.x, away.z)
	bird.velocity = away * FORWARD_SPEED + Vector3.UP * LAUNCH

static func step(bird: CharacterBody3D, dt: float) -> void:
	if bird.velocity.is_zero_approx():
		return
	bird.velocity.y -= GRAVITY * dt
	var hit := bird.move_and_collide(bird.velocity * dt)
	if hit:
		var normal := hit.get_normal()
		var speed := -bird.velocity.dot(normal)
		if normal.y > 0.6 and speed < 3.8:
			bird.velocity = Vector3.ZERO
		else:
			var tangent := bird.velocity.slide(normal)
			bird.velocity = tangent * 0.57 + normal * maxf(0.0, speed) * 0.34
	# The perimeter wall is lower than the top of the flight arc.
	for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(bird.position[axis]) > 19.2:
			bird.position[axis] = signf(bird.position[axis]) * 19.2
			bird.velocity[axis] *= -0.45

# Reconstruct the stunt from the synchronized countdown. No per-bone RPCs.
static func pose(rig: Node3D, age: float, side: float) -> void:
	var airborne := 1.0 - smoothstep(0.87, REST_TIME, age)
	var flare := sin(PI * smoothstep(0.0, 0.46, age))
	var tuck := smoothstep(0.11, 0.37, age) * airborne
	var spin := clampf(age / 1.12, 0.0, 1.0)
	var pitch := TAU * 2.0 * (1.0 - pow(1.0 - spin, 1.38))
	var bank := side * (TAU * smoothstep(0.12, 1.05, age) + PI * 0.5 * smoothstep(0.98, 1.55, age))
	var wobble := sin(22.0 * (age - 1.04)) * 0.34 * smoothstep(1.02, 1.14, age) * airborne
	var size := 1.0 - smoothstep(FADE_AT, HIDE_AT, age)
	rig.scale = Vector3.ONE * maxf(size, 0.001)
	rig.rotation.x = 0
	var body: Node3D = rig.get_node("Body")
	if not body.visible:
		body = rig.get_node("Skin")
	body.basis = Basis(Vector3.BACK, bank + wobble) * Basis(Vector3.RIGHT, pitch + wobble)
	if body.name == &"Skin":
		body.position = body.basis * Vector3.DOWN * 0.42
		return
	body.position = Vector3.ZERO
	var head: MeshInstance3D = body.get_node("Head")
	head.set_blend_shape_value(2, 0.78 * tuck)
	head.set_blend_shape_value(5, 0.34 * (1.0 - airborne))
	var tail: MeshInstance3D = body.get_node("Tail")
	tail.set_blend_shape_value(0, 0.9 * tuck)
	tail.rotation.x = -0.22 * flare
	for sign_side in [-1, 1]:
		var wing: MeshInstance3D = body.get_node("LeftWing" if sign_side < 0 else "RightWing")
		var leg: MeshInstance3D = body.get_node("LeftLeg" if sign_side < 0 else "RightLeg")
		var upper := 1.0 if sign_side == side else 0.0
		var spread := 1.48 * flare + 0.38 * tuck + upper * 0.43 * (1.0 - airborne)
		wing.basis = Basis(Vector3.UP, sign_side * spread) * Basis(Vector3.RIGHT, -0.22 * flare)
		wing.set_blend_shape_value(0, tuck)
		leg.rotation.x = -0.63 * tuck + 0.37 * sin(21 * age + sign_side) * airborne
