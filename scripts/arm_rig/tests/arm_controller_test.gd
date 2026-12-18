extends SceneTree
const Rig = preload("res://Tscn/arm/arm_rig.tscn")
var failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func _run() -> void:
	var rig = Rig.instantiate()
	root.add_child(rig)
	var model = load("res://resource/Model/arms.glb").instantiate()
	var source: Skeleton3D = model.find_child("Skeleton3D", true, false)
	check(rig.skeleton.get_bone_count() == source.get_bone_count(), "bone counts source=%d rig=%d" % [source.get_bone_count(), rig.skeleton.get_bone_count()])
	check(rig.arm_mesh.skin == source.get_node("arm").skin and rig.arm_mesh.mesh == source.get_node("arm").mesh, "original whole mesh and original skin retained; binds=%d" % rig.arm_mesh.skin.get_bind_count())
	check(rig.skeleton.get_bone_count() == 58, "trimmed skeleton has 58 bones")
	for pair in [["riflea", rig.rifle_mesh], ["shielda", rig.shield_mesh]]:
		var original: MeshInstance3D = source.get_node(pair[0])
		var retained: MeshInstance3D = pair[1]
		check(retained.mesh == original.mesh and retained.skin == original.skin, "original weapon mesh and skin retained: " + pair[0])
	for side in ["L", "R"]:
		check(rig.skeleton.find_bone("forearm" + side) == -1, "merged helper removed: " + side)
		var missile: int = rig.skeleton.find_bone("elbow" + side + "_missile1")
		check(rig.skeleton.get_bone_parent(missile) == rig.skeleton.find_bone("ValveBiped.Bip01_" + side + "_Forearm"), "missile follows merged forearm: " + side)
	var weapon: int = rig.skeleton.find_bone("weaponR")
	var shield: int = rig.skeleton.find_bone("elbowL_shield")
	var weapon_rest: Transform3D = rig.skeleton.get_bone_rest(weapon)
	var shield_rest: Transform3D = rig.skeleton.get_bone_rest(shield)
	var passive_count := 0
	var passive_ok := true
	for bone in source.get_bone_count():
		var bone_name := source.get_bone_name(bone)
		if not ("_Clavicle" in bone_name or "_UpperArm" in bone_name or "_Forearm" in bone_name or "_Hand" in bone_name):
			passive_count += 1
			passive_ok = passive_ok and rig.skeleton.get_bone_pose(bone).is_equal_approx(source.get_bone_rest(bone))
	check(passive_ok, "passive/finger/helper local poses remain rest: %d bones" % passive_count)
	model.free()
	var max_error := 0.0
	for x in [-0.12, 0.0, 0.12]:
		for y in [-0.25, -0.1, 0.05]:
			for z in [-0.35, -0.48, -0.55]:
				var left := Transform3D(Basis.IDENTITY, rig.left_shoulder + Vector3(x, y, z))
				var right := Transform3D(Basis.IDENTITY, rig.right_shoulder + Vector3(-x, y, z))
				rig.set_targets(left, right)
				max_error = maxf(max_error, rig.get_hand_pose(true).origin.distance_to(left.origin))
				max_error = maxf(max_error, rig.get_hand_pose(false).origin.distance_to(right.origin))
	check(max_error < 0.01, "reachable 54 samples max wrist error=%.9fm" % max_error)
	var far := Transform3D(Basis.IDENTITY, rig.left_shoulder + Vector3(0.1, -0.2, -2.0))
	rig.set_targets(far, Transform3D(Basis.IDENTITY, rig.right_shoulder + Vector3(-0.1, -0.2, -2.0)))
	var actual: Vector3 = rig.get_hand_pose(true).origin - rig.left_shoulder
	check(absf(actual.length() - rig.arm_length_m * rig.reach_max_ratio) < 0.0001, "far distance=%.9fm expected=%.9fm direction_error=%.9fdeg" % [actual.length(), rig.arm_length_m * rig.reach_max_ratio, rad_to_deg(actual.angle_to(far.origin - rig.left_shoulder))])
	# The static rest pose must scale with arm_length_m instead of folding in place.
	rig.reset_to_rest()
	var default_offset: Vector3 = rig.get_hand_pose(true).origin - rig.left_shoulder
	var default_elbow: float = rig.arms[0].elbow_degrees
	rig.arm_length_m = 1.3
	rig._build_rig()
	rig.reset_to_rest()
	var scaled_offset: Vector3 = rig.get_hand_pose(true).origin - rig.left_shoulder
	var scaled_elbow: float = rig.arms[0].elbow_degrees
	rig.arm_length_m = 0.65
	rig._build_rig()
	rig.reset_to_rest()
	check(scaled_offset.is_equal_approx(default_offset * 2.0) and absf(scaled_elbow - default_elbow) < 0.001, "rest pose scales with arm length: offset=%.6fm vs %.6fm elbow=%.6fdeg vs %.6fdeg" % [scaled_offset.length(), default_offset.length() * 2.0, scaled_elbow, default_elbow])
	var min_angle := INF
	var max_angle := -INF
	var min_distance := INF
	var max_length_error := 0.0
	var max_actual_bone_error := 0.0
	var min_pole := INF
	var max_back := -INF
	var max_shoulder := -INF
	var count := 0
	for x in [-0.8, -0.3, 0.0, 0.3, 0.8]:
		for y in [-0.8, -0.2, 0.2, 0.8]:
			for z in [-1.0, -0.4, -0.01, 0.3, 1.0]:
				for d in range(1, 21):
					var offset := Vector3(x,y,z).normalized() * float(d) * 0.05
					rig.set_targets(Transform3D(Basis.IDENTITY, rig.left_shoulder + offset), Transform3D(Basis.IDENTITY, rig.right_shoulder + offset))
					for arm in rig.arms:
						count += 1
						min_angle = minf(min_angle, arm.elbow_degrees)
						max_angle = maxf(max_angle, arm.elbow_degrees)
						min_distance = minf(min_distance, arm.shoulder.distance_to(arm.wrist_position))
						max_length_error = maxf(max_length_error, absf(arm.shoulder.distance_to(arm.elbow_position) - arm.upper_length))
						max_length_error = maxf(max_length_error, absf(arm.elbow_position.distance_to(arm.wrist_position) - arm.fore_length))
						var actual_elbow: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.fore)).origin
						var actual_shoulder: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.upper)).origin
						max_actual_bone_error = maxf(max_actual_bone_error,actual_elbow.distance_to(arm.elbow_position))
						max_actual_bone_error = maxf(max_actual_bone_error,actual_shoulder.distance_to(arm.shoulder))
						min_pole = minf(min_pole, arm.pole_side)
						max_back = maxf(max_back, maxf(arm.elbow_position.z, arm.wrist_position.z) - arm.shoulder.z)
						max_shoulder = maxf(max_shoulder, rad_to_deg((arm.elbow_position-arm.shoulder).angle_to(rig.shoulder_cone_axis)))
	print("SCAN count=%d elbow=[%.6f,%.6f] pole_min=%.9fm back_max=%.9fm shoulder_max=%.6fdeg" % [count,min_angle,max_angle,min_pole,max_back,max_shoulder])
	print("LENGTH upper=%.9f fore=%.9f effective_min_reach=%.9f max_segment_error=%.9f" % [rig.arms[0].upper_length,rig.arms[0].fore_length,min_distance,max_length_error])
	check(max_actual_bone_error < 0.00001, "actual skeleton shoulder/elbow error=%.9fm" % max_actual_bone_error)
	check(min_angle >= -0.0001 and max_angle <= 150.0001, "elbow hinge limits")
	check(min_pole >= -0.00001, "elbow remains on model pole side, no flips")
	check(max_back <= 0.0001 and max_shoulder <= 110.001, "torso plane and shoulder cone")
	for cardinal in [Vector3.ZERO, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]:
		rig.set_targets(Transform3D(Basis.IDENTITY,rig.left_shoulder+cardinal),Transform3D(Basis.IDENTITY,rig.right_shoulder+cardinal))
		for arm in rig.arms:
			check(arm.wrist_position.is_finite() and arm.elbow_degrees <= 150.001 and arm.pole_side >= -0.00001 and arm.elbow_position.z <= 0.00001, "singular/cardinal target %s" % cardinal)
	var target_position: Vector3 = rig.left_shoulder + Vector3(-0.08, -0.15, -0.45)
	rig.set_targets(Transform3D(Basis.IDENTITY, target_position), Transform3D(Basis.IDENTITY, rig.right_shoulder + Vector3(0.08,-0.15,-0.45)))
	var neutral: Basis = rig.arms[0].neutral_basis
	var hand_frame: Basis = rig.arms[0].hand_correction * rig.arms[0].hand_roll
	var measured_twists: Array[float] = []
	for degrees in [-180.0,-150.0,-135.0,-120.0,-90.0,-45.0,0.0,45.0,90.0,120.0,135.0,150.0,180.0]:
		var target := Transform3D(neutral * Basis(Vector3.FORWARD, deg_to_rad(degrees)), target_position)
		rig.set_targets(target, rig.raw_right_pose)
		var actual_basis: Basis = rig.get_hand_pose(true).basis.orthonormalized() * hand_frame.inverse()
		var measured := -rad_to_deg((neutral.inverse() * actual_basis).get_euler().z)
		measured_twists.append(measured)
		print("TWIST requested=%.1f solved=%.6f measured=%.6f" % [degrees,rig.arms[0].twist_degrees,measured])
		check(absf(measured) <= 135.001 and absf(measured - rig.arms[0].twist_degrees) < 0.001, "actual skin bone twist")
	check(absf(measured_twists[0] + 135.0) < 0.001 and absf(measured_twists[-1] - 135.0) < 0.001, "twist stops at both signed extremes")
	check(rig.raw_left_pose.origin == target_position, "raw target remains unchanged")
	var raw_extreme := Transform3D(Basis.from_euler(Vector3(2.0,1.0,2.0)),rig.left_shoulder+Vector3(0.5,0.3,2.0))
	rig.set_targets(raw_extreme,rig.raw_right_pose)
	check(rig.raw_left_pose == raw_extreme and not rig.get_hand_pose(true).is_equal_approx(raw_extreme), "full raw pose preserved while display is constrained")
	for axis in [Vector3.RIGHT, Vector3.UP]:
		for degrees in [-100.0,-70.0,-40.0,0.0,40.0,70.0,100.0]:
			var target := Transform3D(neutral * Basis(axis,deg_to_rad(degrees)),target_position)
			rig.set_targets(target,rig.raw_right_pose)
			var hand_basis: Basis = rig.get_hand_pose(true).basis.orthonormalized() * hand_frame.inverse()
			var relative: Basis = (neutral * Basis(Vector3.FORWARD,deg_to_rad(rig.arms[0].twist_degrees))).inverse() * hand_basis
			var wrist_angles := relative.get_euler(EULER_ORDER_YXZ) * 180.0 / PI
			check(absf(wrist_angles.x) <= 70.001 and absf(wrist_angles.y) <= 40.001 and absf(wrist_angles.z) < 0.001, "wrist axis=%s input=%.1f actual=%s no wrist roll" % [axis,degrees,wrist_angles])
	rig.reset_to_rest()
	# A model-neutral offset must move both skin frames without consuming the
	# controller-relative range, even when the total crosses the Euler +/-180 seam.
	var saved_min: float = rig.twist_min_degrees
	var saved_max: float = rig.twist_max_degrees
	var saved_soft: float = rig.soft_limit_fraction
	rig.twist_min_degrees = -30.0
	rig.twist_max_degrees = 60.0
	rig.soft_limit_fraction = 0.0
	for model_neutral in [45.0, 170.0, -170.0]:
		rig.twist_neutral_degrees = model_neutral
		for requested in [-80.0, -30.0, 0.0, 60.0, 100.0]:
			var relative_degrees := clampf(requested, -30.0, 60.0)
			for index in 2:
				var arm: Dictionary = rig.arms[index]
				var pos: Vector3 = arm.shoulder + Vector3(0.0, -0.15, -0.45)
				rig._solve(arm, Transform3D(Basis.IDENTITY, pos))
				var input_neutral: Basis = arm.neutral_basis
				var input := Transform3D(input_neutral * Basis(Vector3.FORWARD, deg_to_rad(requested)), pos)
				rig._solve(arm, input)
				var total: float = model_neutral * float(arm.side_sign) + relative_degrees
				var expected_frame := input_neutral * Basis(Vector3.FORWARD, deg_to_rad(total))
				var fore_frame: Basis = rig._model_to_cockpit * rig.skeleton.get_bone_global_pose(arm.fore).basis * arm.fore_correction.inverse()
				var actual_hand: Basis = rig.get_hand_pose(index == 0).basis * (arm.hand_correction * arm.hand_roll).inverse()
				check(fore_frame.is_equal_approx(expected_frame) and actual_hand.is_equal_approx(expected_frame), "neutral %.0f side %d input %.0f aligns forearm and hand" % [model_neutral,index,requested])
				check(absf(arm.twist_degrees - relative_degrees) < 0.001 and absf(arm.twist_total_degrees - total) < 0.001, "relative limits preserve neutral offset")
	# Editor rest uses the same output-neutral offset, without moving joints.
	rig.reset_to_rest()
	var neutral_rest: Transform3D = rig.get_hand_pose(true)
	rig.twist_neutral_degrees = 0.0
	rig.reset_to_rest()
	var zero_rest: Transform3D = rig.get_hand_pose(true)
	check(neutral_rest.origin.is_equal_approx(zero_rest.origin) and not neutral_rest.basis.is_equal_approx(zero_rest.basis), "neutral changes rest orientation without moving wrist")
	rig.twist_neutral_degrees = -170.0
	# The defaults writer must include the new neutral parameter without touching disk.
	var rewritten: String = rig._source_with_defaults(rig.get_script().source_code)
	check("var twist_neutral_degrees: float = -170.0:" in rewritten, "neutral angle participates in script-default serialization")
	rig.twist_neutral_degrees = 0.0
	rig.twist_min_degrees = saved_min
	rig.twist_max_degrees = saved_max
	rig.soft_limit_fraction = saved_soft
	rig.reset_to_rest()
	# Hand base direction: fingers along the controller's -Z, palm turned toward the body midline.
	rig.set_targets(Transform3D(Basis.IDENTITY, rig.left_shoulder + Vector3(0.0, -0.25, -0.45)), Transform3D(Basis.IDENTITY, rig.right_shoulder + Vector3(0.0, -0.25, -0.45)))
	for left in [true, false]:
		var grip: Basis = rig.get_hand_pose(left).basis
		var fingers: Vector3 = grip.x.normalized()
		var palm: Vector3 = -grip.y.normalized()
		var inward := Vector3.RIGHT if left else Vector3.LEFT
		print("HAND %s fingers=%s palm=%s" % ["L" if left else "R", str(fingers), str(palm)])
		check(fingers.dot(Vector3.FORWARD) > 0.99 and palm.dot(inward) > 0.99, "hand %s faces -Z with palm inward" % ["L" if left else "R"])
	rig.reset_to_rest()
	check(rig.skeleton.get_bone_parent(weapon) == rig.arms[1].hand, "rifle follows right hand")
	check(rig.skeleton.get_bone_parent(shield) == rig.arms[0].fore, "shield follows merged left forearm")
	check(rig.skeleton.get_bone_pose(weapon).is_equal_approx(weapon_rest) and rig.skeleton.get_bone_pose(shield).is_equal_approx(shield_rest), "weapon attachments keep local rest through IK scans")
	var rest: Transform3D = rig.get_hand_pose(true)
	await process_frame
	await process_frame
	check(not rig.has_targets and rest.is_equal_approx(rig.get_hand_pose(true)), "no target: static cockpit rest")
	rig.free()
	print("ARM_TEST failures=", failures)
	quit(1 if failures else 0)
