extends CharacterBody3D
## Local inspection controls, active only when this test scene is run directly.

const LIMIT := 2500.0
const SPEED := 95.0
@onready var view: Camera3D = $Camera3D
@onready var stops: Node3D = $"../Viewpoints"

func _ready() -> void:
	if get_tree().current_scene != get_parent():
		set_physics_process(false)
		set_process_unhandled_input(false)
		view.current = false
		return
	view.make_current()
	_jump(0)

func _jump(index: int) -> void:
	global_transform = stops.get_child(index).global_transform
	velocity = Vector3.ZERO
	reset_physics_interpolation()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode < KEY_1 + stops.get_child_count():
			_jump(event.keycode - KEY_1)
		elif event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_object_local(Vector3.UP, -event.relative.x * 0.002)
		rotate_object_local(Vector3.RIGHT, -event.relative.y * 0.002)

func _axis(plus: Key, minus: Key) -> float:
	return float(Input.is_physical_key_pressed(plus)) - float(Input.is_physical_key_pressed(minus))

func _physics_process(delta: float) -> void:
	rotate_object_local(Vector3.BACK, _axis(KEY_Q, KEY_E) * delta)
	var move := Vector3(_axis(KEY_D, KEY_A), _axis(KEY_SPACE, KEY_CTRL), _axis(KEY_S, KEY_W))
	var speed := 320.0 if Input.is_key_pressed(KEY_SHIFT) else SPEED
	velocity = global_basis * move.limit_length() * speed
	move_and_slide()
	if position.length() > LIMIT:
		position = position.limit_length(LIMIT)
