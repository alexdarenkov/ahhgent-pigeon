# Полный код · Агент Клюв

[Инструкция и запуск](../README.md) · [Иерархия](NODES.md)

- [scripts/main.gd](../scripts/main.gd)
- [scripts/controls.gd](../scripts/controls.gd)
- [scripts/pigeon.gd](../scripts/pigeon.gd)
- [scripts/bot.gd](../scripts/bot.gd)
- [scripts/flight.gd](../scripts/flight.gd)
- [scripts/air_pose.gd](../scripts/air_pose.gd)
- [scripts/visual.gd](../scripts/visual.gd)
- [scripts/motion.gd](../scripts/motion.gd)
- [scripts/cover.gd](../scripts/cover.gd)
- [scripts/knockout.gd](../scripts/knockout.gd)
- [scripts/effects.gd](../scripts/effects.gd)
- [scripts/sidearms.gd](../scripts/sidearms.gd)
- [scripts/outline.gdshader](../scripts/outline.gdshader)
- [scripts/city.gd](../scripts/city.gd)
- [scripts/surfaces.gd](../scripts/surfaces.gd)
- [scripts/ui.gd](../scripts/ui.gd)
- [world/bake.gd](../world/bake.gd)
- [art/convert.gd](../art/convert.gd)
- [art/build.py](../art/build.py)
- [tests/benchmark.gd](../tests/benchmark.gd)
- [tests/capacity.gd](../tests/capacity.gd)
- [tests/cover.gd](../tests/cover.gd)
- [tests/flock.gd](../tests/flock.gd)
- [tests/knockout.gd](../tests/knockout.gd)
- [tests/local.gd](../tests/local.gd)
- [tests/network.gd](../tests/network.gd)
- [tests/poses.gd](../tests/poses.gd)
- [tests/skin.gd](../tests/skin.gd)

## [scripts/main.gd](../scripts/main.gd)

```gdscript
extends Node3D

const PIGEON := preload("res://scenes/Pigeon.tscn")
const LIMIT := 8
const BOT_COUNT := 20
const FX := preload("res://scripts/effects.gd")
const MAX_PITCH := 0.32
const MIN_PITCH := -1.12

@onready var actors := $Actors
@onready var ui := $UI
var session: ENetMultiplayerPeer
var connecting := false
var active := false
var paused_input := false
var local_bird
var connect_timeout := 0.0
var flock_points: Array[Vector3] = []
var flock_clock := 0.0
var quality := 1
var hud_delay := 0.0
const QUALITY_NAMES := ["Быстро", "Баланс", "Высоко"]
const SETTINGS := "user://graphics.cfg"

func _ready() -> void:
	# Clients only communicate with peer 1. No client-to-client relay.
	multiplayer.server_relay = false
	$Spawner.spawn_function = make_bird
	multiplayer.peer_connected.connect(peer_arrived)
	multiplayer.peer_disconnected.connect(peer_left)
	multiplayer.connected_to_server.connect(enter_game)
	multiplayer.connection_failed.connect(failed)
	multiplayer.server_disconnected.connect(failed)
	ui.setup(self)
	var prefs := ConfigFile.new()
	prefs.load(SETTINGS)
	var default_quality := 0 if OS.get_name() == "Linux" else 2
	set_quality(int(prefs.get_value("video", "quality", default_quality)))

func cycle_quality() -> void:
	set_quality((quality + 1) % QUALITY_NAMES.size())
	var prefs := ConfigFile.new()
	prefs.set_value("video", "quality", quality)
	prefs.save(SETTINGS)

func set_quality(level: int) -> void:
	quality = clampi(level, 0, 2)
	ui.graphics_text(QUALITY_NAMES[quality])
	if DisplayServer.get_name() == "headless":
		return
	var high := quality == 2
	var fast := quality == 0
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var env: Environment = $Environment.environment
	env.ssao_enabled = not fast and forward
	env.ssil_enabled = high and forward
	env.volumetric_fog_enabled = high and forward
	env.fog_density = 0.0012 if high and forward else 0.004
	env.glow_enabled = not fast
	var view := get_viewport()
	view.msaa_3d = Viewport.MSAA_2X if high else Viewport.MSAA_DISABLED
	view.scaling_3d_scale = 0.75 if fast else 1.0
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	var sun: DirectionalLight3D = $Sun
	sun.light_angular_distance = 0.6 if high else 0.0
	sun.shadow_blur = 1.35 if high else 1.0
	sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL,
		DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][quality]
	sun.directional_shadow_max_distance = [25.0, 43.0, 62.0][quality]
	RenderingServer.directional_shadow_atlas_set_size(4096 if high else 2048, false)
	RenderingServer.directional_soft_shadow_filter_set_quality([1, 2, 4][quality])
	for leaves in get_tree().get_nodes_in_group("leaf_detail"):
		leaves.multimesh.visible_instance_count = ceili(leaves.multimesh.instance_count * 0.32) if fast else -1

func _process(delta: float) -> void:
	if connecting:
		connect_timeout -= delta
		if connect_timeout <= 0.0:
			leave("Истекло время подключения")
	if not active:
		$Lobby/Star.rotation.y = deg_to_rad(125) + sin(Time.get_ticks_msec() * 0.0014) * 0.09
	elif is_instance_valid(local_bird):
		hud_delay -= delta
		if hud_delay <= 0.0:
			ui.update_hud(local_bird, actors, 0.08 - hud_delay)
			hud_delay = 0.08

func start(host: bool, ip: String, port: int) -> void:
	if host:
		# The map may be active a frame before this region has polygons.
		var deadline := Time.get_ticks_msec() + 2500
		while NavigationServer3D.region_get_random_point($Region.get_rid(), 1, true) == Vector3.ZERO:
			if Time.get_ticks_msec() > deadline:
				ui.message("Сетка навигации недоступна")
				return
			await get_tree().physics_frame
	if session != null:
		return
	if port < 1 or port > 65535 or (not host and not ip.is_valid_ip_address()):
		ui.message("Проверьте IP и порт (1–65535)")
		return
	session = ENetMultiplayerPeer.new()
	var error := session.create_server(port, LIMIT - 1) if host else session.create_client(ip, port)
	if error != OK:
		session = null
		ui.message("Ошибка ENet · " + error_string(error))
		return
	multiplayer.multiplayer_peer = session
	if host:
		enter_game()
		update_flocks()
		spawn_player(1)
		for i in BOT_COUNT:
			$Spawner.spawn([0, i, spawn_point(), randf_range(-PI, PI)])
	else:
		connecting = true
		connect_timeout = 9.0
		ui.wait_for_host()

func enter_game() -> void:
	connecting = false
	active = true
	$Lobby.hide()
	ui.enter()
	set_pause(false)

func failed() -> void:
	leave.call_deferred("Нет связи с хостом")

func leave(reason := "") -> void:
	connecting = false
	active = false
	paused_input = false
	local_bird = null
	if session != null:
		session.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		session = null
	for bird in actors.get_children():
		actors.remove_child(bird)
		bird.queue_free()
	for burst in get_tree().get_nodes_in_group("shot_effects"):
		burst.get_node("Audio").stop()
		burst.queue_free()
	$Lobby.show()
	$Lobby/Camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ui.reset(reason)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
		cycle_quality()
		return
	if event.is_action_pressed("ui_cancel"):
		if ui.help.visible:
			ui.help.hide()
			get_viewport().set_input_as_handled()
			return
		if active:
			set_pause(not paused_input)
		elif connecting:
			leave()
		get_viewport().set_input_as_handled()

func set_pause(value: bool) -> void:
	paused_input = value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	ui.pause_panel.visible = value
	ui.hud.visible = not value

func peer_arrived(id: int) -> void:
	if active and multiplayer.is_server():
		spawn_player(id)

func peer_left(id: int) -> void:
	if active and multiplayer.is_server():
		var bird := actors.get_node_or_null("Player_%d" % id)
		if bird:
			bird.queue_free()

func _physics_process(delta: float) -> void:
	if active and multiplayer.is_server():
		flock_clock -= delta
		if flock_clock <= 0.0:
			update_flocks()

func update_flocks() -> void:
	flock_clock = 13.0
	var spots: Array[Vector3] = [Vector3(-5, 0, 3.6), Vector3(5, 0, -0.4)]
	for marker in $Crumbs.get_children():
		spots.append(marker.position)
	spots.shuffle()
	flock_points.clear()
	for i in 5:
		flock_points.append(spots[i])

func flock_target(slot: int) -> Vector3:
	var offset := Vector3.RIGHT.rotated(Vector3.UP, slot * PI * 0.5 + randf_range(-0.36, 0.36))
	var point := flock_points[slot >> 2] + offset * randf_range(0.65, 1.48)
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, point)

func sector_target(cell: int) -> Vector3:
	var centre := Vector3((cell % 4 - 1.5) * 9, 0, (floori(cell / 4.0) - 1.5) * 9)
	var point := centre + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
	return NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, point)

func open_ground() -> Vector3:
	var p := NavigationServer3D.region_get_random_point($Region.get_rid(), 1, true)
	p.y = 0.0
	return p

func spawn_point() -> Vector3:
	var point := Vector3.ZERO
	for attempt in 48:
		point = NavigationServer3D.region_get_random_point($Region.get_rid(), 1, true)
		point.y = 0.03
		var free := true
		for other in actors.get_children():
			if point.distance_squared_to(other.position) < 3.24:
				free = false
				break
		if free:
			break
	return point

func spawn_player(id: int) -> void:
	var taken := []
	for bird in actors.get_children():
		if bird.is_player:
			taken.append(bird.slot)
	for slot in range(1, LIMIT + 1):
		if not taken.has(slot):
			var pos := spawn_point()
			$Spawner.spawn([id, slot, pos, atan2(pos.x, pos.z)])
			return

func make_bird(data: Array) -> Node:
	var bird := PIGEON.instantiate()
	bird.peer_id = data[0]
	bird.is_player = data[0] != 0
	bird.slot = data[1]
	bird.name = "Player_%d" % data[0] if bird.is_player else "Bot_%02d" % data[1]
	bird.position = data[2]
	bird.rotation.y = data[3]
	bird.game = self
	if bird.is_player:
		bird.get_node("Controls").set_multiplayer_authority(bird.peer_id)
		if bird.peer_id == multiplayer.get_unique_id():
			local_bird = bird
	return bird

# The client never supplies a peer ID, a world position, or a hit result.
func sender_bird():
	if not active or not multiplayer.is_server():
		return null
	var id := multiplayer.get_remote_sender_id()
	return actors.get_node_or_null("Player_%d" % id)

@rpc("any_peer", "call_local", "unreliable_ordered", 1)
func move_input(axes: Vector2, yaw: float, lift: bool = false, pitch: float = -0.2) -> void:
	var bird = sender_bird()
	if bird and axes.is_finite() and is_finite(yaw) and is_finite(pitch):
		bird.walk_input = axes.limit_length()
		bird.view_yaw = wrapf(yaw, -PI, PI)
		bird.input_lifetime = 0.3
		bird.hold_flight = lift
		bird.aim_pitch = clampf(pitch, MIN_PITCH, MAX_PITCH)

@rpc("any_peer", "call_local", "reliable")
func action(kind: String) -> void:
	var bird = sender_bird()
	if bird and kind in ["peck", "jump", "weapon", "roll", "cover", "glock", "usp"]:
		bird.act(kind)

@rpc("any_peer", "call_local", "reliable")
func fire(yaw: float, pitch: float) -> void:
	var bird = sender_bird()
	if bird and is_finite(yaw) and is_finite(pitch):
		if bird.has_weapon and bird.can_act() and bird.cooldown <= 0.0:
			bird.shot = Vector2(wrapf(yaw, -PI, PI), clampf(pitch, MIN_PITCH, MAX_PITCH))

@rpc("authority", "call_local", "reliable")
func tracer(start_pos: Vector3, end_pos: Vector3, shooter: int, result: int, weapon_id: int) -> void:
	var shooter_bird := actors.get_node_or_null("Player_%d" % shooter)
	if shooter_bird:
		shooter_bird.model.recoil(weapon_id)
	if DisplayServer.get_name() != "headless":
		FX.shot(self, start_pos, end_pos, result, weapon_id == 1)
	if shooter == multiplayer.get_unique_id():
		ui.feedback(result)
```

## [scripts/controls.gd](../scripts/controls.gd)

