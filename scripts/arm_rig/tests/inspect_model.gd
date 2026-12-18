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
	var model = load("res://resource/Model/arms.glb").instantiate()
	root.add_child(model)
	var skeleton: Skeleton3D = model.find_child("Skeleton3D", true, false)
	var mesh: MeshInstance3D = skeleton.get_node("arm")
	print("SOURCE bones=", skeleton.get_bone_count(), " skin_binds=", mesh.skin.get_bind_count(), " mesh_aabb=", mesh.mesh.get_aabb())
	var material = mesh.get_active_material(0)
	if material is StandardMaterial3D:
		print("TEXTURE ", material.albedo_texture.resource_path if material.albedo_texture != null else "none")
	var parent: Node3D = skeleton
	while parent != model:
		print("SOURCE_TRANSFORM ", parent.name, " ", parent.transform)
		parent = parent.get_parent()
	for child in skeleton.get_children():
		if child is MeshInstance3D:
			print("MESH ", child.name, " transform=", child.transform, " binds=", child.skin.get_bind_count(), " aabb=", child.mesh.get_aabb())
	for side in ["L", "R"]:
		for part in ["Clavicle", "UpperArm", "Forearm", "Hand"]:
			var name := "ValveBiped.Bip01_%s_%s" % [side, part]
			var bone := skeleton.find_bone(name)
			print("CHAIN ", name, " index=", bone, " rest=", skeleton.get_bone_global_rest(bone))
		for name in ["arm" + side, "elbow" + side + "_missile1"]:
			var bone := skeleton.find_bone(name)
			print("PASSIVE_PARENT ", name, " ", skeleton.get_bone_name(skeleton.get_bone_parent(bone)))
	skeleton.reset_bone_poses()
	var upper := skeleton.find_bone("ValveBiped.Bip01_L_UpperArm")
	print("POSE_RESET equals_rest=", skeleton.get_bone_pose(upper).is_equal_approx(skeleton.get_bone_rest(upper)), " local_origin=", skeleton.get_bone_pose_position(upper))
	model.free()
	quit()
