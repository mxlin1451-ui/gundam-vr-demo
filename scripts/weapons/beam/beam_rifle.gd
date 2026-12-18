extends Node3D
## 松开扳机发射。长照射固定在枪口，整次共用一次后座和枪声。

const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
const BeamBolt = preload("res://scripts/weapons/beam/beam_bolt.gd")
const HudSphere = preload("res://scripts/cockpit/hud_sphere.gd")
const Heat = preload("res://scripts/cockpit/heat_source.gd")
const SWEEP_DAMAGE := 80
const SWEEP_RANGE := 800.0

@export var flight_input: FlightInput
@export var sight: HudSphere
@export var own_body: CollisionObject3D
@export var arm_controller: ArmController
@export_range(0.0, 1.0) var trigger_threshold: float = 0.5
@export_range(0.05, 2.0) var fire_interval: float = 0.6
@export_range(0.1, 3.0) var charge_seconds := 0.8
@export var short_sound: AudioStream = preload("res://Audio/BeamFire/Short.wav")
@export var long_sound: AudioStream = preload("res://Audio/BeamFire/Long.wav")
@export_range(1, 8) var pool_size: int = 2
@export_range(10.0, 5000.0) var aim_distance: float = 1000.0

@export_range(0.25, 0.35) var explosion_duration := 0.3
@export_range(0.1, 25.0) var explosion_diameter := 6.0
var _explosions: Array[MeshInstance3D] = []
var _explosion_age := PackedFloat32Array()
var _last_hit_frame := -1
var _next_explosion := 0

signal shot_fired(origin: Vector3, direction: Vector3)

var _bolts: Array[BeamBolt] = []
var _sweep: BeamBolt
var _exclude: Array[RID] = []
var _cooldown: float = 0.0
var _held := false
var _charge := 0.0
var _sound := AudioStreamPlayer.new()
var _glow := MeshInstance3D.new()


func _ready() -> void:
	# 手臂在优先级 100 完成 IK 和后座，随后将直束根部贴到可见枪口。
	process_priority = 110
	_sound.volume_db = -5.0
	add_child(_sound)
	_glow.mesh = Combat.spark_mesh(Vector2.ONE)
	var mat := _glow.mesh.material as StandardMaterial3D
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Combat.PLAYER_FX * 2.0
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow.hide()
	add_child(_glow)
	if arm_controller != null:
		arm_controller.rifle_sight = sight
		arm_controller.align_barrel()
	if own_body != null:
		_exclude.append(own_body.get_rid())
	var disc := Combat.spark_mesh(Vector2.ONE)
	var material := disc.material as StandardMaterial3D
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = false
	var texture := material.albedo_texture as GradientTexture2D
	texture.width = 128
	texture.height = 128
	texture.gradient.offsets = PackedFloat32Array([0, 0.28, 0.68, 0.85, 1])
	texture.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Combat.ENEMY_FX, Combat.ENEMY_FX, Color(Combat.ENEMY_FX, 0)])
	for i in pool_size:
		var fx := MeshInstance3D.new()
		fx.top_level = true
		fx.mesh = disc
		fx.material_override = material.duplicate()
		fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.hide()
		add_child(fx)
		_explosions.append(fx)
		_explosion_age.append(0.0)
		var bolt := BeamBolt.new()
		bolt.heat_hit.connect(_show_explosion)
		if sight != null and sight.tracker != null:
			bolt.lifetime = sight.tracker.ranged_range / bolt.speed + 1.0 / Engine.physics_ticks_per_second
		add_child(bolt)
		_bolts.append(bolt)


func _show_explosion(point: Vector3) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _last_hit_frame:
		return
	_last_hit_frame = frame
	var fx := _explosions[_next_explosion]
	_explosion_age[_next_explosion] = 0.0
	_next_explosion = (_next_explosion + 1) % _explosions.size()
	fx.global_position = point
	fx.scale = Vector3.ONE * explosion_diameter * 0.1
	fx.material_override.albedo_color = Color.WHITE
	fx.reset_physics_interpolation()
	fx.show()