```gdscript
extends Node

@onready var bird := get_parent()
var yaw := 0.0
var pitch := -0.235
var send_in := 0.0
var previous := Vector2.ZERO

func _ready() -> void:
	yaw = bird.rotation.y
	if not bird.is_player or not is_multiplayer_authority():
		set_process_input(false)
		set_physics_process(false)
		return
	bird.get_node("Pivot/Arm/Camera").make_current()

func _input(event: InputEvent) -> void:
	if bird.game.paused_input or not bird.game.active or bird.dead:
		return
	if event is InputEventMouseMotion:
		yaw = wrapf(yaw - event.relative.x * 0.0028, -PI, PI)
		pitch = clampf(pitch - event.relative.y * 0.0028, bird.game.MIN_PITCH, bird.game.MAX_PITCH)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: bird.game.action.rpc_id(1, "glock")
			KEY_2: bird.game.action.rpc_id(1, "usp")
			KEY_E: bird.game.action.rpc_id(1, "peck")
			KEY_SPACE: bird.game.action.rpc_id(1, "jump")
			KEY_CTRL, KEY_C: bird.game.action.rpc_id(1, "roll")
			KEY_Q: bird.game.action.rpc_id(1, "cover")
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_RIGHT: bird.game.action.rpc_id(1, "weapon")
			MOUSE_BUTTON_LEFT: bird.game.fire.rpc_id(1, yaw, pitch)

func _physics_process(delta: float) -> void:
	if not bird.game.active:
		return
	var axes := Vector2.ZERO
	if not bird.game.paused_input and not bird.dead:
		axes.x = int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A))
		axes.y = int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W))
	send_in -= delta
	if send_in <= 0.0 or axes != previous:
		var lift: bool = not bird.game.paused_input and Input.is_physical_key_pressed(KEY_SPACE)
		bird.game.move_input.rpc_id(1, axes.normalized(), yaw, lift, pitch)
		previous = axes
		send_in = 1.0 / 30.0
```

## [scripts/pigeon.gd](../scripts/pigeon.gd)

```gdscript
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
```

## [scripts/bot.gd](../scripts/bot.gd)

```gdscript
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
```

## [scripts/flight.gd](../scripts/flight.gd)

```gdscript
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
```

## [scripts/air_pose.gd](../scripts/air_pose.gd)

```gdscript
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
```

## [scripts/visual.gd](../scripts/visual.gd)

```gdscript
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
```

## [scripts/motion.gd](../scripts/motion.gd)

```gdscript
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
```

## [scripts/cover.gd](../scripts/cover.gd)

```gdscript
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
```

## [scripts/knockout.gd](../scripts/knockout.gd)

```gdscript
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
```

## [scripts/effects.gd](../scripts/effects.gd)

```gdscript
extends RefCounted

const SOUND := preload("res://audio/shot.res")

static func shot(world: Node3D, origin: Vector3, end: Vector3, result: int, suppressed := false) -> void:
	var fx := Node3D.new()
	world.add_child(fx)
	fx.add_to_group("shot_effects")
	fx.global_position = origin
	var sound := AudioStreamPlayer3D.new()
	sound.name = "Audio"
	sound.stream = SOUND
	sound.unit_size = 7.0
	sound.max_distance = 27.0 if suppressed else 48.0
	sound.volume_db = -10.0 if suppressed else -3.0
	sound.pitch_scale = randf_range(0.94, 1.06)
	fx.add_child(sound)
	sound.play()
	var flash := OmniLight3D.new()
	flash.light_color = Color("ff9e4f")
	flash.omni_range = 2.8
	flash.light_energy = 1.7 if suppressed else 6.0
	fx.add_child(flash)
	var fade := fx.create_tween()
	fade.tween_property(flash, "light_energy", 0, 0.085)
	fade.tween_interval(1.9)
	fade.tween_callback(fx.queue_free)
	var direction := origin.direction_to(end)
	if direction.is_zero_approx():
		direction = Vector3.FORWARD
	burst(fx, Vector3.ZERO, direction, false)
	eject(fx, direction, suppressed)
	if result != 0:
		burst(fx, end - origin, Vector3.UP, true)

static func burst(parent: Node3D, offset: Vector3, direction: Vector3, feathers: bool) -> void:
	var emitter := GPUParticles3D.new()
	emitter.emitting = false
	emitter.one_shot = true
	if feathers:
		emitter.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	emitter.amount = 42 if feathers else 18
	emitter.lifetime = 1.55 if feathers else 0.4
	emitter.explosiveness = 0.94
	emitter.position = offset
	emitter.visibility_aabb = AABB(Vector3(-5,-5,-5), Vector3(10,10,10))
	var settings := ParticleProcessMaterial.new()
	settings.direction = direction
	settings.spread = 83 if feathers else 17
	settings.initial_velocity_min = 1.0
	settings.initial_velocity_max = 3.6
	settings.angular_velocity_min = -400
	settings.angular_velocity_max = 400
	settings.gravity = Vector3(0, -4.5 if feathers else 0.85, 0)
	settings.scale_min = 0.5
	settings.scale_max = 1.3
	settings.particle_flag_rotate_y = true
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.colors = PackedColorArray([Color(1,1,1,1 if feathers else 0.36),Color(0.67,0.72,0.85,0)])
	settings.color_ramp = ramp
	emitter.process_material = settings
	var shape := SphereMesh.new()
	shape.radial_segments = 8
	shape.rings = 4
	shape.radius = 0.028 if feathers else 0.076
	shape.height = 0.23 if feathers else 0.14
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.84
	shape.material = mat
	emitter.draw_pass_1 = shape
	parent.add_child(emitter)
	emitter.emitting = true

static func eject(parent: Node3D, direction: Vector3, suppressed: bool) -> void:
	var casing := GPUParticles3D.new()
	casing.emitting = false
	casing.one_shot = true
	casing.amount = 1
	casing.lifetime = 0.49
	casing.position = -direction * (0.8 if suppressed else 0.36)
	var motion := ParticleProcessMaterial.new()
	motion.direction = (direction.cross(Vector3.UP) + 0.62 * Vector3.UP).normalized()
	motion.spread = 9
	motion.initial_velocity_min = 1.65
	motion.initial_velocity_max = 2.35
	motion.gravity = Vector3.DOWN * 10.5
	casing.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	casing.process_material = motion
	var brass := StandardMaterial3D.new()
	brass.metallic = 0.86
	brass.roughness = 0.25
	brass.albedo_color = Color("f0b34e")
	var shell := CylinderMesh.new()
	shell.top_radius = 0.015
	shell.bottom_radius = 0.017
	shell.height = 0.069
	shell.radial_segments = 10
	shell.material = brass
	casing.draw_pass_1 = shell
	parent.add_child(casing)
	casing.emitting = true
```

## [scripts/sidearms.gd](../scripts/sidearms.gd)

```gdscript
extends RefCounted

enum Type { GLOCK, USP }
const NAMES := ["Glock 18", "USP-S"]
const SCENES := [preload("res://scenes/Glock18.tscn"), preload("res://scenes/USP.tscn")]
const SOCKET := Vector3(0.399, 0.192, -0.36)
const LENGTHS := [0.520, 0.961]

static func elevation(pitch: float) -> float:
	# The camera looks over the wing. Converge at a typical engagement distance.
	return clampf(pitch + 0.15, -0.9, 0.45)

static func mount(elevation_angle: float) -> Transform3D:
	# Keep the grip fixed in the wing as the barrel lifts.
	var tilt := Basis(Vector3.RIGHT, elevation_angle)
	var hold := Vector3(0, -0.215, 0.01)
	return Transform3D(tilt, SOCKET + hold - tilt * hold)
```

## [scripts/outline.gdshader](../scripts/outline.gdshader)

```glsl
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
uniform float thickness = 0.024;
void vertex() {
	vec3 world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * world_normal * thickness;
}
void fragment() {
	ALBEDO = vec3(1.0, 0.008, 0.015);
	EMISSION = vec3(3.0, 0.0, 0.0);
}
```

## [scripts/city.gd](../scripts/city.gd)

