extends "res://scripts/cockpit/heat_source.gd"
## 仅敌方导弹注册雷达热源。烟留在世界坐标，弹头销毁后再消散。
const Combat = preload("res://scripts/weapons/combat.gd")
const SPEED := 96.0
const INTERCEPT_RADIUS := 0.825
const SMOKE_LIFE := 1.65
var player_fired := false
var target: Node3D
var aim_part: CollisionShape3D
var aim_local := Vector3.ZERO
var direction := Vector3.FORWARD
var previous_position: Vector3
var age := 0.0
var spent := false
var _motor := Node3D.new()
var _smoke := GPUParticles3D.new()
var _blast: GPUParticles3D
var _flare := MeshInstance3D.new()


func _ready() -> void:
	previous_position = global_position
	if player_fired:
		collision_layer = 0
		collision_mask = 0
		monitoring = false
	else:
		super()
		(get_child(0) as CollisionShape3D).shape.radius = INTERCEPT_RADIUS
		# 先让光束对当前步的相对轨迹做迎击，再执行敌弹自身的命中。
		process_physics_priority = 1
	add_child(_motor)
	var hull := MeshInstance3D.new()
	var shell := CapsuleMesh.new()
	shell.radius = 0.19
	shell.height = 1.9
	hull.mesh = shell
	hull.rotation.x = PI / 2.0
	_motor.add_child(hull)
	var flame := MeshInstance3D.new()
	var jet := CylinderMesh.new()
	jet.top_radius = 0.02
	jet.bottom_radius = 0.24
	jet.height = 2.8
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = Color(3.0, 1.2, 0.21)
	jet.material = hot
	flame.mesh = jet
	flame.rotation.x = PI / 2.0
	flame.position.z = 2.1
	_motor.add_child(flame)
	_flare.mesh = Combat.spark_mesh(Vector2(3.8, 3.8))
	var glow := _flare.mesh.material as StandardMaterial3D
	glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.albedo_color = Color(2.8, 0.75, 0.12)
	_flare.position.z = 1.0
	_motor.add_child(_flare)
	var motion := ParticleProcessMaterial.new()
	motion.gravity = Vector3.ZERO
	motion.spread = 180
	motion.initial_velocity_max = 0.72
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.offsets = PackedFloat32Array([0, 0.045, 0.18, 1])
	fade.gradient.colors = PackedColorArray([Color(1,0.46,0.12,0.9), Color(0.96,0.96,1,0.63), Color(0.69,0.73,0.83,0.31), Color(0.5,0.57,0.69,0)])
	motion.color_ramp = fade
	var expand := CurveTexture.new()
	expand.curve = Curve.new()
	expand.curve.add_point(Vector2(0.0, 0.18))
	expand.curve.add_point(Vector2(0.25, 0.54))
	expand.curve.add_point(Vector2(1.0, 1.0))
	motion.scale_curve = expand
	_smoke.process_material = motion
	_smoke.local_coords = false
	_smoke.lifetime = SMOKE_LIFE
	_smoke.amount = 200 if player_fired else 320
	_smoke.fixed_fps = 60
	_smoke.position.z = 1.4
	_smoke.draw_pass_1 = Combat.spark_mesh(Vector2(7.5,7.5))
	_smoke.draw_pass_1.material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke.visibility_aabb = AABB(-Vector3.ONE * 170.0, Vector3.ONE * 340.0)
	add_child(_smoke)
	_blast = Combat.weapon_burst(Color(2.0, 0.61, 0.12))
	_blast.amount = 44
	_blast.lifetime = 0.36
	_blast.process_material.initial_velocity_max = 19.0
	_blast.draw_pass_1.size = Vector2(0.82, 1.7)
	add_child(_blast)
	_orient()


func _orient() -> void:
	global_basis = Basis.looking_at(direction, Vector3.RIGHT if absf(direction.y) > 0.98 else Vector3.UP)


func _steered_direction(delta: float, next_age: float) -> Vector3:
	var point := aim_part.to_global(aim_local) if is_instance_valid(aim_part) else target.global_position
	var to_target := point - global_position
	if next_age > (0.075 if player_fired else 0.16) and not to_target.is_zero_approx():
		var desired := to_target.normalized()
		var turn := direction.angle_to(desired)
		if turn > 0.0001:
			return direction.slerp(desired, minf(1.0, delta * (7.5 if player_fired else 3.45) / turn)).normalized()
	return direction


func intercept_motion(delta: float) -> Vector3:
	if not is_physics_processing() or not can_process() or not is_instance_valid(target):
		return Vector3.ZERO
	return _steered_direction(delta, age + delta) * SPEED * delta


func _physics_process(delta: float) -> void:
	previous_position = global_position
	age += delta
	if spent:
		if age > SMOKE_LIFE:
			queue_free()
		return
	if age > 6.0 or not is_instance_valid(target) or not target.is_visible_in_tree() or target.hp <= 0:
		_retire(false)
		return
	if not player_fired and not target.flight_input.controls_enabled:
		_retire(false)
		return
	direction = _steered_direction(delta, age)
	_orient()
	var end := global_position + direction * (210.0 if player_fired else SPEED) * delta
	var mask := Combat.ENEMY_LAYER if player_fired else 1 | Combat.SHIELD_LAYER
	var query := PhysicsRayQueryParameters3D.create(global_position, end, mask)
	query.collide_with_areas = true
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = end
		return
	global_position = hit.position
	if player_fired:
		hit.collider.receive_hit(10)
	elif hit.collider.collision_layer & Combat.SHIELD_LAYER:
		hit.collider.receive_hit(10, hit.position)
	elif hit.collider == target:
		target.receive_hit(10)
	_retire(true)


func receive_hit(damage: int) -> void:
	if damage > 0 and not spent:
		_retire(true)


func _retire(explode: bool) -> void:
	spent = true
	age = 0.0
	collision_layer = 0
	if is_in_group(GROUP):
		remove_from_group(GROUP)
	_motor.hide()
	_smoke.emitting = false
	if explode:
		_blast.global_position = global_position
		_blast.restart()
