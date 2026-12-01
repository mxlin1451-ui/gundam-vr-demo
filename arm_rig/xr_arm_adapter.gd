extends XROrigin3D
## Device plumbing only. The rig receives cockpit-local transforms, never world poses.
const FlightInputScript = preload("res://debug_flight/flight_input.gd")
@export var flight_input: FlightInputScript
const ArmControllerScript = preload("res://arm_rig/arm_controller.gd")
@export var arm_controller: ArmControllerScript
@export var desktop_camera: Camera3D
@export var try_initialize_openxr: bool = true
@export var center_seat_on_start: bool = true
@export var xr_camera: XRCamera3D
@export var left_controller: XRController3D
@export var right_controller: XRController3D
var xr_active: bool = false
var _seat_centered: bool = false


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
	elif desktop_camera != null:
		desktop_camera.make_current()


func _process(_delta: float) -> void:
	if not xr_active or arm_controller == null:
		return
	if flight_input == null or not flight_input.left_hand_pose_valid or not flight_input.right_hand_pose_valid:
		if arm_controller.has_targets:
			arm_controller.reset_to_rest()
		return
	# arm_controller and the origin share the seat frame, independent of body motion.
	if center_seat_on_start and not _seat_centered:
		# Seated cockpit origin is the initial head position, rather than the room floor.
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
		flight_input.reset_tracking()
		_seat_centered = true
		return
	var rig_from_cockpit := arm_controller.transform.affine_inverse()
	arm_controller.set_targets(rig_from_cockpit * flight_input.left_hand_pose, rig_from_cockpit * flight_input.right_hand_pose)