```gdscript
extends Node3D

# All decoration is deterministic and outside the navigation bake.
var rng := RandomNumberGenerator.new()
const Surfaces := preload("res://scripts/surfaces.gd")
var batches := [[], [], [], [], [], [], []]
var side := Transform3D.IDENTITY

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Surfaces.apply($"../Region")
	rng.seed = 3817
	paving()
	kiosks()
	for i in 4:
		side = Transform3D(Basis(Vector3.UP, i * PI / 2.0), Vector3.ZERO)
		for j in 6:
			facade(-18.75 + 7.5 * j, j)
		for x in [-12.0, 12.0]:
			tree(x, -14)
		for x in [-7.0, 7.0]:
			lantern(x)
	side = Transform3D.IDENTITY
	for marker in $"../Crumbs".get_children():
		for j in 9:
			var offset := Vector3(randn(0.34), 0.066, randn(0.34))
			box(marker.position + offset, Vector3(0.13, 0.12, 0.15), "e29131" if j % 3 else "ffce60", randn(2))
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 9
	sphere.rings = 5
	var cylinder := CylinderMesh.new()
	cylinder.height = 1.0
	cylinder.top_radius = 0.5
	cylinder.bottom_radius = 0.5
	cylinder.radial_segments = 10
	flush(0, BoxMesh.new())
	flush(1, sphere)
	flush(2, cylinder)
	flush(3, BoxMesh.new())
	flush(4, BoxMesh.new())
	flush(5, SphereMesh.new())
	flush(6, BoxMesh.new())
	batches.clear()

func randn(amount: float) -> float:
	return rng.randf_range(-amount, amount)

func pick(items: Array) -> String:
	return items[rng.randi_range(0, items.size() - 1)]

func box(pos: Vector3, size: Vector3, color: String, yaw := 0.0, kind := 0) -> void:
	var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(size)
	batches[kind].append([side * Transform3D(basis, pos), Color(color).darkened(0.18)])

func flush(index: int, mesh: PrimitiveMesh) -> void:
	var mat := StandardMaterial3D.new()
	if index in [0, 3]:
		mat = Surfaces.stone(Color.WHITE, 0.78, 1.45 if index == 3 else 0.61, 0.3)
	elif index == 4:
		mat.metallic = 0.62
		mat.roughness = 0.24
	elif index == 6:
		mat.emission_enabled = true
		mat.emission = Color("ffbe75")
		mat.emission_energy_multiplier = 2.1
	elif index == 5:
		mesh.radial_segments = 5
		mesh.rings = 2
		mat.backlight_enabled = true
		mat.backlight = Color(0.18, 0.23, 0.08)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true

	mesh.material = mat
	# A world-sized MultiMesh renders all four blocks even when the camera
	# only sees one. Give each neighbourhood its own culling bounds.
	var cells := {}
	for item in batches[index]:
		var p: Vector3 = item[0].origin
		var key := Vector2i(floori(p.x / 12.0), floori(p.z / 12.0))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(item)
	for items in cells.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = mesh
		batch.instance_count = items.size()
		for i in batch.instance_count:
			batch.set_instance_transform(i, items[i][0])
			batch.set_instance_color(i, items[i][1])
		var group := MultiMeshInstance3D.new()
		group.multimesh = batch
		# The ground and tree crowns already cast the broad shadows.
		if index in [3, 5, 6]:
			group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if index == 5:
			group.add_to_group("leaf_detail")
		add_child(group)

func paving() -> void:
	# Dark asphalt strip outside the staggered granite courses.
	for row in range(-40, 40):
		for col in range(-18, 18):
			var x := col + 0.5 + 0.5 * (row & 1)
			if abs(x) > 17.5:
				continue
			var color := pick(["b4aea3","bdb8af","bbb6a8","c2bdb2","c9c4ba"])
			if abs(row + 0.5) in [20.5, 21.5] or abs(x) in [10.0, 10.5, 11.0]:
				color = "8b8780"
			box(Vector3(x,-0.02,row*0.45+0.225),Vector3(0.988,0.052,0.439),color,0,3)
	for i in 4:
		side = Transform3D(Basis(Vector3.UP, i * PI/2), Vector3.ZERO)
		for j in range(-18,18):
			box(Vector3(j+0.5,0,-18.1),Vector3(0.983,0.078,0.24),"cbc0a9",0,3)
	side = Transform3D.IDENTITY
	for i in 180:
		box(Vector3(randn(19), 0.008, randn(19)), Vector3(0.087, 0.009, 0.16), pick(["bd6941","eca137","edb747"]), randn(3))
	for x in range(-4, 4):
		for z in 4:
			box(Vector3(x+0.5, 0.974, 10+z), Vector3(0.985, 0.02, 0.98), pick(["b0ada1","aba594","c4baa1"]),0,3)
	for i in 7:
		box(Vector3(0.22 + randn(0.3), 1.013, 11.61 + randn(0.22)), Vector3(0.066, 0.059, 0.077), "da8322", randn(3))

func tree(x: float, z: float) -> void:
	for i in 11:
		var size := 1.57 + randn(0.4)
		var p := Vector3(x + randn(1.36), 4.15 + randn(0.89), z + randn(1.2))
		box(p, Vector3(size, size * 1.16, size), pick(["375231","748240","344c27","586d33","3b6338"]), randn(3), 1)
		for j in 58:
			var normal := Vector3(randn(1), randn(1), randn(1)).normalized()
			var tip := p + normal * size * rng.randf_range(0.46,0.78)
			box(tip, Vector3(0.5,0.34,0.62), pick(["294d26","7c923c","637c35","3c632b","5a723a"]), randn(3), 5)
	for i in 20:
		box(Vector3(x + randn(1.25), 1.29, z + randn(1.25)), Vector3(0.64, 0.52, 0.71), pick(["627e3c","7eaa37","639144"]), randn(3), 1)

func lantern(x: float) -> void:
	var dark := "24394a"
	box(Vector3(x, 2.1, -19.76), Vector3(0.129, 4.2, 0.129), dark, 0, 2)
	box(Vector3(x, 4.37, -19.76), Vector3(0.43, 0.68, 0.43), "ffe9ad",0,6)
	for a in [-1,1]:
		for b in [-1,1]:
			box(Vector3(x+0.214*a,4.37,-19.76+0.214*b),Vector3(0.04,0.74,0.04),dark,0,4)
	for h in [1.4,1.6,3.8]:
		box(Vector3(x,h,-19.76),Vector3(0.28,0.12,0.28),dark,0,2)
	for y in [4.0, 4.77]:
		box(Vector3(x, y, -19.76), Vector3(0.61, 0.112, 0.61), dark)
	box(Vector3(x, 4.91, -19.76), Vector3(0.28, 0.23, 0.28), dark, 0, 2)

func facade(x: float, index: int) -> void:
	var height := 9.25 + rng.randi_range(0, 2) * 3
	var color: String = ["b38971","cbaf8c","ab8574","d6bd97","8f9d99","b28369"][index]
	var trim := "dfd3bf"
	var glass := "263748"
	var awning := pick(["b74737","236969","bd4b32"])
	box(Vector3(x, height/2, -25), Vector3(7.49, height, 6), color)
	for y in [3.45, height - 0.4, height]:
		box(Vector3(x, y, -24.9), Vector3(7.53, 0.22, 6.57), trim)
	# Metal roof, dormers and rainwater pipe.
	var roof := Basis(Vector3.RIGHT, 0.61) * Basis.from_scale(Vector3(7.48,0.2,3.86))
	batches[4].append([side * Transform3D(roof, Vector3(x,height+1.02,-23.42)), Color("414a53")])
	box(Vector3(x,height+0.71,-25),Vector3(7.48,1.44,3.45),"41434a")
	box(Vector3(x,height+2.08,-25),Vector3(7.5,0.13,0.23),"242e38",0,4)
	box(Vector3(x-3.57,height/2,-21.69),Vector3(0.12,height,0.12),"34404b",0,2)
	for dx in [-2.33, 0.0, 2.33]:
		box(Vector3(x+dx,height+0.72,-22.7),Vector3(1.04,1.22,1.28),trim)
		box(Vector3(x+dx,height+1.34,-22.7),Vector3(1.27,0.12,1.58),"434e5c",0,4)
		box(Vector3(x+dx,height+0.73,-22.03),Vector3(0.78,0.97,0.09),glass,0,4)
		box(Vector3(x+dx,height+0.73,-21.98),Vector3(0.05,0.97,0.05),trim)
	# Storefront glazing and metal mullions.
	for k in range(-6,7):
		box(Vector3(x+k*0.571,1.4,-21.64),Vector3(0.063,2.8,0.084),"203635",0,4)
	box(Vector3(x,2.12,-21.61),Vector3(6.98,0.076,0.095),"283e3a",0,4)
	box(Vector3(x,3.74,-21.66),Vector3(6.87,0.56,0.14),"263735",0,4)
	var signboard := Label3D.new()
	signboard.text = ["P Â T I S S E R I E","B I S T R O","F L E U R S","C A F É","L I B R A I R I E","H Ô T E L"][index]
	signboard.font_size = 64
	signboard.pixel_size = 0.0068
	signboard.outline_size = 0
	signboard.modulate = Color("ffe4b4")
	signboard.transform = side * Transform3D(Basis.IDENTITY, Vector3(x,3.74,-21.53))
	add_child(signboard)
	box(Vector3(x - 2, height + 1, -24), Vector3(0.78, 1.85, 0.73), color)
	box(Vector3(x - 2, height + 1.94, -24), Vector3(0.95, 0.23, 0.96), "a25546")
	for j in 3:
		var wx := x + (j - 1) * 2.34
		box(Vector3(wx, 1.58, -21.91), Vector3(1.98, 3.16, 0.21), glass)
		for level in range(5, int(height), 3):
			var y := float(level) + 0.1
			box(Vector3(wx, y, -21.97), Vector3(1.52, 2.16, 0.21), trim)
			box(Vector3(wx, y, -21.83), Vector3(1.26, 1.91, 0.12), pick([glass,"44535e","384550"]),0,4)
			box(Vector3(wx, y + 0.3, -21.74), Vector3(1.32, 0.082, 0.076), trim)
			box(Vector3(wx, y, -21.74), Vector3(0.08, 1.93, 0.075), trim)
			box(Vector3(wx, y - 1.03, -21.73), Vector3(1.82, 0.19, 0.56), trim)
			if (level + index + j) % 6 == 1:
				for pane in [-1,1]:
					box(Vector3(wx+pane*0.317,y-0.32,-21.766),Vector3(0.535,1.077,0.025),"ffc275",0,6)
			if level == 5:
				box(Vector3(wx, y - 1, -21.43), Vector3(1.91,0.18,1.14), trim)
				for k in 10:
					box(Vector3(wx - 0.86 + k*0.19, y-0.45,-20.93), Vector3(0.038,1.01,0.038),"22282c",0,4)
				box(Vector3(wx,y+0.05,-20.93),Vector3(1.84,0.063,0.067),"27262d",0,4)
			if rng.randf() < 0.35:
				box(Vector3(wx, y - 0.84, -21.52), Vector3(1.28, 0.28, 0.33), "a14c3a")
				box(Vector3(wx, y - 0.62, -21.52), Vector3(1.29, 0.23, 0.36), "628347")
	for j in 13:
		var stripe: String = awning if j % 2 == 0 else trim
		box(Vector3(x + (j-6)*0.53, 3.12, -21.33), Vector3(0.53, 0.22, 1.61), stripe)
		box(Vector3(x + (j-6)*0.53, 2.89, -20.56), Vector3(0.53, 0.35, 0.07), stripe)

func kiosks() -> void:
	for sign_x in [-1,1]:
		var x: float = 8.4 * sign_x
		var z: float = 5.8 * sign_x
		var paint := "254641"
		for i in [-1,1]:
			for j in [-1,1]:
				box(Vector3(x+1.47*i,1.5,z+1.0*j),Vector3(0.18,3,0.18),paint,0,4)
			box(Vector3(x,1.76,z+1.018*i), Vector3(2.83,1.48,0.05),"35454c",0,4)
			box(Vector3(x+1.5*i,1.76,z), Vector3(0.05,1.48,1.94),"283c45",0,4)
			for bar in range(-4,5):
				box(Vector3(x+0.29*bar,1.76,z+1.06*i),Vector3(0.031,1.49,0.035),paint,0,4)
			for h in [0.16,1.04,2.41,2.84]:
				box(Vector3(x,h,z),Vector3(3.15,0.097,2.21),"a0895c",0,4)
			var sign_label := Label3D.new()
			sign_label.text = "P R E S S E"
			sign_label.font_size = 64
			sign_label.outline_size = 0
			sign_label.pixel_size = 0.005
			sign_label.modulate = Color("eed39f")
			sign_label.position = Vector3(x,2.62,z+1.04*i)
			sign_label.rotation.y = PI if i < 0 else 0.0
			add_child(sign_label)
		for j in range(-7,8):
			box(Vector3(x+0.2*j,0.56,z),Vector3(0.045,0.81,2.065),paint,0,4)
```

## [scripts/surfaces.gd](../scripts/surfaces.gd)

```gdscript
extends RefCounted

# Share the identical noise maps across paving, walls, roofs and benches.
static var normal: NoiseTexture2D
static var diffuse: NoiseTexture2D

static func make_textures() -> void:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.055
	noise.fractal_octaves = 5
	noise.fractal_gain = 0.63
	normal = NoiseTexture2D.new()
	normal.width = 256
	normal.height = 256
	normal.noise = noise
	normal.seamless = true
	normal.as_normal_map = true
	normal.bump_strength = 2.5
	diffuse = NoiseTexture2D.new()
	diffuse.noise = noise
	diffuse.width = 256
	diffuse.height = 256
	diffuse.seamless = true
	diffuse.color_ramp = Gradient.new()
	diffuse.color_ramp.colors = PackedColorArray([Color(0.48,0.46,0.44), Color.WHITE])

static func stone(color: Color, roughness: float, scale: float, grit: float) -> StandardMaterial3D:
	if not normal:
		make_textures()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = diffuse
	mat.roughness = roughness
	mat.metallic = 0
	mat.normal_enabled = true
	mat.normal_texture = normal
	mat.normal_scale = grit
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * scale
	return mat

static func apply(region: Node) -> void:
	var concrete := stone(Color("b3a28d"), 0.91, 0.7, 0.52)
	var cap := stone(Color("b4ae9e"), 0.72, 0.75, 0.45)
	var wood := stone(Color("935534"), 0.64, 0.6, 0.36)
	wood.uv1_scale = Vector3(0.2, 2, 2)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("304448")
	steel.metallic = 0.82
	steel.roughness = 0.37
	for block in region.find_children("*","CSGBox3D",true,false):
		var id := String(block.name)
		if id == "Floor":
			block.material = stone(Color("64656a"), 0.93, 1.8, 0.74)
		elif id in ["Roof","Parapet","Border"] or id.begins_with("Planter"):
			block.material = concrete
		elif id in ["Cap","RoofTop"]:
			block.material = cap
		elif id == "Seat" or id.begins_with("Back"):
			block.material = wood
		elif id.begins_with("Post") or id.begins_with("Foot"):
			block.material = steel
```

## [scripts/ui.gd](../scripts/ui.gd)

