extends Node
const Missile = preload("res://scripts/weapons/guided_missile.gd")
const Enemy = preload("res://scripts/cockpit/enemy_unit.gd")
const COUNT := 8
@export_range(0.5, 15.0) var reload_seconds := 4.0
@onready var player := get_parent() as RigidBody3D
@onready var arms := $"../ArmRig" as ArmController
var cooldown := 0.0


func _physics_process(delta: float) -> void:
	cooldown = maxf(0.0, cooldown - delta)
	if cooldown > 0.0 or not player.flight_input.missile_requested or not player.flight_input.controls_enabled or player.hp <= 0:
		return
	var targets: Array[Enemy] = []
	for unit in player.tracker.missile_targets():
		if unit is Enemy and unit.model != null and unit.hp > 0:
			targets.append(unit)
	if targets.is_empty():
		return
	cooldown = reload_seconds
	# 每臂三个实体发射口，第四枚与首枚共用挂点，发射角分开。出膛后立即脱离机体空间。
	for i in COUNT:
		var left := i % 2 == 0
		var row := i >> 1
		var bone := arms.skeleton.find_bone("elbow%s_missile%d" % ["L" if left else "R", 1 + row % 3])
		var origin := arms.skeleton.global_transform * arms.skeleton.get_bone_global_pose(bone).origin
		var spread := Vector3((-1.0 if left else 1.0) * (0.55 + row * 0.13), 0.75 - row * 0.46, -1.0)
		var missile := Missile.new()
		missile.player_fired = true
		var unit := targets[i % targets.size()]
		missile.target = unit
		# 机体原点可能落在两腿之间。跟随动画中的装甲中心，仍由实际碰撞判定命中。
		var torso := unit.parts.get(&"Torso") as Enemy.Part
		if torso != null and not torso.detached:
			missile.aim_part = torso.shape
			missile.aim_local = torso.skin_mesh.get_aabb().get_center()
		missile.direction = (player.global_basis * spread).normalized()
		missile.top_level = true
		missile.position = origin + missile.direction * 1.4
		add_child(missile)
