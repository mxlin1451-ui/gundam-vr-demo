extends CanvasLayer
## 2D 准星覆盖层：把 HUD_Sphere 的瞄准点投影到屏幕。仅桌面模式显示；XR 中由球面 3D 准星负责。

@export var sight: Node3D
@export var aim_distance: float = 1000.0
@onready var reticle: Control = $Reticle


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var visible_now := sight != null and camera != null and not get_viewport().use_xr
	if visible_now and sight.has_method("get_aim_point"):
		var world: Vector3 = sight.get_aim_point(aim_distance)
		visible_now = not camera.is_position_behind(world)
		if visible_now:
			reticle.position = camera.unproject_position(world) - reticle.size * 0.5
	reticle.visible = visible_now