```gdscript
extends CanvasLayer

const INK := Color("121b30")
const GOLD := Color("ffca47")
const PAPER := Color("fff7e7")
const LIGHT := Color("b9c9dd")
const RED := Color("ff796a")
var game
var graphics_buttons: Array[Button] = []
var quality_notice: Label
var notice_left := 0.0
var menu: Control
var hud: Control
var pause_panel: Control
var help: Control
var host: Button
var join: Button
var address: LineEdit
var port: LineEdit
var note: Label
var table: Label
var status: Label
var sidearm: Label
var hint: Label
var result: Label
var feedback_time := 0.0
var bold := SystemFont.new()
var title_font := SystemFont.new()

func setup(main: Node) -> void:
	game = main
	bold.font_names = PackedStringArray(["Arial", "DejaVu Sans", "Liberation Sans"])
	bold.font_weight = 700
	title_font.font_names = PackedStringArray(["Arial Black", "DejaVu Sans", "Arial"])
	title_font.font_weight = 900
	title_font.font_stretch = 95
	menu = layer()
	build_menu()
	hud = layer()
	build_hud()
	pause_panel = layer()
	build_pause()
	help = layer()
	build_help()
	reset("")

func layer() -> Control:
	var root := Control.new()
	root.size = Vector2(1280, 720)
	add_child(root)
	return root

func style(bg: Color, border := Color.TRANSPARENT, radius := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(2)
	s.content_margin_left = 16
	s.content_margin_right = 16
	return s

func panel(parent: Control, rect: Rect2, color: Color) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", style(color))
	parent.add_child(p)
	return p

func label(parent: Node, txt: String, x: int, y: int, size: int, color := PAPER, width := 0) -> Label:
	var l := Label.new()
	l.position = Vector2(x, y)
	l.text = txt
	l.add_theme_font_override("font", bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if width:
		l.size.x = width
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l

func button(parent: Control, txt: String, rect: Rect2, primary := false) -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = txt
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", bold)
	b.add_theme_font_size_override("font_size", 21)
	var bg := GOLD if primary else Color("2c3d59")
	var fg := INK if primary else PAPER
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := bg
		if state == "hover":
			fill = bg.lightened(0.14)
		if state == "pressed" or state == "disabled":
			fill = bg.darkened(0.23)
		b.add_theme_stylebox_override(state, style(fill))
		b.add_theme_color_override("font_" + state + "_color", fg)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(b)
	return b

func field(txt: String, x: int, width: int) -> LineEdit:
	var f := LineEdit.new()
	f.position = Vector2(x, 405)
	f.size = Vector2(width, 54)
	f.text = txt
	f.max_length = 5 if width < 150 else 45
	f.add_theme_font_size_override("font_size", 20)
	f.add_theme_color_override("font_color", PAPER)
	f.add_theme_stylebox_override("normal", style(Color("1b2941"), Color("394964")))
	f.add_theme_stylebox_override("focus", style(Color("1b2941"), GOLD))
	f.text_submitted.connect(func(_s): connect_game(false))
	menu.add_child(f)
	return f

func quality_button(parent: Control, rect: Rect2) -> void:
	var b := button(parent, "", rect)
	b.add_theme_font_size_override("font_size", 17)
	b.pressed.connect(game.cycle_quality)
	graphics_buttons.append(b)

func graphics_text(mode: String) -> void:
	for b in graphics_buttons:
		b.text = "Графика   ·   " + mode + "   F3"
	quality_notice.text = "Графика   ·   " + mode
	notice_left = 1.6 if game.active and not game.paused_input else 0.0
	quality_notice.visible = notice_left > 0

func build_menu() -> void:
	menu.draw.connect(draw_menu)
	label(menu, "СЕТЕВАЯ ИГРА     /     2–8 ИГРОКОВ     /     v%s" % ProjectSettings.get_setting("application/config/version"), 106, 72, 15, GOLD)
	var wordmark := Node2D.new()
	wordmark.position = Vector2(81, 94)
	wordmark.skew = 0.117
	menu.add_child(wordmark)
	for i in 2:
		var logo := label(wordmark, ["АГЕНТ","КЛЮВ"][i], 0, i * 88, 98, [PAPER, GOLD][i])
		logo.add_theme_font_override("font", title_font)
		logo.add_theme_color_override("font_outline_color", [PAPER, GOLD][i])
		logo.add_theme_constant_override("outline_size", 4)
	label(menu, "Затеряйся в стае. Вычисли агентов.", 70, 312, 19, LIGHT)
	label(menu, "IP ХОСТА", 70, 378, 15, LIGHT)
	label(menu, "ПОРТ", 337, 378, 15, LIGHT)
	address = field("127.0.0.1", 70, 251)
	port = field("7777", 337, 105)
	host = button(menu, "Host", Rect2(70, 480, 178, 58), true)
	join = button(menu, "Join", Rect2(264, 480, 178, 58))
	host.pressed.connect(connect_game.bind(true))
	join.pressed.connect(connect_game.bind(false))
	note = label(menu, "", 70, 556, 16, RED)
	note.size.x = 380
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var guide := button(menu, "Как играть", Rect2(44, 620, 145, 48))
	guide.flat = true
	quality_button(menu, Rect2(202,622,240,44))
	guide.add_theme_font_size_override("font_size", 17)
	guide.add_theme_color_override("font_color", LIGHT)
	guide.add_theme_color_override("font_hover_color", GOLD)
	guide.pressed.connect(func(): help.show())
	var rec := label(menu, "REC", 1171, 51, 16)
	rec.add_theme_color_override("font_shadow_color", Color("684035"))
	rec.add_theme_constant_override("shadow_offset_y", 1)

func draw_menu() -> void:
	menu.draw_colored_polygon(PackedVector2Array([Vector2.ZERO,Vector2(565,0),Vector2(503,720),Vector2(0,720)]),INK)
	menu.draw_line(Vector2(565,0),Vector2(503,720),GOLD,5,true)
	menu.draw_line(Vector2(70,599),Vector2(442,599),Color("30405a"),1)
	cross(menu, Vector2(83,81), 12, GOLD)
	menu.draw_rect(Rect2(1136,45,88,33),Color("141d36df"))
	menu.draw_circle(Vector2(1156,61),6,Color("fc5045"))
	for x in [-1,1]:
		for y in [-1,1]:
			var corner := Vector2(911 + 331*x, 360 + 322*y)
			if x < 0:
				corner.x += 26
			menu.draw_polyline(PackedVector2Array([corner-Vector2(0,34*y),corner,corner-Vector2(34*x,0)]),PAPER,3,true)

func cross(parent: Control, at: Vector2, radius: float, color: Color) -> void:
	parent.draw_arc(at,radius,0,TAU,40,color,2,true)
	for i in 4:
		var dir := Vector2.RIGHT.rotated(i * PI/2)
		parent.draw_line(at+dir*(radius-4),at+dir*(radius+5),color,2,true)
	parent.draw_circle(at,2,color)

func build_hud() -> void:
	hud.draw.connect(func():
		cross(hud, Vector2(640,360), 11, Color("172239a0"))
		cross(hud, Vector2(640,360), 9, PAPER))
	var board := panel(hud, Rect2(24,24,218,92), Color("131b30e6"))
	label(board, "СЧЁТ", 18, 12, 15, GOLD)
	table = label(board, "", 18, 37, 17)
	hint = label(panel(hud, Rect2(190,647,900,48), Color("131b30df")), "", 0, 13, 17, PAPER, 900)
	sidearm = label(panel(hud, Rect2(1006,24,250,46), Color("131b30e6")), "", 0, 12, 17, GOLD, 250)
	status = label(hud, "", 320, 56, 25, GOLD, 640)
	result = label(hud, "", 400, 394, 23, GOLD, 480)
	quality_notice = label(hud, "", 320, 95, 19, GOLD, 640)
	for item in [result, status, quality_notice]:
		item.add_theme_color_override("font_outline_color", INK)
		item.add_theme_constant_override("outline_size", 7)

func build_pause() -> void:
	panel(pause_panel,Rect2(-12,-12,1304,744), Color("0b152896"))
	var p := panel(pause_panel,Rect2(418,158,444,404),INK)
	label(p,"Меню",0,35,32,PAPER,444)
	label(p,"Матч продолжается",0,84,17,LIGHT,444)
	button(p,"Продолжить",Rect2(42,137,360,52),true).pressed.connect(game.set_pause.bind(false))
	button(p,"Как играть",Rect2(42,201,360,46)).pressed.connect(func(): help.show())
	quality_button(p, Rect2(42,260,360,46))
	button(p,"Выйти в лобби",Rect2(42,319,360,46)).pressed.connect(game.leave)

func build_help() -> void:
	panel(help,Rect2(-12,-12,1304,744),Color("091125b4"))
	var box := panel(help,Rect2(297,100,686,520),INK)
	label(box,"Как играть",40,30,32,GOLD)
	label(box,"Host создаёт матч. Join подключается по IP хоста.\nСреди 20 обычных голубей прячутся другие игроки.",41,91,19)
	for i in 5:
		var y := 150 + 30 * i
		label(box, ["WASD", "E", "ПКМ", "C / Ctrl", "1"][i], 41, y, 19, GOLD)
		label(box, ["Движение", "Клевать", "Взять / убрать", "Перекат", "Glock 18"][i], 132, y, 19, LIGHT)
		label(box, ["Мышь", "Space", "ЛКМ", "Q", "2"][i], 353, y, 19, GOLD)
		label(box, ["Обзор", "Полёт при удержании", "Выстрел", "К стене / от стены", "USP-S"][i], 444, y, 19, LIGHT)
	label(box,"Убей агента и получи очко. Он вернётся через 3 с.\nЗа попадание в бота — красный контур и замедление на 3 с.\nТолько агенты делают перекат и прижимаются к стене.",41,313,18)
	button(box,"Понятно",Rect2(40,418,606,58),true).pressed.connect(help.hide)

func connect_game(server: bool) -> void:
	if not port.text.is_valid_int():
		message("Введите номер порта")
		return
	game.start(server, address.text.strip_edges(), port.text.to_int())

func message(msg: String) -> void:
	note.text = msg
	note.add_theme_color_override("font_color", RED)

func wait_for_host() -> void:
	host.disabled = true
	join.disabled = true
	note.add_theme_color_override("font_color", GOLD)
	note.text = "Подключение…   Esc — отмена"

func reset(msg: String) -> void:
	host.disabled = false
	join.disabled = false
	menu.show()
	help.hide()
	hud.hide()
	pause_panel.hide()
	message(msg)

func enter() -> void:
	menu.hide()
	help.hide()
	hud.show()
	feedback_time = 0
	result.text = ""
	status.text = ""

func feedback(hit: int) -> void:
	result.text = "АГЕНТ  +1" if hit == 1 else ("ЭТО БОТ!" if hit == -1 else "ПРОМАХ")
	feedback_time = 0.8
	result.show()

func update_hud(bird: Node, actors: Node, elapsed: float) -> void:
	var scores := []
	for other in actors.get_children():
		if other.is_player:
			scores.append("Агент %02d     %02d%s" % [other.slot, other.score, "   · вы" if other == bird else ""])
	scores.sort()
	table.text = "\n".join(scores)
	table.get_parent().size.y = 57 + 24 * scores.size()
	var secs := "%.1f с" % (bird.state_time if bird.is_pecking else bird.status_time)
	status.text = ""
	if bird.dead:
		status.text = "Возвращение через " + secs
	elif bird.is_exposed:
		status.text = "Вас раскрыли!  −65% скорости    " + secs
	elif bird.is_pecking:
		status.text = "Клевание  " + secs
	sidearm.text = ("[1]  Glock 18      2   USP-S" if bird.weapon_id == 0 else "1   Glock 18      [2]  USP-S")
	sidearm.modulate = GOLD if bird.has_weapon else LIGHT
	if bird.state == bird.State.COVER:
		hint.text = "A / D    Вдоль стены       S / Q    Отойти       ПКМ    Оружие       ЛКМ    Выстрел       Esc    Меню"
	elif bird.has_weapon:
		hint.text = "ЛКМ   Выстрел        ПКМ   Спрятать        C   Перекат        Q   Укрытие        Space   Полёт        Esc   Меню"
	else:
		hint.text = "WASD   Ходьба      E   Клевать      C   Перекат      Q   Укрытие      Space   Полёт      ПКМ   Оружие      Esc   Меню"
	feedback_time -= elapsed
	notice_left -= elapsed
	quality_notice.visible = notice_left > 0
	result.visible = feedback_time > 0.0
```

## [world/bake.gd](../world/bake.gd)

```gdscript
extends SceneTree

func _initialize() -> void:
	call_deferred("bake")

func bake() -> void:
	var scene := load("res://scenes/Main.tscn") as PackedScene
	var main := scene.instantiate()
	var region := main.get_node("Region") as NavigationRegion3D
	main.remove_child(region)
	main.free()
	root.add_child(region)
	await physics_frame
	await physics_frame
	region.bake_navigation_mesh(false)
	var mesh := region.navigation_mesh
	var vertices := mesh.vertices
	var floor_polygons: Array[PackedInt32Array] = []
	for i in mesh.get_polygon_count():
		var poly := mesh.get_polygon(i)
		if vertices[poly[0]].y < 0.4:
			floor_polygons.append(poly)
	if floor_polygons.is_empty():
		push_error("No walkable floor")
		quit(1)
		return
	# Only the largest connected island is reachable without jumping.
	var largest: Array[PackedInt32Array] = []
	while not floor_polygons.is_empty():
		var island: Array[PackedInt32Array] = [floor_polygons.pop_back()]
		var index := 0
		while index < island.size():
			var triangle := island[index]
			index += 1
			for other in floor_polygons.duplicate():
				var shared := 0
				for vertex in other:
					if triangle.has(vertex):
						shared += 1
				if shared >= 2:
					island.append(other)
					floor_polygons.erase(other)
		if island.size() > largest.size():
			largest = island
	mesh.clear_polygons()
	for i in vertices.size():
		vertices[i].y = 0.0
	mesh.vertices = vertices
	for poly in largest:
		mesh.add_polygon(poly)
	print("Walkable polygons: ", mesh.get_polygon_count())
	quit(ResourceSaver.save(mesh, "res://world/plaza.tres"))
```

## [art/convert.gd](../art/convert.gd)

```gdscript
extends SceneTree

func _initialize() -> void:
	for key in ["Pigeon", "Glock18", "USP", "Fold"]:
		var file := "res://art/%s.glb" % key
		if not FileAccess.file_exists(file):
			continue
		var doc := GLTFDocument.new()
		var data := GLTFState.new()
		assert(doc.append_from_file(file, data) == OK)
		var imported := doc.generate_scene(data)
		var root_node := Node3D.new()
		root_node.name = "Bird" if key == "Pigeon" else key
		for n in imported.find_children("*", "MeshInstance3D", true, false):
			var part := MeshInstance3D.new()
			part.name = String(n.name).trim_suffix("_001")
			part.transform = n.transform
			var path := "res://models/%s_%s.res" % [key, n.name]
			var mesh: ArrayMesh = n.mesh
			assert(ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) == OK)
			part.mesh = load(path)
			root_node.add_child(part)
			part.owner = root_node
			print(part.name, " ", part.transform.origin, " ", part.get_aabb())
		if key == "Fold":
			imported.free()
			root_node.free()
			continue
		var packed := PackedScene.new()
		assert(packed.pack(root_node) == OK)
		assert(ResourceSaver.save(packed, "res://scenes/%s.tscn" % root_node.name) == OK)
		root_node.free()
		imported.free()
	quit()
```

## [art/build.py](../art/build.py)

