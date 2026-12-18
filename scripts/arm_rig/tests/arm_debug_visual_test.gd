extends SceneTree
const Rig = preload("res://Tscn/arm/arm_rig.tscn")
const Geometry = preload("res://scripts/arm_rig/arm_debug_geometry.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1100, 780)
	var world := Node3D.new()
	root.add_child(world)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.035, 0.045, 0.065)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.65
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -30, 0)
	light.light_energy = 1.2
	world.add_child(light)
	var camera := Camera3D.new()
	camera.position = Vector3(5, 2.0, 5.5)
	world.add_child(camera)
	camera.look_at(Vector3(0, -0.65, -1.0))
	camera.make_current()
	var rig = Rig.instantiate()
	rig.arm_length_m = 2.0
	rig.left_shoulder = Vector3(-2, -0.25, -1)
	rig.right_shoulder = Vector3(2, -0.25, -1)
	rig.rest_wrist_ratio = Vector3(0.08, -0.3, -0.65)
	rig.shoulder_cone_axis = Vector3.FORWARD
	rig.twist_neutral_degrees = -65.224
	rig.hand_roll_degrees = 20
	world.add_child(rig)
	rig.set_process(false)
	var overlay := Node3D.new()
	world.add_child(overlay)
	var builder := Geometry.new()
	for mode in [rig.PreviewPose.REST, rig.PreviewPose.REACH_MAX, rig.PreviewPose.TWIST_MIN, rig.PreviewPose.RECOIL]:
		rig.preview_pose = mode
		rig.apply_preview()
		for child in overlay.get_children():
			overlay.remove_child(child)
			child.free()
		var data := builder.build_geometry(rig)
		for kind in ["bones", "limits", "targets", "actual"]:
			var points: PackedVector3Array = data[kind]
			if points.is_empty(): continue
			var mesh := ImmediateMesh.new()
			var material := StandardMaterial3D.new()
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.no_depth_test = true
			material.albedo_color = {"bones": Color.CYAN, "limits": Color(0.2, 0.4, 0.75), "targets": Color.ORANGE, "actual": Color.GREEN}[kind]
			mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
			for point in points: mesh.surface_add_vertex(point)
			mesh.surface_end()
			var instance := MeshInstance3D.new()
			instance.mesh = mesh
			overlay.add_child(instance)
		for frame in 3: await process_frame
		if DisplayServer.get_name() == "headless":
			if overlay.get_child_count() == 0:
				quit(1)
				return
			continue
		await RenderingServer.frame_post_draw
		var path := OS.get_temp_dir().path_join("arm_debug_preview_%d.png" % mode)
		print("DEBUG_VISUAL ", path, " result=", root.get_texture().get_image().save_png(path))
	quit()
