extends SceneTree

const Enemy = preload("res://cockpit/enemy_unit.gd")
const Hud = preload("res://cockpit/hud_sphere.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene = load("res://debug_flight/combat_demo.tscn").instantiate()
	root.add_child(scene)
	var body = scene.get_node("MechaPlayer")
	body.freeze = true
	var commands = body.flight_input
	var enemy: Enemy = scene.get_node("EnemyMS")
	var shield = body.get_node("ShieldCollider")
	var map = load("res://openxr_action_map.tres")
	var bound := false
	for profile in map.interaction_profiles:
		for binding in profile.bindings:
			if binding.action.resource_name == "heave":
				bound = binding.binding_path == "/user/hand/right/input/menu/click"
	check(bound, "right menu")
	for level in ["easy", "normal", "hard"]:
		enemy.difficulty = load("res://config/enemy_%s.tres" % level)
		check(enemy.difficulty.speed > 0, "load difficulty")
	var half: Vector2 = commands.aim_settings.window_half
	check(half.x > 0 and half.y > 0, "window mesh bounds")
	check(commands.aim_settings.turn_input(Hud.dir_from_screen(half * 0.99)).is_zero_approx(), "inside")
	check(commands.aim_settings.turn_input(Hud.dir_from_screen(half * 1.1)).x > 0, "outside")
	await physics_frame
	await physics_frame
	check(enemy.state == Enemy.State.APPROACH, "approach")
	enemy.position.z = -50
	await physics_frame
	check(enemy.state == Enemy.State.RIFLE, "rifle")
	enemy.hide()
	check(enemy.state == Enemy.State.IDLE, "interrupt")
	enemy.position = Vector3(2, 0, -15)
	enemy.show()
	commands.controls_enabled = true
	commands.inject_actions({&"shield": 1.0, &"heave": 1.0, &"saber_stance": 1.0, &"fire_primary": 1.0})
	commands.sample_input(0.016)
	check(commands.translation_local.y == 1 and commands.melee_assist and commands.fire_primary == 0, "combo suppresses rifle")
	body.tracker.subject = enemy
	body.tracker.in_melee = true
	body._assist()
	check(commands.translation_local.z < 0 and commands.target_angular_velocity.y < 0, "assist turns and advances")
	for i in 4:
		await physics_frame
	check(enemy.state == Enemy.State.SABER and shield.holding and shield.arms.holding_shield, "saber and guard")
	for i in 48:
		await physics_frame
	var arm: Dictionary = shield.arms.arms[0]
	var skeleton: Skeleton3D = shield.arms.skeleton
	var elbow := skeleton.transform * skeleton.get_bone_global_pose(arm.fore).origin
	var wrist := skeleton.transform * skeleton.get_bone_global_pose(arm.hand).origin
	check((wrist - elbow).normalized().x > 0.8 and wrist.y < 0.0, "guard forearm horizontal below cockpit")
	check(enemy.state == Enemy.State.RECOVER and shield.durability == 80 and body.hp == 100, "saber blocked once")
	commands.inject_actions({})
	commands.sample_input(0.016)
	enemy.position = Vector3(0, 0, -50)
	for i in 140:
		await physics_frame
	check(not shield.holding and shield.collision_layer == 0 and body.hp == 90, "unguarded rifle hit")
	shield.set_guard(true)
	shield.receive_hit(80)
	check(not shield.holding and shield.durability == 0, "shield exhausted")
	print("COMBAT failures=", failures, " window_half=", half)
	quit(failures)