```python
"""Blender 5.2, run with blender -b -t 4 --factory-startup -P art/build.py
Mesh coordinates are art-space landmarks. This creates display meshes only.
"""
import bpy, bmesh, math
from math import sin, cos, pi, tau
from mathutils import Vector, Matrix
from pathlib import Path
OUT=Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version=0
palette={}
def color(s):
    def linear(v):
        v=int(v,16)/255
        return v/12.92 if v<0.04045 else ((v+0.055)/1.055)**2.4
    return [linear(s[k:k+2]) for k in (0,2,4)]+[1.]
def mat(name,hex,rough=.7,metal=0):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    m.diffuse_color=color(hex)
    m.metallic=metal
    m.roughness=rough
    b=m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value=m.diffuse_color
    b.inputs["Roughness"].default_value=rough
    b.inputs["Metallic"].default_value=metal
    palette[name]=m
def start(label):
    global group
    group=bpy.data.collections.new(label)
    bpy.context.scene.collection.children.link(group)
def save():
    bpy.ops.object.select_all(action='DESELECT')
    for ob in group.objects: ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT/(group.name+'.glb')), export_format='GLB',
        use_selection=True,export_yup=True,export_apply=True,export_animations=False,export_cameras=False)
def obj(name,verts,faces,mats,origin=(0,0,0),smooth=True):
    mesh=bpy.data.meshes.new(name)
    o=Vector(origin)
    mesh.from_pydata([Vector(v)-o for v in verts],[],faces)
    if isinstance(mats,str):mats=[mats]*len(faces)
    keys=list(dict.fromkeys(mats))
    for k in keys:mesh.materials.append(palette[k])
    for p,k in zip(mesh.polygons,mats):
        p.material_index=keys.index(k)
        p.use_smooth=smooth
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    ob=bpy.data.objects.new(name,mesh)
    ob.location=o
    group.objects.link(ob)
    return ob
def smoothcurve(seq,n):
    for i in range(len(seq)-1):
        a,b,c,d=seq[max(i-1,0)],seq[i],seq[i+1],seq[min(i+2,len(seq)-1)]
        for j in range(n):
            t=j/n
            yield i,[v+t*0.5*((w-u)+t*((2*u-5*v+4*w-x)+t*(-u+3*v-3*w+x))) for u,v,w,x in zip(a,b,c,d)]
    yield len(seq)-1,seq[-1]
def loft(name,profile,equation,material,origin=(0,0,0),n=24,steps=2):
    vs=[];fs=[];ms=[]
    for i,r in smoothcurve(profile,steps):
        a=len(vs)
        vs.extend(equation(r,tau*j/n) for j in range(n))
        m=material(i) if callable(material) else material
        if a:
            for j in range(n):
                p=a+j;q=a+(j+1)%n
                fs.append([p-n,q-n,q,p]);ms.append(last)
        else:
            fs.append(list(range(n)));ms.append(m)
        last=m
    fs.append(list(range(a,a+n)));ms.append(last)
    return obj(name,vs,fs,ms,origin)
def ball(name,loc,size,material,n=16):
    return loft(name, [[pi*(i/10-.5)*.985] for i in range(11)],
        lambda r,t: Vector(loc)+Vector((cos(t)*cos(r[0])*size[0],sin(t)*cos(r[0])*size[1],sin(r[0])*size[2])),
        material,loc,n,1)
def sweep(name,path,material,n=10):
    vs=[];fs=[];ms=[]
    samples=list(smoothcurve(path,2))
    for i,(k,f) in enumerate(samples):
        prev=Vector(samples[max(0,i-1)][1][:3]);nxt=Vector(samples[min(i+1,len(samples)-1)][1][:3])
        axis=(nxt-prev).normalized()
        a=axis.cross(Vector((1,0,0)) if abs(axis.x)<.8 else Vector((0,1,0))).normalized()
        b=axis.cross(a)
        for j in range(n):
            t=tau*j/n
            vs.append(Vector(f[:3])+f[3]*(a*cos(t)+b*sin(t)))
            if i:
                p=i*n+j;q=i*n+(j+1)%n
                fs.append((p-n,q-n,q,p))
                ms.append(material if type(material)==str else material(samples[i-1][0]))
    fs.extend([list(range(n)),list(range(len(vs)-n,len(vs)))])
    ms.extend([ms[0],ms[-1]])
    return obj(name,vs,fs,ms)
def combine(objects,main):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objects:o.select_set(True)
    bpy.context.view_layer.objects.active=main
    bpy.ops.object.join()
    return main
for k,h in [('Breast','a5a8b5'),('Coverts','c1c5d0'),('Bars','343d4e'),('Primaries','525c70'),('Tail','373e50'),('Slate','536378'),('Feet','c56175'),('Cere','e3dfe5'),('Horn','343c4b')]:
    mat(k,h,.76)
mat('Green','3b7772',.44,.22)
mat('Violet','775285',.52,.18)
mat('Iris','db8048',.33)
mat('Pupil','131623',.14)
mat('Glint','f8fdff',.13)
start('Pigeon')
S=.00586
def pt(x,u,v):return Vector((x*S,(335-u)*S,(245-v)*S-.42))
def oval(name,x,u,v,a,b,c,m):
    return ball(name,pt(x,u,v),(a*S,b*S,c*S),m)
# Four landmarks per horizontal section: front u/v, back u/v and half width.
sections=[
(281,46.6,286,46.6,2.5),(274,48,293,48,8.5),(266,53,301,53,14),
(262,61,306,61,17.7),(261.5,70,310,70,18.4),(266,78,313,77,18.9),
(271,88,317,82,20.8),(271,98,322,88,23.9),(269,112,328,96,29.7),
(268,125,335,103,35),(268,139,346,110,39.4),(270,153,355,117,43.4),
(276,168,378,132,46.3),(287,182,399,148,46.6),(303,194,416,169,42.9),
(319,202,423,185,35.4),(333,206,409,196,27.1),(343,208,393,203,20.2),
(353,208.5,375,207,11),(361,208.6,365,208.5,2)]
def trunk(r,t):
    f,y,b,h,w=r
    a=(1-cos(t))*.5
    return pt(sin(t)*w,f+(b-f)*a,y+(h-y)*a)
torso=loft('Head',sections,trunk,lambda i:'Slate' if i<6 else 'Green' if i<9 else 'Violet' if i<11 else 'Breast',n=36,steps=3)
parts=[torso]
beak=[(268,72,7.7,5.4),(262,72.2,7.9,5.2),(256,73.6,5.1,4.2),(252,76.6,2.85,3.1),(249.6,81,0.26,0.35)]
parts.append(loft('Bill',beak,lambda r,t:pt(r[2]*sin(t),r[0],r[1]+r[3]*cos(t)),'Horn',n=16))
for side in [-1,1]:
    parts.extend([oval('Wax',side*3,261.4,68.8,4.9,5.1,3.8,'Cere'),
        oval('Eye',side*15.8,274.6,63.8,2.24,5,5.1,'Iris'),
        oval('Pupil',side*16.91,274,63.6,1.63,3.35,3.42,'Pupil'),
        oval('Spark',side*18.16,272.85,62.4,.44,.94,.94,'Glint')])
combine(parts,torso)
# Folded wing: ventral/dorsal seam, outward distance, thickness, curvature of the bars.
wings=[
(298,132,303,125,31.4,1,0,0),(298,148,319,114,31,9,1,0),
(303,162,338,112.3,33.5,17.8,2,2),(310,171,356,124,36,21.5,5,6),
(316,176,379,143,36.7,20.1,8,11),(328,185,388,150,35.2,18.8,7,11),
(344,192,399,157,32.4,16.8,5,9),(366,195,409,164,28,14,3,8),
(389,199,417,169,24,11,2,7),(412,204,435,181,20,8,1,6),
(437,209,454,194,17,6,0,4),(459,212,468,203,10.4,5.2,0,2),
(470,212,472,208,8,1,0,0)]
def folded(r,t):
    f,y,b,h,x,w,du,dv=r
    a=(1-cos(t))*.5
    return pt(s*(x+w*sin(t)), f+(b-f)*a+du*sin(t)**2, y+(h-y)*a+dv*sin(t)**2)
tail=[(383,187,20,7),(410,196,24,9),(440,208,23,8.2),(470,218,21.4,8.4),(479,221,16.5,6.2),(482,223,8,2.4),(482.2,223,1.7,.4)]
loft('Tail',tail,lambda r,t:pt(sin(t)*r[2],r[0]-sin(t)**4*3,r[1]+cos(t)*r[3]),'Tail',pt(0,386,186),n=22)
for s,side in [(-1,'Left'),(1,'Right')]:
    loft(side+'Wing',wings,folded,lambda i:'Bars' if i in (4,6) else 'Coverts' if i<8 else 'Primaries',pt(32*s,314,133),n=22,steps=3)
    x=s*21.6
    shift=s*5.2
    hip=loft(side+'Leg',[(178,334,6,7),(188,334,13,16),(198,335,11.6,16),(210,338,8.3,10),(217,340,5.9,6),(219,340,3,3)],
        lambda r,t:pt(x+sin(t)*r[2],r[1]+shift+cos(t)*r[3],r[0]),'Breast',pt(x,332+shift,191),n=14)
    def path(items):return [(*pt(x+s*dx,u+shift,v),radius*S) for dx,u,v,radius in items]
    leg=[hip,sweep('Ankle',path([(0,340,214,3.3),(0,338,222,2.7),(.6,334,231.7,3.3)]),'Feet'),
        oval('Foot',x,334+shift,233,5,5.8,3.4,'Feet')]
    for dx,du in [(1,-30),(19,-20),(-14,-18),(9,16)]:
        leg.append(sweep('Toe',path([(0,334,233,3.1),(.34*dx,334+.34*du,234.5,2.8),(.8*dx,334+.8*du,235.2,2.2),
            (.91*dx,334+.91*du,236,1.83),(dx,334+du,239,1.25),(dx*1.03,334+1.03*du,240.6,.24)]),lambda i:'Feet' if i<3 else 'Horn',8))
    combine(leg,hip)
for o in group.objects:
    for vertex in o.data.vertices: vertex.co.z-=.017
# Additive poses for the animated upper body. The rig keeps the hips stationary.
torso.shape_key_add(name='Basis')
peck=torso.shape_key_add(name='Forage')
bob=torso.shape_key_add(name='Nod')
tuck=torso.shape_key_add(name='Tuck')
left=torso.shape_key_add(name='CheckLeft')
right=torso.shape_key_add(name='CheckRight')
low=torso.shape_key_add(name='Low')
sight=torso.shape_key_add(name='LookAhead')
pivot=Vector((0,.14,.14))
for i,v in enumerate(torso.data.vertices):
    t=min(1,max(0,(v.co.z-.072)/.4))
    weight=t*t*(3-2*t)
    peck.data[i].co=pivot+Matrix.Rotation(-.607*weight,3,'X')@(v.co-pivot)
    bob.data[i].co=v.co+Vector((0,.085,-.017))*weight
    neck=Vector((0,.248,.42))
    glance=min(1,max(0,(v.co.z-.255)/.235))
    glance=glance*glance*(3-2*glance)
    for key,sign in ((left,1),(right,-1)):
        turn=Matrix.Rotation(sign*.79*glance,3,'Z')
        key.data[i].co=neck+turn@(v.co-neck)+Vector((-sign*.046,0,-.012))*glance
    # Counter the body pitch during flight without rotating the whole neck.
    skull=Vector((0,.33,.50))
    sight.data[i].co=skull+Matrix.Rotation(.58*glance,3,'X')@(v.co-skull)
    low.data[i].co=v.co+Vector((0,.081,-.135))*weight
    pivot_tuck=Vector((0,.19,.24))
    tuck.data[i].co=pivot_tuck+Matrix.Rotation(-1.19*weight,3,'X')@(v.co-pivot_tuck)
    tuck.data[i].co+=Vector((0,-.22,-.044))*weight
# Keep the leg roots attached. Only the ankle and toes follow the stride.
for side in ('Left','Right'):
    leg=group.objects[side+'Leg']
    leg.shape_key_add(name='Basis')
    for name,offset in [('Stride',(0,.24,0)),('Cross',(.24,0,0)),('Lift',(0,0,.18))]:
        shape=leg.shape_key_add(name=name)
        for i,v in enumerate(leg.data.vertices):
            f=min(1,max(0,(-v.co.z-.01)/.243))
            shape.data[i].co=v.co+Vector(offset)*(f*f*(3-2*f))
# Wrap the long feather tips around the back during a shoulder roll.
for name in ('Tail','LeftWing','RightWing'):
    part=group.objects[name]
    part.shape_key_add(name='Basis')
    fold=part.shape_key_add(name='Fold')
    for i,v in enumerate(part.data.vertices):
        p=v.co+part.location
        d=max(0,-p.y-.11)
        a=min(2.58,d*3.4)
        p.y=max(p.y,-.11)-.298*sin(a)
        p.z+=.285*(1-cos(a))
        fold.data[i].co=p-part.location
# Alternate right wing for the aiming pose. The longest primaries curl over the grip.
grasp=[
(.207,.245,-.108,.012,.015),(.244,.217,-.096,.049,.057),
(.298,.171,-.093,.064,.106),(.321,.115,-.104,.077,.132),
(.335,.070,-.138,.078,.139),(.355,.024,-.182,.076,.130),
(.383,-.010,-.228,.065,.111),(.419,-.033,-.261,.057,.093),
(.461,-.038,-.309,.044,.079),(.477,-.034,-.36,.039,.069),
(.471,-.029,-.405,.036,.056),(.446,-.033,-.449,.033,.045),
(.404,-.040,-.476,.025,.03),(.365,-.044,-.472,.005,.008)]
def curve_wing(r,t):
    x,y,z,w,radius=r
    # Local normal swings from a shoulder cross section to a vertical fan of primaries.
    angle=min(1,max(0,(-z-.09)*4.7))*pi/2
    return (x+w*sin(t), -(z+radius*cos(t)*cos(angle)),y-radius*cos(t)*sin(angle))
# Match the hand-off to WingGrip with the folded wing's topology.
# Map the outermost feathers onto the longer end of the grip profile.
part=group.objects['RightWing']
reach=part.shape_key_add(name='Reach')
shoulder=Vector((.213,.185,-.104))
sweep=Matrix.Rotation(-1.16,3,'Y')@Matrix.Rotation(-.29,3,'Z')
rings=list(smoothcurve(grasp,3))
for i,v in enumerate(part.data.vertices):
    k,j=divmod(i,22)
    f=k+max(0,k-21)/5
    a=int(f)
    r=[x+(y-x)*(f-a) for x,y in zip(rings[a][1],rings[min(39,a+1)][1])]
    x,y,z=curve_wing(r,tau*j/22)
    p=shoulder+sweep@(Vector((x,z,-y))-shoulder)
    reach.data[i].co=Vector((p.x,-p.z,p.y-.055))-part.location
# Flight surfaces share topology with the folded wings. The runtime pivots
# the long axis out of the back and drives the outer wrist independently.
for side,sgn in (('Left',-1),('Right',1)):
    part=group.objects[side+'Wing']
    opened=part.shape_key_add(name='Open')
    bend=part.shape_key_add(name='Wrist')
    for i,v in enumerate(part.data.vertices):
        ring,j=divmod(i,22)
        u=ring/36
        t=tau*j/22
        width=(.175+.18*sin(pi*u))*(1-u**4.7)+.008
        center=-.108+.102*sin(pi*u)-.14*u**3
        edge=sin(t)
        span=1.24*u-.051*cos(t)**2*u**3
        camber=.067*sin(pi*u)+.033*cos(t)**2
        thick=.082*(1-u)**1.9+.008
        opened.data[i].co=Vector((sgn*(center+width*edge),-span,camber-thick*cos(t)))
        tip=max(0,(u-.42)/.58)**1.65
        bend.data[i].co=v.co+Vector((-.09*sgn*tip,.095*tip,.36*tip))
part=group.objects['Tail']
fan=part.shape_key_add(name='Fan')
for i,v in enumerate(part.data.vertices):
    u=min(1,max(0,-v.co.y/.53))
    fan.data[i].co=v.co+Vector((v.co.x*1.85*u,0,.075*u*u))
save()
start('Fold')
loft('WingGrip',grasp,curve_wing,lambda i:'Bars' if i in (4,6) else 'Coverts' if i<8 else 'Primaries',n=18,steps=3)
save()

# Two non-functional, solid exterior props. Local origin is the aim socket.
for name,hex,r,m in [('Graphite','30363b',.34,.79),('Edge','525b65',.31,.76),('Rail','20262d',.48,.58),
    ('Grip','24292b',.72,.08),('GripUSP','313737',.62,.1),('Recess','10151a',.69,.27),
    ('Alloy','77808c',.27,.85),('Insert','868e79',.32,.4),('Dot','eaf9cf',.4,.18),('Safety','d44a35',.34,.27)]:
    mat(name,hex,r,m)
def solid(name,profile,w,m,b=.003,x=0):
    verts=[(x+i*w/2,-u,h) for i in [-1,1] for u,h in profile]
    L=len(profile)
    faces=[list(range(L)),list(range(L,2*L))]
    for i in range(L):
        j=(i+1)%L
        faces.append((i,j,j+L,i+L))
    ob=obj(name,verts,faces,m,smooth=False)
    if b:
        mod=ob.modifiers.new('Edge highlights','BEVEL')
        mod.width=b
        mod.segments=3
        mod.harden_normals=True
        bpy.context.view_layer.objects.active=ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
    return ob
def block(name,u0,u1,z0,z1,w,m,b=.002,x=0):
    return solid(name,[(u0,z0),(u1,z0),(u1,z1),(u0,z1)],w,m,b,x)
def drum(name,u0,u1,r,m,z=0,d=.002):
    return loft(name,[(u0,r-d),(u0+d,r),(u1-d,r),(u1,r-d)],lambda a,t:(a[1]*cos(t),-a[0],z+a[1]*sin(t)),m,n=32,steps=1)
def gun(usp):
    key='USP' if usp else 'Glock18'
    start(key)
    back=.098 if usp else .095
    grip='GripUSP' if usp else 'Grip'
    h=.047 if usp else .039
    front=-.499 if usp else -.51
    # The silhouette of the grip, rail, dust cover and rounded trigger guard.
    frame=solid('Frame',[(front+.012,-.038),(.083,-.038),(.113,-.059),(.112,-.074),(.064,-.087),
        (.054,-.12),(.075,-.177),(.118,-.31),(.119,-.349),(-.044,-.349),(-.071,-.269),
        (-.087,-.204),(-.103,-.172),(-.114,-.127),(-.155,-.102),(-.334,-.102),
        (front+.028,-.094),(front+.012,-.074)],.094,grip,.009)
    solid('Heel',[(-.056,-.34),(.124,-.34),(.133,-.369 if usp else -.398),(-.043,-.374 if usp else -.397),(-.062,-.36)],.103,'Rail',.006)
    if not usp:block('Floor plate',-.047,.14,-.405,-.39,.109,'Grip',.003)
    solid('Guard',[(-.3,-.089),(-.272,-.094),(-.274,-.156),(-.257,-.178),(-.122,-.172),(-.099,-.151),
        (-.085,-.19),(-.107,-.197),(-.268,-.199),(-.297,-.183)],.043,grip,.005)
    solid('Trigger',[(-.174,-.087),(-.202,-.1),(-.207,-.132),(-.229,-.164),(-.212,-.166),(-.188,-.149),(-.166,-.111)],.028,'Rail',.003)
    block('Rail valley',front+.024,.044,-.052,-.039,.096,'Recess')
    for i in range(3 if usp else 1):
        u=front+.049+.043*i
        block('Rail slot',u,u+.014,-.098,-.076,.095,'Rail',.001)
    if usp:
        drum('Collar',-.56,-.484,.028,'Rail')
        drum('Can',-.949,-.555,.055,'Graphite',0,.005)
        for u in [-.952,-.929,-.622,-.601,-.565]:drum('Seam',u,u+.008,.056,'Rail')
        drum('End cap',-.96,-.946,.042,'Rail')
        drum('Bore',-.961,-.958,.018,'Recess',0,.0003)
        for i in range(24):
            t=tau*i/24
            solid('Grip flute',[(-.692,.053),(-.636,.053),(-.632,.055),(-.696,.055)],.006,'Edge',0).rotation_euler.y=t
        solid('Hammer',[(.065,0),(.107,.034),(.128,.027),(.114,-.017),(.081,-.026)],.037,'Rail',.004)
    else:
        drum('End cap',front-.009,front+.004,.027,'Graphite')
        drum('Bore',front-.01,front-.005,.019,'Recess',0,.0003)
        drum('Underlug',front-.001,front+.006,.013,'Recess',-.029)
    for s in [-1,1]:
        solid('Palm panel',[(-.053,-.163),(.038,-.147),(.099,-.318),(-.016,-.322)],.008,'Rail',.002,s*.047)
        for j in range(12):
            u=-.046+j*.0031;z=-.174-j*.012
            block('Stipple',u,u+.089,z-.004,z,.002,'Grip',0,s*.0514)
        for u,z in [(-.119,-.075),(-.071,-.09),(.018,-.092)]:
            ball('Pin',(s*.047,-u,z),(.002,.006,.006),'Recess',10)
        block('Slide catch',-.151,-.06,-.086,-.069,.009,'Graphite',.002,s*.049)
        block('Release',-.104,-.074,-.157,-.129,.012,'Rail',.002,s*.047)
        if usp:
            solid('Safety lever',[(.055,-.054),(.038,-.078),(-.037,-.078),(-.045,-.065),(.014,-.048)],.017,'Rail',.003,s*.053)
            ball('Mark',(s*.062,-.038,-.065),(.0018,.006,.006),'Safety',10)
    combine(list(group.objects),frame)
    slide=solid('Slide',[(front,-.036),(back,-.036),(back,h-.006),(back-.011,h),(front+.016,h),(front,h-.015)],
        .092,'Graphite' if usp else 'Edge',.006)
    block('Lower seam',front+.006,back,-.041,-.036,.091,'Recess',.001)
    block('Chamber',-.22,-.113,h-.008,h+.001,.081,'Recess')
    block('Hood',-.214,-.115,h-.007,h+.0017,.066,'Alloy',.001)
    block('Front post',front+.03,front+.06,h,h+.019,.016,'Rail')
    block('Rear sight',.004,.066,h-.002,h+.01,.09,'Rail')
    for s in [-1,1]:
        block('Notch',.012,.068,h,h+.025,.027,'Rail',.002,s*.031)
        ball('Rear dot',(s*.031,-.068,h+.016),(.005,.0015,.005),'Dot',8)
        if usp:block('Bead',front+.024,.084,.025,.029,.003,'Edge',.001,s*.046)
        for i in range(9 if usp else 7):
            u=.079-i*.011
            lean=-.014 if usp else 0
            solid('Rear serration',[(u,-.031),(u+.005,-.031),(u+.005+lean,h-.012),(u+lean,h-.012)],.003,'Rail',.0006,s*.046)
        if not usp and s<0:
            ball('Selector',(s*.05,-.025,.013),(.007,.025,.024),'Rail',14)
            solid('Selector tab',[(.02,.021),(.034,.008),(-.004,-.026),(-.013,-.012)],.008,'Graphite',.002,s*.057)
    combine([o for o in group.objects if o!=frame],slide)
    save()
gun(False)
gun(True)
# Arrange the assets for editing after their individual exports.
for col in bpy.data.collections:
    offset={'Pigeon':(0,0,0),'Glock18':(-1,0,0),'USP':(1,0,0),'Fold':(0,0,0)}[col.name]
    for o in col.objects:o.location+=Vector(offset)
    if col.name=='Fold':col.hide_viewport=True
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'FieldKit.blend'),compress=True)
```

