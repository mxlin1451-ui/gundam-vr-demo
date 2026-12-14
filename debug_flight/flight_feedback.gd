extends Node
## 只读飞控状态。位移都相对初始位置计算，避免回弹累积漂移。
const FlightBody = preload("res://debug_flight/flight_body.gd")

@export var body: FlightBody
@export var camera: XRCamera3D
@export var cockpit_art: Node3D
@export var dust: GPUParticles3D
@export var vignette: MeshInstance3D

@export_group("Acceleration")
@export_range(0.0, 20.0, 0.5) var fov_gain_deg := 6.0
@export_range(0.0, 0.08, 0.001) var kick_m := 0.028
## XR 保留头部追踪，通过座舱美术层的小幅反向视差模拟惯性。设为 0 可关闭。
@export_range(0.0, 0.01, 0.001) var xr_parallax_m := 0.004
@export_group("Space Dust")
@export var dust_enabled := true
@export_group("Comfort Vignette")
@export var vignette_enabled := true
@export_range(65.0, 75.0, 1.0) var clear_fov_deg := 70.0
@export_range(0.05, 1.5) var turn_start := 0.35
@export_range(0.5, 4.0) var turn_full := 2.0

var _base_fov: float
var _eye: Vector3
var _art_home: Vector3
var _kick := Vector3.ZERO
var _kick_velocity := Vector3.ZERO
var _drive := 0.0
var _shade := 0.0
var _dust_offset := Vector3.ZERO
@onready var _dust_material := dust.process_material as ShaderMaterial
@onready var _mask_material := vignette.material_override as ShaderMaterial


func _ready() -> void:
	_base_fov = camera.fov
	_eye = camera.position
	_art_home = cockpit_art.position


func _process(delta: float) -> void:
	var local_velocity := body.global_basis.transposed() * body.linear_velocity
	var thrust := body.applied_thrust_local / maxf(body.mass * body.a_max, 0.001)
	# 普通满推占 60%，保留余量给闪避。被限速或未成功触发的爆冲不会凭空产生反馈。
	var ratio := thrust.length()
	var intensity := minf(ratio, 1.0) * 0.6 + clampf((ratio - 1.0) / 3.0, 0.0, 1.0) * 0.4
	_drive = lerpf(_drive, intensity, 1.0 - exp(-delta / (0.055 if intensity > _drive else 0.18)))
	_update_kick(-thrust.normalized() * intensity, delta)
	_apply_view(get_viewport().use_xr)
	_update_dust(local_velocity, delta)
	_update_vignette(body.angular_velocity.length(), delta)


func _apply_view(xr: bool) -> void:
	if xr:
		cockpit_art.position = _art_home - _kick * xr_parallax_m
	else:
		cockpit_art.position = _art_home
		camera.fov = minf(179.0, _base_fov + fov_gain_deg * _drive)
		camera.position = _eye + _kick * kick_m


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
	_dust_offset = (_dust_offset - velocity * delta).posmod(72.0)
	_dust_material.set_shader_parameter("offset_m", _dust_offset)
	_dust_material.set_shader_parameter("streak", -velocity * (0.0015 + 0.002 * _drive))
	_dust_material.set_shader_parameter("brightness", smoothstep(0.5, 12.0, speed))


func _update_vignette(rate: float, delta: float) -> void:
	var target := smoothstep(turn_start, maxf(turn_start + 0.01, turn_full), rate)
	var tau := 0.08 if target > _shade else 0.22
	_shade = lerpf(_shade, target, 1.0 - exp(-delta / tau)) if vignette_enabled else 0.0
	vignette.visible = _shade > 0.001
	if vignette.visible:
		_mask_material.set_shader_parameter("strength", _shade)
		_mask_material.set_shader_parameter("clear_radius", tan(deg_to_rad(clear_fov_deg * 0.5)))
