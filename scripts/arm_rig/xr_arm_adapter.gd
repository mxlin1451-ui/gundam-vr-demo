extends XROrigin3D
## Device plumbing only. The rig receives cockpit-local transforms, never world poses.
const FlightInputScript = preload("res://scripts/debug_flight/flight_input.gd")
@export var flight_input: FlightInputScript
const ArmControllerScript = preload("res://scripts/arm_rig/arm_controller.gd")
@export var arm_controller: ArmControllerScript
@export var try_initialize_openxr: bool = true
@export var center_seat_on_start: bool = true
@export var xr_camera: XRCamera3D
@export var left_controller: XRController3D
@export var right_controller: XRController3D
## Pilot shoulder position relative to the seat eye origin; X is mirrored for the left.
## Hand poses are rebased from this point onto the rig's shoulder sockets, so the arm
## shoulders can sit elsewhere in the cockpit. Reach is scaled by the arm-length ratio.
@export var seat_shoulder := Vector3(0.2, -0.25, 0.0)
## 玩家肩→肘→腕总长度（米）；手柄相对肩的位移按机甲臂长 / 此值缩放。
## 例如机甲臂长 2 m、玩家臂长 0.65 m，前伸 0.45 m 对应约 1.38 m。
## 后续开局校准可测量并覆盖此值；不缩放手柄朝向或飞控输入。
@export_range(0.1, 1.2) var pilot_arm_length_m: float = 0.65
var xr_active: bool = false
var _seat_centered: bool = false

enum CalibrationState { GUIDE, WAIT_CONFIRM, CAPTURE_BASELINE, FOLLOW }
signal calibration_changed(state: CalibrationState)
var calibration_state: CalibrationState = CalibrationState.GUIDE
const TRACKING_SETTLE_SECONDS := 0.5
var _tracking_time := 0.0
var _confirm_armed := false
var _pilot_reference: Array[Transform3D] = []
var _rig_reference: Array[Transform3D] = []
var _grip_correction: Array[Basis] = []
var _guide_label: Label3D


func _ready() -> void:
	if not try_initialize_openxr or DisplayServer.get_name() == "headless":
		return
	var interface := XRServer.find_interface("OpenXR")
	if interface == null:
		return
	xr_active = interface.is_initialized() or interface.initialize()
	if xr_active:
		get_viewport().use_xr = true
		xr_camera.make_current()
		begin_calibration()
		_guide_label = Label3D.new()
		_guide_label.name = "CalibrationGuide"
		_guide_label.position = Vector3(0, -0.05, -1.0)
		_guide_label.font_size = 32
		_guide_label.pixel_size = 0.001
		_guide_label.no_depth_test = true
		xr_camera.add_child(_guide_label)


## Rebase a pilot hand pose (controller pose relative to the seat) onto a rig shoulder.
## Keeps the hand's offset from the pilot's shoulder so exterior arm sockets can sit
## anywhere in the cockpit without making the arms reach backwards. Scale only the
## shoulder-relative displacement, never the shoulder translation or the hand rotation.
static func rebase_hand(hand: Transform3D, seat_shoulder: Vector3, rig_shoulder: Vector3, rig_from_cockpit: Transform3D, left: bool, reach_scale: float = 1.0) -> Transform3D:
	var pilot_shoulder := Vector3(-seat_shoulder.x, seat_shoulder.y, seat_shoulder.z) if left else seat_shoulder
	var target := rig_from_cockpit * hand
	target.origin = rig_shoulder + rig_from_cockpit.basis * (hand.origin - pilot_shoulder) * reach_scale
	return target


## 重新校准保留机甲配置；只重采本次会话的玩家基准。
func begin_calibration() -> void:
	_tracking_time = 0.0
	_confirm_armed = false
	_change_calibration_state(CalibrationState.GUIDE)
	if flight_input != null:
		flight_input.controls_enabled = false
		flight_input.clear_aim_reference()
	if arm_controller != null: arm_controller.reset_to_rest()


func _change_calibration_state(state: CalibrationState) -> void:
	if calibration_state == state: return
	calibration_state = state
	calibration_changed.emit(state)


