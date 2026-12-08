@tool
extends EditorProperty
var minimum: SpinBox
var maximum: SpinBox
var _updating := false

func setup(lower: float, upper: float, step: float, suffix: String) -> void:
	var box := HBoxContainer.new()
	for is_min in [true, false]:
		var label := Label.new()
		label.text = "Min" if is_min else "Max"
		box.add_child(label)
		var field := SpinBox.new()
		field.min_value = lower
		field.max_value = upper
		field.step = step
		field.suffix = suffix
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.custom_minimum_size.x = 70
		box.add_child(field)
		add_focusable(field.get_line_edit())
		if is_min: minimum = field
		else: maximum = field
		field.value_changed.connect(_changed)
	add_child(box)
	set_bottom_editor(box)

func _update_property() -> void:
	if minimum == null: return
	_updating = true
	var value: Vector2 = get_edited_object().get(get_edited_property())
	minimum.value = value.x
	maximum.value = value.y
	_updating = false

func _changed(_value: float) -> void:
	if not _updating:
		emit_changed(get_edited_property(), Vector2(minimum.value, maximum.value))
