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
	var contact: Dictionary = saber._contact(point - Vector3.FORWARD * 0.01, point)
	check(contact.get("collider") == hand, "sweep hits animated hand")
	saber._resolve_hit(hand, point, Vector3.FORWARD, Vector3.RIGHT)
	saber._resolve_hit(hand, point, Vector3.FORWARD, Vector3.RIGHT)
	check(enemy.hp == 96 and not hand.detached and hand.skin_mesh.visible, "terminal part once per swing")
	check(is_equal_approx(saber._pulse_left, 0.1) and is_equal_approx(saber._spark_left, 0.03), "feedback timers")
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
