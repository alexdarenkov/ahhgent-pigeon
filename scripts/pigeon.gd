extends CharacterBody3D

enum State { IDLE, WALK, PECK, ROLL, COVER, FLIGHT, AIMING }
const CLIPS := ["IDLE", "WALK", "PECK", "ROLL", "COVER", "FLIGHT", "AIMING"]
const SPEED := 2.8
const GRAVITY := 20.0
const EYE := Vector3(0, 1.57, 0)
const REST := Vector3(0, 0.42, 0)
const Arms := preload("res://scripts/sidearms.gd")
const Cover := preload("res://scripts/cover.gd")
const Knockout := preload("res://scripts/knockout.gd")
const Bot := preload("res://scripts/bot.gd")

var game
var peer_id := 0
var is_player := false
var slot := 0
var is_pecking := false
var has_weapon := false
var weapon_id := Arms.Type.GLOCK
var aim_pitch := -0.2
var is_exposed := false
var dead := false
var score := 0
var status_time := 0.0
var state := State.IDLE
var state_time := 0.0
var posture_side := 1.0
var cover_normal := Vector3.ZERO
var cover_edge := false
var entry_yaw := 0.0
var entry_gap := 0.0
var shoulder := 0.0
var flight_time := 0.0

var walk_input := Vector2.ZERO
var view_yaw := 0.0
var input_lifetime := 0.0
var cooldown := 0.0
var shot := Vector2.INF
var hold_flight := false
var roll_direction := Vector3.ZERO
var smoothed := Vector3.ZERO
var smooth_yaw := 0.0
var brain
var pending := ""
var was_dead := false
var stunt_age := 0.0
var pose_delta := 0.0
var pose_distance := Vector3.ZERO
var pose_turn := 0.0
var pose_height := 0.0

@onready var agent: NavigationAgent3D = $Agent
@onready var model := $Model
@onready var pivot: Node3D = $Pivot
@onready var arm: SpringArm3D = $Pivot/Arm
@onready var ray: RayCast3D = $Pivot/Arm/Camera/Ray
@onready var probe: RayCast3D = $WallProbe

func _ready() -> void:
	view_yaw = rotation.y
	smooth_yaw = view_yaw
	smoothed = position
	ray.add_exception(self)
	arm.set_physics_process(game.local_bird == self)
	if game.local_bird == self:
		follow_camera()
	if not is_player and multiplayer.is_server():
		brain = Bot.new(self)
	apply_life()

func can_act() -> bool:
	return not dead and state not in [State.PECK, State.ROLL]

func act(kind: String) -> void:
	if not can_act():
		return
	if kind in ["glock", "usp"]:
		weapon_id = Arms.Type.GLOCK if kind == "glock" else Arms.Type.USP
		has_weapon = true
	elif kind == "weapon":
		has_weapon = not has_weapon
	else:
		pending = kind

func change(to: State, seconds := 0.0) -> void:
	state = to
	state_time = seconds
	is_pecking = state == State.PECK

func wall_normal(direction: Vector3) -> Vector3:
	probe.target_position = global_basis.inverse() * direction * 0.88
	probe.force_raycast_update()
	if probe.is_colliding() and absf(probe.get_collision_normal().y) < 0.15:
		return probe.get_collision_normal().slide(Vector3.UP).normalized()
	return Vector3.ZERO

func process_action() -> void:
	var kind := pending
	pending = ""
	if not can_act() or not is_on_floor():
		return
	match kind:
		"jump":
			cover_normal = Vector3.ZERO
			velocity.y = 6.8
			flight_time = 0.0
			change(State.FLIGHT)
		"peck":
			if not has_weapon and cover_normal.is_zero_approx():
				change(State.PECK, 1.0)
		"roll":
			if is_exposed:
				return
			posture_side = -1.0 if walk_input.x < -0.1 else 1.0
			roll_direction = input_direction()
			if roll_direction.is_zero_approx():
				roll_direction = Vector3.FORWARD.rotated(Vector3.UP, view_yaw)
			cover_normal = Vector3.ZERO
			has_weapon = false
			rotation.y = atan2(-roll_direction.x, -roll_direction.z)
			change(State.ROLL, 0.4)
		"cover":
			if not cover_normal.is_zero_approx():
				cover_normal = Vector3.ZERO
			else:
				cover_normal = wall_normal(-global_basis.z)
				if not cover_normal.is_zero_approx():
					entry_yaw = rotation.y
					entry_gap = maxf(0.0, (probe.global_position - probe.get_collision_point()).dot(cover_normal) - Cover.DISTANCE)
					change(State.COVER, Cover.DURATION)
					var along := Vector3.UP.cross(cover_normal)
					var view := Vector3.FORWARD.rotated(Vector3.UP, view_yaw)
					var preference := input_direction() if absf(walk_input.x) > 0.1 else view
					posture_side = -1.0 if along.dot(preference) < -0.05 else 1.0

