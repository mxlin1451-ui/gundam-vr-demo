extends Node
## 运动反馈只改变桌面视场和座舱美术层。受击震动独立于飞控。
const FlightBody = preload("res://scripts/debug_flight/flight_body.gd")

@export var body: FlightBody
@export var camera: XRCamera3D
@export var cockpit_art: Node3D
@export var dust: GPUParticles3D
@export var vignette: MeshInstance3D

@export_group("Acceleration")
@export_range(0.0, 30.0, 0.1) var fov_limit_deg := 12.0
@export_range(0.0, 20.0, 0.1) var move_gain_deg := 3.0
@export_range(0.001, 2.0, 0.001) var move_rise := 0.10
@export_range(0.001, 2.0, 0.001) var move_fall := 0.35
@export_range(0.0, 20.0, 0.1) var cruise_gain_deg := 8.0
@export_range(0.001, 2.0, 0.001) var cruise_rise := 0.35
@export_range(0.001, 2.0, 0.001) var cruise_fall := 0.6
@export_range(0.0, 20.0, 0.1) var dodge_gain_deg := 12.0
@export_range(0.001, 2.0, 0.001) var dodge_rise := 0.03
@export_range(0.001, 2.0, 0.001) var dodge_fall := 0.25
@export_range(0.0, 0.0005, 0.0001) var move_parallax_m := 0.0005
@export_range(0.0, 0.001, 0.0001) var cruise_parallax_m := 0.001
@export_range(0.0, 0.002, 0.0001) var dodge_parallax_m := 0.002

@export_group("Space Dust")
@export var dust_enabled := true
@export_range(1.0, 5.0, 0.01) var cruise_flow_scale := 1.4
@export_range(1.0, 5.0, 0.01) var cruise_streak_scale := 1.5
@export_range(1.0, 5.0, 0.01) var dodge_flow_scale := 1.8
@export_range(1.0, 5.0, 0.01) var dodge_streak_scale := 2.0
@export_range(0.0, 1.0, 0.01) var dodge_brightness := 0.3
@export_range(0.001, 2.0, 0.001) var dust_release := 0.3
@export_group("Comfort Vignette")
@export var vignette_enabled := true
@export_range(65.0, 75.0, 1.0) var clear_fov_deg := 70.0
@export_range(0.05, 1.5) var turn_start := 0.35
@export_range(0.5, 4.0) var turn_full := 2.0
@export_range(0.0, 1.0, 0.01) var cruise_shade := 0.3
@export_range(0.0, 1.0, 0.01) var dodge_shade := 0.65

@export_group("Damage")
@export_range(0.0, 0.08) var shake_m := 0.036
var _hit_left := 0.0
var _shake := Vector3.ZERO
var _base_fov: float
var _eye: Vector3
var _art_home: Vector3
var _parallax := Vector3.ZERO
var _cruising := false
var _dodging := false
var _drive := 0.0
var _move_fov := Vector2.ZERO
var _cruise_fov := Vector2.ZERO
var _dodge_fov := Vector2.ZERO
var _dust_burst := 0.0
var _shade := 0.0
var _dust_offset := Vector3.ZERO
@onready var _dust_material := dust.process_material as ShaderMaterial
@onready var _mask_material := vignette.material_override as ShaderMaterial


func _ready() -> void:
	body.damaged.connect(_on_damage)
	_mask_material = _mask_material.duplicate()
	vignette.material_override = _mask_material
	_base_fov = camera.fov
	_eye = camera.position
	_art_home = cockpit_art.position


func _on_damage(_amount: int) -> void:
	_hit_left = 0.42


