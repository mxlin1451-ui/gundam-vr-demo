extends Marker3D
## 追踪空间只补偿头显位移，保留相机自身的旋转。
@export_range(0, 180) var view_max_deg := 150.0
@export_range(0.01, 2.0) var tau_seat := 0.2
@export_range(0.01, 10.0) var omega_seat_max := 2.2
@onready var pivot := get_parent().get_parent() as Node3D
@export var xr_camera: XRCamera3D
@onready var origin := xr_camera.get_parent() as XROrigin3D


func _ready() -> void:
	process_priority = 200
	origin.global_position = global_position


func _process(delta: float) -> void:
	if get_viewport().use_xr:
		sync_tracked_eye(delta)
	elif origin.top_level:
		# 退出 XR 后恢复座椅的变换继承，不能保留最后一帧的追踪原点。
		origin.top_level = false
		origin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		origin.global_transform = global_transform
		origin.reset_physics_interpolation()


func sync_tracked_eye(delta: float) -> void:
	follow_yaw(xr_camera.rotation.y, delta)
	# 已使用座椅的渲染姿态。脱离父变换，防止机体的插值位移再次作用在相机上。
	if not origin.top_level:
		origin.top_level = true
		origin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	align_eye(get_global_transform_interpolated())


func follow_yaw(head_yaw: float, delta: float) -> void:
	# OpenXR 局部读数不会扣除虚拟座椅已承担的角度，避免定头时无限旋转。
	var view := angle_difference(pivot.rotation.y, head_yaw)
	var excess := signf(view) * maxf(absf(view) - deg_to_rad(view_max_deg), 0.0)
	var rate := clampf(excess / tau_seat, -omega_seat_max, omega_seat_max)
	pivot.rotate_y(rate * minf(delta, tau_seat))


func align_eye(seat: Transform3D) -> void:
	origin.global_transform = Transform3D(seat.basis, seat.origin - seat.basis * xr_camera.position)
