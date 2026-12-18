extends Node3D

const MotionStates = preload("res://scripts/debug_flight/motion_states.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
const Part = preload("res://scripts/cockpit/enemy_part.gd")
const SPARK_INTERVAL := 0.03
const SPARK_LIFE := 0.3
const SPARK_POOL := 12
const RUB_INTERVAL := 0.14
const MIN_SWING_SPEED := 2.0
const MIN_SWING_ARC := 0.3

# Mount coordinates in the imported GLB, whose blade mesh origin is away from the emitter.
const EMITTER := Vector3(0.0, 16.31281, 0.11518)
const TIP := Vector3(0.0, 99.92578, 0.11518)
const TRAIL_LIFETIME := 0.12
const MAX_SAMPLES := 9

@export var arm_controller: ArmController
@export var motion_states: MotionStates
const hilt_length := 0.34

@onready var _mount: Node3D = $ModelMount
@onready var _model: Node3D = $ModelMount/Model
@onready var _blade_pivot: Node3D = $ModelMount/Model/BladePivot
@onready var _hitbox: Area3D = $ModelMount/Hitbox
@onready var _collision: CollisionShape3D = $ModelMount/Hitbox/CollisionShape3D
var _sparks: GPUParticles3D
var _ignite_stream: GPUParticles3D
var _trail: MeshInstance3D
var _trail_mesh := ImmediateMesh.new()
var _trail_material := StandardMaterial3D.new()
var _inner_samples := PackedVector3Array()
var _tip_samples := PackedVector3Array()
var _sample_times := PackedFloat32Array()
var _clock := 0.0
var _ignition := 0.0
var _active := false
var _holstered_rifle: MeshInstance3D
var _hand_offset := Transform3D.IDENTITY
var _swing_arc := 0.0
var _hits := {}
var _cut_torso := false
var _pulse_left := 0.0
var _pulse_strength := 0.0
var _touching := false
var _spark_left := 0.0
var _bursts: Array[GPUParticles3D] = []
var _burst_index := 0
var _capsule := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _has_previous := false
var _last_root := Vector3.ZERO
var _last_tip := Vector3.ZERO


func _ready() -> void:
	process_priority = 110
	_blade_pivot.get_node("Blade").set_instance_shader_parameter("tint", Combat.PLAYER_FX)
	_hitbox.collision_mask = Combat.ENEMY_LAYER
	_query.collision_mask = Combat.ENEMY_LAYER
	_query.collide_with_areas = true
	_query.collide_with_bodies = false
	_query.shape = _capsule
	_capsule.radius = (_collision.shape as CapsuleShape3D).radius * _collision.global_basis.x.length()
	_capsule.height = _model.to_global(EMITTER).distance_to(_model.to_global(TIP))
	# The saved sword placement is authored against the rig's initial hand pose.
	# Capture before XR input changes the hand, including the sword's authored scale.
	if arm_controller != null and not arm_controller.arms.is_empty():
		var hand_pose := arm_controller.global_transform * arm_controller.get_hand_pose(false)
		_hand_offset = hand_pose.affine_inverse() * global_transform
	_create_sparks()
	_create_ignite_stream()
	_trail = MeshInstance3D.new()
	_trail.mesh = _trail_mesh
	_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_trail_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_trail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_material.vertex_color_use_as_albedo = true
	add_child(_trail)
	hide()
	_mount.hide()
	_mount.process_mode = Node.PROCESS_MODE_DISABLED
	_set_active(motion_states == null or motion_states.get_state(MotionStates.RIGHT_ARM) == MotionStates.SABER)


func _process(delta: float) -> void:
	_set_active(motion_states == null or motion_states.get_state(MotionStates.RIGHT_ARM) == MotionStates.SABER)
	if not _active:
		return
	if arm_controller != null and not arm_controller.arms.is_empty():
		var rifle := arm_controller.rifle_mesh
		if is_instance_valid(rifle) and rifle.visible:
			rifle.hide()
			_holstered_rifle = rifle
		global_transform = arm_controller.global_transform * arm_controller.get_hand_pose(false) * _hand_offset
	_ignition = move_toward(_ignition, 1.0, delta / ArmController.WEAPON_SWITCH_SECONDS)
	_ignite_stream.emitting = _ignition < 1.0
	_blade_pivot.scale.y = maxf(0.001, ease(_ignition, 0.5))
	if _ignition >= 1.0:
		_update_trail(delta)


func _physics_process(delta: float) -> void:
	if motion_states == null or motion_states.flight_input == null:
		return
	var input := motion_states.flight_input
	var body := get_parent() as Node3D
	_pulse_left = maxf(0.0, _pulse_left - delta)
	if not _active or _ignition < 1.0 or not input.controls_enabled or body.hp <= 0 \
			or (input.xr_active and not input.right_hand_pose_valid):
		_reset_motion()
		_touching = false
		_has_previous = false
		return
	var emitter := _model.to_global(EMITTER)
	var tip := _model.to_global(TIP)
	var speed := input.right_hand_local_velocity.length() if input.right_hand_pose_valid else 0.0
	var hit := _contact(emitter, tip)
	var motion := Vector3.ZERO
	if not hit.is_empty() and _has_previous:
		var fraction := clampf((hit.point - emitter).dot(tip - emitter) / (tip - emitter).length_squared(), 0.0, 1.0)
		motion = (emitter - _last_root).lerp(tip - _last_tip, fraction)
	_last_root = emitter
	_last_tip = tip
	_has_previous = true
	# 接触反馈始终使用几何交点，只有伤害和切割要求手柄完成挥击。
	if speed < MIN_SWING_SPEED:
		_reset_motion()
	else:
		_swing_arc += speed * delta
	if hit.is_empty():
		_touching = false
		return
	var part := instance_from_id(hit.collider_id) as Part
	if part == null or part.detached or part.unit.hp <= 0 or not part.unit.is_visible_in_tree():
		_touching = false
		return
	var strike := _swing_arc >= MIN_SWING_ARC and _resolve_hit(part, hit.point, tip - emitter, motion)
	# 有效挥砍即使落在两次摩擦喷溅之间，也要在切开装甲时立即爆发。
	_spark_left = _spark_left - delta if _touching and not strike else 0.0
	if _spark_left <= 0.0:
		_spark_left = SPARK_INTERVAL + fmod(_spark_left, SPARK_INTERVAL)
		_scatter(hit.point, hit.normal, motion, strike)
	if strike:
		_pulse(1.0, 0.12)
	elif not _touching:
		_pulse(0.65, 0.08)
	else:
		_pulse(0.25, 0.04)
	_touching = true


func _resolve_hit(part: Part, point: Vector3, blade: Vector3, motion: Vector3) -> bool:
	var id := part.get_instance_id()
	if _hits.has(id):
		return false
	_hits[id] = true
	var normal := blade.cross(motion).normalized()
	if _cut_torso and part.weight == 1.0:
		normal = Vector3.ZERO
	var detached: bool = part.unit.receive_hit(Combat.DAMAGE[Combat.Mode.SABER], part, part.weight, point, normal)
	if detached and part.weight == 1.0:
		_cut_torso = true
	return true


func _pulse(strength: float, duration: float) -> void:
	if _pulse_left > 0.0 and strength <= _pulse_strength:
		return
	_pulse_strength = strength
	_pulse_left = RUB_INTERVAL if strength == 0.25 else duration
	var input := motion_states.flight_input
	if input.xr_active and input.right_hand_pose_valid and is_instance_valid(input.right_controller) and input.right_controller.get_is_active():
		input.right_controller.trigger_haptic_pulse("haptic", 0.0, strength, duration, 0.0)


func _reset_motion() -> void:
	_swing_arc = 0.0
	_hits.clear()
	_cut_torso = false


func _contact(root: Vector3, tip: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var axis := root.direction_to(tip)
	_query.motion = Vector3.ZERO
	_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, axis)), (root + tip) * 0.5)
	var hit := space.get_rest_info(_query)
	if not hit.is_empty() or not _has_previous:
		return hit
	# cast_motion 只平移形状。按剑尖走过的弧长分段，绕剑根插值，补足转腕时刃中扫过的区域。
	var from_axis := _last_root.direction_to(_last_tip)
	var angle := from_axis.angle_to(axis)
	var steps := clampi(ceili(angle * _capsule.height / _capsule.radius), 1, 48)
	var start := (_last_root + _last_tip) * 0.5
	for i in steps:
		var t := float(i + 1) / steps
		var end := _last_root.lerp(root, t) + from_axis.slerp(axis, t) * (_capsule.height * 0.5)
		var mid := from_axis.slerp(axis, (i + 0.5) / steps).normalized()
		_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, mid)), start)
		_query.motion = end - start
		if not _query.motion.is_zero_approx():
			var fractions := space.cast_motion(_query)
			if fractions.size() == 2 and fractions[0] < 1.0:
				# 在首次穿入处取装甲表面的点与外法线，避免把火花放在剑轴上。
				_query.transform.origin = start.lerp(end, fractions[1]) + _query.motion.normalized() * 0.001
				_query.motion = Vector3.ZERO
				hit = space.get_rest_info(_query)
				if not hit.is_empty():
					return hit
		if steps > 1:
			_query.motion = Vector3.ZERO
			_query.transform.origin = start.lerp(end, 0.5)
			hit = space.get_rest_info(_query)
			if not hit.is_empty():
				return hit
		start = end
	return {}


