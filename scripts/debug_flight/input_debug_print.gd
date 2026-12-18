extends Node
## Debug-only input printer. Enabled at startup; F1 toggles it. Release builds free this node.
const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")
const LOG_PATH := "user://input_debug.log"
const CHANGE_THRESHOLD := 0.05
const OVERLAY_LINES := 5

@export var flight_input: FlightInput
@export var left_controller: XRController3D
@export var right_controller: XRController3D
@export var overlay_anchor: Node3D

var enabled: bool = true
var _log: FileAccess
var _overlay_label: Label3D
var _overlay_lines: PackedStringArray = []
var _last_actions: Dictionary = {}
var _last_raw: Dictionary = {}
var _last_clutch: bool = false


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return
	_log = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	_build_overlay()
	_connect_controller(left_controller, "left")
	_connect_controller(right_controller, "right")
	_emit("session start, xr_interface=%s" % _interface_status())


func _exit_tree() -> void:
	if _log:
		_log.close()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_F1:
		_set_enabled(not enabled)


func _process(_delta: float) -> void:
	if not enabled or not is_instance_valid(flight_input):
		return
	var source := "xr" if flight_input.xr_active else "keyboard"
	for action in flight_input.actions:
		var value = flight_input.actions[action]
		if _changed(_last_actions, action, value):
			_emit("%s logical %s = %s" % [source, action, _format(value)])
	if flight_input.attitude_clutch != _last_clutch:
		_last_clutch = flight_input.attitude_clutch
		_emit("%s logical attitude_clutch = %s" % [source, _last_clutch])


func _connect_controller(controller: XRController3D, hand: String) -> void:
	if not is_instance_valid(controller):
		return
	controller.button_pressed.connect(_on_button.bind(hand, "press"))
	controller.button_released.connect(_on_button.bind(hand, "release"))
	controller.input_float_changed.connect(_on_float.bind(hand))
	controller.input_vector2_changed.connect(_on_vector2.bind(hand))


func _on_button(button: String, hand: String, state: String) -> void:
	if enabled:
		_emit("xr %s button %s %s" % [hand, button, state])


func _on_float(input: String, value: float, hand: String) -> void:
	if enabled and _changed(_last_raw, "%s/%s" % [hand, input], value):
		_emit("xr %s %s = %s" % [hand, input, _format(value)])


func _on_vector2(input: String, value: Vector2, hand: String) -> void:
	if enabled and _changed(_last_raw, "%s/%s" % [hand, input], value):
		_emit("xr %s %s = %s" % [hand, input, _format(value)])


func _set_enabled(value: bool) -> void:
	enabled = value
	if _overlay_label:
		_overlay_label.visible = enabled
	_emit("input debug %s" % ("on" if enabled else "off"))


func _changed(store: Dictionary, key: Variant, value: Variant) -> bool:
	if store.has(key) and typeof(store[key]) == typeof(value):
		var old: Variant = store[key]
		var delta := 0.0
		match typeof(value):
			TYPE_FLOAT:
				delta = absf(value - old)
			TYPE_VECTOR2:
				delta = (value - old).length()
			_:
				delta = 0.0 if value == old else INF
		if delta < CHANGE_THRESHOLD:
			return false
	store[key] = value
	return true


func _format(value: Variant) -> String:
	match typeof(value):
		TYPE_FLOAT:
			return "%.3f" % value
		TYPE_VECTOR2:
			return "(%.3f, %.3f)" % [value.x, value.y]
		_:
			return str(value)


func _interface_status() -> String:
	var interface := XRServer.find_interface("OpenXR")
	if interface == null:
		return "none"
	return "%s initialized=%s" % [interface.get_name(), interface.is_initialized()]


func _emit(text: String) -> void:
	var line := "[%d ms] %s" % [Time.get_ticks_msec(), text]
	print(line)
	if _log:
		_log.store_line(line)
		_log.flush()
	_overlay_lines.append(line)
	while _overlay_lines.size() > OVERLAY_LINES:
		_overlay_lines.remove_at(0)
	if _overlay_label:
		_overlay_label.text = "\n".join(_overlay_lines)


func _build_overlay() -> void:
	if not is_instance_valid(overlay_anchor):
		return
	_overlay_label = Label3D.new()
	_overlay_label.position = Vector3(-0.5, 1.2, -1.6)
	_overlay_label.pixel_size = 0.0008
	_overlay_label.font_size = 48
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_overlay_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_overlay_label.no_depth_test = true
	_overlay_label.modulate = Color(0.65, 0.93, 1.0)
	overlay_anchor.add_child(_overlay_label)
