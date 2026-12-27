extends RefCounted

const Flight := preload("res://scripts/flight.gd")
var turn_in := 0.0
var turn_target := 0.0
var perched := false
var flight_wait := 0.0
var plan: Flight
var route_index := 0
var last_position := Vector3.ZERO
var stuck := 0.0

func _init(bird) -> void:
	# Stagger departures, including the first few seconds of a new round.
	flight_wait = 1.0 + (bird.slot * 7 % 20) * 1.1 + randf_range(0, 0.7)
	route_index = randi_range(0, 15)
	idle(bird)

func idle(bird) -> void:
	bird.change(bird.State.IDLE, randf_range(2, 4))
	turn_in = randf_range(0.55, 1.65)
	turn_target = bird.rotation.y

func walk(bird) -> void:
	route_index += 1
	var point: Vector3
	if route_index % 3 == 0:
		point = bird.game.flock_target(bird.slot)
	else:
		# A stride coprime to sixteen visits the whole grid over time.
		point = bird.game.sector_target((bird.slot + route_index * 5) % 16)
	if bird.position.distance_squared_to(point) < 6.25:
		point = bird.game.open_ground()
	bird.agent.target_position = point
	bird.change(bird.State.WALK, 24.0)
	last_position = bird.position
	stuck = 0.0

func takeoff(bird, point: Vector3) -> void:
	begin_flight(bird, Flight.new(bird.position, point, 0.0))

func begin_flight(bird, route: Flight) -> void:
	plan = route
	perched = false
	bird.flight_time = -Flight.WINDUP
	bird.change(bird.State.FLIGHT, plan.duration + Flight.WINDUP)
	bird.velocity = Vector3.ZERO

func try_depart(bird) -> bool:
	if not bird.is_on_floor():
		return false
	var candidate = Flight.choose(bird, perched)
	if not candidate:
		flight_wait = randf_range(2, 5)
		return false
	begin_flight(bird, candidate)
	return true

func fly(bird, delta: float) -> Vector3:
	bird.flight_time += delta
	var t: float = bird.flight_time
	if t <= 0.0:
		bird.velocity.y = -0.5
		var away: Vector3 = plan.sample(0.3) - bird.position
		bird.rotation.y = lerp_angle(bird.rotation.y, atan2(-away.x, -away.z), 1.0 - exp(-18 * delta))
		return Vector3.ZERO
	if t < plan.duration:
		var diff: Vector3 = plan.sample(t) - bird.position
		bird.velocity.y = clampf(diff.y / delta, -7.5, 10.0)
		return (diff.slide(Vector3.UP) / delta).limit_length(10.5)
	# No in-air PECK or teleport if the approach was interrupted.
	if not bird.is_on_floor():
		bird.velocity.y = maxf(-6.0, minf(-0.65, bird.velocity.y - 10.0 * delta))
		return Vector3.ZERO
	plan = null
	bird.flight_time = 0.0
	bird.velocity.y = 0.0
	perched = bird.position.y > 0.5
	flight_wait = randf_range(14, 32)
	bird.change(bird.State.PECK, 1.5)
	return Vector3.ZERO

func step(bird, delta: float) -> Vector3:
	flight_wait -= delta
	if bird.state == bird.State.FLIGHT:
		return fly(bird, delta)
	if bird.state == bird.State.IDLE:
		turn_in -= delta
		if turn_in <= 0:
			turn_target = randf_range(-PI, PI)
			turn_in = randf_range(1.0, 3.0)
		bird.rotation.y = lerp_angle(bird.rotation.y, turn_target, 1.0 - exp(-12.0 * delta))
		if bird.state_time <= 0:
			if (perched or flight_wait <= 0.0) and try_depart(bird):
				return Vector3.ZERO
			if perched:
				idle(bird)
			else:
				walk(bird)
	elif bird.state == bird.State.WALK:
		if flight_wait <= 0.0 and try_depart(bird):
			return Vector3.ZERO
		var next: Vector3 = bird.agent.get_next_path_position()
		if bird.position.distance_squared_to(last_position) > 0.04:
			stuck = 0.0
			last_position = bird.position
		stuck += delta
		if bird.agent.is_navigation_finished() or bird.state_time <= 0.0:
			bird.change(bird.State.PECK, 1.5)
		elif stuck > 1.0:
			walk(bird)
		else:
			return (next - bird.position).slide(Vector3.UP).normalized() * bird.SPEED
	elif bird.state == bird.State.PECK and bird.state_time <= 0:
		idle(bird)
	return Vector3.ZERO
