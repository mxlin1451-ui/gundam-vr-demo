extends SceneTree

var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	change_scene_to_file("res://debug_flight/debug_flight.tscn")
	await scene_changed
	var player = current_scene.get_node("MechaPlayer")
	var enemy = current_scene.get_node("EnemyMS")
	var commands = player.flight_input
	var rifle = player.get_node("BeamRifle")
	var shield = player.get_node("ShieldCollider")
	var spawn: Vector3 = player.position
	var enemy_spawn: Vector3 = enemy.position
	commands.inject_actions({})
	await _frames(5)
	check(enemy.target == player and enemy.position.z > enemy_spawn.z, "Dom approaches player")
	check(enemy.skeleton.get_bone_count() == 23, "Dom rig")
	for clip in ["IDLE", "APPROACH", "RIFLE", "SABER", "RECOVER_Rifle", "RECOVER_Saber"]:
		check(enemy.animation.has_animation(clip), "missing clip " + clip)
	check(rifle.sight == player.get_node("CockpitInterior/HUD_Sphere"), "rifle sight")
	check(rifle._bolts[0]._flash.process_material.color == Color(0.09, 1, 0.23), "green player FX")
	check(enemy._bolt._flash.process_material.color == Color(1, 0.035, 0.38), "rose Dom FX")

	commands.inject_actions({"fire_primary": 1.0})
	await _frames(6)
	commands.inject_actions({})
	await _frames(38)
	check(enemy.hp == 90 and player.hp == 100, "opening shot reaches approaching Dom once")
	await _frames(140)
	check(player.hp == 90 and enemy.hp == 90, "Dom rifle hits once")
	check(enemy.animation.current_animation == "RECOVER_Rifle", "rifle recovery")

	enemy.position = Vector3(0, 0, -19)
	commands.inject_actions({"saber_stance": 1.0, "fire_primary": 1.0})
	await _frames(15)
	check(enemy.hp == 90, "no assist damage at a distance")
	await _frames(90)
	check(enemy.hp == 70, "held assist hits once")
	check(player.position.z - enemy.position.z > 7.0 and player.position.z < -10.0, "assist brakes before Dom")
	check(enemy.skeleton.get_node("Blade").visible and not enemy.skeleton.get_node("Rifle").visible, "Dom switches weapon")
	commands.inject_actions({})
	await _frames(55)
	check(player.hp == 70 and enemy.animation.current_animation == "RECOVER_Saber", "Dom melee hit and recovery")

	enemy.receive_hit(70)
	await _frames(10)
	check(enemy.hp == 0 and not enemy.visible and enemy.collision_layer == 0, "defeated Dom is inactive")
	check(not enemy.is_in_group("hud_target") and player.tracker.subject == null, "lost HUD contact")
	await _frames(55)
	check(enemy.hp == 100 and enemy.is_in_group("hud_target") and enemy.position.distance_to(enemy_spawn) < 4.0, "Dom respawns")
	shield.durability = 20
	player.receive_hit(70)
	await _frames(10)
	check(player.hp == 0 and not rifle.try_fire(), "player cannot fire during respawn")
	check(enemy.animation.current_animation == "IDLE", "Dom waits for player")
	await _frames(55)
	check(player.hp == 100 and shield.durability == 100, "player HP and shield restored")
	check(player.position.is_equal_approx(spawn) and player.linear_velocity.is_zero_approx(), "player returns to spawn at rest")
	print("DOM DUEL failures=", failures)
	quit(failures)
