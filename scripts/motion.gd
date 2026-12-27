extends RefCounted

# One phase per pair of steps. Travel is the displacement of the interpolated
# model in its own axes, so there is no extra motion stream over the network.
const CYCLE := 0.78
const ROLL_DURATION := 0.4
var phase := 0.0
var clock := 0.0
var stride := 0.0
var recent_speed := 0.0
var still_time := 0.0
var travel_dir := Vector3.FORWARD
var dip := 0.0
var spread := 0.0
var air := preload("res://scripts/air_pose.gd").new()
var peck_time := 0.0
var cover := 0.0
var cover_side := 1.0
var turn := 0.0
var look := 0.0
var roll := 0.0
var landing := 0.0
var compression := 0.0
var curl := 0.0
var shoulder := 1.0
var rolling := false
var wall := preload("res://scripts/cover.gd").new()
var previous := ""

func advance(delta: float, clip: String, remaining: float, travel: Vector3,
		side: float, yaw_rate: float, armed: bool, edge := false, ready := 0.0,
		flight_stamp := -1.0, clearance := 9.0) -> void:
	clock += delta
	var ground := clip in ["WALK", "COVER", "AIMING"]
	var rise := travel.y
	travel.y = 0.0
	var distance := travel.length() if ground and travel.length_squared() < 0.25 else 0.0
	if distance > 0.0001:
		travel_dir = travel / distance
		phase = fposmod(phase + distance / CYCLE, 1.0)
	# At high refresh rates the host can render twice between physics ticks.
	# Keep the weight steady but only advance the phase on actual travel.
	still_time += delta
	if distance > 0.0001:
		recent_speed = distance / maxf(still_time, 0.001)
		still_time = 0.0
	elif still_time > 0.035 or not ground:
		recent_speed = 0.0
		still_time = 0.0
	var moving := clampf(recent_speed / 0.85, 0.0, 1.0)
	stride = move_toward(stride, moving, delta * (11.0 if ground else 15.0))
	peck_time = peck_time + delta if clip == "PECK" else 0.0
	var pecking := clip == "PECK" and previous != "FLIGHT" and landing < 0.45
	dip = move_toward(dip, float(pecking), delta * 9.0)
	turn = lerpf(turn, clampf(yaw_rate * 0.09, -1, 1), 1.0 - exp(-14 * delta))
	air.advance(delta, clip == "FLIGHT", previous != "FLIGHT", flight_stamp, remaining, rise, turn, clearance)
	spread = air.lift
	var at_wall := clip == "COVER"
	if at_wall:
		cover_side = side
	wall.advance(delta, at_wall, previous != "COVER", remaining, edge, ready, stride)
	cover = move_toward(cover, float(at_wall), delta * (5.8 if at_wall else 7.0))
	var glance := -turn * 0.63
	if at_wall:
		# Look along the wall first. Check the open square after the shoulder lands.
		var scan := smoothstep(0.15, 0.29, wall.elapsed) * (0.94 - 0.67 * wall.check)
		glance = cover_side * lerpf(scan, 0.06, wall.peek)
	elif clip == "IDLE":
		glance += 0.37 * sin(clock * 2.1) * smoothstep(0.1, 0.8, sin(clock * 1.45))
	if armed:
		glance *= lerpf(0.18, 0.85, wall.guard)
	look = lerpf(look, glance, 1.0 - exp(-18 * delta))
	rolling = clip == "ROLL"
	if rolling:
		var server_phase := clampf(1.0 - remaining / ROLL_DURATION, 0.0, 1.0)
		# Interpolate the 30 Hz samples and never unwind a completed turn.
		if previous != "ROLL":
			roll = server_phase
			shoulder = side
		else:
			roll = maxf(roll, clampf(roll + delta / ROLL_DURATION, server_phase, minf(1.0, server_phase + 0.09)))
		landing = 0.0
	else:
		if previous == "ROLL" or previous == "FLIGHT":
			landing = 1.0
		landing = maxf(0, landing - delta * 3.8)
		roll = 0.0
	curl = smoothstep(0.02, 0.27, roll) * (1.0 - smoothstep(0.74, 1.0, roll))
	compression = 0.093 * landing * landing + 0.049 * wall.contact + 0.023 * wall.plant - 0.017 * wall.settle
	previous = clip

