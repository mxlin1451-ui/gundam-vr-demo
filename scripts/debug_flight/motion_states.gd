extends Node
## 移动层与武装层状态接口。只读 FlightInput 的数值，不写飞控、能量或武器。
## 武装层分左右两个槽：右槽 RIFLE/SABER，左槽 NONE/SHIELD，两槽与移动层互不约束。
## 当前只输出状态与 state_changed 信号，持盾动作、持剑姿态、护盾耐久尚未接入（见 TODO）。

const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")

signal state_changed(layer: StringName, from_state: StringName, to_state: StringName)

const LOCOMOTION := &"locomotion"
const RIGHT_ARM := &"right_arm"
const LEFT_ARM := &"left_arm"
const NORMAL := &"normal"
const CRUISING := &"cruising"
const RIFLE := &"rifle"
const SABER := &"saber"
const NONE := &"none"
const SHIELD := &"shield"

@export var flight_input: FlightInput
@export_range(0.0, 1.0) var press_threshold: float = 0.5

var _states: Dictionary = {LOCOMOTION: NORMAL, RIGHT_ARM: RIFLE, LEFT_ARM: NONE}


func get_state(layer: StringName) -> StringName:
	return _states.get(layer, &"")


func _physics_process(_delta: float) -> void:
	if flight_input == null: return
	_set_state(LOCOMOTION, CRUISING if flight_input.cruising else NORMAL)
	_set_state(RIGHT_ARM, SABER if flight_input.saber_stance >= press_threshold else RIFLE)
	_set_state(LEFT_ARM, SHIELD if flight_input.shield >= press_threshold else NONE)


func _set_state(layer: StringName, next: StringName) -> void:
	var previous: StringName = _states[layer]
	if previous == next: return
	_states[layer] = next
	state_changed.emit(layer, previous, next)
	# TODO(animation): 右槽 SABER 的持剑手势和左槽 SHIELD 的持盾姿态待接入。
	#   经 ArmRig 控制权接口申请手部/手指，动作片段挂到 ActionAnimation 或 GestureAnimation。本阶段不做。
	# TODO(shield): 护盾耐久（100，归零强制退出 SHIELD）待伤害系统提供扣减接口。
	# TODO(saber): 挥砍判定待接入。BeamSaber 根据右槽切换显示，BeamRifle 根据 saber_stance 屏蔽开火。
