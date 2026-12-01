class_name ArmController
extends Node3D
## Targets and public poses are in this node's cockpit space (metres).
## No input polling: the adapter supplies only two raw Transform3D values.

@export var model_scene: PackedScene = preload("res://Model/柯西高达.fbx")
@export_range(0.1, 2.0) var arm_length_m: float = 0.65
@export var left_shoulder := Vector3(-0.2, -0.25, 0.0)
@export var right_shoulder := Vector3(0.2, -0.25, 0.0)
@export var rest_wrist_offset := Vector3(0.06, -0.15, -0.45)
@export_range(0.0, 170.0) var elbow_min_degrees: float = 0.0
@export_range(0.0, 175.0) var elbow_max_degrees: float = 150.0
@export_range(1.0, 179.0) var shoulder_cone_degrees: float = 110.0
@export var shoulder_cone_axis := Vector3.DOWN
@export_range(0.0, 89.0) var wrist_pitch_degrees: float = 70.0
@export_range(0.0, 89.0) var wrist_yaw_degrees: float = 40.0
@export_range(-179.0, 0.0) var twist_min_degrees: float = -135.0
@export_range(0.0, 179.0) var twist_max_degrees: float = 135.0
@export_range(0.01, 0.99) var reach_max_ratio: float = 0.98
@export_range(0.01, 0.99) var reach_min_ratio: float = 0.15
@export_range(0.0, 0.5) var soft_limit_fraction: float = 0.2
## FBX pole offset is forward/outward in its Z-up rest. Calibrate it down/outward.
@export var pole_calibration_degrees := Vector3(-90.0, 0.0, 0.0)
@export_range(0.1, 10.0) var bounds_margin_m: float = 1.0

var skeleton: Skeleton3D
var arm_mesh: MeshInstance3D
var raw_left_pose := Transform3D.IDENTITY
var raw_right_pose := Transform3D.IDENTITY
var has_targets: bool = false
var arms: Array[Dictionary] = []
var _model_to_cockpit := Basis(Vector3.LEFT, Vector3.BACK, Vector3.UP)


func _ready() -> void:
	_build_rig()
	reset_to_rest()


func _build_rig() -> void:
	var imported := model_scene.instantiate()
	skeleton = _find_skeleton(imported)
	assert(skeleton != null, "Arm asset needs a Skeleton3D")
	arm_mesh = skeleton.get_node("arm") as MeshInstance3D
	assert(arm_mesh != null and arm_mesh.skin != null, "Arm asset needs the whole skinned arm mesh")
	skeleton.get_parent().remove_child(skeleton)
	skeleton.owner = null
	add_child(skeleton)
	# Keep the imported MeshInstance transform and original Skin bind matrices together.
	for child in skeleton.get_children():
		if child != arm_mesh:
			child.free()
	imported.free()
	skeleton.reset_bone_poses()
	var upper := skeleton.find_bone("ValveBiped.Bip01_L_UpperArm")
	var elbow := skeleton.find_bone("ValveBiped.Bip01_L_Forearm")
	var hand := skeleton.find_bone("ValveBiped.Bip01_L_Hand")
	var original_length := skeleton.get_bone_global_rest(upper).origin.distance_to(skeleton.get_bone_global_rest(elbow).origin) + skeleton.get_bone_global_rest(elbow).origin.distance_to(skeleton.get_bone_global_rest(hand).origin)
	var scale_factor := arm_length_m / original_length
	skeleton.transform = Transform3D(_model_to_cockpit.scaled(Vector3.ONE * scale_factor), Vector3.ZERO)
	# Custom bounds cover the moved mesh, rather than its original FBX rest AABB.
	var radius := arm_length_m + maxf(left_shoulder.length(), right_shoulder.length()) + bounds_margin_m
	var extent := radius / scale_factor
	arm_mesh.custom_aabb = AABB(Vector3.ONE * -extent, Vector3.ONE * extent * 2.0)
	arm_mesh.skeleton = NodePath("..")
	for side in ["L", "R"]:
		var prefix := "ValveBiped.Bip01_%s_" % side
		var u := skeleton.find_bone(prefix + "UpperArm")
		var f := skeleton.find_bone(prefix + "Forearm")
		var h := skeleton.find_bone(prefix + "Hand")
		var c := skeleton.find_bone(prefix + "Clavicle")
		var p := skeleton.find_bone("IK_ElbowPole." + side)
		var ur := skeleton.get_bone_global_rest(u)
		var fr := skeleton.get_bone_global_rest(f)
		var hr := skeleton.get_bone_global_rest(h)
		var original_fore_direction := (_model_to_cockpit * (hr.origin - fr.origin)).normalized()
		arms.append({
			"upper": u, "fore": f, "hand": h, "clavicle": c,
			"shoulder": left_shoulder if side == "L" else right_shoulder,
			"upper_length": ur.origin.distance_to(fr.origin) * scale_factor,
			"fore_length": fr.origin.distance_to(hr.origin) * scale_factor,
			"upper_rest": ur, "fore_rest": fr,
			"upper_axis": (fr.origin - ur.origin).normalized(),
			"fore_axis": (hr.origin - fr.origin).normalized(),
			"fore_correction": Basis(Quaternion(Vector3.FORWARD, original_fore_direction)).inverse() * _model_to_cockpit * fr.basis.orthonormalized(),
			"hand_correction": Basis(Quaternion(Vector3.FORWARD, original_fore_direction)).inverse() * _model_to_cockpit * hr.basis.orthonormalized(),
			"pole": (Basis.from_euler(pole_calibration_degrees * PI / 180.0) * _model_to_cockpit * (skeleton.get_bone_global_rest(p).origin - ur.origin)).normalized(),
		})
		# Translate the clavicle once: all its passive shoulder children move with it.
		var clavicle_global := skeleton.get_bone_global_pose(c)
		clavicle_global.origin += skeleton.transform.affine_inverse() * arms[-1].shoulder - ur.origin
		_set_global_pose(c, clavicle_global)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func set_targets(left: Transform3D, right: Transform3D) -> void:
	raw_left_pose = left
	raw_right_pose = right
	has_targets = true
	_solve(arms[0], left)
	_solve(arms[1], right)


