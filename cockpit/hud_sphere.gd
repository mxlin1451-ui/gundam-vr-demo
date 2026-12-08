extends Node3D
## Spherical marker layer (far HUD). Markers sit on a sphere of hud_radius around this node,
## which is the seat eye reference. Reads target positions only; never writes flight state.
## 图形只使用可替换的 Texture2D；无贴图时隐藏，不生成占位 UI 图案。

const TARGET_GROUP := &"hud_target"
const AimSettings = preload("res://cockpit/aim_settings.gd")
const FlightInput = preload("res://debug_flight/flight_input.gd")

@export var flight_input: FlightInput
@export var aim_settings: AimSettings = preload("res://cockpit/aim_settings.tres")
@export var hud_radius: float = 2.0
@export var radar_range: float = 1000.0
@export var aim_direction: Vector3 = Vector3.FORWARD
@export var locked_target_name: StringName = &""
@export var show_deadzone: bool = true
@export_group("HUD Art / Transparent Textures")
@export var center_texture: Texture2D
@export var reticle_texture: Texture2D
@export var deadzone_texture: Texture2D
@export var roll_texture: Texture2D
@export var frame_texture: Texture2D
@export var lock_texture: Texture2D
## 箭头素材默认朝上，运行时旋转指向目标。
@export var arrow_texture: Texture2D
@export_group("HUD Art / Size in Metres")
@export var center_size := Vector2(0.05, 0.05)
@export var reticle_size := Vector2(0.12, 0.12)
@export var roll_size := Vector2(0.6, 0.02)
@export var frame_size := Vector2(0.12, 0.12)
@export var lock_size := Vector2(0.2, 0.2)
@export var arrow_size := Vector2(0.08, 0.14)

var _mats: Dictionary = {}
var _markers: Array[Node3D] = []
var _arrows: Array[MeshInstance3D] = []
var _center: MeshInstance3D
var _reticle: MeshInstance3D
var _deadzone: MeshInstance3D
var _roll_scale: MeshInstance3D
var _deadzone_geometry_key := Vector3.ZERO


func _ready() -> void:
	_center = _quad(center_size, &"center", Color.WHITE)
	_reticle = _quad(reticle_size, &"reticle", Color.WHITE)
	_roll_scale = _quad(roll_size, &"roll", Color.WHITE)
	_deadzone = MeshInstance3D.new()
	for node in [_center, _reticle, _roll_scale, _deadzone]:
		add_child(node)
	_update_art()
	_place(_center, Vector3.FORWARD)
	var pitch := deg_to_rad(25.0)
	_place(_roll_scale, Vector3(0.0, sin(pitch), -cos(pitch)))


func _process(_delta: float) -> void:
	_update_art()
	_place(_center, Vector3.FORWARD)
	var pitch := deg_to_rad(25.0)
	_place(_roll_scale, Vector3(0.0, sin(pitch), -cos(pitch)))
	_place(_reticle, current_aim_direction())
	_reticle.visible = reticle_texture != null and (flight_input == null or (flight_input.controls_enabled and flight_input.saber_stance < 0.5))
	_update_targets()


func _update_targets() -> void:
	var targets := get_tree().get_nodes_in_group(TARGET_GROUP)
	_ensure_pool(targets.size())
	for i in _markers.size():
		_markers[i].visible = false
		_arrows[i].visible = false
	var half := _deadzone_half()
	for i in targets.size():
		var target := targets[i] as Node3D
		var rel := to_local(target.global_position)
		var distance := rel.length()
		if distance <= 0.0 or distance > radar_range:
			continue
		var dir := rel / distance
		var locked := target.name == locked_target_name
		var inside := in_deadzone(dir, half)
		if inside or (locked and dir.z < 0.0):
			var marker := _markers[i]
			_place(marker, dir)
			marker.visible = true
			var frame := marker.get_node("Frame") as Node3D
			frame.visible = not locked and frame_texture != null
			var lock := marker.get_node("Lock") as Node3D
			lock.visible = locked and lock_texture != null
			var label := marker.get_node("Label") as Label3D
			label.text = "%d m" % roundi(distance)
		if not inside:
			var edge := edge_point(dir, half)
			var arrow := _arrows[i]
			_place(arrow, dir_from_screen(edge), atan2(-edge.x, edge.y))
			arrow.visible = arrow_texture != null


## 准星射线上距离 distance 处的世界坐标，供武器弹道取第二点。
func get_aim_point(distance: float) -> Vector3:
	return global_position + global_basis * current_aim_direction() * distance


func current_aim_direction() -> Vector3:
	# 武器直接读取本物理步输入，不依赖 HUD 的渲染帧更新顺序。
	return flight_input.aim_direction if flight_input != null else aim_direction.normalized()


