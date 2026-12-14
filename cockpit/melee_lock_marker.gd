extends Sprite3D
## 近战标记。换目标复用同一节点时调用 restart()，继承远程完成态时传 true。

signal lock_completed

const HOLD_SECONDS := 1.0
const TRANSITION_SECONDS := 0.20
const COLUMNS := 6
const ROWS := 3

@export var tracking_texture: Texture2D
@export var transition_texture: Texture2D
@export var locked_texture: Texture2D

var is_locked := false
## 独立预览自行计时；接入 HUD 后只播放由 TargetTracker 触发的完成动画。
var external_clock := false
var _elapsed := 0.0


func _ready() -> void:
	visibility_changed.connect(_on_visibility_changed)
	restart()
	# 仅单独运行本场景时提供预览相机。
	if get_tree().current_scene == self:
		var camera := Camera3D.new()
		camera.position.z = 0.55
		add_child(camera)


func _on_visibility_changed() -> void:
	# 父级 HUD 暂时隐藏时保留完成态，直接隐藏本标记则释放目标。
	restart(visible and is_locked)


func restart(inherit_lock: bool = false) -> void:
	_elapsed = 0.0
	is_locked = inherit_lock
	_show_icon(locked_texture if is_locked else tracking_texture)
	set_process(is_visible_in_tree() and not is_locked and not external_clock)


func play_completion() -> void:
	if is_locked:
		return
	_elapsed = HOLD_SECONDS
	set_process(true)
	_process(0.0)


func _process(delta: float) -> void:
	_elapsed += delta
	# 在取整前统一补偿累加误差，避免 90 Hz 下重复首帧、漏掉末帧。
	var transition_time := _elapsed - HOLD_SECONDS + 1e-9
	if transition_time < 0.0:
		return
	if not is_locked:
		is_locked = true
		texture = transition_texture
		hframes = COLUMNS
		vframes = ROWS
		lock_completed.emit()
		if not is_locked:
			return
	if transition_time >= TRANSITION_SECONDS:
		_show_icon(locked_texture)
		set_process(false)
	else:
		frame = floori(transition_time * COLUMNS * ROWS / TRANSITION_SECONDS)


func _show_icon(icon: Texture2D) -> void:
	frame = 0
	hframes = 1
	vframes = 1
	texture = icon
