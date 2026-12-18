extends Node
const Missile = preload("res://scripts/weapons/guided_missile.gd")
@export_range(3.0, 60.0) var interval := 10.0
@onready var enemy := get_node("../EnemyMS") as Node3D
var _delay := 1.2


func _physics_process(delta: float) -> void:
	if not enemy._valid_target() or enemy.hp <= 0:
		return
	var player: Node3D = enemy.target
	var distance := enemy.global_position.distance_to(player.global_position)
	if distance < 65.0 or distance > 420.0 or enemy.state != enemy.State.APPROACH:
		return
	_delay -= delta
	if _delay > 0.0:
		return
	_delay = interval
	player.attack_started.emit()
	for side in [-1.0, 1.0]:
		var missile := Missile.new()
		missile.target = player
		missile.position = enemy.global_position + enemy.global_basis * Vector3(3.4 * side, 2.1, -1.0)
		missile.direction = (enemy.global_basis * Vector3(side * 1.35, 0.61, -1.0)).normalized()
		add_child(missile)