func _scatter(point: Vector3, normal: Vector3, motion: Vector3, strike: bool) -> void:
	# 首次摩擦时按需建池。每个发射器独立留在世界空间，后续触点不拖走上一批火花。
	if _burst_index == _bursts.size():
		var burst: GPUParticles3D
		if _bursts.is_empty():
			burst = Combat.weapon_burst(Color.WHITE)
			burst.lifetime = SPARK_LIFE
			burst.amount = 48
			burst.fixed_fps = 60
			burst.visibility_aabb = AABB(Vector3.ONE * -8.0, Vector3.ONE * 16.0)
			var particles := burst.process_material as ParticleProcessMaterial
			particles.direction = Vector3.FORWARD
			particles.spread = 48.0
			particles.initial_velocity_min = 8.0
			particles.initial_velocity_max = 24.0
			var fade := GradientTexture1D.new()
			fade.gradient = Gradient.new()
			fade.gradient.offsets = PackedFloat32Array([0, 0.24, 0.64, 1])
			fade.gradient.colors = PackedColorArray([Color(4, 3, 1.8), Color(3, 1.3, 0.2), Color(2, 0.38, 0.02), Color(1, 0.1, 0, 0)])
			particles.color_ramp = fade
			burst.draw_pass_1.size = Vector2(0.14, 0.48)
		else:
			burst = _bursts[0].duplicate() as GPUParticles3D
		get_parent().add_child(burst)
		_bursts.append(burst)
	var sparks := _bursts[_burst_index]
	sparks.amount_ratio = 1.0 if strike else 0.75
	_burst_index = (_burst_index + 1) % SPARK_POOL
	var outward := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	var direction := (outward + motion.slide(outward).normalized() * 0.7).normalized()
	sparks.global_transform = Transform3D(Basis(Quaternion(Vector3.FORWARD, direction)), point + outward * 0.035)
	sparks.reset_physics_interpolation()
	sparks.restart()


