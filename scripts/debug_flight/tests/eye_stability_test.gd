extends SceneTree
## 在 HUD 球心前方放置独立图层的标记，检查实际绘制的中心而非仅比较节点位置。
const PROBE_LAYER := 1 << 19


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var player = load("res://Tscn/cockpit/mecha_player.tscn").instantiate()
	var rig = player.get_node("SeatYaw/XROrigin3D")
	rig.try_initialize_openxr = false
	var input = player.flight_input
	input.inject_actions({})
	root.add_child(player)
	var camera: Camera3D = rig.xr_camera
	var hud: Node3D = player.get_node("SeatYaw/CockpitInterior/HUD_Sphere")
	var eye = hud.get_node("../SeatEyeRef")
	var feedback = player.get_node("FlightFeedback")
	camera.cull_mask = PROBE_LAYER
	var probe := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.12)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.MAGENTA
	quad.material = mat
	probe.mesh = quad
	probe.layers = PROBE_LAYER
	hud.add_child(probe)
	probe.position.z = -2.0
	var render := DisplayServer.get_name() != "headless"
	var max_offset := 0.0
	var max_px := 0.0
	var lost := 0
	var peak := 0.0
	var cruise_seen := false
	var bursts := 0
	var last_burst := false
	var tracking_offset := 0.0
	for i in 200:
		match i:
			4:
				player.linear_velocity = Vector3.RIGHT * 180.0
				input.inject_actions({&"move_horizontal": Vector2.RIGHT})
			24:
				input.inject_actions({&"move_horizontal": Vector2.DOWN})
			27:
				input.inject_actions({})
			30:
				player.linear_velocity = Vector3.FORWARD * 180.0
				input.inject_actions({&"move_horizontal": Vector2.DOWN, &"pitch_yaw": Vector2(0.3, 0.3)})
			60:
				input.inject_actions({})
				player.angular_velocity = Vector3.BACK * 2.0
			76, 82, 156, 162:
				input.inject_actions({&"heave": 1.0})
			79, 85, 159, 165:
				input.inject_actions({})
			100:
				# 以合成头部位移执行实际 XR 补偿路径，桌面反馈不能复写头显姿态。
				feedback.set_process(false)
				eye.set_process(false)
				player.linear_velocity = Vector3.RIGHT * 180.0
		await process_frame
		if i >= 100:
			camera.position = Vector3(0.12 * sin(i * 0.2), 0.17, -0.25)
			eye.sync_tracked_eye(1.0 / 90.0)
			if not render:
				# 无头模式不等待渲染提交，手动派发本帧的追踪空间变换通知。
				rig.force_update_transform()
		if render:
			await RenderingServer.frame_post_draw
		cruise_seen = cruise_seen or (input.cruising and player.cruise_strength > 0.0)
		var burst: bool = player.dodge_remaining > 0.0
		if burst and not last_burst:
			bursts += 1
		last_burst = burst
		peak = maxf(peak, player.linear_velocity.length())
		var centre: Vector3 = eye.get_global_transform_interpolated().origin
		if i >= 100:
			var tracked := XRServer.world_origin * camera.position
			tracking_offset = maxf(tracking_offset, tracked.distance_to(centre))
		for node: Node3D in [camera, hud]:
			# 无绘制时不读取相机上一帧的渲染缓存，XR 分支直接验证已提交的追踪姿态。
			var pose := node.global_transform if not render and i >= 100 and node == camera else node.get_global_transform_interpolated()
			var offset := pose.origin.distance_to(centre)
			if i < 100:
				max_offset = maxf(max_offset, offset)
			else:
				tracking_offset = maxf(tracking_offset, offset)
		if not render or i < 3:
			continue
		var image := root.get_texture().get_image()
		var mid := image.get_size() / 2
		var total := Vector2.ZERO
		var count := 0
		for y in range(-20, 20):
			for x in range(-20, 20):
				var c := image.get_pixel(mid.x + x, mid.y + y)
				if c.r > 0.7 and c.b > 0.7 and c.g < 0.3:
					total += Vector2(x + 0.5, y + 0.5)
					count += 1
		if count > 0:
			max_px = maxf(max_px, total.length() / count)
		else:
			lost += 1
	camera.transform = Transform3D.IDENTITY
	eye._process(0.0)
	var restored: bool = not rig.top_level and camera.global_position.distance_to(eye.global_position) < 0.001
	print("EYE peak_mps=", peak, " offset_m=", max_offset, " tracked_m=", tracking_offset,
		" max_px=", max_px, " lost=", lost, " cruise=", cruise_seen, " bursts=", bursts, " restored=", restored)
	player.free()
	var stable := max_offset < 0.001 and tracking_offset < 0.001 and max_px <= 1.0 and lost == 0
	quit(0 if peak >= 179.0 and stable and cruise_seen and bursts == 2 and restored else 1)
