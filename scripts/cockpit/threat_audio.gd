extends Node
## 攻击开始由敌方状态机通知。只轮询最近的存活敌机，导弹和调试标记不触发接近警报。
const Enemy = preload("res://scripts/cockpit/enemy_unit.gd")
const NORMAL = preload("res://Audio/Alert/ALR67_Tone_Approach_Normal.ogg")
const CELL = preload("res://Audio/Alert/ALR67_Tone_Approach_cell.ogg")
const ATTACK = preload("res://Audio/Alert/ALR67_Tone_Attack.ogg")
@onready var body := get_parent() as RigidBody3D
var approach := AudioStreamPlayer.new()
var attack := AudioStreamPlayer.new()
var nearest := INF
var _scan := 0.0
var _wait := 0.0
var _cells := 0


func _ready() -> void:
	add_child(approach)
	add_child(attack)
	# Cell 原音约 0.34 秒，最近时允许上一个尾音播放完。
	approach.max_polyphony = 2
	attack.volume_db = -7.0
	attack.stream = ATTACK
	body.attack_started.connect(_warn)


func _warn() -> void:
	approach.stop()
	if AudioServer.get_driver_name() != "Dummy":
		attack.play()
	_cells = 0
	_wait = ATTACK.get_length() + 0.12


static func interval(distance: float, group: bool) -> float:
	if distance >= 800.0:
		return 1.0
	var coefficient := lerpf(2.0, 1.0, clampf(distance / 800.0, 0.0, 1.0))
	return (1.0 if group else 0.4) / coefficient


func _process(delta: float) -> void:
	_scan -= delta
	_wait -= delta
	if _scan <= 0.0:
		_scan = 0.2
		var best := INF
		if body.hp > 0 and body.flight_input.controls_enabled:
			for unit in get_tree().get_nodes_in_group(Enemy.GROUP):
				if unit is Enemy and unit.model != null and unit.hp > 0 and unit.target == body and unit.is_visible_in_tree():
					best = minf(best, body.global_position.distance_squared_to(unit.global_position))
		nearest = sqrt(best)
		if is_inf(nearest):
			approach.stop()
			_cells = 0
	if is_inf(nearest) or _wait > 0.0 or attack.playing:
		return
	var close := nearest < 800.0
	var clip := CELL if close else NORMAL
	if approach.stream != clip:
		approach.stream = clip
		approach.volume_db = -19.0 if close else -6.0
		_cells = 0
	if AudioServer.get_driver_name() != "Dummy":
		approach.play()
	_cells = (_cells + 1) % 3 if close else 0
	_wait = interval(nearest, _cells == 0)
