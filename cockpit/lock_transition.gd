extends Node3D
## 单目标标记。外部负责定位及距离判定，换目标时调用 reset_ranged()。

const AIM := &"aim_lock"
const LOCKED := &"ranged_to_melee"
const TRACKING := &"ranged_to_melee_tracking"

@onready var transition: AnimatedSprite3D = $Transition
@onready var subject_mark: Sprite3D = $SubjectMark
@onready var melee: Sprite3D = $MeleeLockMarker

var is_locked := false
var in_melee := false


func _ready() -> void:
	transition.frame_changed.connect(_handoff_at_last_frame)
	transition.frame_changed.connect(_sync_subject_mark)
	transition.animation_changed.connect(_sync_subject_mark)
	melee.lock_completed.connect(func(): is_locked = true)
	reset_ranged()


func reset_ranged(locked: bool = false) -> void:
	in_melee = false
	is_locked = locked
	melee.hide()
	transition.show()
	transition.stop()
	transition.speed_scale = 1.0
	transition.animation = LOCKED if locked else TRACKING
	_sync_subject_mark()


func _sync_subject_mark() -> void:
	# 确认片段的前九帧自带双 V，淡出时接回主体图案。
	subject_mark.visible = (transition.animation == AIM and transition.frame >= 9) \
		or (transition.animation == LOCKED and transition.frame == 0)


func complete_ranged_lock() -> void:
	if in_melee or is_locked:
		return
	is_locked = true
	transition.speed_scale = 1.0
	transition.play(AIM)


func complete_melee_lock() -> void:
	if in_melee and melee.visible:
		melee.play_completion()


func set_melee(enabled: bool) -> void:
	if enabled == in_melee:
		return
	in_melee = enabled
	var clip := LOCKED if is_locked else TRACKING
	transition.speed_scale = 1.0 if enabled else -1.0
	# 在边界折返时，从当前帧反向播放，避免跳回起点。
	if transition.is_playing() and transition.animation == clip:
		return
	melee.hide()
	transition.show()
	transition.stop()
	transition.play(clip, 1.0, not enabled)


func _handoff_at_last_frame() -> void:
	if not in_melee or transition.animation == AIM:
		return
	if transition.frame != transition.sprite_frames.get_frame_count(transition.animation) - 1:
		return
	# 从尾帧首次出现开始计时。已锁定时跳过近战追踪和二次确认。
	transition.pause()
	transition.hide()
	melee.show()
	melee.restart(is_locked)