func pose(rig: Node3D, rest: Dictionary, draw: float, kick: float, wind: float) -> float:
	var body: Node3D = rig.get_node("Body")
	var head: MeshInstance3D = body.get_node("Head")
	var tail: MeshInstance3D = body.get_node("Tail")
	var brace := smoothstep(0, 1, cover)
	var weight := stride * (1.0 - curl) * (1.0 - dip)
	# A short pivot step replaces the walk cycle during the approach.
	if previous == "COVER":
		weight *= smoothstep(0.14, 0.26, wall.elapsed)
	var flank := cover_side * brace
	var peek := wall.peek * brace
	var swing := sin(phase * TAU) * weight
	var lift := absf(swing)
	var lean := -turn * 0.105 * (1.0 - brace) + flank * (0.105 + 0.087 * wall.contact - 0.19 * peek)
	var crouch := brace * 0.059 + draw * 0.028 + peek * 0.028 + compression + wind * 0.035
	var bounce := air.height + lift * lift * 0.034 - crouch + 0.006 * sin(clock * 3.6) * (1.0 - weight)
	var gait := fposmod(phase * 2.0, 1.0)
	var nod := (1.0 - smoothstep(0.08, 0.74, gait) + smoothstep(0.74, 1.0, gait)) * weight
	head.set_blend_shape_value(0, dip * (0.85 + 0.15 * cos(peck_time * 18.0 + 2.2)))
	head.set_blend_shape_value(1, nod * (1.0 - 0.6 * draw) + 0.14 * brace + 0.65 * peek + 0.62 * air.feet)
	head.set_blend_shape_value(2, curl)
	head.set_blend_shape_value(3, maxf(0, -look) * (1.0 - curl - dip))
	head.set_blend_shape_value(4, maxf(0, look) * (1.0 - curl - dip))
	head.set_blend_shape_value(5, (0.38 * air.push + 0.35 * brace + 0.34 * wall.contact + 0.27 * peek + 0.18 * draw + 0.3 * wind) * (1.0 - curl))
	head.set_blend_shape_value(6, clampf(-air.attitude * 1.43, 0.0, 1.0))
	rig.rotation.x = -PI/4 * smoothstep(0.0, 1.0, dip)
	var pitch := air.attitude - 0.076 * weight + 0.035 * brace - 0.17 * peek - 0.13 * wall.plant + 0.046 * kick - landing * 0.14
	var sway := (air.bank + swing * 0.048 + lean + 0.1 * wind) * (1.0 - curl)
	var twist := swing * 0.036 + wind * 0.19 - draw * 0.087
	twist += flank * (0.08 + 0.12 * wall.contact - 0.095 * peek) - cover_side * 0.26 * wall.plant
	var torso := Basis.from_euler(Vector3(pitch, twist, sway))
	var tuck := 0.0
	if rolling:
		# Plant, dip onto one shoulder, pass over the back and push off.
		var spin := smoothstep(0.07, 0.955, roll)
		var bank := 0.49 * shoulder * curl
		torso = Basis(Vector3.BACK, bank) * Basis(Vector3.RIGHT, -TAU * spin) * torso
		tuck = sin(PI * smoothstep(0.0, 0.34, roll))
		# Lower the centre through the shoulder contact, then rise onto the feet.
		var push := smoothstep(0.14, 0.27, roll) * (1.0 - smoothstep(0.27, 0.405, roll))
		var recovery := smoothstep(0.66, 0.79, roll) * (1.0 - smoothstep(0.79, 0.88, roll))
		bounce = -0.077 * tuck + 0.026 * curl - 0.074 * smoothstep(0.79, 1.0, roll)
		bounce -= 0.087 * push + 0.045 * recovery
	# The roll rotates the tucked mesh, leaving the physics and camera upright.
	body.basis = torso.scaled_local(Vector3(1, 1.0 - 0.09 * curl, 1.0 - 0.13 * curl))
	body.position = Vector3(0.033 * swing + 0.092 * shoulder * curl, 0, kick * 0.029)
	body.position.x += flank * (-0.032 + 0.085 * peek) + 0.044 * cover_side * wall.plant
	body.position.z += 0.045 * wall.plant - 0.105 * peek
	tail.set_blend_shape_value(0, maxf(curl, brace * (0.19 + 0.24 * wall.contact)))
	tail.set_blend_shape_value(1, spread * (0.38 + 0.62 * air.brake))
	tail.rotation = Vector3(-0.10 * weight - 0.17 * brace + spread * (0.04 + 0.27 * air.brake + 0.06 * air.beat) - 0.15 * crouch,
		-swing * 0.105 - turn * 0.12 + flank * 0.13, -sway * 0.52)
	for side in [-1, 1]:
		var leg: MeshInstance3D = body.get_node("LeftLeg" if side < 0 else "RightLeg")
		var wing: MeshInstance3D = body.get_node("LeftWing" if side < 0 else "RightWing")
		foot(leg, rest[leg], side, weight, bounce, body)
		wing_pose(wing, side, swing, wind, brace, draw, pitch)
	return bounce - dip * 0.14

