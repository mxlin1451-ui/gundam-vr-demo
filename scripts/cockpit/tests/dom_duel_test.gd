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
	change_scene_to_file("res://Tscn/flight/debug_flight.tscn")
	await scene_changed
	var player = current_scene.get_node("MechaPlayer")
	var enemy = current_scene.get_node("EnemyMS")
	var commands = player.flight_input
	var rifle = player.get_node("BeamRifle")
	var shield = player.get_node("ShieldCollider")
	var impact = player.get_node("SeatYaw/CockpitInterior/ImpactFX")
	impact.graze_rate = 0.0
	var spawn: Vector3 = player.position
	var enemy_spawn: Vector3 = enemy.position
	commands.inject_actions({})
	await _frames(5)
	check(enemy.target == player and enemy.position.z > enemy_spawn.z, "Dom approaches player")
	check(enemy.has_node("EnemyTrail") and not player.has_node("EnemyTrail") and enemy._trail_mesh.get_surface_count() == 1, "enemy flight leaves a ribbon")
	check(enemy.skeleton.get_bone_count() == 23, "Dom rig")
	for clip in ["IDLE", "APPROACH", "RIFLE", "SABER", "RECOVER_Rifle", "RECOVER_Saber"]:
		check(enemy.animation.has_animation(clip), "missing clip " + clip)
	check(rifle.sight == player.get_node("SeatYaw/CockpitInterior/HUD_Sphere"), "rifle sight")
	check(rifle._bolts[0]._flash.process_material.color == Color(0.09, 1, 0.23), "green player FX")
	check(enemy._bolt._flash.process_material.color == Color(1, 0.035, 0.38), "rose Dom FX")

	commands.inject_actions({"fire_primary": 1.0})
	await _frames(6)
	commands.inject_actions({})
	await _frames(38)
	check(enemy.hp == 90 and player.hp == 100, "opening shot reaches approaching Dom once")
	await _frames(86)
	var alerts = player.get_node("ThreatAudio")
	check(enemy.state == enemy.State.RIFLE and alerts._wait > 0.5 and alerts._cells == 0 and player.hp == 100 and player.get_node("FlightFeedback")._hit_left == 0, "attack warning precedes damage")
	await _frames(54)
	check(player.hp == 90 and enemy.hp == 90, "Dom rifle hits once")
	check(impact.position.distance_to(impact.hud.position) > 1.99 and absf(impact.basis.y.dot(impact.position - impact.hud.position)) < 0.0001, "hostile hit emits on tangent plane")
	check(enemy._trail_mesh.get_surface_count() == 0, "trail expires at rest")
	check(enemy.animation.current_animation == "RECOVER_Rifle", "rifle recovery")

	enemy.position = Vector3(0, 0, -19)
	player.tracker.in_melee = true
	player.tracker.subject = enemy
	player.tracker.state = player.tracker.State.LOCKED
	commands.inject_actions({"saber_stance": 1.0, "fire_primary": 1.0})
	await _frames(15)
	check(enemy.hp == 90 and player.assault_advancing and player.applied_thrust_local.z < 0, "assault supplies thrust without automatic damage")
	commands.inject_actions({"saber_stance": 1.0})
	await _frames(24)
	check(not player.assault_active and player.applied_brake_force.z > 0 and player.position.z <= -7, "blade range ends thrust and restores SAS")
	await _frames(66)
	check(enemy.hp == 90, "no simulated wrist swing")
	check(enemy.skeleton.get_node("Blade").visible and not enemy.skeleton.get_node("Rifle").visible, "Dom switches weapon")
	commands.inject_actions({})
	await _frames(55)
	check(player.hp == 70 and enemy.animation.current_animation == "RECOVER_Saber", "Dom melee hit and recovery")

	enemy.receive_hit(90)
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
	impact.enabled = false
	var previous: Vector3 = impact.position
	impact.trigger()
	check(not impact.visible and impact.position == previous, "independent impact toggle")
	impact.enabled = true
	commands.inject_actions({"shield": 1.0})
	await _frames(3)
	var exclude: Array[RID] = [enemy.get_rid()]
	enemy._bolt.fire(player.global_position + Vector3.FORWARD * 10.0, Vector3.BACK, exclude)
	await _frames(6)
	check(shield.durability == 90 and impact.position != previous and player.hp == 100, "shield intercept triggers impact")
	print("DOM DUEL failures=", failures)
	quit(failures)
