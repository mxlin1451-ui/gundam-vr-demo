extends SceneTree

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _frames(count: int) -> void:
	for i in count:
		await physics_frame


func _run() -> void:
	# 测试仅静音本进程的混音总线，保留真实设备上的流播放检查。
	AudioServer.set_bus_mute(0, true)
	var live := AudioServer.get_driver_name() != "Dummy"
	print("audio driver ", AudioServer.get_driver_name())
	change_scene_to_file("res://Tscn/flight/debug_flight.tscn")
	await scene_changed
	var player = current_scene.get_node("MechaPlayer")
	var enemy = current_scene.get_node("EnemyMS")
	enemy.set_physics_process(false)
	var input = player.flight_input
	var rifle = player.get_node("BeamRifle")
	var alert = player.get_node("ThreatAudio")
	var hud = rifle.sight
	alert.set_process(false)
	enemy.position.z = -900
	alert._process(0.21)
	if live:
		check(alert.approach.playing, "far tone playback")
	check(alert.approach.stream == alert.NORMAL and alert._wait == 1.0, "far tone every second")
	enemy.position.z = -400
	alert._process(1.01)
	check(alert.approach.stream == alert.CELL and alert._cells == 1, "close tone")
	var gap: float = alert._wait
	alert._process(gap)
	check(alert._cells == 2 and is_equal_approx(gap, alert._wait), "second cell")
	alert._process(gap)
	check(alert._cells == 0 and alert._wait > gap, "three cells then group gap")
	player.attack_started.emit()
	if live:
		check(alert.attack.playing and not alert.approach.playing, "attack interrupts approach")
	check(alert.attack.stream == alert.ATTACK and alert._wait > alert.attack.stream.get_length(), "attack has priority")
	enemy.hide()
	alert._process(1.0)
	check(is_inf(alert.nearest), "no contact resets cadence")
	enemy.position.z = -150
	enemy.show()
	input.inject_actions({})
	await _frames(5)
	input.inject_actions({"fire_primary": 1.0})
	await _frames(72)
	check(rifle._held and not rifle._bolts[0].active and rifle._glow.visible, "full charge waits for release")
	input.inject_actions({})
	await _frames(3)
	var shot = rifle._bolts[0]
	if live:
		check(rifle._sound.playing, "charged audio playback")
	check(shot.active and shot.damage == 20 and shot.width > 1.0 and shot.length > 50.0 and rifle._sound.stream == rifle.long_sound, "charged shot")
	await _frames(83)
	check(enemy.hp == 80, "charged impact deals double once")
	input.inject_actions({"fire_primary": 1.0})
	await _frames(5)
	input.inject_actions({})
	await _frames(2)
	if live:
		check(rifle._sound.playing, "short audio playback")
	check(shot.active and shot.damage == 10 and shot.width == 1.0 and shot.length == 50.0 and rifle._sound.stream == rifle.short_sound, "pool restores short bolt")
	await _frames(70)
	check(enemy.hp == 70, "short impact")
	input.inject_actions({"fire_primary": 1.0})
	await _frames(12)
	input.inject_actions({"saber_stance": 1.0})
	await _frames(4)
	check(not rifle._held and not shot.active, "switch cancels charge")
	hud.set_process(false)
	player.freeze = true
	var ticks = hud.get_node("SmPitchTicks")
	var layer = hud.animations[2]
	check(ticks.material_override == layer.material, "pitch frames reach visible mesh")
	hud._last_attitude = Basis.IDENTITY
	hud._pitch_deg = 0.0
	for pitch in [45, 88, 92, 123, 96]:
		player.basis = Basis(Vector3.RIGHT, deg_to_rad(pitch))
		hud._update_animations(0.016)
		check(absf(hud._pitch_deg - pitch) < 0.001, "continuous pitch through zenith")
		var index := HudAnimation.pitch_frame(pitch, layer.pitch_cycle_deg, layer.frames.size())
		check(ticks.material_override.albedo_texture == layer.frames[index], "tick frame at %d" % pitch)
	current_scene.queue_free()
	await _frames(5)
	print("CHARGE ALERT failures=", failures)
	quit(failures)
