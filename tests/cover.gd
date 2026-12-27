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
