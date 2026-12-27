extends RefCounted

var turn_in := 0.0
var turn_target := 0.0
var perched := false
var approach := false
var flight_wait := 0.0
var destination := Vector3.ZERO

func _init(bird) -> void:
	flight_wait = 2.0 if bird.slot == 0 else randf_range(32, 115)
	idle(bird)

func idle(bird) -> void:
	bird.change(bird.State.IDLE, randf_range(2, 4))
	turn_in = randf_range(0.55, 1.65)
	turn_target = bird.rotation.y

func takeoff(bird, point: Vector3) -> void:
	destination = point
	bird.change(bird.State.FLIGHT, 2.8)
	bird.velocity.y = 5.0

func step(bird, delta: float) -> Vector3:
	flight_wait -= delta
	if bird.state == bird.State.IDLE:
		turn_in -= delta
		if turn_in <= 0:
			turn_target = randf_range(-PI, PI)
			turn_in = randf_range(1.0, 3.0)
		bird.rotation.y = lerp_angle(bird.rotation.y, turn_target, 1.0 - exp(-12.0 * delta))
		if bird.state_time <= 0:
			if perched:
				takeoff(bird, Vector3(bird.position.x, 0, 8.0))
			else:
				approach = flight_wait <= 0
				var point: Vector3 = bird.game.flock_target(bird.slot)
				if approach:
					point = Vector3(randf_range(-3.0,3.0), 0, 8.1)
				bird.agent.target_position = point
				bird.change(bird.State.WALK, 24.0)
	elif bird.state == bird.State.WALK:
		var next: Vector3 = bird.agent.get_next_path_position()
		if bird.agent.is_navigation_finished() or bird.state_time <= 0:
			if approach and bird.position.distance_to(bird.agent.target_position) < 0.7:
				takeoff(bird, Vector3(bird.position.x, 0.98, 10.85))
			else:
				bird.change(bird.State.PECK, 1.5)
		else:
			return (next - bird.position).slide(Vector3.UP).normalized() * bird.SPEED
	elif bird.state == bird.State.PECK and bird.state_time <= 0:
		idle(bird)
	elif bird.state == bird.State.FLIGHT:
		var diff: Vector3 = (destination - bird.position).slide(Vector3.UP)
		if (diff.length() < 0.18 and bird.is_on_floor() and bird.velocity.y <= 0) or bird.state_time <= 0:
			perched = bird.position.y > 0.6
			flight_wait = randf_range(48, 135)
			approach = false
			bird.change(bird.State.PECK, 1.5)
		else:
			bird.velocity.y = maxf(-3.0, bird.velocity.y - 9.4 * delta)
			return diff.limit_length(bird.SPEED * delta) / delta
	return Vector3.ZERO
