extends SceneTree
## Headless smoke test for the desktop preview scene (no OpenXR).

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var rig = load("res://Tscn/arm/arm_rig.tscn").instantiate()
	root.add_child(rig)
	rig.set_process(false)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 0, 2)
	camera.make_current()
	await process_frame
	await process_frame

	var camera_ok: bool = root.get_camera_3d() == camera
	var rig_ok: bool = rig.arms.size() == 2 and rig.arm_mesh != null
	var rest: Transform3D = rig.get_hand_pose(true)

	rig.preview_pose = rig.PreviewPose.REACH_MAX
	rig.apply_preview()
	await process_frame
	var reach: Transform3D = rig.get_hand_pose(true)

	rig.preview_pose = rig.PreviewPose.TWIST_MIN
	rig.apply_preview()
	for frame in 4:
		await process_frame
	var twist: Transform3D = rig.get_hand_pose(true)
	var twist_ok: bool = not twist.is_equal_approx(reach) and not reach.is_equal_approx(rest)

	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "user://arm_preview.png"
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