func _process(delta: float) -> void:
	if _sweep != null and _sweep.active:
		_sweep.attach_to_muzzle(arm_controller.get_muzzle_position())
	for i in _explosions.size():
		var fx := _explosions[i]
		if not fx.visible:
			continue
		_explosion_age[i] += delta
		var t := _explosion_age[i] / explosion_duration
		fx.scale = Vector3.ONE * explosion_diameter * lerpf(0.1, 1.0, minf(t / 0.4, 1.0))
		fx.material_override.albedo_color = Color(Color.WHITE, clampf((1.0 - t) / 0.6, 0.0, 1.0))
		fx.visible = t < 1.0


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	var can_shoot := _can_fire() and (flight_input == null or (not flight_input.input_interrupted
		and (not flight_input.xr_active or flight_input.right_hand_pose_valid)))
	if _sweep != null:
		if not can_shoot or not _sweep.active:
			_sweep.stop_sweep()
			_sweep = null
			if is_instance_valid(sight):
				sight.end_sweep()
		else:
			arm_controller.align_barrel()
			var origin := arm_controller.get_muzzle_position()
			_sweep.aim_sweep(origin, _shot_direction(origin))
	if not can_shoot or flight_input == null:
		_held = false
		_charge = 0.0
		_glow.hide()
		return
	if flight_input.fire_primary >= trigger_threshold:
		_held = true
		_charge = minf(_charge + delta, charge_seconds)
		_glow.global_position = arm_controller.shot_origin()
		_glow.scale = Vector3.ONE * (0.95 if _charge >= charge_seconds else 0.55 * _charge / charge_seconds)
		_glow.visible = _charge > 0.1
	elif _held:
		_held = false
		_glow.hide()
		try_fire(_charge >= charge_seconds)
		_charge = 0.0


func _can_fire() -> bool:
	if arm_controller == null or sight == null or arm_controller.right_saber or arm_controller.is_weapon_switching():
		return false
	if own_body != null and "hp" in own_body and own_body.hp <= 0:
		return false
	return flight_input == null or (flight_input.controls_enabled and flight_input.saber_stance < 0.5)


## 只有准星射线实际穿过敌弹才取它的深度。会聚点始终留在射线上，不吸附弹心。
func _shot_direction(origin: Vector3) -> Vector3:
	var eye := sight.global_position
	var point := sight.get_aim_point(aim_distance)
	var query := PhysicsRayQueryParameters3D.create(eye, point, Heat.MISSILE_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var axis := (point - eye).normalized()
		var depth := axis.dot(hit.collider.global_position - eye)
		if depth > axis.dot(origin - eye):
			point = eye + axis * depth
	return (point - origin).normalized()


func try_fire(charged := false) -> bool:
	if not _can_fire() or _cooldown > 0.0 or _sweep != null: return false
	var bolt := _free_bolt()
	if bolt == null: return false
	if charged:
		_sweep = bolt
		sight.begin_sweep()
	var origin := arm_controller.shot_origin()
	if charged:
		origin = arm_controller.get_muzzle_position()
	var direction := _shot_direction(origin)
	# 池中上一次可能是长照射，短射恢复原始长度。
	bolt.length = 50.0
	bolt.width = 3.8 if charged else 1.5
	bolt.damage = SWEEP_DAMAGE if charged else Combat.DAMAGE[Combat.Mode.RIFLE]
	bolt.fire(origin, direction, _exclude, SWEEP_RANGE if charged else 0.0)
	_sound.stream = long_sound if charged else short_sound
	if AudioServer.get_driver_name() != "Dummy":
		_sound.play()
	_cooldown = fire_interval
	arm_controller.trigger_recoil(false, arm_controller.global_basis.inverse() * direction)
	shot_fired.emit(origin, direction)
	return true


func _free_bolt() -> BeamBolt:
	for bolt in _bolts:
		if not bolt.active:
			return bolt
	return null
