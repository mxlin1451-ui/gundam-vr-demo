extends Resource
## HUD 与输入共用的座舱角度空间配置；不读取头显朝向。

## 可见视野的切平面半宽/半高（tan(半视场角)），不是像素。
@export var hud_half_fov := Vector2(0.8, 0.5)
@export_range(0.01, 1.0, 0.01) var deadzone_scale: float = 0.6
## 单独调节死区宽高；(1, 1) 对应策划案默认比例。
@export var deadzone_axis_scale := Vector2.ONE
@export var hand_turn_enabled: bool = true
## 校准后手柄位移对虚拟瞄准射线的增益（每米）；0 只使用旋转。
@export_range(0.0, 5.0, 0.05) var translation_gain: float = 1.0
@export_range(0.01, 2.0) var tau_pull := 0.25

var window_half := Vector2.ZERO


func deadzone_half() -> Vector2:
	if window_half.x > 0.0 and window_half.y > 0.0:
		return window_half
	return Vector2(maxf(hud_half_fov.x, 0.001), maxf(hud_half_fov.y, 0.001)) * clampf(deadzone_scale, 0.01, 1.0) * Vector2(maxf(deadzone_axis_scale.x, 0.001), maxf(deadzone_axis_scale.y, 0.001))


func direction_from_hand(hand: Transform3D, reference: Transform3D) -> Vector3:
	# 在座舱轴上应用相对校准姿态；任意初始握姿都指向机头。
	var rotation_delta := hand.basis.orthonormalized() * reference.basis.orthonormalized().inverse()
	var ray := rotation_delta * Vector3.FORWARD + (hand.origin - reference.origin) * maxf(translation_gain, 0.0)
	# 手伸到身后或射线退化时，保留平面方向并限制到前方半球。
	ray.z = minf(ray.z, -0.001)
	return ray.normalized()


func turn_input(direction: Vector3, omega_max: float) -> Vector2:
	if not hand_turn_enabled or direction.z >= 0.0 or not direction.is_finite():
		return Vector2.ZERO
	var half := deadzone_half()
	var result := Vector2.ZERO
	for axis in 2:
		var angle := atan2(direction[axis], -direction.z)
		var excess := maxf(0.0, absf(angle) - atan(half[axis]))
		result[axis] = signf(angle) * minf(excess / tau_pull, maxf(omega_max, 0.0))
	return result