## [tests/benchmark.gd](../tests/benchmark.gd)

```gdscript
# Run without VSync. One repeatable pan around the square, ignoring shader warm-up.
extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	seed(183072)
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	await game.start(true, "", 18790)
	var host = game.local_bird
	host.position = Vector3(0, 0.01, 0)
	var controls = host.get_node("Controls")
	controls.set_physics_process(false)
	controls.set_process_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in 20:
		var bot = game.actors.get_node("Bot_%02d" % i)
		bot.position = Vector3(0, 0.03, -[5.3, 9.1, 14.8][i % 3]).rotated(Vector3.UP, TAU * i / 20.0)
		bot.state_time = 120.0
		bot.brain.turn_in = 120.0
	if game.has_method("set_quality") and not OS.get_cmdline_user_args().is_empty():
		game.set_quality(int(OS.get_cmdline_user_args()[0]))
	var times := PackedFloat64Array()
	var triangles := 0
	var draws := 0
	var frames := 360
	var last := 0
	for i in range(-120, frames):
		controls.yaw = i * TAU / frames
		host.follow_camera()
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if i >= 0:
			times.append((now - last) / 1000.0)
			triangles += int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			draws += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		last = now
	var ms := 0.0
	for t in times:
		ms += t / frames
	times.sort()
	print("BENCH %s %s scale=%.2f fps=%.1f mean_ms=%.2f p95_ms=%.2f primitives=%d draws=%d" % [
		RenderingServer.get_current_rendering_method(), root.size, root.scaling_3d_scale,
		1000.0 / ms, ms, times[int(frames * 0.95)], triangles / frames, draws / frames])
	game.leave()
	await process_frame
	quit()
```

## [tests/capacity.gd](../tests/capacity.gd)

```gdscript
extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	var host = OS.get_cmdline_user_args().has("host")
	await game.start(host, "127.0.0.1", 18779)
	var deadline = Time.get_ticks_msec() + 9000
	while game.actors.get_child_count() != 28 and Time.get_ticks_msec() < deadline:
		await process_frame
	var ok = game.actors.get_child_count() == 28 and game.local_bird != null
	print("Players ",game.actors.get_child_count() - 20," ready ", ok)
	if host:
		await create_timer(3).timeout
	else:
		await create_timer(1.5).timeout
	game.leave()
	await process_frame
	quit(0 if ok else 1)
```

