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
