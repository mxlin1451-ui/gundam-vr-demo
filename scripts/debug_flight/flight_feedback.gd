extends Node
## 只读飞控状态。位移都相对初始位置计算，避免回弹累积漂移。
const FlightBody = preload("res://scripts/debug_flight/flight_body.gd")

@export var body: FlightBody
@export var camera: XRCamera3D
@export var cockpit_art: Node3D
@export var dust: GPUParticles3D
@export var vignette: MeshInstance3D

@export_group("Acceleration")
@export_range(0.0, 30.0, 0.1) var fov_limit_deg := 12.0
@export_range(0.0, 20.0, 0.1) var move_gain_deg := 3.6
@export_range(0.001, 2.0, 0.001) var move_rise := 0.10
@export_range(0.001, 2.0, 0.001) var move_fall := 0.35
@export_range(0.0, 20.0, 0.1) var cruise_gain_deg := 6.0
@export_range(0.001, 2.0, 0.001) var cruise_rise := 0.35
@export_range(0.001, 2.0, 0.001) var cruise_fall := 0.6
@export_range(0.0, 20.0, 0.1) var dodge_gain_deg := 8.0
@export_range(0.001, 2.0, 0.001) var dodge_rise := 0.03
@export_range(0.001, 2.0, 0.001) var dodge_fall := 0.25
@export_range(0.0, 0.08, 0.001) var kick_m := 0.028
## XR 保留头部追踪，通过座舱美术层的小幅反向视差模拟惯性。设为 0 可关闭。
@export_range(0.0, 0.01, 0.001) var xr_parallax_m := 0.004
@export_range(0.0, 0.04, 0.001) var burst_vibration_m := 0.014
@export_range(0.0, 0.015, 0.001) var cruise_vibration_m := 0.004
var _g_offset := Vector3.ZERO
var _amplitude := 0.0
var _phase := 0.0
@export_group("Space Dust")
@export var dust_enabled := true
@export_range(1.0, 5.0, 0.01) var dodge_flow_scale := 1.8
@export_range(1.0, 5.0, 0.01) var dodge_streak_scale := 2.0
@export_range(0.0, 1.0, 0.01) var dodge_brightness := 0.3
@export_range(0.001, 2.0, 0.001) var dust_release := 0.3
@export_group("Comfort Vignette")
@export var vignette_enabled := true
@export_range(65.0, 75.0, 1.0) var clear_fov_deg := 70.0
@export_range(0.05, 1.5) var turn_start := 0.35
@export_range(0.5, 4.0) var turn_full := 2.0

@export_group("Damage")
@export_range(0.0, 0.08) var shake_m := 0.036
var _hit_left := 0.0
var _shake := Vector3.ZERO
var _base_fov: float
var _eye: Vector3
var _art_home: Vector3
var _kick := Vector3.ZERO
var _kick_velocity := Vector3.ZERO
var _drive := 0.0
var _move_fov := Vector2.ZERO
var _cruise_fov := Vector2.ZERO
var _dodge_fov := Vector2.ZERO
var _dust_burst := 0.0
var _dust_peak := 0.0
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
	var cruising := body.flight_input.cruising
	var dodging := body.dodge_remaining > 0.0
	var burst := clampf(ratio / maxf(body.k_burst, 0.001), 0.0, 1.0) if dodging else 0.0
	_update_curves(minf(ratio, 1.0) if not cruising and not dodging else 0.0, cruising, burst, delta)
	_update_kick(-thrust.normalized() * intensity, delta)
	_update_vibration(delta, burst, cruising, ratio, local_velocity.length())
	_apply_view(get_viewport().use_xr)
	_update_dust(local_velocity, delta)
	_update_vignette(body.angular_velocity.length(), delta)


## 两级同时间常数的一阶滞后，按常值输入精确积分，避免帧率改变拖尾。
static func _lag(state: Vector2, target: float, rise: float, fall: float, delta: float) -> Vector2:
	var t := delta / maxf(0.001, rise if target >= state.x else fall)
	var first := state.x - target
	return Vector2.ONE * target + Vector2(first, state.y - target + first * t) * exp(-t)


