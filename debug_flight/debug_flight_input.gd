extends "res://debug_flight/flight_input.gd"
## Desktop adapter injects only logical flight actions, never a pose.
var synthetic_enabled: bool = false
var _injected_actions: Dictionary = {}


func inject_actions(values: Dictionary) -> void:
	synthetic_enabled = true
	_injected_actions.clear()
	for action in [&"move_horizontal", &"pitch_yaw", &"heave", &"thruster_boost", &"dodge_click", &"dodge_tap", &"sas_toggle", &"shield"]:
		if values.has(action):
			_injected_actions[action] = values[action]


func _sample_desktop(_delta: float) -> void:
	if synthetic_enabled:
		actions.merge(_injected_actions, true)
		return
	if not DisplayServer.window_is_focused():
		_cancel_action_sequences()
		return
	fire_primary = Input.get_action_strength("fire_primary")
	calibrate_confirm = fire_primary >= 0.5
	saber_stance = Input.get_action_strength("saber_stance")
	if saber_stance >= 0.5: fire_primary = 0.0
	actions[&"shield"] = Input.get_action_strength("debug_shield")
	var move := Input.get_vector("move_left", "move_right", "move_backward", "move_forward", 0.0)
	actions[&"move_horizontal"] = move
	actions[&"pitch_yaw"] = Vector2(Input.get_axis("yaw_left", "yaw_right"), Input.get_axis("pitch_down", "pitch_up")).limit_length()
	actions[&"heave"] = Input.get_axis("move_down", "move_up")
	actions[&"thruster_boost"] = Input.get_action_strength("thruster_boost")
	actions[&"dodge_click"] = Input.is_action_pressed("debug_dodge")
	actions[&"sas_toggle"] = Input.is_action_pressed("sas_toggle")
