extends SceneTree

var failures: int = 0


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene = load("res://debug_flight/debug_flight.tscn").instantiate()
	var sphere = scene.get_node("MechaPlayer/CockpitInterior/SeatEyeRef/HUD_Sphere")
	# 内存纹理仅验证标记显隐；生产场景素材槽保持为空。
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var texture := ImageTexture.create_from_image(image)
	sphere.frame_texture = texture
	sphere.lock_texture = texture
	sphere.arrow_texture = texture
	root.add_child(scene)
	await process_frame
	await process_frame
	var dashboard = sphere.get_node("HUD_Dashboard")
	check(dashboard.get_scene_instance() != null, "dashboard scene instantiated")
	var xr_camera: XRCamera3D = scene.get_node("MechaPlayer/XROrigin3D/XRCamera3D")
	var seat_eye = scene.get_node("MechaPlayer/CockpitInterior/SeatEyeRef")
	check(seat_eye.global_position.is_equal_approx(xr_camera.global_position), "seat eye reference coincides with XRCamera3D")
	check(sphere.global_position.is_equal_approx(xr_camera.global_position), "HUD sphere origin is the viewpoint")
	check(sphere.get_node_or_null("ArmRig") != null, "arm rig sits under the HUD sphere")
	var body: RigidBody3D = scene.get_node("MechaPlayer")
	for i in 60:
		await physics_frame
	check(body.global_position.is_zero_approx(), "idle body is not pushed by cockpit colliders, pos=%s" % body.global_position)
	var frames := 0
	var locks := 0
	var arrows := 0
	for marker in sphere._markers:
		if marker.visible:
			frames += 1
			if marker.get_node("Lock").visible:
				locks += 1
	for arrow in sphere._arrows:
		if arrow.visible:
			arrows += 1
	check(frames == 2, "front target and locked target have markers, got %d" % frames)
	check(locks == 1, "locked target shows lock box, got %d" % locks)
	check(arrows == 3, "side, behind and locked-outside targets show arrows, got %d" % arrows)
	print("HUD_SCENE failures=", failures)
	scene.queue_free()
	quit(0 if failures == 0 else 1)