func reset_to_rest() -> void:
	has_targets = false
	if arms.is_empty():
		return
	for i in 2:
		var offset := rest_wrist_offset
		offset.x *= -1.0 if i == 0 else 1.0
		_solve(arms[i], Transform3D(Basis.IDENTITY, arms[i].shoulder + offset))


func get_hand_pose(left: bool) -> Transform3D:
	var arm := arms[0 if left else 1]
	var result := skeleton.transform * skeleton.get_bone_global_pose(arm.hand)
	result.basis = result.basis.orthonormalized()
	return result


func _soft_limit(value: float, lower: float, upper: float) -> float:
	var bound := upper if value >= 0.0 else -lower
	var amount := absf(value)
	var band := bound * soft_limit_fraction
	if band < 0.000001 or amount <= bound - band:
		return clampf(value, lower, upper)
	# f(t)=t+t²-t³: derivative 1 at the band start and 0 at the stop.
	var t := clampf((amount - bound + band) / band, 0.0, 1.0)
	return signf(value) * (bound - band + band * (t + t * t - t * t * t))


func _limit_swing(direction: Vector3, axis: Vector3, limit: float) -> Vector3:
	var angle := axis.angle_to(direction)
	if angle < 0.000001:
		return direction
	var tangent := direction - axis * axis.dot(direction)
	if tangent.length_squared() < 0.000001:
		tangent = Vector3.RIGHT
	return axis * cos(_soft_limit(angle, -limit, limit)) + tangent.normalized() * sin(_soft_limit(angle, -limit, limit))


func _triangle(arm: Dictionary, direction: Vector3, distance: float) -> Dictionary:
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(0.0, a * a - along * along))
	var pole: Vector3 = arm.pole - direction * arm.pole.dot(direction)
	if pole.length_squared() < 0.000001:
		pole = Vector3.DOWN - direction * Vector3.DOWN.dot(direction)
	if pole.length_squared() < 0.000001:
		pole = Vector3.RIGHT - direction * Vector3.RIGHT.dot(direction)
	pole = pole.normalized()
	return {"elbow_offset": direction * along + pole * height, "pole": pole}


