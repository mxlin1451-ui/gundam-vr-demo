extends Node
## Unified cockpit-local commands. Pose data is available only from tracked XR devices.
const Combat = preload("res://weapons/combat.gd")
const AimSettings = preload("res://cockpit/aim_settings.gd")
@export var aim_settings: AimSettings

func _ready() -> void:
	resolve_aim_settings()


## 显式赋值优先，否则取素材配置并缓存到本字段，保证调用方拿到同一实例。
func resolve_aim_settings() -> AimSettings:
	if aim_settings == null:
		var source := GameAssets.default_assets()
		aim_settings = source.aim_settings as AimSettings if source != null else null
	return aim_settings
@export var left_controller: XRController3D
@export var right_controller: XRController3D
@export var attitude_deadzone_deg: float = 5.0
@export var attitude_max_deg: float = 40.0
@export var omega_max: float = 2.2
@export_range(0.0, 1.0) var clutch_press_threshold: float = 0.6
@export_range(0.0, 1.0) var clutch_release_threshold: float = 0.4
## 前向双击的两次按下最长间隔（秒），用于进入/退出高速巡航。
@export_range(0.1, 1.0) var cruise_double_tap_window: float = 0.35

enum DodgeInputMode { CLICK, TAP }
@export var dodge_input_mode: DodgeInputMode = DodgeInputMode.CLICK

var actions: Dictionary = {}
var dodge := Vector2.ZERO
var translation_local := Vector3.ZERO
var translation_raw_local := Vector3.ZERO
var target_angular_velocity := Vector3.ZERO
var boost: float = 0.0
var fire_primary: float = 0.0
# Calibration reads the raw trigger even while gameplay commands are suppressed.
var calibrate_confirm: bool = false
var controls_enabled: bool = true
var melee_assist := false
var saber_stance: float = 0.0
var target_switch := Vector2.ZERO
var recenter_requested: bool = false
var sas_toggle_requested: bool = false
var attitude_clutch: bool = false
var left_hand_pose := Transform3D.IDENTITY
var right_hand_pose := Transform3D.IDENTITY
var left_hand_pose_valid: bool = false
var right_hand_pose_valid: bool = false
var right_hand_local_velocity := Vector3.ZERO
var xr_active: bool = false
## 座舱局部准星方向与本帧牵引输出；HUD 和武器只读。
var aim_direction := Vector3.FORWARD
var aim_pose_valid: bool = false
var hand_turn_input := Vector2.ZERO
var _aim_reference := Transform3D.IDENTITY
var _aim_reference_valid: bool = false
var _clutch_reference := Basis.IDENTITY
var _clutch_needs_release: bool = false
var _previous_right_position := Vector3.ZERO
var _previous_right_valid: bool = false
var cruising: bool = false
var shield: float = 0.0
var _forward_latched: bool = false
var _cruise_tap_pending: bool = false
var _cruise_tap_clock: float = 0.0
var _dodge_click_pressed: bool = false
var _dodge_tap_pressed: bool = false
var _tap_elapsed: float = 0.0
var _tap_origin := Vector2.ZERO
var _tap_displacement: float = 0.0
var _sas_toggle_pressed: bool = false


func sample_input(delta: float) -> void:
	_reset_commands()
	var interface := XRServer.find_interface("OpenXR")
	xr_active = interface != null and interface.is_initialized() and get_viewport().use_xr
	if not xr_active:
		_update_clutch(false, false, Basis.IDENTITY)
		_previous_right_valid = false
		_sample_desktop(delta)
		_resolve_actions(delta)
		_gate_controls()
		return
	# Never fall back to desktop controls during an XR session, even after tracking loss.
	if interface.get_session_state() != OpenXRInterface.SESSION_STATE_FOCUSED:
		_update_clutch(false, false, Basis.IDENTITY)
		_previous_right_valid = false
		_cancel_action_sequences()
		return
	left_hand_pose_valid = _pose_valid(left_controller)
	right_hand_pose_valid = _pose_valid(right_controller)
	if left_hand_pose_valid:
		left_hand_pose = (left_controller.get_parent() as Node3D).transform * left_controller.transform
		target_switch = left_controller.get_vector2("target_switch")
		actions[&"move_horizontal"] = left_controller.get_vector2("move_horizontal")
		actions[&"attitude_clutch"] = left_controller.get_float("attitude_clutch")
		actions[&"shield"] = left_controller.get_float("shield")
		for action in [&"dodge_click", &"dodge_tap", &"sas_toggle"]:
			actions[action] = left_controller.is_button_pressed(action)
	else:
		_cancel_action_sequences()
	var grip: float = actions.get(&"attitude_clutch", 0.0)
	var threshold := clutch_release_threshold if attitude_clutch else clutch_press_threshold
	_update_clutch(left_hand_pose_valid, grip >= threshold, left_hand_pose.basis)
	if right_hand_pose_valid:
		actions[&"pitch_yaw"] = right_controller.get_vector2("pitch_yaw")
		right_hand_pose = (right_controller.get_parent() as Node3D).transform * right_controller.transform
		if _previous_right_valid and delta > 0.0:
			right_hand_local_velocity = (right_hand_pose.origin - _previous_right_position) / delta
		_previous_right_position = right_hand_pose.origin
		actions[&"heave"] = float(right_controller.is_button_pressed("heave"))
		_sample_weapon(right_controller.get_float("saber_stance"), right_controller.get_float("fire_primary"))
		recenter_requested = right_controller.is_button_pressed("recenter")
	_previous_right_valid = right_hand_pose_valid
	_resolve_actions(delta)
	_update_right_aim()
	_gate_controls()


