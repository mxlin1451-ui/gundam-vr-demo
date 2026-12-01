extends "res://debug_flight/flight_input.gd"
## Desktop adapter maps only buttons and sticks. No keyboard/mouse pose simulation.
var synthetic_enabled: bool = false
var _synthetic_translation := Vector3.ZERO
var _synthetic_deflection := Vector3.ZERO
var _synthetic_boost: float = 0.0


func inject_controls(local_translation: Vector3, deflection_degrees: Vector3, boost_value: float = 0.0) -> void:
	# Numerical tests only; never connected to keyboard or mouse events.
	synthetic_enabled = true
	_synthetic_translation = local_translation
	_synthetic_deflection = deflection_degrees
	_synthetic_boost = boost_value


func _sample_desktop(_delta: float) -> void:
	if synthetic_enabled:
		translation_local = _synthetic_translation.limit_length()
		boost = clampf(_synthetic_boost, 0.0, 1.0)
		target_angular_velocity = Vector3(_angular_rate(_synthetic_deflection.x), _angular_rate(_synthetic_deflection.y), _angular_rate(_synthetic_deflection.z))
		return
	if not DisplayServer.window_is_focused():
		return
	var move := Input.get_vector("move_left", "move_right", "move_forward", "move_backward", 0.0)
	translation_local = Vector3(move.x, Input.get_axis("move_down", "move_up"), move.y).limit_length()
	boost = Input.get_action_strength("thruster_boost")
	saber_stance = Input.get_action_strength("saber_stance")
	fire_primary = Input.get_action_strength("fire_primary") if saber_stance < 0.5 else 0.0
	target_switch = Vector2(Input.get_axis("target_previous", "target_next"), 0.0)
