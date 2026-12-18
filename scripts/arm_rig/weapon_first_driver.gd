class_name WeaponFirstDriver
extends RefCounted
## 武器目标的 1€ 滤抖与角速度/线速度限幅。dt<=0 时原样返回目标且不推进状态。

var _position := Vector3.ZERO
var _rotation := Quaternion.IDENTITY
var _linear_speed := 0.0
var _angular_speed := 0.0
var _initialized := false


static func _alpha(cutoff: float, dt: float) -> float:
	return 1.0 / (1.0 + 1.0 / (TAU * maxf(cutoff, 0.001) * dt))


func reset() -> void:
	_initialized = false
	_linear_speed = 0.0
	_angular_speed = 0.0


func step(target: Transform3D, dt: float, min_cutoff: float, beta: float, max_angular_deg: float, max_linear: float) -> Transform3D:
	if dt <= 0.0 or not target.origin.is_finite() or not target.basis.is_finite():
		return target
	var rotation := target.basis.orthonormalized().get_rotation_quaternion()
	if not _initialized:
		_initialized = true
		_position = target.origin
		_rotation = rotation
		return Transform3D(Basis(_rotation), _position)
	if _rotation.dot(rotation) < 0.0:
		rotation = -rotation
	var raw_linear := (target.origin - _position).length() / dt
	_linear_speed = lerpf(_linear_speed, raw_linear, _alpha(1.0, dt))
	var raw_angular := 2.0 * acos(clampf(absf(_rotation.dot(rotation)), 0.0, 1.0)) / dt
	_angular_speed = lerpf(_angular_speed, raw_angular, _alpha(1.0, dt))
	var position := _position.lerp(target.origin, _alpha(min_cutoff + beta * _linear_speed, dt))
	var smoothed := _rotation.slerp(rotation, _alpha(min_cutoff + beta * _angular_speed, dt))
	var move := position - _position
	var max_move := maxf(max_linear, 0.0) * dt
	if move.length() > max_move:
		position = _position + move.normalized() * max_move
	var turn := _rotation.angle_to(smoothed)
	var max_turn := deg_to_rad(maxf(max_angular_deg, 0.0)) * dt
	if turn > max_turn and turn > 0.0:
		smoothed = _rotation.slerp(smoothed, max_turn / turn)
	_position = position
	_rotation = smoothed.normalized()
	return Transform3D(Basis(_rotation), _position)