func reset_tracking() -> void:
	clear_aim_reference()
	_reset_commands()
	_update_clutch(false, false, Basis.IDENTITY)
	_previous_right_valid = false
	_cancel_action_sequences()


func _sample_weapon(grip: float, trigger: float) -> void:
	saber_stance = clampf(grip, 0.0, 1.0)
	calibrate_confirm = trigger >= 0.5
	var mode := Combat.mode(saber_stance >= 0.5)
	melee_assist = mode == Combat.Mode.SABER and trigger >= 0.5
	fire_primary = clampf(trigger, 0.0, 1.0) if mode == Combat.Mode.RIFLE else 0.0


func _sample_desktop(_delta: float) -> void:
	pass


func _pose_valid(controller: XRController3D) -> bool:
	return is_instance_valid(controller) and controller.get_is_active() and controller.get_has_tracking_data()


func _reset_commands() -> void:
	aim_direction = Vector3.FORWARD
	aim_pose_valid = false
	hand_turn_input = Vector2.ZERO
	actions.clear()
	dodge = Vector2.ZERO
	translation_local = Vector3.ZERO
	translation_raw_local = Vector3.ZERO
	target_angular_velocity = Vector3.ZERO
	boost = 0.0
	fire_primary = 0.0
	calibrate_confirm = false
	saber_stance = 0.0
	melee_assist = false
	shield = 0.0
	target_switch = Vector2.ZERO
	recenter_requested = false
	sas_toggle_requested = false
	left_hand_pose_valid = false
	right_hand_pose_valid = false
	right_hand_local_velocity = Vector3.ZERO


func _gate_controls() -> void:
	if controls_enabled: return
	aim_direction = Vector3.FORWARD
	aim_pose_valid = false
	hand_turn_input = Vector2.ZERO
	dodge = Vector2.ZERO
	translation_local = Vector3.ZERO
	translation_raw_local = Vector3.ZERO
	target_angular_velocity = Vector3.ZERO
	fire_primary = 0.0
	saber_stance = 0.0
	melee_assist = false
	shield = 0.0
	target_switch = Vector2.ZERO
	sas_toggle_requested = false
	_update_clutch(false, false, Basis.IDENTITY)
	_cancel_action_sequences()


func _update_clutch(pose_valid: bool, pressed: bool, local_basis: Basis) -> void:
	target_angular_velocity = Vector3.ZERO
	if not pose_valid:
		attitude_clutch = false
		_clutch_needs_release = true
		return
	if not pressed:
		attitude_clutch = false
		_clutch_needs_release = false
		return
	if _clutch_needs_release:
		return
	if not attitude_clutch:
		_clutch_reference = local_basis.orthonormalized()
		attitude_clutch = true
	# q_rel = q_base^-1 * q_hand, both measured relative to the cockpit.
	var q_base := _clutch_reference.get_rotation_quaternion()
	var q_hand := local_basis.orthonormalized().get_rotation_quaternion()
	var angles := (q_base.inverse() * q_hand).get_euler()
	target_angular_velocity.z = _angular_rate(rad_to_deg(angles.z))


func _angular_rate(degrees: float) -> float:
	var maximum := maxf(attitude_max_deg, attitude_deadzone_deg + 0.001)
	var amount := clampf((absf(degrees) - attitude_deadzone_deg) / (maximum - attitude_deadzone_deg), 0.0, 1.0)
	return signf(degrees) * amount * amount * maxf(omega_max, 0.0)


