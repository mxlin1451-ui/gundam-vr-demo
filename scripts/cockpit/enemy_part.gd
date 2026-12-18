extends Area3D
## 每个部件保留独立命中身份，雷达仍只看到敌机根节点。
const Combat = preload("res://scripts/weapons/combat.gd")
var unit: Area3D
var skin_mesh: MeshInstance3D
var attachment: BoneAttachment3D
var shape := CollisionShape3D.new()
var weight := 0.5
var detached := false
var velocity := Vector3.ZERO
var _last_joint: Vector3
var _sample_valid := false


func bind(enemy: Area3D, skeleton: Skeleton3D, mesh: MeshInstance3D) -> void:
	unit = enemy
	skin_mesh = mesh
	var part := String(mesh.name)
	var bone_name := part.replace("_", ".")
	if part == "Torso":
		weight = 1.0
		bone_name = "Hips"
	elif part == "HeadArmor":
		bone_name = "Neck"
	elif part.begins_with("Hand") or part.begins_with("Foot"):
		weight = 0.2
	attachment = BoneAttachment3D.new()
	attachment.name = part + "Joint"
	skeleton.add_child(attachment)
	attachment.bone_name = bone_name
	collision_mask = 0
	collision_layer = Combat.ENEMY_LAYER
	monitoring = false
	attachment.add_child(self)
	shape.shape = mesh.mesh.create_convex_shape(true, true)
	shape.transform = skeleton.get_bone_global_rest(attachment.bone_idx).affine_inverse() * mesh.transform
	add_child(shape)


func sample(delta: float) -> void:
	var joint := attachment.global_position
	velocity = (joint - _last_joint) / maxf(delta, 0.00001) if _sample_valid else Vector3.ZERO
	_sample_valid = true
	_last_joint = joint


func sync(active: bool) -> void:
	if not active:
		_sample_valid = false
	elif not _sample_valid:
		velocity = Vector3.ZERO
	collision_layer = Combat.ENEMY_LAYER if active and not detached else 0
	skin_mesh.visible = not detached


func receive_hit(damage: int) -> void:
	if not detached:
		unit.receive_hit(damage)


## 无头渲染器没有注册 SkinReference，直接按当前骨骼姿态烘焙。
static func bake(mesh: MeshInstance3D, skeleton: Skeleton3D) -> ArrayMesh:
	var transforms: Array[Transform3D] = []
	for i in mesh.skin.get_bind_count():
		var bone := skeleton.find_bone(mesh.skin.get_bind_name(i))
		if bone < 0:
			bone = mesh.skin.get_bind_bone(i)
		transforms.append(skeleton.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(i))
	var baked := ArrayMesh.new()
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var stride := bones.size() / points.size()
		for i in points.size():
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			for j in range(i * stride, (i + 1) * stride):
				if weights[j] <= 0.0:
					continue
				var pose := transforms[bones[j]]
				p += (pose * points[i]) * weights[j]
				n += (pose.basis * normals[i]) * weights[j]
			points[i] = p
			normals[i] = n.normalized()
		arrays[Mesh.ARRAY_BONES] = null
		arrays[Mesh.ARRAY_WEIGHTS] = null
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		baked.surface_set_material(surface, mesh.get_active_material(surface))
	return baked