func _feasible_triangle(arm: Dictionary, direction: Vector3, distance: float) -> Dictionary:
	var triangle := _triangle(arm, direction, distance)
	var elbow: Vector3 = triangle.elbow_offset
	if _shoulder_allowed(elbow):
		return triangle
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(0.0, a * a - along * along))
	# Intersect the elbow circle with the torso half-plane and shoulder cone.
	# Feasible boundaries are A*cos(theta)+B*sin(theta)=C; no iterative IK.
	var pole_axis: Vector3 = triangle.pole
	var tangent := direction.cross(pole_axis)
	var candidates: Array[float] = [-PI * 0.5, PI * 0.5]
	var cone_axis := shoulder_cone_axis.normalized()
	for axis in [Vector3.BACK, cone_axis]:
		var threshold := 0.0 if axis == Vector3.BACK else a * cos(deg_to_rad(shoulder_cone_degrees))
		var av: float = height * pole_axis.dot(axis)
		var bv: float = height * tangent.dot(axis)
		var cv: float = threshold - direction.dot(axis) * along
		var magnitude := sqrt(av * av + bv * bv)
		if magnitude > 0.0000001 and absf(cv) <= magnitude:
			var phase := atan2(bv, av)
			var deviation := acos(clampf(cv / magnitude, -1.0, 1.0))
			for value in [phase - deviation, phase + deviation]:
				var wrapped := wrapf(value, -PI, PI)
				if absf(wrapped) <= PI * 0.5 + 0.000001:
					candidates.append(wrapped)
	candidates.sort_custom(func(x: float, y: float) -> bool: return absf(x) < absf(y))
	for value in candidates:
		var pole := pole_axis * cos(value) + tangent * sin(value)
		elbow = direction * along + pole * height
		if _shoulder_allowed(elbow):
			return {"elbow_offset": elbow, "pole": pole}
	return {}


func _shoulder_allowed(elbow: Vector3) -> bool:
	return elbow.z <= 0.0000001 and elbow.normalized().dot(shoulder_cone_axis.normalized()) >= cos(deg_to_rad(shoulder_cone_degrees)) - 0.000001


