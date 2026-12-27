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
