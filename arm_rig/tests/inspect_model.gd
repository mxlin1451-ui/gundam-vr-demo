extends SceneTree
## Resource/API probe, intentionally runs without an XR runtime.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	print("ENGINE ", Engine.get_version_info().string)
	for name in ["TwoBoneIK3D", "SkeletonModifier3D", "SkeletonIK3D"]:
		print("CLASS ", name, " exists=", ClassDB.class_exists(name))
	var ik = ClassDB.instantiate("TwoBoneIK3D")
	ik.set("setting_count", 1)
	for property in ik.get_property_list():
		if String(property.name).begins_with("settings/"):
			print("IK_SETTING ", property.name)
	ik.free()
	print("XR tracking API exists=", ClassDB.class_has_method("XRNode3D", "get_has_tracking_data"))
	print("XR seat API exists=", ClassDB.class_has_method("XRServer", "center_on_hmd"))
	var model = load("res://Model/柯西高达.fbx").instantiate()
	root.add_child(model)
	var skeleton: Skeleton3D = model.find_child("Skeleton3D", true, false)
	var mesh: MeshInstance3D = skeleton.get_node("arm")
	print("SOURCE bones=", skeleton.get_bone_count(), " skin_binds=", mesh.skin.get_bind_count(), " mesh_aabb=", mesh.mesh.get_aabb())
	var parent: Node3D = skeleton
	while parent != model:
		print("SOURCE_TRANSFORM ", parent.name, " ", parent.transform)
		parent = parent.get_parent()
	for side in ["L","R"]:
		for part in ["shoulder", "arm", "forearm", "elbow"]:
			var name: String = part + side + ("_missile1" if part == "elbow" else "")
			var bone := skeleton.find_bone(name)
			print("PASSIVE_PARENT ", name, " ", skeleton.get_bone_name(skeleton.get_bone_parent(bone)))
	skeleton.reset_bone_poses()
	var upper := skeleton.find_bone("ValveBiped.Bip01_L_UpperArm")
	print("POSE_RESET equals_rest=", skeleton.get_bone_pose(upper).is_equal_approx(skeleton.get_bone_rest(upper)), " local_origin=", skeleton.get_bone_pose_position(upper))
	model.free()
	quit()