func calibration_prompt() -> String:
	match calibration_state:
		CalibrationState.GUIDE:
			return "姿态校准：请坐好，保持双手追踪。\n将双手摆成装甲的初始姿态。"
		CalibrationState.WAIT_CONFIRM:
			return "将双手摆成装甲的初始姿态，\n松开后按右扳机确认。"
		CalibrationState.CAPTURE_BASELINE:
			return "已记录姿态，请松开右扳机开始跟随。"
	return ""


## 纯采样入口便于无 XR 验证；只有双手有效、稳定且确认上升沿才提交基准。
func sample_calibration(left: Transform3D, right: Transform3D, valid: bool, confirm: bool, delta: float, rig_from_cockpit: Transform3D = Transform3D.IDENTITY) -> void:
	if arm_controller == null: return
	valid = valid and left.origin.is_finite() and right.origin.is_finite() and left.basis.is_finite() and right.basis.is_finite()
	if not valid:
		begin_calibration()
		return
	if calibration_state == CalibrationState.GUIDE:
		arm_controller.reset_to_rest()
		_tracking_time += maxf(delta, 0.0)
		if _tracking_time >= TRACKING_SETTLE_SECONDS:
			_confirm_armed = not confirm
			_change_calibration_state(CalibrationState.WAIT_CONFIRM)
	elif calibration_state == CalibrationState.WAIT_CONFIRM:
		arm_controller.reset_to_rest()
		if not confirm: _confirm_armed = true
		elif _confirm_armed:
			_pilot_reference = [Transform3D(rig_from_cockpit.basis * left.basis, rig_from_cockpit.basis * left.origin),
				Transform3D(rig_from_cockpit.basis * right.basis, rig_from_cockpit.basis * right.origin)]
			if flight_input != null: flight_input.set_aim_reference(right)
			_rig_reference.clear()
			_grip_correction.clear()
			for i in 2:
				var initial := arm_controller.get_rest_target(i == 0)
				# Start at the displayed, constrained wrist rather than an unreachable raw target.
				initial.origin = arm_controller.get_hand_pose(i == 0).origin
				_rig_reference.append(initial)
				_grip_correction.append(_pilot_reference[i].basis.inverse() * initial.basis)
			_change_calibration_state(CalibrationState.CAPTURE_BASELINE)
	elif calibration_state == CalibrationState.CAPTURE_BASELINE:
		if not confirm: _change_calibration_state(CalibrationState.FOLLOW)
	if flight_input != null:
		flight_input.controls_enabled = calibration_state == CalibrationState.FOLLOW
	if calibration_state == CalibrationState.FOLLOW:
		arm_controller.track_targets(map_calibrated_hand(left, true, rig_from_cockpit), map_calibrated_hand(right, false, rig_from_cockpit))


## 相对已确认姿态匹配位置和朝向；位移用米制臂长比，不积分，不改 raw 飞控姿态。
func map_calibrated_hand(hand: Transform3D, left: bool, rig_from_cockpit: Transform3D) -> Transform3D:
	var index := 0 if left else 1
	var reach_scale := arm_controller.arm_length_m / maxf(pilot_arm_length_m, 0.1)
	var target := _rig_reference[index]
	target.origin += (rig_from_cockpit.basis * hand.origin - _pilot_reference[index].origin) * reach_scale
	target.basis = rig_from_cockpit.basis * hand.basis * _grip_correction[index]
	return target


func _process(delta: float) -> void:
	if not xr_active or arm_controller == null or flight_input == null: return
	if center_seat_on_start and not _seat_centered and flight_input.left_hand_pose_valid and flight_input.right_hand_pose_valid:
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
		flight_input.reset_tracking()
		_seat_centered = true
		begin_calibration()
		return
	var rig_from_cockpit := arm_controller.global_transform.affine_inverse() * (get_parent() as Node3D).global_transform
	arm_controller.right_saber = flight_input.saber_stance >= 0.5
	sample_calibration(flight_input.left_hand_pose, flight_input.right_hand_pose,
		flight_input.left_hand_pose_valid and flight_input.right_hand_pose_valid,
		flight_input.calibrate_confirm, delta, rig_from_cockpit)
	if _guide_label != null:
		_guide_label.text = calibration_prompt()
		_guide_label.visible = calibration_state != CalibrationState.FOLLOW
