extends SceneTree
## 无头检查响应与接线。使用实际渲染器时还检查像素及绘制调用。
const Feedback = preload("res://scripts/debug_flight/flight_feedback.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var scene := load("res://Tscn/flight/debug_flight.tscn").instantiate() as Node3D
	var fx: Feedback = scene.get_node("MechaPlayer/FlightFeedback")
	scene.get_node("InputDebugPrint").free()
	scene.get_node("MechaPlayer/SeatYaw/XROrigin3D").try_initialize_openxr = false
	fx.body.flight_input.inject_actions({})
	root.add_child(scene)
	var home := fx.camera.position
	var fov := fx.camera.fov
	var hud := fx.cockpit_art.get_parent()
	var art_home := fx.cockpit_art.position
	check(hud.body == fx.body, "speed layers read player velocity")
	check(not fx.dust.visible and not fx.vignette.visible, "idle draws no effects")
	fx.body.flight_input.inject_actions({&"move_horizontal": Vector2(0, 1)})
	for i in 12:
		await physics_frame
		await process_frame
	check(fx.camera.fov > fov and fx.camera.position == home, "forward thrust widens FOV without moving the eye")
	check(fx.cockpit_art.position.z < art_home.z and fx.cockpit_art.position.distance_to(art_home) <= 0.000501, "movement art shift bounded by 0.5 mm")
	check(fx.dust.visible and fx.dust.emitting and fx.dust.local_coords, "local dust enabled")
	var streak: Vector3 = fx.dust.process_material.get_shader_parameter("streak")
	check(streak.z > 0.0 and not fx.vignette.visible, "dust flows backward without turn mask")
	fx.body.flight_input.inject_actions({&"move_horizontal": Vector2.RIGHT})
	await physics_frame
	await physics_frame
	fx.body.flight_input.inject_actions({})
	await physics_frame
	await physics_frame
	fx.body.flight_input.inject_actions({&"move_horizontal": Vector2.RIGHT})
	for i in 8:
		await physics_frame
		await process_frame
	check(fx.body.dodge_remaining > 0.0 and fx.camera.position == home, "right dodge keeps view centred")
	check(is_equal_approx(fx._shade, 0.65) and fx.vignette.visible, "successful dodge shades 65 percent")
	check(fx.cockpit_art.position.x > art_home.x and fx.cockpit_art.position.distance_to(art_home) <= 0.002001, "burst art shift bounded by 2 mm")
	check(fx.camera.fov > fov and fx.camera.fov <= fov + fx.fov_limit_deg, "dodge zoom bounded")
	fx.camera.fov = fov
	fx._apply_view(true)
	check(fx.camera.position == home and fx.camera.fov == fov, "XR projection and tracked eye untouched")
	check(fx.cockpit_art.position.x > art_home.x, "XR right dodge offsets art right")
	check(hud.global_position.is_equal_approx(hud.get_node("../SeatEyeRef").global_position), "XR kick leaves marker sphere centred on eye")
	fx._apply_view(false)
	fx.body.flight_input.inject_actions({})
	fx.body.freeze = true
	fx.set_process(false)
	fx.body.applied_thrust_local = Vector3.ZERO
	fx.body.linear_velocity = Vector3.ZERO
	fx.body.angular_velocity = Vector3.ZERO
	fx.body.dodge_remaining = 0.0
	for i in 540:
		fx._process(1.0 / 90.0)
	check(fx.camera.position.is_equal_approx(home) and absf(fx.camera.fov - fov) < 0.001, "returns to authored eye and FOV")
	check(fx.cockpit_art.position == art_home, "art returns to calibrated position")
	check(not fx.dust.visible and not fx.dust.emitting, "dust stops")
	fx.body.flight_input.cruising = true
	fx.body.cruise_strength = 1.0
	fx._process(1.0)
	check(not fx.vignette.visible and is_equal_approx(fx.camera.fov, fov), "stationary cruise is neutral")
	fx.body.linear_velocity = Vector3.FORWARD * 90.0
	fx.body.cruise_strength = 0.0
	fx.body.flight_input.dodge_up = true
	fx._process(1.0)
	check(not fx.vignette.visible and is_equal_approx(fx.camera.fov, fov), "no effects for empty energy or rejected burst")
	fx.body.flight_input.dodge_up = false
	fx.body.flight_input.cruising = false
	fx.body.dodge_remaining = 0.1
	fx._process(1.0)
	check(not fx.vignette.visible, "capped dodge with no thrust is neutral")
	fx.body.dodge_remaining = 0.0
	fx.body.linear_velocity = Vector3.ZERO
	fx._on_damage(10)
	fx._process(0.01)
	check(fx.camera.position != home and fx.vignette.visible and is_zero_approx(fx._shade), "damage feedback independent")
	var tracked_eye := Vector3(0.05, -0.1, 0.12)
	fx.camera.position = tracked_eye
	fx._apply_view(true)
	check(fx.camera.position == tracked_eye and fx.cockpit_art.position != art_home, "XR damage moves art only")
	check(fx._mask_material.get_shader_parameter("damage") > 0.9, "damage red edge survives XR")
	fx._process(0.5)
	check(fx.camera.position == home and not fx.vignette.visible, "damage returns to calibrated eye")
	fx.camera.rotation.y = 0.6
	fx._process(0.1)
	check(not fx.vignette.visible, "head rotation alone does not shade")
	fx.camera.rotation.y = 0.0
	fx._update_vignette(2.2, 0.8)
	check(fx.vignette.visible and fx._shade > 0.99, "rapid roll closes mask")
	fx._update_vignette(0.0, 2.0)
	check(not fx.vignette.visible, "mask fades out")
	var at_tau := 1.0 - 2.0 / exp(1.0)
	fx.body.applied_thrust_local = Vector3.FORWARD * fx.body.mass * fx.body.a_max
	fx.body.linear_velocity = Vector3.FORWARD * 80.0
	fx._process(fx.move_rise)
	check(absf(fx._move_fov.y - 3.0 * at_tau) < 0.0001, "movement two-stage rise")
	fx._process(2.0)
	check(is_equal_approx(fx.camera.fov, fov + 3.0), "movement peak")
	fx.body.flight_input.cruising = true
	fx.body.cruise_strength = 1.0
	fx._process(fx.cruise_rise)
	check(absf(fx._cruise_fov.y - 8.0 * at_tau) < 0.0001 and is_equal_approx(fx.camera.fov, fov + 3.0), "cruise takeover never stacks")
	fx._process(8.0)
	check(is_equal_approx(fx.camera.fov, fov + 8.0) and is_equal_approx(fx._shade, 0.30), "moving cruise FOV and mask")
	check(absf(fx.cockpit_art.position.distance_to(art_home) - 0.001) < 0.000001, "cruise parallax 1 mm")
	fx._dust_offset = Vector3.ZERO
	fx._drive = 0.0
	fx._update_dust(Vector3.LEFT * 20.0, 0.1)
	check(absf(fx._dust_offset.x - 2.8) < 0.0001, "cruise dust speed x1.4")
	check(absf(fx._dust_material.get_shader_parameter("streak").x - 0.045) < 0.0001, "cruise dust length x1.5")
	fx.body.dodge_remaining = 0.2
	fx._process(fx.dodge_rise)
	check(absf(fx._dodge_fov.y - 12.0 * at_tau) < 0.0001 and is_equal_approx(fx._shade, 0.65), "dodge dominates cruise")
	fx._process(1.0)
	check(is_equal_approx(fx.camera.fov, fov + 12.0), "combined limit")
	fx._update_vignette(2.2, 1.0)
	check(fx._shade > 0.99, "turn dominates speed mask")
	fx._dust_offset = Vector3.ZERO
	fx._drive = 0.0
	fx._update_dust(Vector3.LEFT * 20.0, 0.1)
	check(absf(fx._dust_offset.x - 3.6) < 0.0001, "dust speed x1.8")
	check(absf(fx._dust_material.get_shader_parameter("streak").x - 0.06) < 0.0001, "dust length x2")
	check(is_equal_approx(fx._dust_material.get_shader_parameter("brightness"), 1.3), "dust brightness +0.3")
	fx.body.applied_thrust_local = Vector3.ZERO
	fx.body.dodge_remaining = 0.0
	fx.body.linear_velocity = Vector3.ZERO
	fx.body.flight_input.cruising = false
	fx.body.cruise_strength = 0.0
	fx._process(0.15)
	check(is_equal_approx(fx._dust_burst, 0.5), "dust halfway back")
	fx._process(0.15)
	check(is_zero_approx(fx._dust_burst), "dust returns after 0.3 s")
	fx._process(0.30)
	check(absf(fx._cruise_fov.y - 8.0 * (1.0 - at_tau)) < 0.0001, "cruise two-stage decay")
	fx._process(10.0)
	fx._update_dust(Vector3.ZERO, 0.01)
	if DisplayServer.get_name() != "headless":
		await _check_render(scene, fx)
	print("FLIGHT_FEEDBACK failures=", failures)
	scene.free()
	quit(0 if failures == 0 else 1)


func _capture(label: String) -> Image:
	for i in 6:
		await RenderingServer.frame_post_draw
	var calls := root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	var samples := PackedFloat64Array()
	for i in 41:
		await RenderingServer.frame_post_draw
		samples.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
	samples.sort()
	print(label, " draws=", calls, " GPU median ms=", samples[20])
	return root.get_texture().get_image()


func _check_render(scene: Node3D, fx: Feedback) -> void:
	# 保持实际驾驶位与 HUD，屏蔽外景及调试图层，避免其他像素干扰比较。
	for node in scene.find_children("*", "GeometryInstance3D"):
		node.visible = false
	scene.get_node("HUD").hide()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.25, 0.25, 0.25)
	fx.camera.environment = env
	var hud := fx.cockpit_art.get_parent()
	hud.set_process(false)
	var hud_meshes := hud.find_children("Sm*", "MeshInstance3D")
	for node in hud_meshes:
		var active: StandardMaterial3D = node.get_active_material(0)
		check(active == node.material_override, "material override is active")
		check(active.cull_mode == BaseMaterial3D.CULL_DISABLED, "HUD double-sided override")
	var base := await _capture("idle")
	print("render size=", base.get_size())
	fx._update_dust(Vector3.LEFT * 75.0, 0.02)
	var particles := await _capture("dust")
	check(particles.get_data() != base.get_data(), "dust renders against space")
	fx._update_dust(Vector3.LEFT * 75.0, 0.03)
	for i in 6:
		await RenderingServer.frame_post_draw
	check(particles.get_data() != root.get_texture().get_image().get_data(), "dust moves")
	fx._update_dust(Vector3.ZERO, 0.01)
	fx._cruising = true
	fx._update_vignette(0.0, 1.0)
	var cruise := await _capture("cruise")
	fx._dodging = true
	fx._update_vignette(0.0, 1.0)
	var dodge := await _capture("dodge")
	fx._cruising = false
	fx._dodging = false
	fx._update_vignette(2.2, 1.0)
	var mask := await _capture("vignette")
	var mid := mask.get_size() / 2
	check(cruise.get_pixelv(mid) == base.get_pixelv(mid) and dodge.get_pixelv(mid) == base.get_pixelv(mid), "speed masks leave centre clear")
	check(base.get_pixel(5, mid.y).r > cruise.get_pixel(5, mid.y).r and cruise.get_pixel(5, mid.y).r > dodge.get_pixel(5, mid.y).r and dodge.get_pixel(5, mid.y).r > mask.get_pixel(5, mid.y).r, "rendered edge darkens across flight states")
	check(mask.get_pixelv(mid) == base.get_pixelv(mid), "clear center")
	check(mask.get_pixel(5, mid.y).r < 0.03, "dark periphery")
	var focal := mid.y / tan(deg_to_rad(fx.camera.fov * 0.5))
	var inner := mid.x + roundi(focal * tan(deg_to_rad(34.0)))
	check(mask.get_pixel(inner, mid.y) == base.get_pixel(inner, mid.y), "70 degree clear cone")
	fx._update_vignette(0.0, 2.0)
	for node in hud_meshes:
		node.visible = true
	var both := await _capture("HUD double sided")
	check(both.get_data() != base.get_data(), "HUD visible from cockpit")
	for node in hud_meshes:
		node.material_override.cull_mode = BaseMaterial3D.CULL_BACK
	var back := await _capture("HUD back cull")
	for node in hud_meshes:
		node.material_override.cull_mode = BaseMaterial3D.CULL_FRONT
	var front := await _capture("HUD front cull")
	print("HUD back cull blank=", back.get_data() == base.get_data(), " front cull identical=", both.get_data() == front.get_data())
	for node in hud_meshes:
		node.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	fx._update_dust(Vector3.LEFT * 75.0, 0.02)
	fx._update_vignette(2.2, 1.0)
	await _capture("HUD + dust + vignette")
