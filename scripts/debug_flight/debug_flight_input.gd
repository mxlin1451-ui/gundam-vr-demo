extends "res://scripts/debug_flight/flight_input.gd"
## Desktop adapter injects only logical flight actions, never a pose.
var synthetic_enabled: bool = false
var _injected_actions: Dictionary = {}


func inject_actions(values: Dictionary) -> void:
	synthetic_enabled = true
	_injected_actions.clear()
	for action in [&"move_horizontal", &"pitch_yaw", &"heave", &"missile_salvo", &"thruster_boost", &"dodge_click", &"dodge_tap", &"shield", &"fire_primary", &"saber_stance"]:
		if values.has(action):
			_injected_actions[action] = values[action]


func _sample_desktop(_delta: float) -> void:
	if synthetic_enabled:
		actions.merge(_injected_actions, true)
		target_switch.x = actions.get(&"pitch_yaw", Vector2.ZERO).x
		_sample_weapon(actions.get(&"saber_stance", 0.0), actions.get(&"fire_primary", 0.0))
		return
	if not DisplayServer.window_is_focused():
		input_interrupted = true
		_cancel_action_sequences()
		return
	_sample_weapon(Input.get_action_strength("saber_stance"), Input.get_action_strength("fire_primary"))
	actions[&"shield"] = Input.get_action_strength("debug_shield")
	var move := Input.get_vector("move_left", "move_right", "move_backward", "move_forward", 0.0)
	var pitch := Input.get_axis("pitch_down", "pitch_up")
	target_switch.x = Input.get_axis("target_previous", "target_next")
	actions[&"move_horizontal"] = move
	actions[&"pitch_yaw"] = Vector2(Input.get_axis("yaw_left", "yaw_right"), pitch).limit_length()
	actions[&"missile_salvo"] = Input.is_action_pressed("missile_salvo")
	actions[&"heave"] = Input.get_axis("move_down", "move_up")
	actions[&"thruster_boost"] = Input.get_action_strength("thruster_boost")