func _solve(arm: Dictionary, target: Transform3D) -> void:
	var shoulder: Vector3 = arm.shoulder
	var offset := target.origin - shoulder
	var direction := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.FORWARD
	# The torso plane is z=shoulder.z. Ease the desired ray into its front hemisphere.
	direction = _limit_swing(direction, Vector3.FORWARD, PI * 0.5)
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var min_d := maxf(arm_length_m * reach_min_ratio, sqrt(a * a + b * b + 2.0 * a * b * cos(deg_to_rad(elbow_max_degrees))))
	var max_d := minf(arm_length_m * reach_max_ratio, sqrt(a * a + b * b + 2.0 * a * b * cos(deg_to_rad(elbow_min_degrees))))
	var distance := clampf(offset.length(), min_d, max_d)
	# Ease the upper arm's cone first, rotating the target triangle consistently.
	var initial := _triangle(arm, direction, distance)
	var upper_direction: Vector3 = initial.elbow_offset.normalized()
	var limited_upper := _limit_swing(upper_direction, shoulder_cone_axis.normalized(), deg_to_rad(shoulder_cone_degrees))
	direction = Basis(Quaternion(upper_direction, limited_upper.normalized())) * direction
	direction = _limit_swing(direction, Vector3.FORWARD, PI * 0.5)
	var triangle := _feasible_triangle(arm, direction, distance)
	if triangle.is_empty():
		# Some wrist rays have no possible elbow inside the shoulder cone. Find the
		# closest frontward ray with a valid circle; lengths and hinge stay exact.
		var original_direction := direction
		var low := 0.0
		var high := 1.0
		for iteration in 16:
			var middle := (low + high) * 0.5
			var candidate := original_direction.slerp(Vector3.DOWN, middle).normalized()
			var candidate_triangle := _feasible_triangle(arm, candidate, distance)
			if candidate_triangle.is_empty():
				low = middle
			else:
				high = middle
		direction = original_direction.slerp(Vector3.DOWN, high).normalized()
		triangle = _feasible_triangle(arm, direction, distance)
	var elbow_offset: Vector3 = triangle.elbow_offset
	var wrist_offset := direction * distance
	var elbow_position := shoulder + elbow_offset
	var wrist_position := shoulder + wrist_offset
	var fore_direction := (wrist_position - elbow_position).normalized()
	var neutral := Basis(Quaternion(Vector3.FORWARD, fore_direction))
	var local_rotation := (neutral.inverse() * target.basis.orthonormalized()).get_rotation_quaternion().normalized()
	# Swing/twist decomposition about controller -Z. Twist belongs to Forearm, never Hand.
	var twist_q := Quaternion(0.0, 0.0, local_rotation.z, local_rotation.w)
	if twist_q.length_squared() < 0.000001:
		twist_q = Quaternion.IDENTITY
	else:
		twist_q = twist_q.normalized()
	var twist := -2.0 * atan2(twist_q.z, twist_q.w)
	if absf(absf(twist) - PI) < 0.00001:
		# +180 and -180 are the same Transform3D. Retain the approached side at
		# that exact antipode, rather than jumping from one visible stop to the other.
		var previous: float = arm.get("last_raw_twist", twist)
		twist = signf(previous if absf(previous) > 0.00001 else twist) * PI
	else:
		twist = wrapf(twist, -PI, PI)
	arm["last_raw_twist"] = twist
	var swing := Basis(twist_q.inverse() * local_rotation)
	# Extract yaw/pitch without Euler's +/-90 pitch branch (which adds a false
	# 180-degree yaw when a controller pitches beyond the wrist stop).
	var pitch_requested := atan2(-swing.z.y, swing.y.y)
	var yaw_requested := atan2(-swing.x.z, swing.x.x)
	twist = _soft_limit(twist, deg_to_rad(twist_min_degrees), deg_to_rad(twist_max_degrees))
	var pitch := _soft_limit(pitch_requested, -deg_to_rad(wrist_pitch_degrees), deg_to_rad(wrist_pitch_degrees))
	var yaw := _soft_limit(yaw_requested, -deg_to_rad(wrist_yaw_degrees), deg_to_rad(wrist_yaw_degrees))
	var upper_basis: Basis = Basis(Quaternion(arm.upper_axis, (_model_to_cockpit.inverse() * elbow_offset).normalized())) * arm.upper_rest.basis.orthonormalized()
	var fore_basis: Basis = _model_to_cockpit.inverse() * neutral * Basis(Vector3.FORWARD, twist) * arm.fore_correction
	var hand_basis: Basis = neutral * Basis(Vector3.FORWARD, twist) * Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ) * arm.hand_correction
	_set_global_pose(arm.upper, Transform3D(upper_basis, skeleton.transform.affine_inverse() * shoulder))
	_set_global_pose(arm.fore, Transform3D(fore_basis, skeleton.transform.affine_inverse() * elbow_position))
	_set_global_pose(arm.hand, Transform3D(_model_to_cockpit.inverse() * hand_basis, skeleton.transform.affine_inverse() * wrist_position))
	arm["elbow_position"] = elbow_position
	arm["wrist_position"] = wrist_position
	arm["elbow_degrees"] = rad_to_deg(PI - (shoulder - elbow_position).angle_to(wrist_position - elbow_position))
	arm["twist_degrees"] = rad_to_deg(twist)
	arm["pitch_degrees"] = rad_to_deg(pitch)
	arm["yaw_degrees"] = rad_to_deg(yaw)
	arm["neutral_basis"] = neutral
	arm["pole_side"] = elbow_offset.dot(arm.pole - wrist_offset.normalized() * arm.pole.dot(wrist_offset.normalized()))


func _set_global_pose(bone: int, desired: Transform3D) -> void:
	var parent := skeleton.get_bone_parent(bone)
	var local := desired
	if parent >= 0:
		local = skeleton.get_bone_global_pose(parent).affine_inverse() * desired
	# Godot 4 Skeleton3D stores the full local pose (reset_bone_pose copies rest).
	# If expressing an increment: delta=rest^-1*local, then pose=rest*delta=local.
	# Feeding delta alone discards the rest translation/rotation and collapses the skin.
	skeleton.set_bone_pose_position(bone, local.origin)
	skeleton.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())
	skeleton.set_bone_pose_scale(bone, Vector3.ONE)
