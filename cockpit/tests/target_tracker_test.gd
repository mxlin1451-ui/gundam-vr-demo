extends SceneTree

const Tracker = preload("res://cockpit/target_tracker.gd")
const Enemy = preload("res://cockpit/enemy_unit.gd")
const Heat = preload("res://cockpit/heat_source.gd")

var failures := 0
var hud
var tracker: Tracker


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _marker(source):
	for i in tracker.contacts.size():
		if tracker.contacts[i].source == source:
			return hud._markers[i]
	return null


func _tick(delta: float, aim := Vector3.FORWARD, axis := 0.0) -> void:
	hud.flight_input.controls_enabled = true
	hud.flight_input.aim_direction = aim
	hud.flight_input.target_switch.x = axis
	hud._process(delta)


func _scan() -> void:
	for i in 4:
		await physics_frame
	tracker._refresh_left = 0.0
	_tick(0.0)


func _run() -> void:
	var scene = load("res://debug_flight/debug_flight.tscn").instantiate()
	# Isolate the fixture group from the live opponent in the flight scene.
	scene.get_node("EnemyMS").hide()
	var body = scene.get_node("MechaPlayer")
	body.freeze = true
	var targets = scene.get_node("HudTestTargets")
	hud = body.get_node("CockpitInterior/HUD_Sphere")
	root.add_child(scene)
	hud.set_process(false)
	tracker = body.get_node("TargetTracker")
	await _scan()
	check(hud.tracker == tracker and hud._markers.size() == 20, "fixed pool and scene wiring")
	check(get_nodes_in_group(Heat.GROUP).is_empty(), "hidden fixtures stay out of group")
	targets.show()
	await _scan()
	var enemy = targets.get_node("TestTarget_Locked/EnemyUnit")
	var front = targets.get_node("TestTarget_Front/EnemyUnit")
	var side = targets.get_node("TestTarget_Side/EnemyUnit")
	var missile = targets.get_node("TestMissile/HeatSource")
	check(_marker(enemy) != null and _marker(missile) != null, "physics registers both heat types")
	if _marker(enemy) == null or _marker(missile) == null:
		scene.free()
		quit(1)
		return
	check(_marker(side).arrow.visible and not _marker(side).ranged.visible, "off-axis enemy arrow")
	check(_marker(missile).radar.visible and not _marker(missile).arrow.visible, "missile radar only")
	missile.global_position = Vector3(0, 0, 40)
	_tick(0.7)
	check(not _marker(missile).visible and not _marker(missile).arrow.visible, "no missile arrow even nearby")
	_tick(0.1, Vector3.RIGHT)
	check(tracker.state == Tracker.State.NONE, "aim leaving the triangle cancels tracking")
	_tick(0.99)
	check(tracker.subject == enemy and tracker.state == Tracker.State.TRACKING, "new one-second hold")
	_tick(0.01)
	check(tracker.state == Tracker.State.LOCKED and hud._primary.visible
		and not hud._double_v.visible and not hud._primary.subject_mark.visible, "clip already contains double V")
	for i in 31:
		await process_frame
	check(hud._primary.subject_mark.is_visible_in_tree(), "clip hands off to persistent double V")
	for i in 14:
		await process_frame
	_tick(0.0, Vector3.LEFT)
	check(tracker.subject == enemy and hud._double_v.visible and _marker(enemy).ranged.visible, "lock persists after animation")
	var old_position: Vector3 = enemy.global_position
	enemy.global_position = Vector3(160, 0, -120)
	_tick(0.0)
	check(_marker(enemy).arrow.visible and _marker(enemy).ranged.visible and hud._double_v.visible,
		"front subject beyond deadzone retains marker with arrow")
	enemy.global_position = Vector3(0, 0, 160)
	_tick(0.0)
	check(_marker(enemy).arrow.visible and not _marker(enemy).ranged.visible and not hud._double_v.visible,
		"rear subject only shows arrow")
	enemy.global_position = old_position
	_tick(0.0, Vector3.LEFT, 1.0)
	check(tracker.subject == front and tracker.state == Tracker.State.TRACKING, "manual target switch")
	_tick(0.0, Vector3.LEFT)
	_tick(1.0, hud.to_local(front.global_position).normalized())
	check(tracker.state == Tracker.State.LOCKED, "manual target requires aim")
	front.global_position = Vector3(0, 0, -100)
	_tick(0.0)
	check(tracker.in_melee and tracker.state == Tracker.State.LOCKED, "100 m preserves completed lock")
	for i in 36:
		await process_frame
	check(hud._primary.melee.visible and hud._primary.melee.is_locked, "handoff to completed icon")
	front.global_position = Vector3(0, 0, -800)
	_tick(0.0)
	check(not tracker.in_melee and tracker.state == Tracker.State.LOCKED, "800 m still locked")
	for i in 10:
		await process_frame
	var halfway: int = hud._primary.transition.frame
	check(halfway > 0 and halfway < 9, "reverse transition advances from melee endpoint")
	front.global_position.z = -100
	_tick(0.0)
	check(hud._primary.transition.frame == halfway and hud._primary.transition.speed_scale > 0,
		"boundary reversal continues from current frame")
	for i in 15:
		await process_frame
	_tick(0.0)
	check(hud._primary.melee.visible and hud._primary.melee.is_locked, "reversal keeps completion")
	front.global_position.z = -101
	_tick(0.0)
	for i in 36:
		await process_frame
	_tick(0.0, Vector3.LEFT)
	check(hud._double_v.visible and _marker(front).ranged.visible and tracker.state == Tracker.State.LOCKED,
		"returning to ranged restores double V")
	front.global_position = Vector3(0, 0, -801)
	_tick(0.0, Vector3.RIGHT)
	check(tracker.subject == null and _marker(front).radar.visible, "above 800 m unlocks")
	front.global_position = Vector3(0, 0, -1000)
	_tick(0.0, Vector3.RIGHT)
	check(_marker(front).radar.visible, "1000 m radar inclusive")
	front.global_position.z = -1001
	_tick(1.0)
	check(_marker(front) == null and tracker.subject == enemy, "range exit, acquire new enemy")
	front.global_position = Vector3(5, 0, -70)
	await _scan()
	check(tracker.subject == front and tracker.state == Tracker.State.TRACKING, "nearby enemy preempts remote lock")
	_tick(0.4)
	check(tracker.elapsed == 0.0, "range animation does not count towards hold")
	for i in 36:
		await process_frame
	_tick(0.99)
	check(tracker.state == Tracker.State.TRACKING and not hud._primary.melee.is_locked,
		"melee before 1 s: elapsed=%f state=%d icon=%s" % [tracker.elapsed, tracker.state, hud._primary.melee.is_locked])
	_tick(0.01)
	check(tracker.state == Tracker.State.LOCKED and hud._primary.melee.is_locked, "melee completes after one second")
	front.get_parent().hide()
	_tick(0.0, Vector3.RIGHT)
	check(tracker.subject == null and not front.is_in_group(Heat.GROUP), "hidden enemy released immediately")
	targets.hide()
	var samples := Node3D.new()
	scene.add_child(samples)
	for i in 20:
		var source = Enemy.new() if i < 9 else Heat.new()
		source.position = Vector3((i - 10) * 3, 0, -60 if i == 0 else -300)
		samples.add_child(source)
	await _scan()
	var counts := [0, 0, 0]
	for entry in tracker.contacts:
		if entry.source != null:
			counts[entry.band] += 1
	check(counts == [11, 8, 1], "one shared pool, counts %s" % [counts])
	tracker.subject.free()
	_tick(0.0, Vector3.RIGHT)
	check(tracker.subject == null and not hud._double_v.visible, "deleted subject leaves no stale lock")
	samples.free()
	for i in 20:
		var missile_only = Heat.new()
		missile_only.position = Vector3((i - 10) * 2, 0, -90)
		scene.add_child(missile_only)
	await _scan()
	var plain_count := 0
	for marker in hud._markers:
		if marker.radar.is_visible_in_tree() and not marker.arrow.visible and not marker.label.visible:
			plain_count += 1
	check(plain_count == 20 and tracker.subject == null, "all 20 slots can show plain radar icons")
	scene.free()
	print("TARGET_TRACKER failures=", failures)
	quit(0 if failures == 0 else 1)