func can_peek() -> bool:
	# Test the wall in front of the leading shoulder, not the wall behind us.
	var side := Vector3.UP.cross(cover_normal) * posture_side
	var start := probe.global_position + side * Cover.PEEK_REACH
	var q := PhysicsRayQueryParameters3D.create(start, start - cover_normal * 0.88, 1)
	var space := get_world_3d().direct_space_state
	if not space.intersect_ray(q).is_empty():
		return false
	# A perpendicular wall at an inside corner must also block the lean.
	q.from = probe.global_position
	q.to = start
	return space.intersect_ray(q).is_empty()

func input_direction() -> Vector3:
	return Vector3(walk_input.x, 0, walk_input.y).rotated(Vector3.UP, view_yaw)

func player_velocity(delta: float) -> Vector3:
	input_lifetime -= delta
	if input_lifetime <= 0:
		walk_input = Vector2.ZERO
		hold_flight = false
	if state in [State.ROLL, State.PECK] and state_time < 0.00001:
		change(State.IDLE)
	process_action()
	if state == State.ROLL:
		return roll_direction * 6.5
	if state == State.PECK:
		return Vector3.ZERO
	var direction := input_direction()
	var speed := SPEED * (0.35 if is_exposed else 1.0)
	if not cover_normal.is_zero_approx():
		if walk_input.y > 0.4 or wall_normal(-cover_normal).dot(cover_normal) < 0.95:
			cover_normal = Vector3.ZERO
		else:
			var elapsed := Cover.DURATION - state_time
			var gap := probe.global_position.distance_to(probe.get_collision_point()) - Cover.DISTANCE
			var remaining := entry_gap * (1.0 - Cover.slide_fraction(elapsed))
			if gap > remaining + 0.001:
				move_and_collide(-cover_normal * (gap - remaining))
			cover_edge = can_peek()
			var tangent := Vector3.UP.cross(cover_normal)
			if tangent.dot(Vector3.RIGHT.rotated(Vector3.UP, view_yaw)) < 0:
				tangent = -tangent
			return tangent * walk_input.x * speed
	if not is_on_floor() or velocity.y > 0.1:
		change(State.FLIGHT)
		flight_time += delta
		if hold_flight:
			if flight_time < 0.62:
				velocity.y = maxf(velocity.y, 4.0)
			velocity.y = maxf(velocity.y - 5.6 * delta, -1.65)
		else:
			velocity.y -= GRAVITY * delta
	else:
		flight_time = 0.0
		change(State.AIMING if has_weapon else (State.IDLE if direction.is_zero_approx() else State.WALK))
	return direction * speed

func _physics_process(delta: float) -> void:
	if not game.active:
		return
	if multiplayer.is_server():
		simulate(delta)
	if game.local_bird == self:
		follow_camera()

func simulate(delta: float) -> void:
	cooldown = maxf(0, cooldown - delta)
	state_time = maxf(0, state_time - delta)
	status_time = maxf(0, status_time - delta)
	if dead:
		if status_time > 0.00001:
			Knockout.step(self, delta)
		else:
			respawn()
		return
	if status_time < 0.00001:
		is_exposed = false
	var motion: Vector3 = player_velocity(delta) if is_player else brain.step(self, delta)
	if state != State.COVER:
		cover_edge = false
	var offset := 0.55 if has_weapon else (0.42 if state == State.COVER else 0.0)
	shoulder = move_toward(shoulder, offset, 3.5 * delta)
	update_hitbox()
	if shot.is_finite():
		if can_act() and has_weapon and cooldown <= 0:
			shoot(shot)
			if is_exposed:
				motion = motion.limit_length(SPEED * 0.35)
		shot = Vector2.INF
	if state == State.COVER:
		var along := Vector3.UP.cross(cover_normal) * posture_side + cover_normal * 0.045
		var tangent_yaw := atan2(-along.x, -along.z)
		var guard := Cover.ready_weight(cover_normal, view_yaw) if has_weapon else 1.0
		var goal := lerp_angle(view_yaw, tangent_yaw, guard)
		var progress := Cover.turn_fraction(Cover.DURATION - state_time)
		if progress < 1.0:
			rotation.y = lerp_angle(entry_yaw, goal, progress)
		else:
			rotation.y = lerp_angle(rotation.y, goal, 1.0 - exp(-16.0 * delta))
	else:
		var facing := Vector3.FORWARD.rotated(Vector3.UP, view_yaw) if has_weapon else motion
		if facing.length_squared() > 0.001:
			rotation.y = lerp_angle(rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-12.0 * delta))
	velocity.x = motion.x
	velocity.z = motion.z
	if state != State.FLIGHT:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	position.x = clampf(position.x, -19.2, 19.2)
	position.z = clampf(position.z, -19.2, 19.2)

