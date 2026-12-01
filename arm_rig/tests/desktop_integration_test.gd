extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var scene = load("res://debug_flight/debug_flight.tscn").instantiate()
	scene.get_node("FlightBody").flight_input.inject_controls(Vector3.ZERO, Vector3.ZERO)
	root.add_child(scene)
	var rig = scene.get_node("FlightBody/ArmRig")
	var first: Transform3D = rig.get_hand_pose(true)
	for frame in 10:
		await physics_frame
		await process_frame
	var camera_ok: bool = root.get_camera_3d() == scene.get_node("FlightBody/Camera3D")
	var stationary: bool = first.is_equal_approx(rig.get_hand_pose(true)) and not rig.has_targets
	var body = scene.get_node("FlightBody")
	print("DESKTOP current_camera=", root.get_camera_3d().get_path(), " rest_static=", stationary, " integration_count=", body.integration_count, " xr_active=", scene.get_node("FlightBody/XROrigin3D").xr_active)
	quit(0 if camera_ok and stationary and body.integration_count > 0 else 1)
