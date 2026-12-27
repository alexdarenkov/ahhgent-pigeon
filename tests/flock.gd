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
