extends RefCounted

# Sample the replicated flight clock between network packets. All secondary
# motion stays local, including wrist lag and a short flare on touchdown.
var age := 0.0
var lift := 0.0
var feet := 0.0
var brake := 0.0
var push := 0.0
var beat := 0.0
var wrist := 0.0
var attitude := 0.0
var height := 0.0
var climb_rate := 0.0
var bank := 0.0
var phase := 0.0
var power := 0.0

func advance(dt: float, flying: bool, entering: bool, stamp: float, remaining: float,
		rise: float, turn: float, ground_clearance: float) -> void:
	var k := 1.0 - exp(-15.0 * dt)
	if not flying:
		lift = move_toward(lift, 0.0, dt * 4.8)
		feet = move_toward(feet, 0.0, dt * 9.0)
		brake = move_toward(brake, 0.0, dt * 5.0)
		push = 0.0
		beat = lerpf(beat, 0.18, k)
		wrist = move_toward(wrist, 0.0, dt * 6)
		attitude = move_toward(attitude, 0.0, dt * 3.5)
		height = move_toward(height, 0.0, dt * 0.85)
		bank = lerpf(bank, 0.0, k)
		return
	if entering:
		age = maxf(stamp, -0.15)
		climb_rate = 0.0
		power = 1.0
	elif stamp < -0.5:
		age += dt
	else:
		age = clampf(age + dt, stamp - 0.04, stamp + 0.05)
	var vertical := clampf(rise / maxf(dt, 0.001), -9.0, 9.0)
	climb_rate = lerpf(climb_rate, vertical, 1.0 - exp(-9 * dt))
	var flare := 0.0
	if remaining > 0.0:
		flare = 1.0 - smoothstep(0.08, 0.72, remaining)
	elif climb_rate < -0.2:
		flare = 1.0 - smoothstep(0.15, 1.18, ground_clearance)
	brake = lerpf(brake, flare, k)
	push = sin(PI * smoothstep(-0.15, 0.015, age))
	lift = smoothstep(-0.09, 0.15, age)
	feet = smoothstep(0.0, 0.24, age) * (1.0 - brake)
	# Alternate a short powered burst with gliding. During a climb the
	# downstroke stays strong. The wing tips trail the leading edge.
	var pulse := smoothstep(-0.3, 0.45, sin(age * 3.9 + 1.0))
	var effort := maxf(1.0 - smoothstep(0.5, 1.1, age), smoothstep(0.2, 3.5, climb_rate))
	var cruise := 0.08 + 0.69 * pulse * smoothstep(-2.7, 0.2, climb_rate)
	power = lerpf(power, maxf(effort, cruise), k)
	# Use the same stroke phase even when a client joins in mid-flight.
	phase = 1.15 + TAU * (3.45 * age + 0.54 * (1.0 - exp(-1.6 * maxf(age, 0.0))))
	var wave := sin(phase + 0.18 * sin(phase))
	beat = lerpf(0.11 + power * (0.16 + 0.78 * wave), 0.68, brake)
	wrist = (-cos(phase) * 0.81 - 0.26 * wave) * power * (1.0 - brake)
	height = -0.064 * push - 0.034 * wave * power * lift
	attitude = lerpf(-0.46 + clampf(climb_rate * 0.054, -0.22, 0.39), 0.07, brake) * lift
	bank = lerpf(bank, clampf(turn * 1.3, -0.49, 0.49) * feet, k)
