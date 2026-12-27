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
