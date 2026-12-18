extends SceneTree

const Enemy = preload("res://scripts/cockpit/enemy_unit.gd")
const Hud = preload("res://scripts/cockpit/hud_sphere.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene = load("res://Tscn/flight/combat_demo.tscn").instantiate()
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
				bound = binding.binding_path == "/user/hand/left/input/menu/click"
	check(bound, "left menu")
	for level in ["easy", "normal", "hard"]:
		enemy.difficulty = load("res://resource/config/enemy_%s.tres" % level)
		check(enemy.difficulty.speed > 0, "load difficulty")
	var half: Vector2 = commands.aim_settings.window_half
	check(half.x > 0 and half.y > 0, "window mesh bounds")
	check(commands.aim_settings.turn_input(Hud.dir_from_screen(half * 0.99), commands.omega_max).is_zero_approx(), "inside")
	check(commands.aim_settings.turn_input(Hud.dir_from_screen(half * 1.1), commands.omega_max).x > 0, "outside")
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
	check(commands.translation_local.y == 1 and commands.assault_requested and commands.fire_primary == 0, "combo suppresses rifle")
	body.tracker.subject = enemy
	body.tracker.in_melee = true
	body.tracker.state = body.tracker.State.LOCKED
	body._update_assault(0.016, body.global_transform)
	check(body.assault_active and not body.assault_advancing and commands.target_angular_velocity.y < 0, "assault turns before thrust")
	commands.sample_input(0.016)
	check(not commands.assault_requested, "held trigger is not another edge")
	var saved_position: Vector3 = enemy.global_position
	enemy.position.x += 5.0
	body._update_assault(0.016, body.global_transform)
	check(body.assault_point == saved_position, "assault does not chase")
	enemy.global_position = saved_position
	var aligned := Transform3D(Basis.looking_at(saved_position), Vector3.ZERO)
	body._update_assault(0.016, aligned)
	check(body.assault_advancing and commands.translation_local == Vector3.FORWARD, "aligned thrust along body")
	for cause in ["range", "timeout", "grip", "disabled", "death"]:
		commands.assault_requested = true
		body._update_assault(0.01, aligned)
		commands.assault_requested = false
		check(body.assault_active, "active before " + cause)
		match cause:
			"range": enemy.position = Vector3.FORWARD * 12.0
			"grip": commands.saber_stance = 0.0
			"disabled": commands.controls_enabled = false
			"death": body.hp = 0
		body._update_assault(3.0 if cause == "timeout" else 0.01, aligned)
		check(not body.assault_active, "stop on " + cause)
		enemy.global_position = saved_position
		body.hp = 100
		commands.controls_enabled = true
		commands.saber_stance = 1.0
	for i in 4:
		await physics_frame
	check(enemy.state == Enemy.State.SABER and shield.holding and shield.arms.holding_shield, "saber and guard")
	for i in 48:
		await physics_frame
	var arm: Dictionary = shield.arms.arms[0]
	var skeleton: Skeleton3D = shield.arms.skeleton
	var shield_pose := skeleton.transform * skeleton.get_bone_global_pose(skeleton.find_bone("elbowL_shield"))
	check(shield_pose.basis.z.normalized().dot(Vector3.FORWARD) > 0.999 and shield_pose.basis.x.normalized().dot(Vector3.RIGHT) > 0.999, "outer face forward and long edge horizontal")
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
