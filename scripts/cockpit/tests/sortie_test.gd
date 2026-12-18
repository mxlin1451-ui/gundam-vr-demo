extends SceneTree

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _capture() -> void:
	if "--frames" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		for i in 4:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		image.resize(720, 405)
		print("FRAME ", Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.89)))


func _run() -> void:
	change_scene_to_file("res://Tscn/flight/sortie.tscn")
	await scene_changed
	var scene = current_scene
	scene.set_process(false)
	var player = scene.player
	var enemy = scene.get_node("EnemyMS")
	var shield = player.get_node("ShieldCollider")
	var launcher = scene.get_node("MissileLauncher")
	var alerts = player.get_node("ThreatAudio")
	var fx = player.get_node("FlightFeedback")
	var command = player.flight_input
	command.inject_actions({})
	check(scene.panels.size() == 3, "all three cockpit surfaces display instrument loops")
	check(player.freeze and not enemy.can_process() and not launcher.can_process(), "combat suspended")
	check(scene._rear.current and not scene.camera.current, "rear shot before cut")
	for t in [0.0, 0.43, 0.66, 1.35, 2.24]:
		scene._animate(t)
		await _capture()
		var seal: float = scene._shell_mat.get_shader_parameter("seal")
		check(is_equal_approx(seal, smoothstep(0.23, 0.62, t)), "shutter travel")
	check(scene.seat.basis.is_equal_approx(scene.home) and scene._rear.current, "seat faces forward before edit")
	scene._animate(2.46)
	await _capture()
	check(scene.camera.current and not scene._rear.current, "cut to first person")
	scene._animate(3.62)
	await _capture()
	scene._animate(4.25)
	await _capture()
	scene._process(5.41)
	scene._process(0.5)
	check(scene._last_frame == 12 and not player.freeze and enemy.can_process(), "24fps after startup")
	check(scene.seat.basis.is_equal_approx(scene.home) and scene.camera.basis.is_equal_approx(scene.camera_home), "view restored")
	scene._process(4.0)
	check(scene._last_frame == 12, "loop remains synchronized")
	scene.get_node("HUD").hide()
	enemy.position.z = -150.0 # 原近距拦截工况
	command.inject_actions({"shield": 1.0})
	for i in 33:
		await physics_frame
	await _capture()
	check(shield.field.visible and shield.holding, "field visible")
	var origin: Vector3 = shield.shape.global_position
	shield.receive_hit(10, origin + Vector3(0.2, 0.3, 0))
	check(shield.material.get_shader_parameter("impact").is_equal_approx(Vector2(0.2,-0.3)), "local ripple centre")
	await _capture()
	for i in 66:
		await physics_frame
	check(launcher.get_child_count() == 2, "two launched threats")
	if launcher.get_child_count() == 2:
		# 单独验证导弹，避免截图时推进的额外物理步让步枪也命中。
		enemy.set_physics_process(false)
		var missile = launcher.get_child(0)
		check(not missile.can_lock() and missile.is_in_group("hud_target") and not missile._smoke.local_coords, "world-space trail on radar-only heat source")
		await _capture()
		missile.receive_hit(10)
		check(missile.spent and not missile.is_in_group("hud_target") and missile.collision_layer == 0, "interception removes collision and radar")
	for i in 75:
		await physics_frame
	check(shield.durability == 80 and player.hp == 100, "other guided missile strikes shield")
	check(fx._hit_left == 0, "no camera hit for blocked projectile")
	shield.receive_hit(80)
	check(not shield.holding and shield._broken and shield.field.visible, "depleted shield shatters")
	await _capture()
	player.receive_hit(10)
	check(fx._hit_left > 0.0 and player.hp == 90, "damage starts feedback")
	await _capture()
	check(alerts.interval(900, false) == 1.0 and alerts.interval(0, false) == 0.2, "warning cadence limits")
	for d in [0, 200, 500, 780]:
		check(alerts.interval(d,true) > alerts.interval(d,false) and alerts.interval(d,false) < alerts.interval(d+10,false), "nearer is faster")
	for i in 145:
		await physics_frame
	check(not shield.field.visible and launcher.get_child_count() == 0, "fragments and smoke clear")
	print("SORTIE failures=", failures)
	quit(failures)
