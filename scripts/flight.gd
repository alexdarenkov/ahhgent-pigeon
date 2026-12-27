extends RefCounted

# A plan is evaluated only by the server. The actor still uses move_and_slide
# and replicates its normal position, yaw and flight clock.
const WINDUP := 0.15
const MAX_AIRBORNE := 6
const TREE_CENTRES := [Vector2(12,14), Vector2(14,12)]
var origin: Vector3
var target: Vector3
var bend: Vector3
var duration: float
var altitude: float
var climb: float
var descent: float

func _init(start: Vector3, end: Vector3, curve: float) -> void:
	origin = start
	target = end
	var horizontal := (end - start).slide(Vector3.UP)
	var distance := horizontal.length()
	bend = horizontal.normalized().cross(Vector3.UP) * curve
	duration = maxf(1.55, distance / 6.9 + 1.13)
	var clearance := clampf(distance * 0.32, 1.3, 5.7)
	altitude = maxf(maxf(origin.y, target.y) + 1.45, clearance + randf_range(0.15, 0.95))
	climb = minf(duration * 0.42, 0.65 + (altitude - origin.y) * 0.13)
	descent = minf(duration * 0.48, 0.72 + (altitude - target.y) * 0.18)

func sample(seconds: float) -> Vector3:
	var t := clampf(seconds / duration, 0, 1)
	# Ease into the turn and brake before the feet extend.
	var u := t - sin(TAU * t) * 0.78 / TAU
	var p := origin.lerp(target, u) + bend * sin(u * PI)
	var up := clampf(seconds / climb, 0, 1)
	var down := smoothstep(duration - descent, duration, seconds)
	p.y = lerpf(origin.y, altitude, up * (2.0 - up))
	p.y = lerpf(p.y, target.y, down)
	return p

func clear_path(bird) -> bool:
	var space: PhysicsDirectSpaceState3D = bird.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.36
	query.shape = sphere
	query.collision_mask = 1
	var count := ceili(duration * 10.0)
	var previous := origin
	for i in range(1, count + 1):
		var p := sample(duration * i / count)
		if maxf(absf(p.x), absf(p.z)) > 18.9:
			return false
		# Fine foliage is decorative and absent from the collision map.
		if p.y > 0.9 and p.y < 6.2:
			var quadrant := Vector2(absf(p.x), absf(p.z))
			for tree in TREE_CENTRES:
				if quadrant.distance_squared_to(tree) < 6.25:
					return false
		query.transform = Transform3D(Basis.IDENTITY, previous + Vector3.UP * 0.44)
		query.motion = p - previous
		if space.cast_motion(query)[0] < 0.999:
			return false
		previous = p
	return true

static func perch(game, index: int) -> Vector3:
	var sign_x := 1.0 if randf() > 0.5 else -1.0
	match index:
		0, 1:
			var roof: Node3D = game.get_node("Region/CorniceNorth" if index == 0 else "Region/CorniceSouth")
			return roof.to_global(Vector3(sign_x * randf_range(0.54, 1.06), 0.09, randf_range(-0.57, 0.57)))
		2, 3:
			var seat: Node3D = game.get_node("Region/BenchLeft/Seat" if index == 2 else "Region/BenchRight/Seat")
			return seat.to_global(Vector3(sign_x * randf_range(0.52, 1.24), 0.085, 0.21))
		_:
			return Vector3(randf_range(-3.3, 3.3), 0.98, randf_range(10.25, 12.38))

static func choose(bird, from_roof: bool):
	var others: Array = bird.game.actors.get_children()
	var flights := []
	for other in others:
		if not other.is_player and not other.dead and other.state == other.State.FLIGHT and other.brain.plan:
			flights.append(other)
	if flights.size() >= MAX_AIRBORNE:
		return null
	var elevated := not from_roof and randf() < 0.46
	var first := randi_range(0, 4)
	for attempt in 12:
		var point: Vector3
		if elevated and attempt < 5:
			point = perch(bird.game, (first + attempt) % 5)
		else:
			point = bird.game.open_ground()
		var distance: float = bird.position.distance_to(point)
		if distance < (9.0 if attempt < 8 else 5.0) or distance > 34.0:
			continue
		var busy := false
		for other in others:
			if other != bird and not other.dead and other.position.distance_squared_to(point) < 1.8:
				busy = true
				break
		if busy:
			continue
		var arc = new(bird.position, point, randf_range(-1.0, 1.0) * minf(4.5, distance * 0.2))
		for other in flights:
			var route = other.brain.plan
			if point.distance_squared_to(route.target) < 2.0:
				busy = true
				break
			for step in range(1, 1 + ceili(arc.duration * 4.0)):
				var t := step * 0.25
				if arc.sample(t).distance_squared_to(route.sample(other.flight_time + t)) < 2.25:
					busy = true
					break
			if busy:
				break
		if not busy and arc.clear_path(bird):
			return arc
	return null
