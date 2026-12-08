extends SceneTree
## Headless smoke test for the desktop preview scene (no OpenXR).

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene = load("res://arm_rig/arm_preview.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	var rig = scene.get_node("ArmRig")
	var camera: Camera3D = scene.get_node("Camera3D")
	var camera_ok: bool = root.get_camera_3d() == camera
	var rig_ok: bool = rig.arms.size() == 2 and rig.arm_mesh != null
	var rest: Transform3D = rig.get_hand_pose(true)

	scene._set_pose(1) # REACH
	await process_frame
	var reach: Transform3D = rig.get_hand_pose(true)

	scene._set_pose(2) # TWIST
	for frame in 4:
		await process_frame
	var twist: Transform3D = rig.get_hand_pose(true)
	var twist_ok: bool = not twist.is_equal_approx(reach)

	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "res://arm_rig/tests/arm_preview.png"
		print("PREVIEW screenshot=", path, " result=", root.get_texture().get_image().save_png(path))

	print(
		"PREVIEW camera=", camera.global_position,
		" camera_ok=", camera_ok,
		" rig_ok=", rig_ok,
		" rest=", rest.origin,
		" reach=", reach.origin,
		" twist_ok=", twist_ok
	)
	quit(0 if camera_ok and rig_ok and twist_ok else 1)
