extends "res://debug_flight/flight_input.gd"
## Desktop adapter injects only logical flight actions, never a pose.
var synthetic_enabled: bool = false
var _injected_actions: Dictionary = {}


func inject_actions(values: Dictionary) -> void:
	synthetic_enabled = true
	_injected_actions.clear()
	for action in [&"move_horizontal", &"pitch_yaw", &"heave", &"thruster_boost", &"dodge_click", &"dodge_tap", &"sas_toggle", &"shield", &"fire_primary", &"saber_stance"]:
		if values.has(action):
			_injected_actions[action] = values[action]


## Shift+方向键冲刺：Shift+↑ 前向推进（boost 保持），Shift+←/→/↓ 按下瞬间闪避。
## 返回 move（替代 WASD 的平移输入）、dodge（本帧闪避方向，非闪避为零向量）与 pitch_enabled。
static func dash_step(shift_held: bool, pressed: Dictionary, previous: Dictionary, move: Vector2) -> Dictionary:
	# Backward is move.y < 0 (same convention as move_backward), not Vector2.DOWN.
	var dash_keys := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_DOWN: Vector2(0, -1)}
	var dodge := Vector2.ZERO
	for key in dash_keys:
		var down: bool = pressed.get(key, false)
		if shift_held and down and not previous.get(key, false):
			dodge = dash_keys[key]
	for key in dash_keys:
		previous[key] = pressed.get(key, false)
	if not shift_held:
		return {"move": move, "dodge": Vector2.ZERO, "pitch_enabled": true}
	if not dodge.is_zero_approx():
		return {"move": dodge, "dodge": dodge, "pitch_enabled": false}
	var forward := Vector2(move.x, 1.0) if pressed.get(KEY_UP, false) else move
	return {"move": forward, "dodge": Vector2.ZERO, "pitch_enabled": false}


var _dash_previous := {}


func _sample_desktop(_delta: float) -> void:
	if synthetic_enabled:
		actions.merge(_injected_actions, true)
		_sample_weapon(actions.get(&"saber_stance", 0.0), actions.get(&"fire_primary", 0.0))
		return
	if not DisplayServer.window_is_focused():
		_cancel_action_sequences()
		return
	_sample_weapon(Input.get_action_strength("saber_stance"), Input.get_action_strength("fire_primary"))
	actions[&"shield"] = Input.get_action_strength("debug_shield")
	var move := Input.get_vector("move_left", "move_right", "move_backward", "move_forward", 0.0)
	var pitch := Input.get_axis("pitch_down", "pitch_up")
	var pressed := {
		KEY_UP: Input.is_physical_key_pressed(KEY_UP),
		KEY_LEFT: Input.is_physical_key_pressed(KEY_LEFT),
		KEY_RIGHT: Input.is_physical_key_pressed(KEY_RIGHT),
		KEY_DOWN: Input.is_physical_key_pressed(KEY_DOWN),
	}
	var dash := dash_step(Input.is_physical_key_pressed(KEY_SHIFT), pressed, _dash_previous, move)
	if not Input.is_physical_key_pressed(KEY_SHIFT):
		target_switch.x = Input.get_axis("target_previous", "target_next")
	move = dash.move
	if not dash.pitch_enabled:
		pitch = 0.0
	actions[&"move_horizontal"] = move
	actions[&"pitch_yaw"] = Vector2(Input.get_axis("yaw_left", "yaw_right"), pitch).limit_length()
	actions[&"heave"] = Input.get_axis("move_down", "move_up")
	actions[&"thruster_boost"] = Input.get_action_strength("thruster_boost")
	actions[&"dodge_click"] = Input.is_action_pressed("debug_dodge") or not dash.dodge.is_zero_approx()
	actions[&"sas_toggle"] = Input.is_action_pressed("sas_toggle")
