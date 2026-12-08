@tool
extends EditorPlugin

const Gizmo = preload("res://addons/arm_debug/arm_gizmo.gd")
const Inspector = preload("res://addons/arm_debug/arm_inspector.gd")
var gizmo_plugin: EditorNode3DGizmoPlugin
var inspector_plugin: EditorInspectorPlugin

func _enter_tree() -> void:
	gizmo_plugin = Gizmo.new()
	gizmo_plugin.undo_redo = get_undo_redo()
	add_node_3d_gizmo_plugin(gizmo_plugin)
	inspector_plugin = Inspector.new()
	add_inspector_plugin(inspector_plugin)

func _exit_tree() -> void:
	remove_node_3d_gizmo_plugin(gizmo_plugin)
	remove_inspector_plugin(inspector_plugin)
