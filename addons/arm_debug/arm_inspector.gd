@tool
extends EditorInspectorPlugin
const RangeProperty = preload("res://addons/arm_debug/range_property.gd")
const RigScript = preload("res://scripts/arm_rig/arm_controller.gd")

func _can_handle(object: Object) -> bool:
	return object is RigScript

func _parse_begin(object: Object) -> void:
	var panel := VBoxContainer.new()
	var help := Label.new()
	help.text = "初始姿态 → 选限位 → 拖动 Preview Amount\n青色：骨架　绿色：实际腕点\n橙色：请求腕点/误差　蓝色：范围\n初始模式可拖动肩点、腕点、锥轴；支持撤销。"
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(help)
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(status)
	var refresh := func() -> void:
		if is_instance_valid(status) and is_instance_valid(object):
			status.text = object.preview_report()
	refresh.call()
	object.preview_changed.connect(refresh)
	panel.tree_exiting.connect(func() -> void:
		if is_instance_valid(object) and object.preview_changed.is_connected(refresh):
			object.preview_changed.disconnect(refresh))
	add_custom_control(panel)

func _parse_property(_object: Object, _type: Variant.Type, name: String, _hint: PropertyHint, _hint_string: String, _usage: int, _wide: bool) -> bool:
	if name not in ["elbow_limits_degrees", "reach_limits_ratio", "twist_limits_degrees"]: return false
	var editor := RangeProperty.new()
	if name == "reach_limits_ratio": editor.setup(0.01, 0.99, 0.01, "")
	elif name == "elbow_limits_degrees": editor.setup(0, 175, 1, "°")
	else: editor.setup(-179, 179, 1, "°")
	add_property_editor(name, editor)
	return true