func foot(leg: MeshInstance3D, base: Transform3D, side: float, weight: float,
		bounce: float, body: Node3D) -> void:
	var t := fposmod(phase + (0.5 if side < 0 else 0.0), 1.0)
	# The support foot moves back at ground speed. The other foot lifts,
	# travels past it and lands toe-first without translating the hip.
	var airborne_phase := maxf(0.0, (t - 0.5) * 2.0)
	var reach := (0.25 - t if t <= 0.5 else smoothstep(0, 1, airborne_phase) * 0.5 - 0.25) * CYCLE
	var step := travel_dir * reach * weight
	var arc := sin(PI * airborne_phase) * weight
	arc *= 0.55 + 0.45 * arc
	var ground := (1.0 - curl) * (1.0 - air.feet)
	var ankle := base.origin + Vector3.DOWN * 0.305
	var fix := body.transform.affine_inverse() * (ankle + Vector3.DOWN * (bounce - air.height * spread)) - ankle
	var lead := side == cover_side
	var pivot := wall.plant if lead else wall.contact
	var lateral := (step.x + side * 0.031 * cover + fix.x) * ground
	var fore := (step.z + fix.z - side * cover_side * 0.066 * cover) * ground
	var vertical := (0.105 * arc + 0.072 * pivot + fix.y + (0.17 + 0.09 * (1.0 - smoothstep(0.2, 0.4, roll))) * curl) * ground
	leg.set_blend_shape_value(0, clampf(-fore / 0.24, -1.0, 1.0))
	leg.set_blend_shape_value(1, clampf(lateral / 0.24, -1.0, 1.0))
	leg.set_blend_shape_value(2, clampf(vertical / 0.18, -0.5, 1.0))
	leg.position = base.origin + Vector3(-side * 0.047 * curl, dip * 0.14 + 0.083 * air.feet + curl * 0.08, 0.082 * air.feet - 0.048 * air.brake)
	leg.position = leg.position.rotated(Vector3.RIGHT, PI/4 * dip)
	leg.rotation = Vector3(PI/4 * dip - 0.98 * air.feet + 0.19 * air.brake - 1.12 * curl - arc * 0.145,
		-side * cover * 0.21, 0)

func wing_pose(wing: MeshInstance3D, side: float, swing: float, wind: float,
		brace: float, draw: float, pitch: float) -> void:
	if not wing.visible:
		return
	var opening := 0.21 * wind if side > 0 else 0.09 * draw + 0.14 * wind
	var outer := 1.0 if side == cover_side else 0.0
	opening += outer * (0.42 * wall.plant + 0.12 * wall.settle) - (1.0 - outer) * 0.06 * brace
	var feather := swing * 0.075 - 0.12 * brace + 0.069 * landing + 0.23 * wall.plant * outer
	var yaw := side * (spread * (1.48 - 0.18 * air.brake) + opening + swing * side * 0.025)
	var tilt := side * (spread * air.beat + 0.024 * sin(clock * 3.6) - curl * 0.12)
	var open_index := 1 if side < 0 else 2
	wing.set_blend_shape_value(0, maxf(curl, brace * (0.26 - 0.12 * outer + 0.17 * wall.contact)))
	wing.set_blend_shape_value(open_index, spread)
	wing.set_blend_shape_value(open_index + 1, air.wrist * spread)
	var counter := Basis(Vector3.RIGHT, -pitch * spread * 0.86)
	wing.basis = counter * Basis(Vector3.BACK, tilt) * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, feather)
