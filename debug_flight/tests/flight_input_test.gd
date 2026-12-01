extends SceneTree

var failures: int = 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var script = load("res://debug_flight/debug_flight_input.gd")
	var commands = script.new()
	root.add_child(commands)
	check(is_zero_approx(commands._angular_rate(5.0)), "angular deadzone")
	check(is_equal_approx(commands._angular_rate(40.0), 2.2), "angular saturation")
	check(is_equal_approx(commands._angular_rate(-22.5), -0.55), "quadratic curve")
	commands._update_clutch(true, false, Basis.IDENTITY)
	var reference := Basis.from_euler(Vector3(0.2, 0.5, 0.1))
	commands._update_clutch(true, true, reference)
	check(commands.target_angular_velocity.is_zero_approx(), "clutch captures neutral")
	commands._update_clutch(true, true, Basis(Vector3.UP, deg_to_rad(40.0)) * reference)
	check(commands.target_angular_velocity.is_equal_approx(Vector3(0, 2.2, 0)), "cockpit yaw independent of wrist reference")
	commands.sample_input(0.01)
	check(commands.target_angular_velocity.is_zero_approx() and not commands.attitude_clutch, "desktop cannot turn or retain pose")
	commands._update_clutch(true, true, reference)
	check(not commands.attitude_clutch, "tracking recovery requires release")
	commands._update_clutch(true, false, reference)
	commands._update_clutch(true, true, reference)
	check(commands.attitude_clutch, "regrip after recovery")
	Input.action_press("move_forward")
	Input.action_press("move_up")
	Input.action_press("thruster_boost")
	Input.action_press("fire_primary")
	commands.sample_input(0.01)
	check(commands.translation_local.is_equal_approx(Vector3(0, 1, -1).normalized()), "InputMap translation and normalization")
	check(commands.boost == 1.0 and commands.fire_primary == 1.0, "InputMap boost and fire")
	Input.action_press("saber_stance")
	commands.sample_input(0.01)
	check(commands.saber_stance == 1.0 and commands.fire_primary == 0.0, "saber suppresses rifle")
	for action in ["move_forward", "move_up", "thruster_boost", "fire_primary", "saber_stance"]:
		Input.action_release(action)
	commands.sample_input(0.01)
	check(commands.translation_local == Vector3.ZERO and commands.boost == 0.0 and commands.fire_primary == 0.0, "released actions reset")
	check(ClassDB.class_has_method("OpenXRInterface", "get_session_state"), "OpenXR session state API")
	commands.inject_controls(Vector3(2, 2, 2), Vector3.ZERO, 2.0)
	commands.sample_input(0.01)
	check(is_equal_approx(commands.translation_local.length(), 1.0) and commands.boost == 1.0, "bounded debug injection")
	check(not commands.left_hand_pose_valid and not commands.right_hand_pose_valid, "desktop pose invalid")
	var map = load("res://openxr_action_map.tres")
	var names := []
	for action_set in map.get_action_sets():
		for action in action_set.get_actions():
			names.append(action.resource_name)
	for action in ["move_horizontal", "move_up", "move_down", "attitude_clutch", "thruster_boost", "fire_primary", "saber_stance", "target_switch", "recenter"]:
		check(action in names, "missing XR action: " + action)
	for profile in map.get_interaction_profiles():
		var bound := []
		for binding in profile.get_bindings():
			bound.append(binding.action.resource_name)
		for action in ["attitude_clutch", "thruster_boost", "fire_primary", "saber_stance"]:
			check(action in bound, "profile analog binding: " + action)
	for action in ["move_left", "move_right", "move_forward", "move_backward", "move_up", "move_down", "thruster_boost", "fire_primary", "saber_stance", "target_previous", "target_next"]:
		check(InputMap.has_action(action) and InputMap.action_get_events(action).size() == 1, "desktop binding: " + action)
	var scene = load("res://debug_flight/debug_flight.tscn").instantiate()
	scene.get_node("FlightBody").flight_input.inject_controls(Vector3.ZERO, Vector3.ZERO)
	root.add_child(scene)
	var input = scene.get_node("FlightBody").flight_input
	check(input.left_controller == scene.get_node("FlightBody/XROrigin3D/LeftHand"), "left controller wiring")
	await physics_frame
	await physics_frame
	check(scene.get_node("FlightBody").integration_count > 0, "physics samples input")
	print("FLIGHT_INPUT failures=", failures)
	commands.queue_free()
	scene.queue_free()
	quit(0 if failures == 0 else 1)
