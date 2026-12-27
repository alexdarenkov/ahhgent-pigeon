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