func update_hitbox() -> void:
	var height := 0.72 if dead or state == State.ROLL else 1.22
	if not is_equal_approx($Hitbox.shape.height, height):
		$Hitbox.shape.height = height
		$Hitbox.position.y = height * 0.5

func apply_life() -> void:
	if dead or was_dead:
		model.reset_pose()
	was_dead = dead
	stunt_age = 0.0
	pose_delta = 0.0
	pose_distance = Vector3.ZERO
	pose_turn = 0.0
	pose_height = 0.0
	model.visible = true
	$Contact.visible = true
	collision_layer = 0 if dead else 2
	update_hitbox()
	if not dead:
		smoothed = position
		smooth_yaw = rotation.y
		model.position = REST
		model.rotation = Vector3.ZERO

func die(direction: Vector3) -> void:
	if dead or not multiplayer.is_server():
		return
	dead = true
	is_exposed = false
	has_weapon = false
	cover_normal = Vector3.ZERO
	cover_edge = false
	shoulder = 0.0
	flight_time = 0.0
	hold_flight = false
	posture_side = -1.0 if direction.dot(basis.x) < 0.0 else 1.0
	change(State.IDLE)
	status_time = Knockout.RESPAWN
	shot = Vector2.INF
	pending = ""
	walk_input = Vector2.ZERO
	apply_life()
	Knockout.launch(self, direction)

func respawn() -> void:
	position = game.spawn_point()
	velocity = Vector3.ZERO
	dead = false
	status_time = 0.0
	input_lifetime = 0.0
	hold_flight = false
	walk_input = Vector2.ZERO
	change(State.IDLE)
	if is_player:
		rotation.y = view_yaw
	else:
		rotation.y = randf_range(-PI, PI)
		agent.target_position = position
		brain = Bot.new(self)
	apply_life()

func camera_center(at: Vector3, right: Vector3) -> Vector3:
	var eye := at + EYE
	if shoulder < 0.001:
		return eye
	var obstruction := PhysicsRayQueryParameters3D.create(eye, eye + right * (shoulder + 0.14), 1)
	var wall := get_world_3d().direct_space_state.intersect_ray(obstruction)
	if wall:
		return eye + right * maxf(0, eye.distance_to(wall.position) - 0.14)
	return eye + right * shoulder

func follow_camera() -> void:
	pivot.global_rotation = Vector3($Controls.pitch, $Controls.yaw, 0)
	var anchor := global_position if multiplayer.is_server() else smoothed
	pivot.global_position = camera_center(anchor, pivot.global_basis.x)

