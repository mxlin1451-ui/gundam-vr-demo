extends Node
## Unified cockpit-local commands. Pose data is available only from tracked XR devices.
@export var left_controller: XRController3D
@export var right_controller: XRController3D
@export var attitude_deadzone_deg: float = 5.0
@export var attitude_max_deg: float = 40.0
@export var omega_max: float = 2.2
@export_range(0.0, 1.0) var clutch_press_threshold: float = 0.6
@export_range(0.0, 1.0) var clutch_release_threshold: float = 0.4

var translation_local := Vector3.ZERO
var target_angular_velocity := Vector3.ZERO
var boost: float = 0.0
var fire_primary: float = 0.0
var saber_stance: float = 0.0
var target_switch := Vector2.ZERO
var recenter_requested: bool = false
var attitude_clutch: bool = false
var left_hand_pose := Transform3D.IDENTITY
var right_hand_pose := Transform3D.IDENTITY
var left_hand_pose_valid: bool = false
var right_hand_pose_valid: bool = false
var right_hand_local_velocity := Vector3.ZERO
var xr_active: bool = false
var _clutch_reference := Basis.IDENTITY
var _clutch_needs_release: bool = false
var _previous_right_position := Vector3.ZERO
var _previous_right_valid: bool = false


func sample_input(delta: float) -> void:
	_reset_commands()
	var interface := XRServer.find_interface("OpenXR")
	xr_active = interface != null and interface.is_initialized() and get_viewport().use_xr
	if not xr_active:
		_update_clutch(false, false, Basis.IDENTITY)
		_previous_right_valid = false
		_sample_desktop(delta)
		return
	# Never fall back to desktop controls during an XR session, even after tracking loss.
	if interface.get_session_state() != OpenXRInterface.SESSION_STATE_FOCUSED:
		_update_clutch(false, false, Basis.IDENTITY)
		_previous_right_valid = false
		return
	left_hand_pose_valid = _pose_valid(left_controller)
	right_hand_pose_valid = _pose_valid(right_controller)
	var cockpit := get_parent() as Node3D
	if left_hand_pose_valid:
		left_hand_pose = cockpit.global_transform.affine_inverse() * left_controller.global_transform
		var move := left_controller.get_vector2("move_horizontal").limit_length()
		translation_local = Vector3(move.x, float(left_controller.is_button_pressed("move_up")) - float(left_controller.is_button_pressed("move_down")), -move.y).limit_length()
		boost = clampf(left_controller.get_float("thruster_boost"), 0.0, 1.0)
	var grip := left_controller.get_float("attitude_clutch") if left_hand_pose_valid else 0.0
	var threshold := clutch_release_threshold if attitude_clutch else clutch_press_threshold
	_update_clutch(left_hand_pose_valid, grip >= threshold, left_hand_pose.basis)
	if right_hand_pose_valid:
		right_hand_pose = cockpit.global_transform.affine_inverse() * right_controller.global_transform
		if _previous_right_valid and delta > 0.0:
			right_hand_local_velocity = (right_hand_pose.origin - _previous_right_position) / delta
		_previous_right_position = right_hand_pose.origin
		saber_stance = clampf(right_controller.get_float("saber_stance"), 0.0, 1.0)
		fire_primary = clampf(right_controller.get_float("fire_primary"), 0.0, 1.0) if saber_stance < 0.5 else 0.0
		target_switch = right_controller.get_vector2("target_switch").limit_length()
		recenter_requested = right_controller.is_button_pressed("recenter")
	_previous_right_valid = right_hand_pose_valid


func reset_tracking() -> void:
	_reset_commands()
	_update_clutch(false, false, Basis.IDENTITY)
	_previous_right_valid = false


func _sample_desktop(_delta: float) -> void:
	pass


func _pose_valid(controller: XRController3D) -> bool:
	return is_instance_valid(controller) and controller.get_is_active() and controller.get_has_tracking_data()


func _reset_commands() -> void:
	translation_local = Vector3.ZERO
	target_angular_velocity = Vector3.ZERO
	boost = 0.0
	fire_primary = 0.0
	saber_stance = 0.0
	target_switch = Vector2.ZERO
	recenter_requested = false
	left_hand_pose_valid = false
	right_hand_pose_valid = false
	right_hand_local_velocity = Vector3.ZERO


func _update_clutch(pose_valid: bool, pressed: bool, local_basis: Basis) -> void:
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
	# Spatial relative rotation keeps pitch/yaw/roll in cockpit axes, not wrist axes.
	var angles := (local_basis.orthonormalized() * _clutch_reference.transposed()).get_euler()
	target_angular_velocity = Vector3(_angular_rate(rad_to_deg(angles.x)), _angular_rate(rad_to_deg(angles.y)), _angular_rate(rad_to_deg(angles.z)))


func _angular_rate(degrees: float) -> float:
	var maximum := maxf(attitude_max_deg, attitude_deadzone_deg + 0.001)
	var amount := clampf((absf(degrees) - attitude_deadzone_deg) / (maximum - attitude_deadzone_deg), 0.0, 1.0)
	return signf(degrees) * amount * amount * maxf(omega_max, 0.0)