func _process(delta: float) -> void:
	_hit_left = maxf(_hit_left - delta, 0.0)
	var t := 0.42 - _hit_left
	_shake = Vector3(sin(97.0 * t), sin(128.0 * t), cos(78.0 * t)) * pow(_hit_left / 0.42, 2.0)
	var local_velocity := body.global_basis.transposed() * body.linear_velocity
	var thrust := body.applied_thrust_local / maxf(body.mass * body.a_max, 0.001)
	# 普通满推占 60%，保留余量给闪避。被限速或未成功触发的爆冲不会凭空产生反馈。
	var ratio := thrust.length()
	var intensity := minf(ratio, 1.0) * 0.6 + clampf((ratio - 1.0) / 3.0, 0.0, 1.0) * 0.4
	_drive = lerpf(_drive, intensity, 1.0 - exp(-delta / (0.055 if intensity > _drive else 0.18)))
	# 巡航开关可在停车后保持。以实际运动和获准的推力判定高速档。
	_cruising = body.flight_input.cruising and body.cruise_strength > 0.0 and local_velocity.length_squared() > 0.25
	_dodging = body.dodge_remaining > 0.0 and not body.assault_active and ratio > 0.0
	_update_curves(minf(ratio, 1.0), delta)
	var limit := dodge_parallax_m if _dodging else (cruise_parallax_m if _cruising else move_parallax_m)
	var seat_thrust := cockpit_art.get_parent_node_3d().global_basis.transposed() * body.global_basis * thrust
	_parallax = seat_thrust.limit_length() * limit
	_apply_view(get_viewport().use_xr)
	_update_dust(local_velocity, delta)
	_update_vignette(body.angular_velocity.length(), delta)


## 两级同时间常数的一阶滞后，按常值输入精确积分，避免帧率改变拖尾。
static func _lag(state: Vector2, target: float, rise: float, fall: float, delta: float) -> Vector2:
	var t := delta / maxf(0.001, rise if target >= state.x else fall)
	var first := state.x - target
	return Vector2.ONE * target + Vector2(first, state.y - target + first * t) * exp(-t)


func _update_curves(move: float, delta: float) -> void:
	# 高速档进入时保留普通推力的视场，避免交接时先收窄再拉宽。
	_move_fov = _lag(_move_fov, move * move_gain_deg, move_rise, move_fall, delta)
	_cruise_fov = _lag(_cruise_fov, cruise_gain_deg if _cruising else 0.0, cruise_rise, cruise_fall, delta)
	_dodge_fov = _lag(_dodge_fov, dodge_gain_deg if _dodging else 0.0, dodge_rise, dodge_fall, delta)
	_dust_burst = 1.0 if _dodging else move_toward(_dust_burst, 0.0, delta / maxf(dust_release, 0.001))


func _apply_view(xr: bool) -> void:
	var damage := _shake * shake_m
	cockpit_art.position = _art_home + _parallax - (damage * 0.14 if xr else Vector3.ZERO)
	if not xr:
		var gain := maxf(_move_fov.y, maxf(_cruise_fov.y, _dodge_fov.y))
		camera.fov = minf(179.0, _base_fov + clampf(gain, 0.0, fov_limit_deg))
		if camera.position != _eye + damage:
			camera.position = _eye + damage


func _update_dust(velocity: Vector3, delta: float) -> void:
	var speed := velocity.length()
	var active := dust_enabled and speed > 0.5
	if active != dust.visible:
		dust.visible = active
		dust.emitting = active
		if active:
			dust.restart()
	if not active:
		return
	# 周期与粒子盒子边长一致，长距离飞行时保持浮点精度。
	var flow := maxf(cruise_flow_scale if _cruising else 1.0, lerpf(1.0, dodge_flow_scale, _dust_burst))
	var stretch := maxf(cruise_streak_scale if _cruising else 1.0, lerpf(1.0, dodge_streak_scale, _dust_burst))
	_dust_offset = (_dust_offset - velocity * delta * flow).posmod(72.0)
	_dust_material.set_shader_parameter("offset_m", _dust_offset)
	_dust_material.set_shader_parameter("streak", -velocity * (0.0015 + 0.002 * _drive) * stretch)
	_dust_material.set_shader_parameter("streak_scale", stretch)
	_dust_material.set_shader_parameter("brightness", smoothstep(0.5, 12.0, speed) + dodge_brightness * _dust_burst)


func _update_vignette(rate: float, delta: float) -> void:
	var turn := smoothstep(turn_start, maxf(turn_start + 0.01, turn_full), rate)
	var speed := dodge_shade if _dodging else (cruise_shade if _cruising else 0.0)
	var tau := 0.08 if turn > _shade else 0.22
	_shade = maxf(speed, lerpf(_shade, turn, 1.0 - exp(-delta / tau))) if vignette_enabled else 0.0
	vignette.visible = _shade > 0.001 or _hit_left > 0.0
	if vignette.visible:
		_mask_material.set_shader_parameter("strength", _shade)
		_mask_material.set_shader_parameter("damage", _hit_left / 0.42)
		_mask_material.set_shader_parameter("clear_radius", tan(deg_to_rad(clear_fov_deg * 0.5)))
