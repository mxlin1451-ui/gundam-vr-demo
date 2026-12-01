extends SceneTree
const Rig = preload("res://arm_rig/arm_rig.tscn")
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
	var model = load("res://Model/柯西高达.fbx").instantiate()
	var source: Skeleton3D = model.find_child("Skeleton3D", true, false)
	check(rig.skeleton.get_bone_count() == source.get_bone_count(), "bone counts source=%d rig=%d" % [source.get_bone_count(), rig.skeleton.get_bone_count()])
	check(rig.arm_mesh.skin == source.get_node("arm").skin and rig.arm_mesh.mesh == source.get_node("arm").mesh, "original whole mesh and original skin retained; binds=%d" % rig.arm_mesh.skin.get_bind_count())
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
	var measured_twists: Array[float] = []
	for degrees in [-180.0,-150.0,-135.0,-120.0,-90.0,-45.0,0.0,45.0,90.0,120.0,135.0,150.0,180.0]:
		var target := Transform3D(neutral * Basis(Vector3.FORWARD, deg_to_rad(degrees)), target_position)
		rig.set_targets(target, rig.raw_right_pose)
		var actual_basis: Basis = rig.get_hand_pose(true).basis.orthonormalized() * rig.arms[0].hand_correction.inverse()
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
			var hand_basis: Basis = rig.get_hand_pose(true).basis.orthonormalized() * rig.arms[0].hand_correction.inverse()
			var relative: Basis = (neutral * Basis(Vector3.FORWARD,deg_to_rad(rig.arms[0].twist_degrees))).inverse() * hand_basis
			var wrist_angles := relative.get_euler(EULER_ORDER_YXZ) * 180.0 / PI
			check(absf(wrist_angles.x) <= 70.001 and absf(wrist_angles.y) <= 40.001 and absf(wrist_angles.z) < 0.001, "wrist axis=%s input=%.1f actual=%s no wrist roll" % [axis,degrees,wrist_angles])
	rig.reset_to_rest()
	var rest: Transform3D = rig.get_hand_pose(true)
	await process_frame
	await process_frame
	check(not rig.has_targets and rest.is_equal_approx(rig.get_hand_pose(true)), "no target: static cockpit rest")
	rig.free()
	print("ARM_TEST failures=", failures)
	quit(1 if failures else 0)
