extends SceneTree
## Windowed reproducible render check; writes only explicitly requested QA screenshots.
const FlightScene = preload("res://Tscn/flight/debug_flight.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1280, 900)
	var scene := FlightScene.instantiate()
	scene.get_node("MechaPlayer").flight_input.inject_actions({})
	scene.get_node("MechaPlayer/SeatYaw/XROrigin3D").try_initialize_openxr = false
	root.add_child(scene)
	var rig = scene.get_node("MechaPlayer/ArmRig")
	var camera: XRCamera3D = scene.get_node("MechaPlayer/SeatYaw/XROrigin3D/XRCamera3D")
	camera.make_current()
	print("VISIBILITY bare_mesh_center=", rig.arm_mesh.mesh.get_aabb().get_center(), " behind_origin_camera=", camera.is_position_behind(rig.arm_mesh.mesh.get_aabb().get_center()))
	for surface in rig.arm_mesh.mesh.get_surface_count():
		var material = rig.arm_mesh.get_active_material(surface)
		print("VISUAL material=", material, " color=", material.albedo_color if material is StandardMaterial3D else "custom")
	var left := Transform3D(Basis.IDENTITY, Vector3(-0.30, -0.32, -0.52))
	var right := Transform3D(Basis.IDENTITY, Vector3(0.30, -0.32, -0.52))
	rig.set_targets(left, right)
	for frame in 8:
		await process_frame
	if DisplayServer.get_name() == "headless":
		quit(0 if rig.arm_mesh.is_visible_in_tree() and camera.current else 1)
		return
	await RenderingServer.frame_post_draw
	var path := "user://arms_visible.png"
	print("VISUAL screenshot=", path, " result=", root.get_texture().get_image().save_png(path))
	print("VISUAL wrists=", rig.get_hand_pose(true).origin, " ", rig.get_hand_pose(false).origin)
	print("VISUAL mesh_transform=", rig.arm_mesh.transform, " skeleton_transform=", rig.skeleton.transform, " near=", camera.near)
	for twist in [-135.0, 0.0, 135.0]:
		var ln: Basis = rig.arms[0].neutral_basis
		var rn: Basis = rig.arms[1].neutral_basis
		rig.set_targets(Transform3D(ln * Basis(Vector3.FORWARD, deg_to_rad(twist)), left.origin), Transform3D(rn * Basis(Vector3.FORWARD, deg_to_rad(twist)), right.origin))
		for frame in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		print("VISUAL twist=", twist, " screenshot_result=", root.get_texture().get_image().save_png("user://arms_twist_%d.png" % int(twist)))
	quit()
