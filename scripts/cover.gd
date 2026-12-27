extends RefCounted

# Shared timing for server movement and the local pose. Only the initial
# approach and turn affect the CharacterBody, all follow-through is visual.
const DURATION := 0.56
const CONTACT := 0.16
const DISTANCE := 0.37
const PEEK_REACH := 0.58

var elapsed := 0.0
var contact := 0.0
var plant := 0.0
var settle := 0.0
var peek := 0.0
var guard := 0.0
var check := 0.0

static func slide_fraction(seconds: float) -> float:
	return smoothstep(0.0, CONTACT, seconds)

static func turn_fraction(seconds: float) -> float:
	return smoothstep(0.0, CONTACT + 0.035, seconds)

static func ready_weight(normal: Vector3, yaw: float) -> float:
	var into_wall := -Vector3.FORWARD.rotated(Vector3.UP, yaw).dot(normal)
	return smoothstep(0.04, 0.48, into_wall)

func advance(dt: float, active: bool, entering: bool, remaining: float,
		edge: bool, ready: float, moving: float) -> void:
	if active:
		# Don't replay the approach when joining during a held pose.
		var sample := clampf(DURATION - remaining, 0.0, DURATION)
		if entering:
			elapsed = sample
		else:
			elapsed = maxf(sample, elapsed + dt)
			if remaining > 0.0:
				elapsed = minf(elapsed, sample + 0.05)
		plant = sin(PI * smoothstep(0.0, CONTACT, elapsed))
		contact = sin(PI * smoothstep(0.09, 0.35, elapsed))
		settle = sin(PI * smoothstep(0.23, DURATION, elapsed))
		var scan := fposmod(maxf(0.0, elapsed - 0.32), 3.4)
		check = smoothstep(0.0, 0.16, scan) * (1.0 - smoothstep(0.76, 1.02, scan))
	else:
		plant = move_toward(plant, 0.0, dt * 9.0)
		contact = move_toward(contact, 0.0, dt * 8.0)
		settle = move_toward(settle, 0.0, dt * 7.0)
		check = 0.0
	var lean := smoothstep(0.24, 0.54, elapsed) * (1.0 - 0.75 * moving)
	peek = move_toward(peek, lean if active and edge else 0.0, dt * 5.0)
	guard = move_toward(guard, ready if active else 0.0, dt * 7.5)
