extends SceneTree

const Part = preload("res://scripts/cockpit/enemy_part.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	var scene := load("res://Tscn/flight/debug_flight.tscn").instantiate() as Node3D
	root.add_child(scene)
	var enemy = scene.get_node("EnemyMS")
	var saber = scene.get_node("MechaPlayer/BeamSaber")
	enemy.target = null
	enemy.set_physics_process(false)
	saber.set_physics_process(false)
	await physics_frame
	await physics_frame
	check(enemy.parts.size() == 16 and not enemy.has_node("Hull"), "16 independent armour sections")
	for part: Part in enemy.parts.values():
		check(part.attachment.bone_idx >= 0 and part.shape.shape is ConvexPolygonShape3D, "bone convex " + part.skin_mesh.name)
		check(part.collision_layer == Combat.ENEMY_LAYER, "hit layer " + part.skin_mesh.name)
	var hand: Part = enemy.parts["Hand_R"]
	var fore: Part = enemy.parts["LowerArm_R"]
	var torso: Part = enemy.parts["Torso"]
	var point := hand.shape.to_global(hand.skin_mesh.get_aabb().get_center())
	var contact: Dictionary = saber._contact(point - Vector3.RIGHT * 2.78, point + Vector3.RIGHT * 2.78)
	check(contact.get("collider_id") == hand.get_instance_id(), "whole blade hits animated hand")
	await _check_contact(scene, saber, enemy)
	saber._resolve_hit(hand, point, Vector3.FORWARD, Vector3.RIGHT)
	saber._resolve_hit(hand, point, Vector3.FORWARD, Vector3.RIGHT)
	check(enemy.hp == 96 and not hand.detached and hand.skin_mesh.visible, "terminal part once per swing")
	saber._reset_motion()
	saber._resolve_hit(hand, point, Vector3.FORWARD, Vector3.RIGHT)
	check(enemy.hp == 92, "new swing can hit the same endpoint")
	var joint_velocity := Vector3(2, 3, 4)
	fore.velocity = joint_velocity
	var axis := fore.attachment.global_position.direction_to(fore.shape.to_global(fore.skin_mesh.get_aabb().get_center()))
	var collider_pose := fore.shape.global_transform
	saber._resolve_hit(fore, point, Vector3.FORWARD, Vector3.RIGHT)
	check(enemy.hp == 82 and fore.detached and hand.detached and not enemy.parts["UpperArm_R"].detached, "only distal branch removed")
	check(not fore.skin_mesh.visible and not hand.skin_mesh.visible and fore.collision_layer == 0 and hand.collision_layer == 0, "visuals and hits disabled together")
	var chunk := scene.get_child(-1) as RigidBody3D
	check(chunk.linear_velocity.distance_to(joint_velocity.slide(axis)) < 0.001, "joint tangent")
	var copied := false
	for node in chunk.get_children():
		if node is CollisionShape3D and node.shape == fore.shape.shape:
			copied = node.global_transform.is_equal_approx(collider_pose)
		if node is MeshInstance3D:
			check(node.skin == null and node.mesh.surface_get_arrays(0)[Mesh.ARRAY_BONES] == null, "frozen mesh")
	check(copied, "collider transferred in world pose")
	var cut_point: Vector3 = enemy.global_position + Vector3.UP * 3.0
	var count := scene.get_child_count()
	saber._resolve_hit(torso, cut_point, Vector3.FORWARD, Vector3.LEFT)
	check(enemy.hp == 62 and torso.detached and saber._cut_torso and scene.get_child_count() == count + 2, "single torso plane creates two pieces")
	for side in 2:
		var piece := scene.get_child(count + side) as RigidBody3D
		var visual := piece.get_child(0) as MeshInstance3D
		var mesh := visual.mesh
		var cap := mesh.get_surface_count() - 1
		check(mesh.surface_get_material(cap).resource_name == "CutCap" and mesh.surface_get_array_len(cap) >= 3, "triangulated cap")
		var worst := 0.0
		for surface in mesh.get_surface_count():
			for vertex in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				var dy := visual.to_global(vertex).y - cut_point.y
				worst = maxf(worst, absf(dy) if surface == cap else dy * (side * 2 - 1))
		check(worst < 0.0002, "world-space half-plane error %s" % worst)
	check(not enemy.parts["HeadArmor"].detached and not enemy.parts["LowerLeg_L"].detached, "torso cut preserves other parts")
	var other := load("res://Tscn/cockpit/enemy_ms.tscn").instantiate() as Node3D
	scene.add_child(other)
	saber._resolve_hit(other.parts["Torso"], Vector3.UP * 3, Vector3.FORWARD, Vector3.LEFT)
	check(other.hp == 80 and not other.parts["Torso"].detached, "at most one torso cut across targets")
	saber._resolve_hit(other.parts["Foot_L"], Vector3.ZERO, Vector3.FORWARD, Vector3.LEFT)
	check(other.hp == 76 and not other.parts["Foot_L"].detached, "foot cannot separate")
	enemy.receive_hit(62)
	enemy._physics_process(1.1)
	check(hand.velocity == Vector3.ZERO and fore.velocity == Vector3.ZERO, "respawn discards joint velocity")
	check(enemy.hp == 100 and hand.skin_mesh.visible and torso.collision_layer == Combat.ENEMY_LAYER and enemy.skeleton.get_node("Rifle").visible, "respawn restores armour and weapon")
	scene.free()
	print("SABER_PARTS failures=", failures)
	quit(failures)


func _check_contact(scene: Node3D, saber, enemy) -> void:
	# 在剑身中央布置一个已知半径的小部件，剑尖和剑根都在外面。
	saber.set_process(false)
	saber._set_active(true)
	saber._ignition = 1.0
	var emitter: Vector3 = saber._model.to_global(saber.EMITTER)
	var tip: Vector3 = saber._model.to_global(saber.TIP)
	var axis := emitter.direction_to(tip)
	var cross_dir := axis.cross(Vector3.FORWARD).normalized()
	var part := Part.new()
	part.unit = enemy
	part.weight = 0.2
	part.collision_layer = Combat.ENEMY_LAYER
	part.collision_mask = 0
	part.shape.shape = SphereShape3D.new()
	part.shape.shape.radius = 0.18
	part.add_child(part.shape)
	scene.add_child(part)
	part.global_position = emitter.lerp(tip, 0.5) + cross_dir * 0.25
	saber.set_physics_process(true)
	for i in 3:
		await physics_frame
	saber.set_physics_process(false)
	check(enemy.hp == 100 and saber._touching and saber._pulse_strength == 0.65, "light contact pulses without damage")
	check(saber._bursts.size() >= 1, "first contact emits sparks")
	if not saber._bursts.is_empty():
		var burst: GPUParticles3D = saber._bursts[0]
		check(absf(burst.global_position.distance_to(part.global_position) - 0.215) < 0.01, "sparks at armour surface")
		check(-burst.global_basis.z.dot(cross_dir) < -0.9 and burst.amount * burst.amount_ratio == 36, "hot sparks travel outwards")
	for i in 14:
		saber._physics_process(0.01)
	check(saber._pulse_strength == 0.25 and saber._bursts.size() >= 5 and enemy.hp == 100, "friction repeats with no damage")
	var commands = saber.motion_states.flight_input
	commands.right_hand_pose_valid = true
	commands.right_hand_local_velocity = Vector3.RIGHT * 2.5
	for i in 5:
		saber._physics_process(0.02)
	check(enemy.hp == 100, "swing below arc threshold")
	var strike_index: int = saber._burst_index
	saber._spark_left = 0.028
	saber._physics_process(0.02)
	check(saber._burst_index != strike_index and saber._bursts[strike_index].amount_ratio == 1.0, "strike immediately emits a full burst")
	for i in 2:
		saber._physics_process(0.02)
	check(enemy.hp == 96 and saber._pulse_strength == 1.0, "strong strike overrides friction and deals damage once")
	commands.right_hand_pose_valid = false
	commands.right_hand_local_velocity = Vector3.ZERO
	enemy.hp = 100
	var center := part.global_position
	var length := emitter.distance_to(tip)
	saber._has_previous = false
	for offset in [0.0, length]:
		var from: Vector3 = center - Vector3.RIGHT * offset
		var end_contact: Dictionary = saber._contact(from, from + Vector3.RIGHT * length)
		check(end_contact.get("collider_id") == part.get_instance_id(), "contact at blade end %s" % offset)
	saber._has_previous = true
	saber._last_root = center - Vector3.RIGHT * length * 0.5 + Vector3.UP * 2.0
	saber._last_tip = saber._last_root + Vector3.RIGHT * length
	var pass_through: Dictionary = saber._contact(saber._last_root + Vector3.DOWN * 4, saber._last_tip + Vector3.DOWN * 4)
	check(pass_through.get("collider_id") == part.get_instance_id(), "fast crossing with both end poses clear")
	var pivot := center - Vector3.RIGHT * length * 0.73
	saber._last_root = pivot
	saber._last_tip = pivot + Vector3.RIGHT.rotated(Vector3.UP, -0.6) * length
	var turn: Dictionary = saber._contact(pivot, pivot + Vector3.RIGHT.rotated(Vector3.UP, 0.6) * length)
	check(turn.get("collider_id") == part.get_instance_id(), "wrist rotation catches mid-blade crossing")
	commands.xr_active = true
	saber._physics_process(0.02)
	check(not saber._has_previous and not saber._touching, "tracking loss clears sweep and contact")
	commands.xr_active = false
	part.free()
	for i in 12:
		saber._physics_process(0.02)
	check(not saber._touching and saber._pulse_left <= 0.0, "leaving armour stops haptics")
	if DisplayServer.get_name() != "headless":
		await _check_sparks(scene, saber._bursts[strike_index])


func _check_sparks(scene: Node3D, burst: GPUParticles3D) -> void:
	# 隔离发射器，验证真正绘制了由白变橙的粒子，而非仅创建了节点。
	scene.get_node("HUD").hide()
	var camera := Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	camera.cull_mask = 1 << 19
	burst.layers = camera.cull_mask
	scene.add_child(camera)
	camera.make_current()
	camera.global_position = burst.global_position + Vector3.BACK * 8.0
	camera.reset_physics_interpolation()
	burst.restart()
	var elapsed := 0.0
	while elapsed < 0.13:
		await RenderingServer.frame_post_draw
		elapsed += burst.get_process_delta_time()
	var image := root.get_texture().get_image()
	var orange := 0
	for y in range(0, image.get_height(), 2):
		for x in range(0, image.get_width(), 2):
			var c := image.get_pixel(x, y)
			if c.r > 0.45 and c.r > c.g and c.g > c.b + 0.1:
				orange += 1
	print("SABER_SPARKS orange samples=", orange)
	check(orange > 8, "visible orange impact sparks")
	camera.free()
