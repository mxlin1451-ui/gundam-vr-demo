extends Area3D
## 挂在热源的标记点。基础热源（敌方导弹）只参加雷达检测。

const GROUP := &"hud_target"
const LAYER := 1 << 30


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 0
	monitoring = false
	var point := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.1
	point.shape = sphere
	add_child(point)
	visibility_changed.connect(_sync_membership)
	_sync_membership()


func _sync_membership() -> void:
	if is_visible_in_tree():
		add_to_group(GROUP)
	elif is_in_group(GROUP):
		remove_from_group(GROUP)


func can_lock() -> bool:
	return false
