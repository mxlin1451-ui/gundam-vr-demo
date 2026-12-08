@tool
extends RefCounted
## Shared editor/render-test geometry in ArmRig local metres.

func build_geometry(rig: Node3D) -> Dictionary:
	var bones := PackedVector3Array()
	var limits := PackedVector3Array()
	var targets := PackedVector3Array()
	var actual := PackedVector3Array()
	if rig.preview_bones:
		for bone in rig.skeleton.get_bone_count():
			var parent: int = rig.skeleton.get_bone_parent(bone)
			if parent < 0: continue
			# Imported root/clavicle helpers remain at bind positions; show only
			# segments within a driven arm subtree, not misleading root connectors.
			var driven := false
			for arm in rig.arms:
				var ancestor := parent
				while ancestor >= 0:
					if ancestor == arm.upper:
						driven = true
						break
					ancestor = rig.skeleton.get_bone_parent(ancestor)
			if not driven: continue
			bones.append((rig.skeleton.transform * rig.skeleton.get_bone_global_pose(parent)).origin)
			bones.append((rig.skeleton.transform * rig.skeleton.get_bone_global_pose(bone)).origin)
	for index in 2:
		var arm: Dictionary = rig.arms[index]
		var wrist: Vector3 = rig.get_hand_pose(index == 0).origin
		var requested: Vector3 = arm.get("preview_target", wrist)
		_cross(actual, wrist, rig.arm_length_m * 0.025)
		_cross(targets, requested, rig.arm_length_m * 0.035)
		targets.append(requested)
		targets.append(wrist)
		if not rig.preview_limits: continue
		var reach: Vector2 = rig.effective_reach(arm)
		for radius in [reach.x, reach.y]:
			_arc(limits, arm.shoulder, Vector3.RIGHT, Vector3.FORWARD, radius, 0.0, TAU)
			_arc(limits, arm.shoulder, Vector3.UP, Vector3.FORWARD, radius, 0.0, TAU)
		var axis: Vector3 = rig._cone_axis()
		var frame := Basis(Quaternion(Vector3.FORWARD, axis))
		var radius: float = arm.upper_length
		var angle: float = deg_to_rad(rig.shoulder_cone_degrees)
		var center: Vector3 = arm.shoulder + axis * radius * cos(angle)
		_arc(limits, center, frame.x, frame.y, radius * sin(angle), 0.0, TAU)
		for step in 8:
			var phase := TAU * float(step) / 8.0
			limits.append(arm.shoulder)
			limits.append(center + (frame.x * cos(phase) + frame.y * sin(phase)) * radius * sin(angle))
		# Axis endpoint is both a visual reference and a draggable direction control.
		limits.append(arm.shoulder)
		limits.append(arm.shoulder + axis * rig.arm_length_m * 0.45)
		var fore: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.fore)).origin
		var fore_axis := (wrist - fore).normalized()
		var fore_frame := Basis(Quaternion(Vector3.FORWARD, fore_axis))
		var neutral: float = deg_to_rad(rig.twist_neutral_degrees * float(arm.side_sign))
		_arc(limits, wrist, fore_frame.x, -fore_frame.y, rig.arm_length_m * 0.12, neutral + deg_to_rad(rig.twist_min_degrees), neutral + deg_to_rad(rig.twist_max_degrees))
		# Forearm neutral tick makes the twist arc readable relative to the mesh.
		actual.append(wrist)
		actual.append(wrist + (fore_frame.x * cos(neutral) - fore_frame.y * sin(neutral)) * rig.arm_length_m * 0.12)
	return {"bones": bones, "limits": limits, "targets": targets, "actual": actual}

func _cross(lines: PackedVector3Array, point: Vector3, radius: float) -> void:
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.FORWARD]:
		lines.append(point - axis * radius)
		lines.append(point + axis * radius)

func _arc(lines: PackedVector3Array, center: Vector3, x: Vector3, y: Vector3, radius: float, start: float, end: float) -> void:
	for step in 48:
		var a := lerpf(start, end, float(step) / 48.0)
		var b := lerpf(start, end, float(step + 1) / 48.0)
		lines.append(center + (x * cos(a) + y * sin(a)) * radius)
		lines.append(center + (x * cos(b) + y * sin(b)) * radius)

