extends Node3D
## 一个热源一个节点。箭头与图案共用名额，外框按距离替换。

const Combat = preload("res://weapons/combat.gd")
const Tracker = preload("res://cockpit/target_tracker.gd")
var radar: MeshInstance3D
var ranged: MeshInstance3D
var arrow: MeshInstance3D
var label := Label3D.new()
var _metres := -1


func setup(hud) -> void:
	radar = hud._quad(hud.frame_size, &"frame", Combat.GreenPath)
	# 512 方图的有效框宽约 310 像素。
	ranged = hud._quad(hud.lock_size * (512.0 / 310.0), &"lock", Combat.GreenPath)
	arrow = hud._quad(hud.arrow_size, &"arrow", Combat.GreenPath)
	label.pixel_size = 0.001
	label.font_size = 32
	label.modulate = Combat.GreenPath
	for node in [radar, ranged, arrow, label]:
		add_child(node)
	hide()


func display(hud, entry, primary: bool, animated: bool, half: Vector2) -> void:
	var dir: Vector3 = entry.direction
	var enemy: bool = entry.source.can_lock()
	var draw_frame: bool = entry.inside or (primary and dir.z < 0.0)
	arrow.visible = enemy and not entry.inside and hud.arrow_texture != null
	visible = draw_frame or arrow.visible
	if not visible:
		return
	if draw_frame:
		hud._place(self, dir)
	else:
		transform = Transform3D.IDENTITY
	if arrow.visible:
		var edge: Vector2 = hud.edge_point(dir, half)
		hud._place(arrow, hud.dir_from_screen(edge), atan2(-edge.x, edge.y))
		arrow.transform = transform.affine_inverse() * arrow.transform
	radar.visible = draw_frame and entry.band == Tracker.Band.RADAR and hud.frame_texture != null
	ranged.visible = draw_frame and entry.band == Tracker.Band.RANGED and not animated and hud.lock_texture != null
	label.visible = draw_frame and enemy
	if label.visible:
		var width: float = hud.frame_size.x if entry.band == Tracker.Band.RADAR else hud.lock_size.x
		if entry.band == Tracker.Band.MELEE or (animated and hud.returning_to_range()):
			width = hud.melee_lock_size.x
		label.position = Vector3(width * 0.5 + 0.04, -width * 0.5 - 0.01, 0.0)
		var metres: int = roundi(entry.distance)
		if metres != _metres:
			_metres = metres
			label.text = "%d m" % metres
