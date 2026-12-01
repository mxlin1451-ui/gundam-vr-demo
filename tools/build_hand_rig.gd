# 从 柯西高达.fbx 提取左右手 Mesh 与完整骨架，生成两份单手场景：
#   debug_rig/hand_rig_L.tscn、debug_rig/hand_rig_R.tscn
# 每份是一个 Skeleton3D（完整骨骼，rest 姿态）+ 只含该侧手部三角面的蒙皮网格。
# 运行（在项目根目录）：
#   Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/build_hand_rig.gd
# 原模型手指与前臂权重都写在同一个 "arm" 网格上，这里按骨骼权重筛出手部三角面，再按 x 符号分左右。
extends SceneTree

const FBX_PATH := "res://Model/柯西高达.fbx"
const OUT_DIR := "res://debug_rig"
const SOURCE_MESH_NAME := "arm"
const HAND_BONE_PATTERN := "(?i)(hand|finger)"
# 顶点上手部骨骼权重之和 >= 该值时视为手部顶点；三角面需至少 2 个顶点为手部。
const HAND_WEIGHT_THRESHOLD := 0.5


func _init() -> void:
	quit(_build())


func _build() -> int:
	var ps := load(FBX_PATH) as PackedScene
	if ps == null:
		push_error("无法加载 FBX：" + FBX_PATH)
		return 1
	var root := ps.instantiate()
	var src_skel := root.find_child("Skeleton3D", true, false) as Skeleton3D
	var src_mesh := root.find_child(SOURCE_MESH_NAME, true, false) as MeshInstance3D
	if src_skel == null or src_mesh == null or src_mesh.mesh == null or src_mesh.skin == null:
		push_error("FBX 中缺少 Skeleton3D 或带蒙皮的 %s 网格" % SOURCE_MESH_NAME)
		return 1

	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	for side in ["L", "R"]:
		var sign_x := 1.0 if side == "L" else -1.0
		var hand_mesh := _extract_hand_mesh(src_mesh, sign_x, side)
		if hand_mesh == null:
			return 1
		var mesh_path := "%s/hand_mesh_%s.res" % [OUT_DIR, side]
		if ResourceSaver.save(hand_mesh, mesh_path) != OK:
			push_error("保存失败：" + mesh_path)
			return 1
		var rig := _make_rig(src_skel, src_mesh.skin, hand_mesh, side)
		var packed := PackedScene.new()
		if packed.pack(rig) != OK:
			push_error("打包场景失败：" + side)
			return 1
		var scene_path := "%s/hand_rig_%s.tscn" % [OUT_DIR, side]
		if ResourceSaver.save(packed, scene_path) != OK:
			push_error("保存场景失败：" + scene_path)
			return 1
		print("OK %s 手 AABB=%s -> %s" % [side, hand_mesh.get_aabb(), scene_path])
	root.free()
	return 0


func _extract_hand_mesh(src: MeshInstance3D, sign_x: float, side: String) -> ArrayMesh:
	var mesh := src.mesh as ArrayMesh
	if mesh == null or mesh.get_surface_count() != 1:
		push_error("%s 网格应只有一个 surface" % SOURCE_MESH_NAME)
		return null
	var skin := src.skin
	var arrays := mesh.surface_get_arrays(0)
	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones := arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights := arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	var src_indices = arrays[Mesh.ARRAY_INDEX]
	var vcount := verts.size()

	var hand_re := RegEx.new()
	hand_re.compile(HAND_BONE_PATTERN)
	var hand_bind := {}
	for i in skin.get_bind_count():
		if hand_re.search(skin.get_bind_name(i)) != null:
			hand_bind[i] = true

	var is_hand := PackedByteArray()
	is_hand.resize(vcount)
	for v in vcount:
		var w := 0.0
		for k in 4:
			if hand_bind.has(bones[v * 4 + k]):
				w += weights[v * 4 + k]
		is_hand[v] = 1 if w >= HAND_WEIGHT_THRESHOLD else 0

	var tri_total: int = (src_indices.size() if src_indices != null else vcount) / 3
	var remap := {}
	var kept_verts: Array[int] = []
	var new_indices := PackedInt32Array()
	for t in tri_total:
		var ids: Array[int] = []
		for c in 3:
			ids.append(src_indices[t * 3 + c] if src_indices != null else t * 3 + c)
		var hand_count := 0
		for id in ids:
			hand_count += is_hand[id]
		if hand_count < 2:
			continue
		var cx := (verts[ids[0]].x + verts[ids[1]].x + verts[ids[2]].x) / 3.0
		if cx * sign_x <= 0.0:
			continue
		for id in ids:
			if not remap.has(id):
				remap[id] = kept_verts.size()
				kept_verts.append(id)
			new_indices.append(remap[id])

	if new_indices.is_empty():
		push_error("%s 手未筛选出三角面" % side)
		return null

	var out_arrays := []
	out_arrays.resize(Mesh.ARRAY_MAX)
	for t in Mesh.ARRAY_MAX:
		if t == Mesh.ARRAY_INDEX or arrays[t] == null:
			continue
		var src_arr = arrays[t]
		var stride: int = src_arr.size() / vcount
		var dst = src_arr.slice(0, 0)
		for id in kept_verts:
			for k in stride:
				dst.append(src_arr[id * stride + k])
		out_arrays[t] = dst
	out_arrays[Mesh.ARRAY_INDEX] = new_indices

	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out_arrays)
	out.surface_set_material(0, src.get_active_material(0))
	print("%s 手顶点 %d，三角面 %d" % [side, kept_verts.size(), new_indices.size() / 3])
	return out


func _make_rig(src_skel: Skeleton3D, skin: Skin, hand_mesh: ArrayMesh, side: String) -> Skeleton3D:
	# 复制完整骨架（骨骼名、父子关系、rest 变换），不带原模型的其他网格。
	var sk := Skeleton3D.new()
	sk.name = "HandSkeleton_" + side
	var n := src_skel.get_bone_count()
	for i in n:
		sk.add_bone(src_skel.get_bone_name(i))
	for i in n:
		sk.set_bone_parent(i, src_skel.get_bone_parent(i))
		sk.set_bone_rest(i, src_skel.get_bone_rest(i))
	sk.reset_bone_poses()

	var mi := MeshInstance3D.new()
	mi.name = "HandMesh"
	mi.mesh = hand_mesh
	mi.skin = skin
	# 蒙皮网格剔除用的是原始网格 AABB；把它放在骨架局部的大包围盒里，避免手在视野内被误剔除。
	mi.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2))
	sk.add_child(mi)
	mi.owner = sk
	return sk
