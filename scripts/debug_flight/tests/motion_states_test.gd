extends SceneTree
## 状态接口回归：移动层与武装层槽位只读飞控输入，且只在状态变化时发出信号。

const DebugInput = preload("res://scripts/debug_flight/debug_flight_input.gd")
const MotionStates = preload("res://scripts/debug_flight/motion_states.gd")

var failures: int = 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)
	print("PASS " if value else "FAIL ", message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var commands = DebugInput.new()
	root.add_child(commands)
	var states = MotionStates.new()
	states.flight_input = commands
	root.add_child(states)
	var changes: Array = []
	states.state_changed.connect(func(layer: StringName, from_state: StringName, to_state: StringName) -> void: changes.append([layer, from_state, to_state]))

	commands.inject_actions({})
	commands.sample_input(0.01)
	states._physics_process(0.0)
	check(states.get_state(MotionStates.LOCOMOTION) == MotionStates.NORMAL and states.get_state(MotionStates.RIGHT_ARM) == MotionStates.RIFLE and states.get_state(MotionStates.LEFT_ARM) == MotionStates.NONE, "initial states are normal, rifle, none")
	check(changes.is_empty(), "no signal without a state change")

	commands.inject_actions({&"shield": 1.0})
	commands.sample_input(0.01)
	commands.saber_stance = 1.0
	states._physics_process(0.0)
	check(states.get_state(MotionStates.LEFT_ARM) == MotionStates.SHIELD and states.get_state(MotionStates.RIGHT_ARM) == MotionStates.SABER, "shield and saber occupy independent arm slots")
	check(changes.size() == 2, "each slot change emits one signal")
	states._physics_process(0.0)
	check(changes.size() == 2, "steady state emits no duplicate signal")

	commands.inject_actions({})
	commands.sample_input(0.01)
	states._physics_process(0.0)
	check(states.get_state(MotionStates.LEFT_ARM) == MotionStates.NONE and states.get_state(MotionStates.RIGHT_ARM) == MotionStates.RIFLE, "release returns both slots to default")
	check(changes.size() == 4 and changes[3] == [MotionStates.LEFT_ARM, MotionStates.SHIELD, MotionStates.NONE], "release emits the slot exit")

	commands.inject_actions({&"shield": 0.3})
	commands.sample_input(0.01)
	states._physics_process(0.0)
	check(states.get_state(MotionStates.LEFT_ARM) == MotionStates.NONE, "shield below press threshold does not enter SHIELD")

	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	commands.inject_actions({})
	commands.sample_input(0.05)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	states._physics_process(0.0)
	check(states.get_state(MotionStates.LOCOMOTION) == MotionStates.CRUISING, "forward double tap moves locomotion to cruising")
	check(changes.back() == [MotionStates.LOCOMOTION, MotionStates.NORMAL, MotionStates.CRUISING], "cruise entry emits locomotion signal")
	check(states.get_state(MotionStates.RIGHT_ARM) == MotionStates.RIFLE and states.get_state(MotionStates.LEFT_ARM) == MotionStates.NONE, "cruise does not change arm slots")

	var empty = MotionStates.new()
	root.add_child(empty)
	empty._physics_process(0.0)
	check(empty.get_state(MotionStates.LOCOMOTION) == MotionStates.NORMAL, "missing flight input is a safe no-op")

	print("MOTION_STATES failures=", failures)
	quit(1 if failures else 0)