func _ensure_pool(count: int) -> void:
	while _markers.size() < count:
		var marker := Node3D.new()
		var frame := _quad(frame_size, &"frame", Color.WHITE)
		frame.name = "Frame"
		var lock := _quad(lock_size, &"lock", Color.WHITE)
		lock.name = "Lock"
		lock.visible = false
		var label := Label3D.new()
		label.name = "Label"
		label.pixel_size = 0.001
		label.font_size = 32
		label.position = Vector3(0.12, -0.12, 0.0)
		label.modulate = Color(0.65, 0.93, 1.0)
		marker.add_child(frame)
		marker.add_child(lock)
		marker.add_child(label)
		add_child(marker)
		_markers.append(marker)
		var arrow := _quad(arrow_size, &"arrow", Color.WHITE)
		arrow.visible = false
		add_child(arrow)
		_arrows.append(arrow)


## 只生成贴图的球面承载网格与 UV；矩形框图案来自美术贴图。
func _deadzone_mesh() -> ArrayMesh:
	var half := _deadzone_half()
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	const STEPS := 16
	for y in STEPS + 1:
		for x in STEPS + 1:
			var uv := Vector2(float(x), float(y)) / STEPS
			uvs.append(uv)
			vertices.append(dir_from_screen(Vector2((uv.x * 2.0 - 1.0) * half.x, (1.0 - uv.y * 2.0) * half.y)) * hud_radius)
	for y in STEPS:
		for x in STEPS:
			var a := y * (STEPS + 1) + x
			indices.append_array(PackedInt32Array([a, a + 1, a + STEPS + 1, a + 1, a + STEPS + 2, a + STEPS + 1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat(&"deadzone", Color.WHITE))
	return mesh


func _deadzone_half() -> Vector2:
	return aim_settings.deadzone_half() if aim_settings != null else Vector2(0.48, 0.3)


func _texture_for(key: StringName) -> Texture2D:
	match key:
		&"center": return center_texture
		&"reticle": return reticle_texture
		&"deadzone": return deadzone_texture
		&"roll": return roll_texture
		&"frame": return frame_texture
		&"lock": return lock_texture
		&"arrow": return arrow_texture
	return null


func _update_art() -> void:
	for key in _mats:
		var mat: StandardMaterial3D = _mats[key]
		mat.albedo_texture = _texture_for(key)
		# 空资源必须透明，不能退回显示实心 Quad。
		var color: Color = mat.get_meta(&"tint")
		mat.albedo_color = color if mat.albedo_texture != null else Color(0, 0, 0, 0)
	_center.visible = center_texture != null
	_roll_scale.visible = roll_texture != null
	_deadzone.visible = show_deadzone and deadzone_texture != null
	var half := _deadzone_half()
	var geometry_key := Vector3(half.x, half.y, hud_radius)
	if _deadzone.mesh == null or geometry_key != _deadzone_geometry_key:
		_deadzone.mesh = _deadzone_mesh()
		_deadzone_geometry_key = geometry_key


func _place(node: Node3D, dir: Vector3, spin: float = 0.0) -> void:
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
	node.transform = Transform3D(Basis.looking_at(dir, up) * Basis(Vector3.BACK, spin), dir * hud_radius)


func _quad(size: Vector2, key: StringName, color: Color) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = size
	mesh.material = _mat(key, color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.visible = _texture_for(key) != null
	return node


func _mat(key: StringName, color: Color) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = _material(color)
		_mats[key].albedo_texture = _texture_for(key)
		if _texture_for(key) == null:
			_mats[key].albedo_color = Color(0, 0, 0, 0)
	return _mats[key]


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.set_meta(&"tint", color)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


## Projection onto the depth plane: x = d.x / depth, y = d.y / depth, depth = forward component.
## Behind the seat there is no projection, so the raw screen-plane direction is returned.
static func screen_of(dir: Vector3) -> Vector2:
	var depth := -dir.z
	if depth > 0.0:
		return Vector2(dir.x, dir.y) / depth
	return Vector2(dir.x, dir.y)


static func in_deadzone(dir: Vector3, half: Vector2) -> bool:
	if dir.z >= 0.0:
		return false
	var p := screen_of(dir)
	return absf(p.x) <= half.x and absf(p.y) <= half.y


## Where the ray from the centre through dir leaves the DeadZone rectangle.
static func edge_point(dir: Vector3, half: Vector2) -> Vector2:
	var v := screen_of(dir)
	if v.is_zero_approx():
		v = Vector2.UP
	var t := INF
	if absf(v.x) > 0.0:
		t = minf(t, half.x / absf(v.x))
	if absf(v.y) > 0.0:
		t = minf(t, half.y / absf(v.y))
	return v * t


static func dir_from_screen(p: Vector2) -> Vector3:
	return Vector3(p.x, p.y, -1.0).normalized()
