extends SceneTree

var failures: int = 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var commands = load("res://scripts/debug_flight/debug_flight_input.gd").new()
	root.add_child(commands)
	check(is_zero_approx(commands._angular_rate(5.0)), "angular deadzone")
	check(is_equal_approx(commands._angular_rate(40.0), 2.2), "angular saturation")
	check(is_equal_approx(commands._angular_rate(-22.5), -0.55), "quadratic curve")
	commands._update_clutch(true, false, Basis.IDENTITY)
	var reference := Basis.from_euler(Vector3(0.2, 0.5, 0.1))
	commands._update_clutch(true, true, reference)
	check(commands.target_angular_velocity.is_zero_approx(), "clutch captures neutral")
	commands._update_clutch(true, true, reference * Basis(Vector3.BACK, deg_to_rad(40.0)))
	check(commands.target_angular_velocity.is_equal_approx(Vector3(0, 0, 2.2)), "clutch maps relative wrist roll")
	commands._update_clutch(true, true, reference * Basis(Vector3.UP, deg_to_rad(40.0)))
	check(commands.target_angular_velocity.is_zero_approx(), "clutch ignores wrist yaw")
	commands._update_clutch(true, true, reference * Basis(Vector3.RIGHT, deg_to_rad(40.0)))
	check(commands.target_angular_velocity.is_zero_approx(), "clutch ignores wrist pitch")
	commands._update_clutch(true, true, reference * Basis(Vector3.BACK, deg_to_rad(40.0)))
	commands.actions = {&"pitch_yaw": Vector2(0, 1)}
	commands._resolve_actions(0.01)
	check(commands.target_angular_velocity.is_equal_approx(Vector3(2.2, 0, 2.2)), "right pitch and grip roll combine")
	check(commands.translation_local == Vector3.ZERO, "right pitch does not produce heave")
	commands._update_clutch(true, false, reference)
	check(commands.target_angular_velocity.is_zero_approx(), "release clears target")
	commands.sample_input(0.01)
	check(not commands.attitude_clutch, "desktop cannot retain clutch")
	commands._update_clutch(true, true, reference)
	check(not commands.attitude_clutch, "tracking recovery requires release")
	commands._update_clutch(true, false, reference)
	commands._update_clutch(true, true, reference)
	check(commands.attitude_clutch, "regrip after recovery")
	commands._sample_clutch(true, 0.5, reference, 0.1)
	check(commands.attitude_clutch and not commands.leveling, "grip hysteresis")
	commands._sample_clutch(true, 0.4, reference, 0.1)
	commands._sample_clutch(true, 0.6, reference, 0.15)
	commands._sample_clutch(true, 1.0, reference * Basis(Vector3.BACK, 1.0), 0.02)
	check(commands.leveling and commands.target_angular_velocity.z == 0, "second edge at 0.35 s blocks roll")
	commands._sample_clutch(true, 0.0, reference, 0.02)
	commands._sample_clutch(true, 0.6, reference, 0.02)
	check(not commands.leveling and commands.attitude_clutch and commands.target_angular_velocity.z == 0, "third edge cancels and recaptures neutral")
	commands._sample_clutch(true, 0.4, reference, 0.01)
	commands._sample_clutch(true, 0.6, reference, 0.01)
	commands._sample_clutch(true, 0.4, reference, 0.01)
	commands._sample_clutch(true, 0.6, reference, 0.35)
	check(not commands.leveling, "late regrip stays manual")
	commands.inject_actions({&"move_horizontal": Vector2(0, 1), &"heave": 1.0, &"thruster_boost": 2.0, &"attitude_clutch": 1.0})
	commands.sample_input(0.01)
	check(commands.translation_local.is_equal_approx(Vector3(0, 1, -1).normalized()), "translation normalization")
	check(commands.translation_raw_local == Vector3(0, 1, -1), "SAS preserves raw stick axes before normalization")
	check(commands.boost == 1.0 and not commands.attitude_clutch, "bounded boost and no debug clutch")
	check(not commands.left_hand_pose_valid and not commands.right_hand_pose_valid, "desktop pose invalid")
	commands.inject_actions({&"pitch_yaw": Vector2(1, 0), &"move_horizontal": Vector2.UP, &"dodge_click": true})
	commands.sample_input(0.01)
	check(commands.target_angular_velocity.is_equal_approx(Vector3(0, -2.2, 0)), "right stick yaw without clutch")
	check(commands.dodge == Vector2.ZERO, "click disabled")
	commands.inject_actions({&"move_horizontal": Vector2.LEFT, &"dodge_click": true})
	commands.sample_input(0.01)
	check(commands.dodge == Vector2.ZERO, "held click does not retrigger on direction change")
	commands.inject_actions({})
	commands.sample_input(0.01)
	commands.inject_actions({&"move_horizontal": Vector2.LEFT, &"dodge_click": true})
	commands.sample_input(0.01)
	check(commands.dodge == Vector2.LEFT, "second left press triggers dodge")
	commands.inject_actions({})
	commands.sample_input(0.01)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1), &"dodge_click": true})
	commands.sample_input(0.01)
	check(commands.dodge == Vector2.ZERO, "forward dodge rejected")
	commands.reset_tracking()
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	check(not commands.cruising and commands.boost == 0.0, "single forward press does not cruise")
	commands.sample_input(0.5)
	check(not commands.cruising, "held forward is one press, not a double tap")
	commands.inject_actions({})
	commands.sample_input(0.01)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	check(not commands.cruising, "press after the window starts a new single tap")
	commands.inject_actions({})
	commands.sample_input(0.05)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	check(commands.cruising and commands.boost == 1.0, "forward double tap enters cruise")
	commands.inject_actions({&"move_horizontal": Vector2(0, 0.79)})
	commands.sample_input(0.01)
	check(commands.cruising and commands.boost == 1.0, "cruise latches after the stick returns to centre")
	commands.inject_actions({})
	commands.sample_input(0.05)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	check(not commands.cruising, "new forward push leaves cruise")
	commands.inject_actions({})
	commands.sample_input(0.05)
	commands.inject_actions({&"move_horizontal": Vector2(0, 1)})
	commands.sample_input(0.01)
	check(commands.cruising and commands.boost == 1.0, "second double tap re-enters cruise")
	commands.cancel_cruise()
	commands.inject_actions({&"thruster_boost": 0.5})
	commands.sample_input(0.01)
	check(commands.boost == 0.5, "desktop boost works without cruise")
	commands.inject_actions({&"move_horizontal": Vector2(0, 1), &"thruster_boost": 0.5})
	commands.sample_input(0.3)
	check(commands.boost == 0.5 and not commands.cruising, "forward hold alone does not cruise")
	commands.inject_actions({&"shield": 1.0})
	commands.sample_input(0.01)
	check(commands.shield == 1.0, "shield action is sampled")
	commands.inject_actions({})
	commands.sample_input(0.01)
	check(commands.translation_local == Vector3.ZERO and commands.translation_raw_local == Vector3.ZERO and commands.boost == 0.0 and commands.dodge == Vector2.ZERO and commands.shield == 0.0, "released actions reset")
	commands.left_hand_pose_valid = true
	commands.left_hand_pose.basis = Basis(Vector3.RIGHT, deg_to_rad(-40.0))
	commands.actions = {}
	commands._resolve_actions(0.3)
	check(commands.translation_local == Vector3.ZERO and commands.boost == 0.0 and commands.dodge == Vector2.ZERO, "hand pose alone produces no movement or gestures")

	commands.reset_tracking()
	commands.inject_actions({&"move_horizontal": Vector2.RIGHT, &"dodge_tap": true})
	commands.sample_input(0.01)
	commands.inject_actions({&"move_horizontal": Vector2.RIGHT})
	commands.sample_input(0.05)
	check(commands.dodge == Vector2.ZERO, "short touch disabled")
	commands.inject_actions({})
	commands.sample_input(0.1)
	commands.inject_actions({&"move_horizontal": Vector2.RIGHT})
	commands.sample_input(0.21)
	check(commands.dodge == Vector2.ZERO, "late second tap cannot dodge")
	commands.reset_tracking()
	commands.inject_actions({&"move_horizontal": Vector2.RIGHT})
	commands.sample_input(0.01)
	check(commands.dodge == Vector2.ZERO, "tracking reset cancels unfinished tap")
	commands.inject_actions({&"heave": 1.0})
	commands.sample_input(0.01)
	check(not commands.dodge_up and commands.translation_local == Vector3.UP, "single Menu rises")
	commands.inject_actions({})
	commands.sample_input(0.1)
	commands.inject_actions({&"heave": 1.0})
	commands.sample_input(0.1)
	check(commands.dodge_up, "second Menu starts an upward dodge")
	commands.sample_input(0.01)
	check(not commands.dodge_up, "holding Menu does not retrigger dodge")
	check(ClassDB.class_has_method("OpenXRInterface", "get_session_state"), "OpenXR session state API")
	var map = load("res://openxr_action_map.tres")
	var names := {}
	for action_set in map.get_action_sets():
		for action in action_set.get_actions():
			names[action.resource_name] = action.action_type
	for action in ["move_horizontal", "pitch_yaw", "attitude_clutch", "thruster_boost", "dodge", "shield", "fire_primary", "saber_stance", "target_switch", "haptic", "heave", "missile_salvo", "dodge_click", "dodge_tap"]:
		check(names.has(action), "missing XR action: " + action)
	for action in ["move_horizontal", "pitch_yaw", "dodge", "target_switch"]:
		check(names[action] == OpenXRAction.OPENXR_ACTION_VECTOR2, "XR vector action: " + action)
	for action in ["heave", "missile_salvo", "dodge_click", "dodge_tap"]:
		check(names[action] == OpenXRAction.OPENXR_ACTION_BOOL, "XR Bool action: " + action)
	var vive_found := false
	for profile in map.get_interaction_profiles():
		if profile.interaction_profile_path == "/interaction_profiles/htc/vive_controller":
			vive_found = true
			var paths := {}
			for binding in profile.get_bindings():
				paths[binding.action.resource_name] = binding.binding_path
			check(paths.get("pitch_yaw") == "/user/hand/right/input/trackpad", "Vive right trackpad controls pitch/yaw")
			check(paths.get("attitude_clutch") == "/user/hand/left/input/squeeze/click", "Vive left Grip controls Roll clutch")
			check(paths.get("missile_salvo") == "/user/hand/right/input/menu/click" and not paths.has("sas_toggle"), "Vive right Menu launches missiles, left no SAS conflict")
			for pair in [["heave", "menu/click"], ["dodge_click", "trackpad/click"], ["dodge_tap", "trackpad/touch"]]:
				check(paths.get(pair[0]) == "/user/hand/left/input/" + pair[1], "Vive binding: " + pair[0])
		var bound := []
		for binding in profile.get_bindings():
			bound.append(binding.action.resource_name)
			check(binding.action.resource_name != "thruster_boost", "cruise must not bind trigger")
		for action in ["attitude_clutch", "shield", "fire_primary", "saber_stance"]:
			check(action in bound, "profile binding: " + action)
	check(vive_found, "Vive interaction profile")
	for pair in [["missile_salvo", KEY_M], ["move_up", KEY_I], ["move_down", KEY_K], ["yaw_left", KEY_J], ["yaw_right", KEY_L], ["pitch_up", KEY_UP], ["pitch_down", KEY_DOWN], ["debug_dodge", KEY_ALT], ["thruster_boost", KEY_SHIFT]]:
		check(InputMap.action_get_events(pair[0])[0].physical_keycode == pair[1], "desktop key: " + pair[0])
	var scene = load("res://Tscn/flight/debug_flight.tscn").instantiate()
	var body = scene.get_node("MechaPlayer")
	body.flight_input.inject_actions({})
	root.add_child(scene)
	check(body.flight_input.left_controller == scene.get_node("MechaPlayer/SeatYaw/XROrigin3D/LeftHand"), "controller wiring")
	await physics_frame
	await physics_frame
	check(body.integration_count > 0, "physics samples input")
	check(not names.has("sas_toggle") and not InputMap.has_action("sas_toggle"), "SAS always active")
	for value in [1.0, 0.0, 1.0]:
		body.flight_input.inject_actions({&"heave": value})
		for frame in 3:
			await physics_frame
	for frame in 5:
		await physics_frame
	check(body.dodge_remaining > 0.0 and body.linear_velocity.y > 3.0 and absf(body.linear_velocity.x) < 0.01, "upward burst accelerates on local Y")
	print("FLIGHT_INPUT failures=", failures)
	commands.queue_free()
	scene.queue_free()
	quit(0 if failures == 0 else 1)