## [tests/cover.gd](../tests/cover.gd)

```gdscript
extends SceneTree

const STEP := 1.0 / 60.0
var game
var bird
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func tick(count: int) -> void:
	for i in count:
		bird.simulate(STEP)
		bird._process(STEP)

func run() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	game.set_process(false)
	game.set_physics_process(false)
	game.active = true
	await physics_frame
	await physics_frame
	for side in [-1.0, 1.0]:
		# Use the actual south kiosk, with no simulated mouse or network latency.
		bird = game.make_bird([2, 1, Vector3(8.4, 0.002, 7.61), 0.0])
		game.actors.add_child(bird)
		bird.set_physics_process(false)
		bird.set_process(false)
		tick(5)
		bird.view_yaw = -side * 0.12
		bird.act("cover")
		tick(5)
		check(bird.state == bird.State.COVER and bird.posture_side == side, "Shoulder selection")
		check(bird.position.z > 7.2 and bird.position.z < 7.6 and bird.model.motion.wall.plant > 0.8, "Plant before contact")
		tick(9)
		check(absf(bird.position.z - 7.17) < 0.005 and bird.model.motion.wall.contact > 0.85, "Contact at wall")
		tick(23)
		check(-bird.basis.z.x * side > 0.98 and not bird.cover_edge, "Side-on hold at solid wall")
		bird.act("weapon")
		tick(26)
		var mount: Node3D = bird.model.get_node("WeaponMount")
		check(mount.visible and -mount.global_basis.z.y > 0.94 and mount.global_position.z > 7.17, "High guard outside wall")
		bird.position.x = 8.4 + 1.24 * side
		tick(25)
		check(bird.cover_edge and bird.model.motion.wall.peek > 0.95, "Lean past the kiosk edge")
		bird.view_yaw = -side * 2.1
		tick(30)
		var view := Vector3.FORWARD.rotated(Vector3.UP, bird.view_yaw)
		check(-mount.global_basis.z.dot(view) > 0.99, "Return to camera aim")
		bird.act("cover")
		tick(16)
		check(bird.state == bird.State.AIMING and not bird.cover_edge and bird.model.motion.cover == 0, "Release into aim")
		bird.free()
	game.active = false
	game.free()
	print("FAILURES ", failures)
	quit(int(failures > 0))
```

## [tests/flock.gd](../tests/flock.gd)

```gdscript
extends SceneTree

var failed := 0
var flights := 0
var landed := 0
var missed := 0
var long_flights := 0
var peak_height := 0.0
var max_air := 0
var min_active := 20
var ground := {}
var sky := {}
var sites := {}
var pilots := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failed += 1

func cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(floori((p.x + 20) / 10), 0, 3), clampi(floori((p.z + 20) / 10), 0, 3))

func run() -> void:
	var args := OS.get_cmdline_user_args()
	seed(27413 if args.is_empty() else int(args[0]))
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	await game.start(true, "", 18791)
	var bots: Array = game.actors.get_children()
	bots.erase(game.local_bird)
	for b in bots:
		b.set_process(false)
	var targets := {}
	var invalid := false
	for tick in 60 * 120:
		await physics_frame
		var air := 0
		for b in bots:
			var p: Vector3 = b.position
			if not p.is_finite() or absf(p.x) > 19.21 or absf(p.z) > 19.21 or p.y < -0.12 or b.state in [b.State.COVER,b.State.ROLL,b.State.AIMING]:
				invalid = true
			if b.state == b.State.FLIGHT:
				air += 1
				if p.y > 2.0:
					sky[cell(p)] = true
				peak_height = maxf(peak_height, p.y)
				if not targets.has(b):
					var plan = b.brain.plan
					targets[b] = plan.target
					flights += 1
					pilots[b] = true
					if plan.origin.distance_to(plan.target) > 15.0:
						long_flights += 1
				if b.flight_time > 10.0:
					invalid = true
			else:
				if targets.has(b):
					landed += 1
					if p.distance_to(targets[b]) > 0.27 or not b.is_on_floor():
						if missed < 5:
							print("Deviation ",p," goal ",targets[b])
						missed += 1
					if p.y > 0.5:
						sites[Vector2i(signi(roundi(p.x)) if p.z < 9 else 0, roundi(p.y * 10))] = true
					targets.erase(b)
				if b.state == b.State.WALK and p.y < 0.2:
					ground[cell(p)] = true
		max_air = maxi(max_air, air)
		min_active = mini(min_active, bots.size() - air)
	print("Flights ", flights, " landed ", landed, " missed ", missed, " long ", long_flights,
		" maximum Y ",peak_height," concurrent ",max_air," perches ",sites.keys())
	check(not invalid, "All positions valid and no spy actions")
	check(ground.size() == 16, "Walked in all 16 cells")
	check(sky.size() >= 12, "Air routes span the map")
	check(pilots.size() == 20, "All 20 bots took off")
	check(max_air <= 6 and min_active >= 14, "Ground population maintained")
	check(long_flights >= 15 and peak_height > 4.0, "Sustained high flights")
	check(sites.size() == 5, "Both kiosks, both benches and the low roof")
	check(landed > 40 and missed == 0, "Planned touchdowns reached")
	game.leave()
	await process_frame
	print("FAILURES ", failed)
	quit(int(failed > 0))
```

## [tests/knockout.gd](../tests/knockout.gd)

```gdscript
extends SceneTree

const DT := 1.0 / 60.0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func tick(bird, count: int) -> void:
	for i in count:
		bird.simulate(DT)
		bird._process(DT)

func run() -> void:
	seed(774)
	var game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	game.set_process(false)
	game.set_physics_process(false)
	game.active = true
	game.update_flocks()
	var bot = game.make_bird([0, 3, Vector3(-4.5, 0.03, 3.8), 0.0])
	game.actors.add_child(bot)
	bot.set_physics_process(false)
	bot.set_process(false)
	var identity: int = bot.get_instance_id()
	for pass_index in 2:
		bot.brain.perched = true
		bot.brain.plan = bot.brain.Flight.new(bot.position, Vector3(4,0,5), 0.0)
		bot.position = Vector3(-4.5, 0.03, 3.8)
		bot.die(Vector3.RIGHT)
		check(bot.dead and bot.collision_layer == 0 and not bot.can_act(), "No target or input while down")
		tick(bot, 30)
		check(bot.position.y > 2 and bot.position.x > -1.2 and bot.model.visible, "Airborne in shot direction")
		var remaining: float = bot.status_time
		bot.die(Vector3.LEFT)
		check(bot.status_time == remaining and bot.velocity.x > 0, "No second launch")
		tick(bot, 40)
		check(bot.velocity.y > 0, "Rebound")
		tick(bot, 41)
		check(bot.velocity.is_zero_approx() and bot.model.visible and bot.position.y < 0.1, "Grounded recovery pose")
		tick(bot, 68)
		check(not bot.model.visible and bot.dead, "Hidden before respawn")
		tick(bot, 1)
		check(not bot.dead and bot.get_instance_id() == identity and bot.model.visible, "Respawn after exactly 180 ticks")
		check(bot.collision_layer == 2 and bot.get_node("Hitbox").shape.height > 1.2, "Targetable again")
		check(bot.model.scale.is_equal_approx(Vector3.ONE) and not bot.brain.perched and bot.brain.plan == null, "Clean pose and navigation reset")
		check(bot.state == bot.State.IDLE and bot.position.y < 0.1 and bot.velocity == Vector3.ZERO, "Fresh ground spawn")
		bot.state_time = 0.001
		tick(bot, 2)
		check(bot.state == bot.State.WALK, "Bot resumes navigation")
	bot.position = Vector3(8.4, 0.03, 7.4)
	bot.die(Vector3.FORWARD)
	tick(bot, 7)
	check(bot.velocity.z > 0 and bot.position.z > 7.1, "Solid kiosk deflects flight")
	bot.position = Vector3(19.1, 2, 0)
	bot.velocity = Vector3.RIGHT * 5.0
	tick(bot, 3)
	check(bot.position.x <= 19.2 and bot.velocity.x < 0, "Stays within bounds")
	game.active = false
	game.free()
	print("FAILURES ", failures)
	quit(int(failures > 0))
```

## [tests/local.gd](../tests/local.gd)

```gdscript
extends SceneTree

var game
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func click(button_index: MouseButton) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button_index
		event.pressed = pressed
		event.position = Vector2(640, 360)
		Input.parse_input_event(event)

func key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)

func run() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	await game.start(true, "", 18778)
	await create_timer(0.25).timeout
	var bird = game.local_bird
	var controls = bird.get_node("Controls")
	check(game.FX.SOUND.get_length() > 0.9, "Shot audio contains PCM samples")
	check(root.get_camera_3d() == bird.get_node("Pivot/Arm/Camera"), "Local camera")
	var before: float = controls.yaw
	check(bird.position.distance_to(game.actors.get_child(1).position) > 1.5, "Separate navigation spawns")
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(100 * root.get_screen_transform().x.x, 0)
	Input.parse_input_event(motion)
	click(MOUSE_BUTTON_RIGHT)
	await create_timer(0.1).timeout
	check(is_equal_approx(cos(controls.yaw - before), cos(0.28)), "Mouse orbit")
	check(bird.has_weapon and bird.get_node("Model/WeaponMount/Glock18").is_visible_in_tree(), "RMB draws Glock")
	key(KEY_2)
	await create_timer(0.12).timeout
	check(bird.weapon_id == 1 and bird.get_node("Model/WeaponMount/USP").is_visible_in_tree(), "2 draws USP")
	check(bird.model.get_node("Grip").visible and not bird.model.get_node("Body/RightWing").visible, "Grasp replaces folded wing")
	key(KEY_1)
	await create_timer(0.12).timeout
	check(bird.weapon_id == 0 and bird.model.get_node("WeaponMount").get_child_count() == 1, "1 restores Glock without stacking")
	var bot = game.actors.get_node("Bot_00")
	for other in game.actors.get_children():
		if not other.is_player:
			other.position = Vector3(other.slot - 7, 0.01, -14)
			other.state_time = 4.0
	bird.position = Vector3(-5, 0.01, 5)
	bot.position = Vector3(-5, 0.01, -1)
	controls.yaw = 0
	controls.pitch = -atan(0.97 / 6)
	await create_timer(0.1).timeout
	click(MOUSE_BUTTON_LEFT)
	await create_timer(0.1).timeout
	check(bird.cooldown > 0 and not bird.is_exposed and is_instance_valid(bot), "LMB and obstruction by bench")
	click(MOUSE_BUTTON_RIGHT)
	await create_timer(0.1).timeout
	check(not bird.model.get_node("Grip").visible and bird.model.get_node("Body/RightWing").visible, "Holster restores wing")
	key(KEY_E)
	await create_timer(0.22).timeout
	check(bird.is_pecking and is_equal_approx(bird.model.rotation.x, -PI/4), "Peck tilt")
	await create_timer(0.86).timeout
	key(KEY_SPACE)
	await create_timer(0.2).timeout
	check(bird.position.y > 0.5, "Jump key")
	key(KEY_ESCAPE)
	await create_timer(0.05).timeout
	click(MOUSE_BUTTON_RIGHT)
	await create_timer(0.1).timeout
	check(game.paused_input and not bird.has_weapon, "Menu blocks gameplay")
	key(KEY_ESCAPE)
	await create_timer(0.1).timeout
	check(not game.paused_input, "Resume")
	bird.position = Vector3(0,0.01,2)
	controls.yaw = 0
	await create_timer(0.16).timeout
	key(KEY_C)
	await create_timer(0.2).timeout
	check(bird.state == bird.State.ROLL and bird.get_node("Hitbox").shape.height < 0.8, "Roll collider")
	check(bot.get_node("Hitbox").shape.height > 1.2, "Other colliders unaffected")
	await create_timer(0.3).timeout
	check(absf(bird.position.z + 0.6) < 0.08 and bird.get_node("Hitbox").shape.height > 1.2, "Roll distance and recovery")
	bird.position = Vector3(0,0.01,-19)
	bird.rotation.y = 0
	await create_timer(0.2).timeout
	key(KEY_Q)
	await create_timer(0.2).timeout
	check(bird.state == bird.State.COVER and bird.shoulder > 0.4, "Cover probe and camera")
	controls.set_physics_process(false)
	var z: float = bird.position.z
	game.move_input.rpc_id(1, Vector2.RIGHT, 0.0, false)
	await create_timer(0.19).timeout
	check(bird.position.x > 0.25 and absf(bird.position.z-z)<0.03, "Wall tangent movement")
	game.move_input.rpc_id(1, Vector2.DOWN, 0.0, false)
	await create_timer(0.1).timeout
	check(bird.state != bird.State.COVER, "Detach with S")
	bird.position = Vector3(0,0.01,7.6)
	await create_timer(0.3).timeout
	game.action.rpc_id(1,"jump")
	for i in 6:
		game.move_input.rpc_id(1, Vector2.DOWN, 0.0, true)
		await create_timer(0.18).timeout
	check(bird.state == bird.State.FLIGHT and bird.position.y > 3, "Sustained flight")
	game.move_input.rpc_id(1, Vector2.ZERO, 0.0, false)
	await create_timer(1.3).timeout
	check(bird.is_on_floor() and absf(bird.position.y - 0.98)<0.04, "Roof landing")
	# Route across the right bench, forcing a path around its edges.
	bot.brain.flight_wait = 30.0
	bot.brain.plan = null
	bot.brain.perched = false
	bot.flight_time = 0.0
	bot.velocity = Vector3.ZERO
	bot.position = Vector3(5, 0.02, 1)
	bot.agent.target_position = Vector3(5, 0, -5)
	bot.state = bot.State.WALK
	bot.state_time = 24
	var top_speed := 0.0
	for i in 300:
		await physics_frame
		top_speed = maxf(top_speed, Vector2(bot.velocity.x, bot.velocity.z).length())
		if bot.is_pecking:
			break
	check(is_equal_approx(top_speed, 2.8), "Bot speed")
	check(bot.is_pecking and bot.position.distance_to(Vector3(5,0,-5)) < 0.5, "Agent navigates around bench")
	await create_timer(1.6).timeout
	check(bot.state == bot.State.IDLE and not bot.is_pecking, "Bot returns to idle")
	bot.position = Vector3(1, 0.02, 8.1)
	bot.brain.takeoff(bot, Vector3(1,0.98,10.85))
	await create_timer(2.0).timeout
	check(bot.brain.perched and bot.is_on_floor() and bot.is_pecking, "Bot perches and pecks on roof")
	game.leave()
	await process_frame
	print("FAILURES ", failures)
	quit(int(failures > 0))
```

