extends RefCounted
## 每枚玩家光束复用一个球。短射按相对速度求交，长照射按扫转姿态检查整条线段。
const Heat = preload("res://scripts/cockpit/heat_source.gd")
const Missile = preload("res://scripts/weapons/guided_missile.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
var _query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()
var _intercept_radius_squared := 0.0
var _missiles: Array[Missile] = []
var _motions: Array[Vector3] = []


func _init() -> void:
	_query.shape = _sphere
	_query.collide_with_areas = true
	_query.collision_mask = 1 | Combat.ENEMY_LAYER | Heat.MISSILE_LAYER


func prepare(tree: SceneTree, delta: float, radius: float, exclude: Array[RID]) -> void:
	if radius != _sphere.radius:
		_sphere.radius = radius
	_intercept_radius_squared = (radius + Missile.INTERCEPT_RADIUS) * (radius + Missile.INTERCEPT_RADIUS)
	_missiles.clear()
	_motions.clear()
	var skip := exclude.duplicate()
	for node in tree.get_nodes_in_group(Heat.GROUP):
		if node is Missile and not node.spent and not node.player_fired:
			_missiles.append(node)
			if delta > 0.0:
				_motions.append(node.intercept_motion(delta))
			# 已按相对运动计算，不能再把敌弹起点当作静止球。
			skip.append(node.get_rid())
	_query.exclude = skip


func sweep(space: PhysicsDirectSpaceState3D, start: Vector3, motion: Vector3, sweep_fraction := -1.0) -> Dictionary:
	_query.transform = Transform3D(Basis.IDENTITY, start)
	_query.motion = Vector3.ZERO
	# cast_motion 忽略起点已经重叠的对象。
	var hit := space.get_rest_info(_query)
	var first := 0.0
	if hit.is_empty():
		_query.motion = motion
		var bounds := space.cast_motion(_query)
		first = 1.0
		if bounds.size() == 2 and bounds[0] < 1.0:
			first = bounds[1]
			_query.motion = Vector3.ZERO
			_query.transform = Transform3D(Basis.IDENTITY, start + motion * first)
			hit = space.get_rest_info(_query)
	# 球扫末端的半球会越过束端，不能让 1.9 m 的半径变成额外射程。
	if not hit.is_empty() and sweep_fraction >= 0.0 and (hit.point - start).dot(motion) > motion.length_squared():
		hit = {}
		first = 1.0
	if not hit.is_empty():
		hit = {"position": hit.point, "collider": instance_from_id(hit.collider_id)}
	for i in _missiles.size():
		var missile := _missiles[i]
		if missile.spent:
			continue
		var centre := missile.global_position
		var relative := motion
		if sweep_fraction < 0.0:
			relative -= _motions[i]
		else:
			centre = missile.previous_position.lerp(centre, sweep_fraction)
		var time := _intercept_time(start - centre, relative)
		if time > first or (time == first and not hit.is_empty()):
			continue
		if sweep_fraction < 0.0:
			centre += _motions[i] * time
		var normal := (start + motion * time - centre).normalized()
		var point := centre + normal * Missile.INTERCEPT_RADIUS
		if sweep_fraction >= 0.0 and (point - start).dot(motion) > motion.length_squared():
			continue
		first = time
		hit = {"position": point, "collider": missile, "centre": centre}
	if hit.has("centre"):
		hit.collider.global_position = hit.centre
	return hit


# 两球同一物理步内首次相交的时间比例。相对起点已经在半径内时立即命中。
func _intercept_time(offset: Vector3, relative: Vector3) -> float:
	var c := offset.length_squared() - _intercept_radius_squared
	if c <= 0.0:
		return 0.0
	var b := offset.dot(relative)
	if b >= 0.0:
		return INF
	var a := relative.length_squared()
	# 用最近点计算弦长，避免 800 m 远处擦边时两个大数相减损失精度。
	var closest := -b / a
	var half_chord_sq := _intercept_radius_squared - (offset + relative * closest).length_squared()
	if half_chord_sq < 0.0:
		return INF
	return closest - sqrt(half_chord_sq / a)
