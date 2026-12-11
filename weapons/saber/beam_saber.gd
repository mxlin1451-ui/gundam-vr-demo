extends Node3D

const MotionStates = preload("res://debug_flight/motion_states.gd")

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


func _ready() -> void:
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
	fade.colors = PackedColorArray([Color(0.9, 0.95, 1.0, 0.9), Color(0.2, 0.7, 1.0, 0.0)])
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
	fade.colors = PackedColorArray([Color(1.0, 0.72, 0.86, 0.9), Color(1.0, 0.1, 0.32, 0.0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	_sparks.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.025) * unit
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	var soft_edge := Gradient.new()
	soft_edge.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.0)])
	var texture := GradientTexture2D.new()
	texture.width = 16
	texture.height = 16
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.gradient = soft_edge
	material.albedo_texture = texture
	quad.material = material
	_sparks.draw_pass_1 = quad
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
		_trail_mesh.surface_set_color(Color(1.0, 0.04, 0.24, 0.0))
		_trail_mesh.surface_add_vertex(_inner_samples[i])
		_trail_mesh.surface_set_color(Color(1.0, 0.22, 0.46, 0.36 * strength * strength))
		_trail_mesh.surface_add_vertex(_tip_samples[i])
	_trail_mesh.surface_end()
