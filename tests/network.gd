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
