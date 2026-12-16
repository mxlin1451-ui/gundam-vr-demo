extends Marker3D
## 追踪空间只补偿头显位移，保留相机自身的旋转。
@export var xr_camera: XRCamera3D
@onready var origin := xr_camera.get_parent() as XROrigin3D


func _ready() -> void:
	process_priority = 200
	origin.global_position = global_position


func _process(_delta: float) -> void:
	if get_viewport().use_xr:
		# 与渲染中的座舱取同一插值时刻，避免对追踪姿态再次插值。
		origin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		align_eye(get_global_transform_interpolated())


func align_eye(seat: Transform3D) -> void:
	origin.global_transform = Transform3D(seat.basis, seat.origin - seat.basis * xr_camera.position)
