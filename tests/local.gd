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
