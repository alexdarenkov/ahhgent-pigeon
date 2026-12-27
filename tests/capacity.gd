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