func _update_curves(move: float, cruising: bool, burst: float, delta: float) -> void:
	_move_fov = _lag(_move_fov, move * move_gain_deg, move_rise, move_fall, delta)
	_cruise_fov = _lag(_cruise_fov, float(cruising) * cruise_gain_deg, cruise_rise, cruise_fall, delta)
	_dodge_fov = _lag(_dodge_fov, dodge_gain_deg if burst > 0.0 else 0.0, dodge_rise, dodge_fall, delta)
	if burst > 0.0:
		_dust_peak = burst
		_dust_burst = burst
	else:
		_dust_burst = move_toward(_dust_burst, 0.0, _dust_peak * delta / maxf(dust_release, 0.001))


func _update_vibration(delta: float, burst: float, cruising: bool, thrust: float, speed: float) -> void:
	# 加速阶段由推力驱动，匀速巡航只保留低幅振动。冲刺停止后短暂衰减。
	var load_g := burst_vibration_m * burst
	if cruising:
		var drive := maxf(minf(thrust, 1.0), 0.45 * clampf(speed / body.v_burst, 0.0, 1.0))
		load_g = maxf(load_g, cruise_vibration_m * drive)
	var tau := 0.022 if load_g > _amplitude else 0.115
	_amplitude = lerpf(_amplitude, load_g, 1.0 - exp(-delta / tau))
	_phase = fposmod(_phase + delta * TAU, TAU)
	_g_offset = Vector3(
		0.57 * sin(_phase * 13.0) + 0.33 * sin(_phase * 23.0),
		0.72 * sin(_phase * 17.0) + 0.28 * cos(_phase * 11.0),
		0.36 * cos(_phase * 19.0)) * _amplitude


func _apply_view(xr: bool) -> void:
	if xr:
		cockpit_art.position = _art_home - _kick * xr_parallax_m - (_shake * shake_m + _g_offset) * 0.14
	else:
		cockpit_art.position = _art_home
		var gain := _move_fov.y + _cruise_fov.y + _dodge_fov.y
		camera.fov = minf(179.0, _base_fov + clampf(gain, 0.0, fov_limit_deg))
		camera.position = _eye + _kick * kick_m + _shake * shake_m + _g_offset


func _update_kick(target: Vector3, delta: float) -> void:
	# 欠阻尼弹簧的解析解。推力起落时震动一次，匀推不持续抖动。
	const DECAY := 18.0
	const FREQUENCY := 36.0
	var error := _kick - target
	var b := (_kick_velocity + DECAY * error) / FREQUENCY
	var c := cos(FREQUENCY * delta)
	var s := sin(FREQUENCY * delta)
	var falloff := exp(-DECAY * delta)
	var offset := (error * c + b * s) * falloff
	_kick_velocity = (b * c - error * s) * (FREQUENCY * falloff) - DECAY * offset
	_kick = target + offset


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
	var flow := lerpf(1.0, dodge_flow_scale, _dust_burst)
	var stretch := lerpf(1.0, dodge_streak_scale, _dust_burst)
	_dust_offset = (_dust_offset - velocity * delta * flow).posmod(72.0)
	_dust_material.set_shader_parameter("offset_m", _dust_offset)
	_dust_material.set_shader_parameter("streak", -velocity * (0.0015 + 0.002 * _drive) * stretch)
	_dust_material.set_shader_parameter("streak_scale", stretch)
	_dust_material.set_shader_parameter("brightness", smoothstep(0.5, 12.0, speed) + dodge_brightness * _dust_burst)


func _update_vignette(rate: float, delta: float) -> void:
	var target := smoothstep(turn_start, maxf(turn_start + 0.01, turn_full), rate)
	var tau := 0.08 if target > _shade else 0.22
	_shade = lerpf(_shade, target, 1.0 - exp(-delta / tau)) if vignette_enabled else 0.0
	vignette.visible = _shade > 0.001 or _hit_left > 0.0
	if vignette.visible:
		_mask_material.set_shader_parameter("strength", _shade)
		_mask_material.set_shader_parameter("damage", _hit_left / 0.42)
		_mask_material.set_shader_parameter("clear_radius", tan(deg_to_rad(clear_fov_deg * 0.5)))
