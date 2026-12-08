extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var scene = load("res://debug_flight/debug_flight.tscn").instantiate()
	scene.get_node("MechaPlayer").flight_input.inject_actions({})
	root.add_child(scene)
	var rig = scene.get_node("MechaPlayer/CockpitInterior/SeatEyeRef/HUD_Sphere/ArmRig")
	var rest_ok := true
	for arm in rig.arms:
		var rest_offset: Vector3 = arm.wrist_position - arm.shoulder
		rest_ok = rest_ok and rest_offset.y < 0.0 and rest_offset.z < 0.0 and arm.elbow_position.y < arm.shoulder.y
		rest_ok = rest_ok and absf(rest_offset.length() - rig.rest_wrist_ratio.length() * rig.arm_length_m) < 0.001
	var first: Transform3D = rig.get_hand_pose(true)
	for frame in 10:
		await physics_frame
		await process_frame
	var stationary: bool = first.is_equal_approx(rig.get_hand_pose(true)) and not rig.has_targets
	var body = scene.get_node("MechaPlayer")
	var xr = scene.get_node("MechaPlayer/XROrigin3D")
	var rig_from_cockpit: Transform3D = rig.global_transform.affine_inverse() * (xr.get_parent() as Node3D).global_transform
	var left_hand := Transform3D(Basis.IDENTITY, Vector3(-0.25, -0.35, -0.45))
	var right_hand := Transform3D(Basis.IDENTITY, Vector3(0.25, -0.35, -0.45))
	var reach_scale: float = rig.arm_length_m / xr.pilot_arm_length_m
	var left_target: Transform3D = xr.rebase_hand(left_hand, xr.seat_shoulder, rig.left_shoulder, rig_from_cockpit, true, reach_scale)
	var right_target: Transform3D = xr.rebase_hand(right_hand, xr.seat_shoulder, rig.right_shoulder, rig_from_cockpit, false, reach_scale)
	var pilot_left := Vector3(-xr.seat_shoulder.x, xr.seat_shoulder.y, xr.seat_shoulder.z)
	var mapping_ok := left_target.origin.is_equal_approx(rig.left_shoulder + (left_hand.origin - pilot_left) * reach_scale)
	rig.set_targets(left_target, right_target)
	var reach_ok: bool = rig.get_hand_pose(true).origin.distance_to(left_target.origin) < 0.001 and rig.arms[0].wrist_position.z < rig.left_shoulder.z - 0.3
	var forward_ok := true
	for arm in rig.arms:
		forward_ok = forward_ok and arm.elbow_position.z < arm.shoulder.z - 0.1 and arm.elbow_position.y < arm.shoulder.y
	# At the scene's 2 m arm length, neutral / lowered / extended controller
	# positions must remain reachable without the shoulder constraint lifting them.
	var posture_ok := true
	# Weapon-first may slide the grip along the barrel; this check covers the direct hand path.
	var weapon_first_saved: bool = rig.weapon_first
	rig.weapon_first = false
	for sample in [Vector3(0.25, -0.445, -0.4225), Vector3(0.25, -0.35, -0.45), Vector3(0.3, -0.45, -0.4), Vector3(0.25, -0.3, -0.6)]:
		var sample_left := Transform3D(Basis.IDENTITY, Vector3(-sample.x, sample.y, sample.z))
		var sample_right := Transform3D(Basis.IDENTITY, sample)
		var mapped_left: Transform3D = xr.rebase_hand(sample_left, xr.seat_shoulder, rig.left_shoulder, rig_from_cockpit, true, reach_scale)
		var mapped_right: Transform3D = xr.rebase_hand(sample_right, xr.seat_shoulder, rig.right_shoulder, rig_from_cockpit, false, reach_scale)
		rig.set_targets(mapped_left, mapped_right)
		for index in 2:
			var arm: Dictionary = rig.arms[index]
			var expected: Transform3D = mapped_left if index == 0 else mapped_right
			posture_ok = posture_ok and arm.wrist_position.distance_to(expected.origin) < 0.001
			posture_ok = posture_ok and arm.elbow_position.y < arm.shoulder.y and arm.elbow_position.z < arm.shoulder.z
			print("POSTURE hand=", index, " pilot=", sample, " elbow=", arm.elbow_position - arm.shoulder, " wrist_error=", arm.wrist_position.distance_to(expected.origin))
	rig.weapon_first = weapon_first_saved
	rig.set_targets(left_target, right_target)
	print("DESKTOP rest_ok=", rest_ok, " posture_ok=", posture_ok)
	# Moving the HUD/eye origin must not contaminate a shoulder-relative displacement.
	var shifted_frame := Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 2, 1))
	var transformed: Transform3D = xr.rebase_hand(left_hand, xr.seat_shoulder, rig.left_shoulder, shifted_frame, true, reach_scale)
	var frame_ok := transformed.origin.is_equal_approx(rig.left_shoulder + shifted_frame.basis * (left_hand.origin - pilot_left) * reach_scale) and transformed.basis.is_equal_approx(shifted_frame.basis * left_hand.basis)
	print("DESKTOP forward_ok=", forward_ok, " frame_ok=", frame_ok)
	print("DESKTOP rest_static=", stationary, " integration_count=", body.integration_count, " xr_active=", xr.xr_active)
	print("DESKTOP mapping_ok=", mapping_ok, " target=", left_target.origin, " wrist=", rig.arms[0].wrist_position, " reach_ok=", reach_ok)
	quit(0 if stationary and rest_ok and posture_ok and body.integration_count > 0 and mapping_ok and reach_ok and forward_ok and frame_ok else 1)