func shoot(angles: Vector2) -> void:
	cooldown = 0.5
	view_yaw = angles.x
	aim_pitch = angles.y
	var aim := Basis.from_euler(Vector3(angles.y, angles.x, 0))
	var center := camera_center(global_position, aim.x)
	# Reconstruct the arm on the server, including obstruction by walls.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = arm.shape
	query.transform = Transform3D(aim, center)
	query.motion = aim.z * arm.spring_length
	query.collision_mask = 1
	var space := get_world_3d().direct_space_state
	var safe := space.cast_motion(query)[0]
	var length := maxf(0.0, safe * arm.spring_length - arm.margin)
	var origin := center + aim.z * length
	ray.global_transform = Transform3D(aim, origin)
	ray.force_raycast_update()
	var end := origin - aim.z * 64.0
	var target
	if ray.is_colliding():
		end = ray.get_collision_point()
		target = ray.get_collider()
	# No shooting through a bench or over cover that blocks the barrel.
	var level := Basis(Vector3.UP, view_yaw)
	var mount := Arms.mount(Arms.elevation(aim_pitch))
	var muzzle := global_position + Vector3.UP * (REST.y + Arms.SOCKET.y) + level.x * Arms.SOCKET.x
	var block := space.intersect_ray(PhysicsRayQueryParameters3D.create(muzzle, end, 1))
	if block:
		end = block.position
		target = null
	var result := 0
	if target is CharacterBody3D and target != self and not target.dead:
		target.die(-aim.z)
		if target.is_player:
			score += 1
			result = 1
		else:
			is_exposed = true
			is_pecking = false
			status_time = 3.0
			result = -1
	var flash := global_position + REST + level * (mount * Vector3(0, 0, -Arms.LENGTHS[weapon_id]))
	if block and muzzle.distance_to(end) < muzzle.distance_to(flash):
		flash = end
	game.tracer.rpc(flash, end, peer_id, result, weapon_id)

func _process(delta: float) -> void:
	if not game.active:
		return
	if was_dead != dead:
		apply_life()
	if not multiplayer.is_server():
		update_hitbox()
	var snap := multiplayer.is_server() or smoothed.distance_squared_to(position) > 2.25
	var t := 1.0 if snap else 1.0 - exp(-26.0 * delta)
	var last_location := smoothed
	var last_yaw := smooth_yaw
	smoothed = smoothed.lerp(position, t)
	smooth_yaw = lerp_angle(smooth_yaw, rotation.y, t)
	model.rotation.y = angle_difference(rotation.y, smooth_yaw)
	$Contact.global_position = smoothed + global_basis * Vector3(0, 0.008, 0.06)
	if dead:
		# Smooth the 30 Hz countdown between snapshots without rewinding.
		var stamp := Knockout.RESPAWN - status_time
		stunt_age = maxf(stunt_age, clampf(stunt_age + delta, stamp, stamp + 0.05))
		model.visible = stunt_age < Knockout.HIDE_AT
		$Contact.visible = model.visible
		if model.visible:
			Knockout.pose(model, stunt_age, posture_side)
			model.global_position = smoothed + REST * model.scale.y
		return
	# Keep all positions at display rate. Only throttle distant, ordinary
	# poses. The same rules apply to an undercover player and to an NPC.
	pose_distance += smoothed - last_location
	pose_turn += angle_difference(last_yaw, smooth_yaw)
	pose_delta += delta
	if game.local_bird != self and state in [State.IDLE, State.WALK, State.PECK] and not has_weapon and not is_exposed and model.last_clip == CLIPS[state] and model.draw_time == 0.0:
		var cam := get_viewport().get_camera_3d()
		if cam:
			var dist_sq := cam.global_position.distance_squared_to(smoothed)
			var interval := 0.0
			if cam.is_position_behind(smoothed) and dist_sq > 4.0:
				interval = 0.08
			elif dist_sq > 196.0 or (game.quality == 0 and dist_sq > 81.0):
				interval = 1.0 / 30.0
			if pose_delta < interval:
				model.global_position = smoothed + REST + Vector3.UP * pose_height
				return
	var travel := pose_distance.rotated(Vector3.UP, -smooth_yaw)
	var yaw_rate := pose_turn / maxf(pose_delta, 0.001)
	var ready := Cover.ready_weight(cover_normal, view_yaw) if state == State.COVER and has_weapon else 0.0
	var clearance := 9.0
	if is_player and state == State.FLIGHT and travel.y <= 0.0:
		var ray_start := smoothed + Vector3.UP * 0.08
		var surface := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(ray_start, ray_start + Vector3.DOWN * 1.4, 1))
		if surface:
			clearance = maxf(0, smoothed.y - surface.position.y)
	pose_height = model.animate(pose_delta, CLIPS[state], state_time, has_weapon, is_exposed,
		weapon_id, aim_pitch, angle_difference(smooth_yaw, view_yaw), travel, posture_side, yaw_rate, cover_edge, ready,
		flight_time, clearance)
	model.global_position = smoothed + REST + Vector3.UP * pose_height
	pose_turn = 0.0
	pose_delta = 0.0
	pose_distance = Vector3.ZERO