func _set_active(enabled: bool) -> void:
	if enabled == _active:
		return
	_active = enabled
	visible = enabled
	_mount.visible = enabled
	_mount.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
	_hitbox.set_deferred("monitoring", enabled)
	_collision.set_deferred("disabled", not enabled)
	_sparks.emitting = enabled
	if enabled:
		_ignition = 0.0
		_blade_pivot.scale.y = 0.001
		_sparks.restart()
		_ignite_stream.restart()
	else:
		_ignite_stream.emitting = false
		_restore_rifle()
		_inner_samples.clear()
		_tip_samples.clear()
		_sample_times.clear()
		_trail_mesh.clear_surfaces()


func _exit_tree() -> void:
	_restore_rifle()


func _restore_rifle() -> void:
	if is_instance_valid(_holstered_rifle):
		_holstered_rifle.show()
	_holstered_rifle = null


## 点亮时沿刃身从剑柄向剑尖发射粒子：初速度使粒子恰好在点亮结束时抵达剑尖。
func _create_ignite_stream() -> void:
	_ignite_stream = GPUParticles3D.new()
	_ignite_stream.position = _model.transform * EMITTER
	_ignite_stream.emitting = false
	_ignite_stream.amount = 48
	_ignite_stream.lifetime = ArmController.WEAPON_SWITCH_SECONDS
	_ignite_stream.fixed_fps = 30
	_ignite_stream.local_coords = true
	_ignite_stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var blade := _model.transform.basis * (TIP - EMITTER)
	var process := ParticleProcessMaterial.new()
	process.direction = blade.normalized()
	process.spread = 2.0
	process.gravity = Vector3.ZERO
	process.initial_velocity_min = blade.length() / ArmController.WEAPON_SWITCH_SECONDS
	process.initial_velocity_max = process.initial_velocity_min
	process.scale_min = 0.5
	process.scale_max = 1.0
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(Combat.PLAYER_FX.lightened(0.4), 0.9), Color(Combat.PLAYER_FX, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	_ignite_stream.process_material = process
	_ignite_stream.draw_pass_1 = _sparks.draw_pass_1
	_mount.add_child(_ignite_stream)


func _create_sparks() -> void:
	_sparks = GPUParticles3D.new()
	_sparks.position = _model.transform * EMITTER
	_sparks.emitting = false
	_sparks.amount = 10
	_sparks.lifetime = 0.23
	_sparks.fixed_fps = 30
	_sparks.local_coords = true
	var unit := hilt_length / 0.34
	_sparks.visibility_aabb = AABB(Vector3(-0.25, -0.1, -0.25) * unit, Vector3(0.5, 0.65, 0.5) * unit)
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 43.0
	process.gravity = Vector3.ZERO
	process.initial_velocity_min = 0.35 * unit
	process.initial_velocity_max = 1.8 * unit
	process.scale_min = 0.45
	process.scale_max = 1.0
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(Combat.PLAYER_FX.lightened(0.25), 0.9), Color(Combat.PLAYER_FX, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	_sparks.process_material = process
	_sparks.draw_pass_1 = Combat.spark_mesh(Vector2(0.018, 0.025) * unit)
	_mount.add_child(_sparks)


func _update_trail(delta: float) -> void:
	# In the carrier's local space, the ribbon follows the mech without turning flight into a slash.
	_clock += delta
	if _sample_times.is_empty():
		_clock = 0.0
	var model_pose := transform * _mount.transform * _model.transform
	var tip := model_pose * TIP
	var inner := model_pose * EMITTER.lerp(TIP, 0.4)
	var moved := _tip_samples.is_empty() or tip.distance_to(_tip_samples[-1]) >= hilt_length * 0.10
	while not _sample_times.is_empty() and (
		_clock - _sample_times[0] >= TRAIL_LIFETIME or (moved and _sample_times.size() >= MAX_SAMPLES)
	):
		_sample_times.remove_at(0)
		_inner_samples.remove_at(0)
		_tip_samples.remove_at(0)
	if moved or _sample_times.is_empty():
		_sample_times.append(_clock)
		_inner_samples.append(inner)
		_tip_samples.append(tip)

	if _trail_mesh.get_surface_count() > 0:
		_trail_mesh.clear_surfaces()
	if _sample_times.size() < 2:
		return
	_trail.transform = transform.affine_inverse()
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _trail_material)
	for i in _sample_times.size():
		var strength := 1.0 - (_clock - _sample_times[i]) / TRAIL_LIFETIME
		_trail_mesh.surface_set_color(Color(Combat.PLAYER_FX, 0.0))
		_trail_mesh.surface_add_vertex(_inner_samples[i])
		_trail_mesh.surface_set_color(Color(Combat.PLAYER_FX, 0.36 * strength * strength))
		_trail_mesh.surface_add_vertex(_tip_samples[i])
	_trail_mesh.surface_end()
