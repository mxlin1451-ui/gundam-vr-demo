@tool
extends EditorNode3DGizmoPlugin
const Geometry = preload("res://scripts/arm_rig/arm_debug_geometry.gd")
const RigScript = preload("res://scripts/arm_rig/arm_controller.gd")
var undo_redo: EditorUndoRedoManager

func _init() -> void:
	create_material("bones", Color(0.15, 0.95, 1.0), false, true)
	create_material("limits", Color(0.25, 0.5, 1.0, 0.65), false, true)
	create_material("target", Color(1.0, 0.55, 0.12), false, true)
	create_material("actual", Color(0.25, 1.0, 0.45), false, true)
	create_handle_material("handles")

func _get_gizmo_name() -> String:
	return "Arm Pose Debugger"

func _has_gizmo(node: Node3D) -> bool:
	return node is RigScript

func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var rig = gizmo.get_node_3d()
	if not rig.debug_preview or not is_instance_valid(rig.skeleton) or rig.arms.is_empty(): return
	var data := Geometry.new().build_geometry(rig)
	var bones: PackedVector3Array = data.bones
	var limits: PackedVector3Array = data.limits
	var targets: PackedVector3Array = data.targets
	var actual: PackedVector3Array = data.actual
	if not bones.is_empty(): gizmo.add_lines(bones, get_material("bones", gizmo))
	if not limits.is_empty(): gizmo.add_lines(limits, get_material("limits", gizmo))
	gizmo.add_lines(targets, get_material("target", gizmo))
	gizmo.add_lines(actual, get_material("actual", gizmo))
	if not bones.is_empty(): gizmo.add_collision_segments(bones)
	if rig.preview_pose == RigScript.PreviewPose.REST:
		gizmo.add_handles(_handle_positions(rig), get_material("handles", gizmo), PackedInt32Array([0, 1, 2, 3, 4]))

func _handle_positions(rig: Node3D) -> PackedVector3Array:
	return PackedVector3Array([rig.left_shoulder, rig.right_shoulder, rig._rest_target(0).origin, rig._rest_target(1).origin, rig.left_shoulder + rig._cone_axis() * rig.arm_length_m * 0.45])

func _get_handle_name(_gizmo: EditorNode3DGizmo, id: int, _secondary: bool) -> String:
	return ["左肩安装点", "右肩安装点", "初始左腕（左右镜像）", "初始右腕（左右镜像）", "肩部活动锥轴"][id]

func _property(id: int) -> StringName:
	return [&"left_shoulder", &"right_shoulder", &"rest_wrist_ratio", &"rest_wrist_ratio", &"shoulder_cone_axis"][id]

func _get_handle_value(gizmo: EditorNode3DGizmo, id: int, _secondary: bool) -> Variant:
	return gizmo.get_node_3d().get(_property(id))

func _set_handle(gizmo: EditorNode3DGizmo, id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var rig = gizmo.get_node_3d()
	var point: Vector3 = rig.global_transform * _handle_positions(rig)[id]
	var plane := Plane(camera.global_basis.z.normalized(), point)
	var intersection: Variant = plane.intersects_ray(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
	if intersection == null: return
	var local: Vector3 = rig.global_transform.affine_inverse() * Vector3(intersection)
	if id < 2:
		rig.set(_property(id), local)
	elif id < 4:
		var offset: Vector3 = (local - (rig.left_shoulder if id == 2 else rig.right_shoulder)) / rig.arm_length_m
		if id == 2: offset.x = -offset.x
		rig.rest_wrist_ratio = offset
	else:
		var axis: Vector3 = local - rig.left_shoulder
		if not axis.is_zero_approx(): rig.shoulder_cone_axis = axis.normalized()

func _commit_handle(gizmo: EditorNode3DGizmo, id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var rig = gizmo.get_node_3d()
	var property := _property(id)
	if cancel:
		rig.set(property, restore)
		return
	var value: Variant = rig.get(property)
	undo_redo.create_action("调整手臂 " + String(property))
	undo_redo.add_do_property(rig, property, value)
	undo_redo.add_undo_property(rig, property, restore)
	undo_redo.commit_action()
