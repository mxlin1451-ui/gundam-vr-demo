extends Node3D
## 左侧先完成远程锁定，右侧进入近战后才开始计时。空格重播。

func _ready() -> void:
	_replay()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept"):
		_replay()


func _replay() -> void:
	$Locked.reset_ranged()
	$Tracking.reset_ranged()
	$Locked.complete_ranged_lock()
	$SwitchDelay.start()


func _switch_both() -> void:
	$Locked.set_melee(true)
	$Tracking.set_melee(true)
