extends SceneTree
const DebugInput = preload("res://scripts/debug_flight/debug_flight_input.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func _run() -> void:
	var commands := DebugInput.new()
	root.add_child(commands)
	for pair in [["move_left", KEY_A], ["move_right", KEY_D], ["move_backward", KEY_S], ["move_forward", KEY_W], ["target_previous", KEY_LEFT], ["target_next", KEY_RIGHT]]:
		check(InputMap.action_get_events(pair[0])[0].physical_keycode == pair[1], "keyboard binding " + pair[0])
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		commands.reset_tracking()
		for strength in [0.95, 0.8, 1.0, 0.79]:
			commands.inject_actions({&"move_horizontal": direction * strength, &"thruster_boost": 1.0})
			commands.sample_input(0.05)
			check(commands.dodge == Vector2.ZERO and not commands.cruising, "release must go below 0.8")
		commands.inject_actions({&"move_horizontal": direction * 0.95, &"thruster_boost": 1.0})
		commands.sample_input(0.2)
		check(commands.boost == 1.0 and commands.cruising == (direction.y > 0), "Shift independent at inclusive double tap window")
		check(commands.dodge == (Vector2.ZERO if direction.y > 0 else direction), "directional double tap")
		commands.sample_input(0.01)
		check(commands.dodge == Vector2.ZERO, "single-frame event")
	for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2.ONE.normalized()]:
		commands.reset_tracking()
		for move in [Vector2.DOWN, Vector2.ZERO, Vector2.DOWN, Vector2.DOWN, Vector2.ZERO, direction * 0.5]:
			commands.inject_actions({&"move_horizontal": move})
			commands.sample_input(0.01)
		check(commands.cruising, "hold, release and threshold retain cruise")
		commands.inject_actions({&"move_horizontal": direction * 0.51})
		commands.sample_input(0.01)
		check(not commands.cruising, "any new direction exits cruise")
	commands.free()
	print("DASH_INPUT failures=", failures)
	quit(1 if failures else 0)