## [tests/network.gd](../tests/network.gd)

```gdscript
# Two real ENet peers, independent processes, deterministic firing lane.
extends SceneTree

var game
var failures := 0
var port := 18777

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func wait_for(predicate: Callable, seconds := 3.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not predicate.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await process_frame
	return true

func run() -> void:
	game = load("res://scenes/Main.tscn").instantiate()
	root.add_child(game)
	await physics_frame
	await physics_frame
	var server := OS.get_cmdline_user_args().has("host")
	game.ui.port.text = str(port)
	if server:
		game.ui.host.pressed.emit()
		await wait_for(func(): return game.active)
		await host_test()
	else:
		game.ui.join.pressed.emit()
		await client_test()
	game.leave()
	await process_frame
	print("FAILURES ", failures)
	quit(int(failures > 0))

func host_test() -> void:
	check(game.actors.get_child_count() == 21 and game.local_bird.peer_id == 1, "Host + 20 NPC")
	if not await wait_for(func(): return game.actors.get_child_count() == 22, 12):
		check(false, "Client joined")
		return
	var guest = game.actors.get_child(21)
	var host = game.local_bird
	for i in 20:
		var bot = game.actors.get_node("Bot_%02d" % i)
		bot.position = Vector3(i - 7, 0.03, -10)
		bot.state_time = 30.0
	host.position = Vector3(0, 0.03, -4)
	guest.position = Vector3(0, 0.03, 2)
	var pilot = game.actors.get_node("Bot_19")
	pilot.brain.takeoff(pilot, Vector3(8.4, 3.09, 5.8))
	var dummy = game.actors.get_node("Bot_00")
	dummy.position = Vector3(0, 0.03, -7)
	check(await wait_for(func(): return guest.is_pecking), "Remote E")
	check(await wait_for(func(): return guest.position.y > 0.42), "Remote jump")
	check(await wait_for(func(): return host.dead), "Client killed host")
	check(guest.score == 1, "Server score")
	check(guest.weapon_id == 0 and guest.model.pistol.name == "Glock18", "Host sees remote Glock")
	check(await wait_for(func(): return guest.is_exposed), "NPC penalty")
	check(game.actors.get_child_count() == 22 and dummy.dead and dummy.collision_layer == 0, "NPC knocked out without despawn")
	check(guest.score == 1, "No extra frag for a bot")
	check(guest.weapon_id == 1 and guest.model.pistol.name == "USP", "Host sees remote USP")
	var before: Vector3 = guest.position
	await create_timer(1.8).timeout
	check(absf(before.distance_to(guest.position) - 1.73) < 0.32, "Slowed despite movement input")
	check(await wait_for(func(): return not host.dead and not guest.is_exposed), "Respawn and penalty clear")
	check(pilot.brain.perched and pilot.is_on_floor() and absf(pilot.position.y - 3.09) < 0.04, "Kiosk landing on server")
	check(not dummy.dead and dummy.collision_layer == 2 and dummy.state == dummy.State.IDLE, "Bot respawn and AI reset")
	check(host.position.distance_to(Vector3(0,0,-4)) > 0.1, "New spawn")
	check(await wait_for(func(): return guest.state == guest.State.ROLL), "Remote roll")
	check(guest.posture_side == -1.0, "Remote roll on left shoulder")
	check(await wait_for(func(): return guest.state != guest.State.ROLL), "Roll recovery")
	guest.position = Vector3(0, 0.01, -19)
	guest.rotation.y = 0
	check(await wait_for(func(): return guest.state == guest.State.COVER), "Remote wall cover")
	check(await wait_for(func(): return guest.state == guest.State.FLIGHT), "Remote launch from cover")
	game.action.rpc_id(1, "usp")
	check(await wait_for(func(): return game.actors.get_child_count() == 21, 6), "Disconnect cleanup")
	check(await wait_for(func(): return game.actors.get_child_count() == 22), "Reconnect")
	await create_timer(0.6).timeout

func client_test() -> void:
	if not await wait_for(func(): return game.actors.get_child_count() == 22, 10):
		check(false, "Client replicated actors")
		return
	var guest = game.local_bird
	var host = game.actors.get_node("Player_1")
	check(guest != host and guest.get_node("Controls").is_multiplayer_authority() and not guest.is_multiplayer_authority(), "Separate authorities")
	guest.get_node("Controls").yaw = 0.0
	await create_timer(0.3).timeout
	check(guest.position.distance_to(Vector3(0,0,2)) < 0.1, "Replicated transform")
	game.fire.rpc_id(1, 0.0, -0.16)
	game.action.rpc_id(1, "peck")
	check(await wait_for(func(): return guest.is_pecking), "Peck synchronized")
	var pilot = game.actors.get_node("Bot_19")
	check(await wait_for(func(): return pilot.state == pilot.State.FLIGHT and pilot.model.motion.spread > 0.8, 0.45), "Replicated wing deployment")
	game.action.rpc_id(1, "weapon")
	await create_timer(0.4).timeout
	check(not guest.has_weapon and not host.dead, "No weapon while pecking, no unarmed shot")
	check(await wait_for(func(): return not guest.is_pecking), "Peck ends")
	game.action.rpc_id(1, "jump")
	check(await wait_for(func(): return guest.position.y > 0.4), "Jump synchronized")
	await create_timer(0.9).timeout
	game.action.rpc_id(1, "weapon")
	check(await wait_for(func(): return guest.has_weapon), "Weapon synchronized")
	await create_timer(0.35).timeout
	game.fire.rpc_id(1, atan(0.55 / 6), -atan(0.97 / 6))
	check(await wait_for(func(): return host.dead and guest.score == 1), "Death and +1 synchronized")
	check(await wait_for(func(): return host.dead and host.position.y > 1.4 and host.model.visible), "Remote agent tumbles")
	game.action.rpc_id(1, "usp")
	check(await wait_for(func(): return guest.weapon_id == 1 and guest.model.current_weapon == 1), "USP selected on both peers")
	await create_timer(0.65).timeout
	game.fire.rpc_id(1, atan(0.55 / 9), -atan(0.97 / 9))
	var victim = game.actors.get_node("Bot_00")
	check(await wait_for(func(): return guest.is_exposed and victim.dead), "Penalty synchronized")
	check(await wait_for(func(): return victim.position.y > 1.2 and victim.model.visible and victim.collision_layer == 0), "Remote bot tumbles")
	guest.get_node("Controls").set_physics_process(false)
	for i in 13:
		game.move_input.rpc_id(1, Vector2(0,-3), 0.0)
		await create_timer(0.18).timeout
	check(not guest.dead and guest.is_exposed and guest.model.highlighted, "Red outline")
	check(await wait_for(func(): return not guest.is_exposed and not host.dead), "Timers replicated")
	check(pilot.state != pilot.State.FLIGHT and absf(pilot.position.y - 3.09) < 0.04 and pilot.model.motion.spread < 0.01, "Replicated kiosk landing")
	check(await wait_for(func(): return not victim.dead and victim.model.visible and victim.collision_layer == 2), "Same bot respawned on client")
	var old_z: float = guest.position.z
	for i in 5:
		game.move_input.rpc_id(1, Vector2(0,-3), 0.0)
		await create_timer(0.1).timeout
	check(absf(old_z - guest.position.z - 1.4) < 0.35, "Movement at 2.8 m/s with clamped input")
	game.move_input.rpc_id(1, Vector2.LEFT, 0.0)
	await create_timer(0.08).timeout
	game.action.rpc_id(1, "roll")
	check(await wait_for(func(): return guest.state == guest.State.ROLL), "Roll replicated")
	check(await wait_for(func(): return guest.model.motion.shoulder == -1.0), "Left shoulder replicated")
	game.move_input.rpc_id(1, Vector2.ZERO, 0.0)
	check(await wait_for(func(): return guest.position.z < -18.5), "Arrived at test wall")
	await create_timer(0.15).timeout
	game.action.rpc_id(1, "cover")
	check(await wait_for(func(): return guest.state == guest.State.COVER and guest.shoulder > 0.3), "Cover camera replicated")
	check(await wait_for(func(): return guest.model.motion.cover_side == 1.0 and guest.model.motion.cover > 0.8), "Cover pose replicated")
	game.action.rpc_id(1, "jump")
	for i in 5:
		game.move_input.rpc_id(1, Vector2.ZERO, 0.0, true)
		await create_timer(0.19).timeout
	check(guest.state == guest.State.FLIGHT and guest.position.y > 3, "Glide replicated")
	game.leave()
	await create_timer(0.6).timeout
	game.ui.join.pressed.emit()
	check(await wait_for(func(): return game.actors.get_child_count() == 22), "Late join sees 20 NPC and 2 players")
	check(await wait_for(func(): return game.actors.get_node("Player_1").model.current_weapon == 1), "Late join sees drawn USP")
```

## [tests/poses.gd](../tests/poses.gd)

```gdscript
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
```

## [tests/skin.gd](../tests/skin.gd)

```gdscript
extends SceneTree

## Round-trip the local mesh through GLB to test both animation adapters.
func _initialize():
	call_deferred("run")
func run():
	var bird = load("res://scenes/Bird.tscn").instantiate()
	var animator = AnimationPlayer.new()
	animator.name="AnimationPlayer"
	bird.add_child(animator)
	var library = AnimationLibrary.new()
	animator.add_animation_library("",library)
	var clips = load("res://scripts/pigeon.gd").CLIPS
	for clip in clips:
		var anim = Animation.new()
		var track = anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(track, "Head")
		anim.position_track_insert_key(track,0,Vector3(0,.478,-.251))
		anim.position_track_insert_key(track,.25,Vector3(0,.44,-.251))
		library.add_animation(clip,anim)
	var doc = GLTFDocument.new()
	var state = GLTFState.new()
	assert(doc.append_from_scene(bird,state) == OK)
	var data: PackedByteArray = doc.generate_buffer(state)
	bird.free()
	for use_tree in [false,true]:
		var imported = GLTFState.new()
		assert(doc.append_from_buffer(data, "", imported) == OK)
		var glb = doc.generate_scene(imported)
		var v = load("res://scenes/PigeonVisual.tscn").instantiate()
		var skin = v.get_node("Skin")
		skin.add_child(glb)
		var ap = glb.find_child("AnimationPlayer",true,false)
		print(ap.get_animation_list())
		if use_tree:
			var tree = AnimationTree.new()
			tree.name = "AnimationTree"
			skin.add_child(tree)
			tree.anim_player=tree.get_path_to(ap)
			var graph = AnimationNodeStateMachine.new()
			for clip in clips:
				var a = AnimationNodeAnimation.new()
				a.animation = clip
				graph.add_node(clip,a)
			tree.tree_root = graph
		root.add_child(v)
		for clip in clips:
			v.animate(0.016,clip,0.4,false,clip=="WALK")
			await physics_frame
			await physics_frame
			var cur = v.playback.get_current_node() if use_tree else ap.current_animation
			assert(cur == clip)
			print("PASS ", "AnimationTree " if use_tree else "AnimationPlayer ", clip)
		v.queue_free()
		await process_frame
	quit()
```
