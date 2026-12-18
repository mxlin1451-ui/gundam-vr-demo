extends SceneTree

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	change_scene_to_file("res://Tscn/flight/sortie.tscn")
	await scene_changed
	var scene = current_scene
	var body = scene.player
	var salvo = body.get_node("PlayerSalvo")
	var input = body.flight_input
	var units := [scene.get_node("EnemyMS"), scene.get_node("WingLeft"), scene.get_node("WingRight")]
	scene._finish()
	check(scene.camera.current and scene.seat.basis.is_equal_approx(scene.home), "skip restores cockpit view")
	input.inject_actions({&"missile_salvo": true})
	for i in 6:
		await physics_frame
	check(salvo.cooldown == 0.0 and salvo.get_child_count() == 0, "no fire or cooldown before lock")
	input.inject_actions({})
	for i in 60:
		await physics_frame
		if body.tracker.missile_targets().size() == 3:
			break
	check(body.tracker.state != body.tracker.State.LOCKED, "first salvo precedes rifle lock")
	var targets = body.tracker.missile_targets()
	check(targets.size() == 3 and targets.front() == units[0], "three ranged locks, primary first")
	input.inject_actions({&"missile_salvo": true})
	for i in 5:
		await physics_frame
	var counts := [0, 0, 0]
	for shot in salvo.get_children():
		check(shot.player_fired and not shot.is_in_group("hud_target"), "friendly missile never appears on radar")
		counts[units.find(shot.target)] += 1
	check(counts[0] == 3 and mini(counts[1], counts[2]) == 2 and maxi(counts[1], counts[2]) == 3, "eight missiles distributed across ranged locks")
	for i in 130:
		await physics_frame
	var health := [units[0].hp, units[1].hp, units[2].hp]
	print("SALVO distribution=", counts, " remaining HP=", health)
	check(health == [70, 100 - counts[1] * 10, 100 - counts[2] * 10], "guided warheads hit moving enemy parts")
	# 保持远程测试距离，避免等待装填时因目标接近进入近战。
	for unit in units:
		unit.set_physics_process(false)
	for i in 140:
		await physics_frame
	check(salvo.cooldown == 0.0 and salvo.get_child_count() == 0, "held trigger does not fire after reload")
	units[1].hide()
	units[2].hide()
	input.inject_actions({&"saber_stance": 1.0})
	for i in 4:
		await physics_frame
	check(body.tracker.subject == null, "saber has no rifle lock")
	input.inject_actions({&"saber_stance": 1.0, &"missile_salvo": true})
	for i in 4:
		await physics_frame
	check(salvo.get_child_count() == 8, "single lock receives all eight")
	for shot in salvo.get_children():
		check(shot.target == units[0], "all missiles on remaining primary")
	print("SALVO failures=", failures)
	quit(failures)