func _resolve_actions(delta: float) -> void:
	var move: Vector2 = actions.get(&"move_horizontal", Vector2.ZERO)
	var pitch_yaw: Vector2 = actions.get(&"pitch_yaw", Vector2.ZERO)
	var heave: float = clampf(actions.get(&"heave", 0.0), -1.0, 1.0)
	translation_raw_local = Vector3(move.x, heave, -move.y)
	move = move.limit_length()
	pitch_yaw = pitch_yaw.limit_length()
	translation_local = Vector3(move.x, heave, -move.y).limit_length()
	target_angular_velocity.x = pitch_yaw.y * omega_max
	target_angular_velocity.y = -pitch_yaw.x * omega_max
	shield = clampf(actions.get(&"shield", 0.0), 0.0, 1.0)
	# 前向双击切换巡航：按下阈值 0.95，松开滞回至 0.8；桌面 W 通过同一 move_horizontal 前向输入判定。
	var forward := move.y >= 0.95 - 0.000001 or (_forward_latched and move.y >= 0.8 - 0.000001)
	var forward_press := forward and not _forward_latched
	_forward_latched = forward
	_cruise_tap_clock += delta
	if _cruise_tap_pending and _cruise_tap_clock > cruise_double_tap_window:
		_cruise_tap_pending = false
	if forward_press:
		if _cruise_tap_pending:
			_cruise_tap_pending = false
			cruising = not cruising
		else:
			_cruise_tap_pending = true
			_cruise_tap_clock = 0.0
	boost = maxf(1.0 if cruising else 0.0, clampf(actions.get(&"thruster_boost", 0.0), 0.0, 1.0))

	var click: bool = actions.get(&"dodge_click", false)
	var touch: bool = actions.get(&"dodge_tap", false)
	var triggered := click and not _dodge_click_pressed and dodge_input_mode == DodgeInputMode.CLICK
	if touch and not _dodge_tap_pressed:
		_tap_elapsed = 0.0
		_tap_origin = move
		_tap_displacement = 0.0
	elif _dodge_tap_pressed:
		_tap_elapsed += delta
		_tap_displacement = maxf(_tap_displacement, move.distance_to(_tap_origin))
		if not touch and dodge_input_mode == DodgeInputMode.TAP:
			triggered = _tap_elapsed <= 0.25 + 0.000001 and _tap_displacement <= 0.1 + 0.000001
	_dodge_click_pressed = click
	_dodge_tap_pressed = touch
	dodge = Vector2.ZERO
	if triggered:
		# Quantize the current stick direction; the forward sector cannot dodge.
		if absf(move.x) > absf(move.y):
			dodge = Vector2(signf(move.x), 0.0)
		elif move.y < 0.0:
			dodge = Vector2(0.0, -1.0)
	var toggle: bool = actions.get(&"sas_toggle", false)
	sas_toggle_requested = toggle and not _sas_toggle_pressed
	_sas_toggle_pressed = toggle


func cancel_cruise() -> void:
	cruising = false
	boost = 0.0


func _cancel_action_sequences() -> void:
	cancel_cruise()
	_forward_latched = false
	_cruise_tap_pending = false
	_dodge_click_pressed = false
	_dodge_tap_pressed = false
	_tap_elapsed = 0.0
	_tap_displacement = 0.0
	_sas_toggle_pressed = false


## 与手臂校准同时提交，避免任意初始握姿产生机体转向。
func set_aim_reference(reference: Transform3D) -> void:
	_aim_reference_valid = reference.origin.is_finite() and reference.basis.is_finite() and absf(reference.basis.determinant()) > 0.000001
	if _aim_reference_valid:
		_aim_reference = reference


func clear_aim_reference() -> void:
	_aim_reference_valid = false
	aim_direction = Vector3.FORWARD
	aim_pose_valid = false
	hand_turn_input = Vector2.ZERO


func _update_right_aim() -> void:
	aim_direction = Vector3.FORWARD
	aim_pose_valid = false
	hand_turn_input = Vector2.ZERO
	var settings := resolve_aim_settings()
	if not controls_enabled or saber_stance >= 0.5 or not right_hand_pose_valid or not _aim_reference_valid or settings == null:
		return
	if not right_hand_pose.origin.is_finite() or not right_hand_pose.basis.is_finite() or absf(right_hand_pose.basis.determinant()) <= 0.000001:
		return
	aim_direction = settings.direction_from_hand(right_hand_pose, _aim_reference)
	aim_pose_valid = true
	hand_turn_input = settings.turn_input(aim_direction)
	# 两种 Pitch/Yaw 输入叠加后逐轴限幅，Roll 保留左 Grip 输出。
	var maximum := maxf(omega_max, 0.0)
	target_angular_velocity.x = clampf(target_angular_velocity.x + hand_turn_input.y * maximum, -maximum, maximum)
	target_angular_velocity.y = clampf(target_angular_velocity.y - hand_turn_input.x * maximum, -maximum, maximum)
