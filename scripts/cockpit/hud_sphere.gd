extends Node3D
## Spherical marker layer (far HUD). Markers sit on a sphere of hud_radius around this node,
## anchored to the cockpit. Reads target positions only; never writes flight state.
## 图形只使用可替换的 Texture2D；无贴图时隐藏，不生成占位 UI 图案。

const Tracker = preload("res://scripts/cockpit/target_tracker.gd")
const TargetMarker = preload("res://scripts/cockpit/hud_target_marker.gd")
const LockTransition = preload("res://Tscn/cockpit/lock_transition.tscn")
const AimSettings = preload("res://scripts/cockpit/aim_settings.gd")
const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")

@export var flight_input: FlightInput
@export var aim_settings: AimSettings
@export var hud_radius: float = 2.0
@export var tracker: Tracker
@export var aim_direction: Vector3 = Vector3.FORWARD
@export var show_deadzone: bool = true
## 机体刚体，用于读取速度（SPEED 动画）；为空时速度按 0 处理。
@export var body: RigidBody3D
## 中央准星和内侧双曲线随机体同向滚转。最外侧弧形刻度固定在座舱内。
@export var rotating_reticle: MeshInstance3D
@export var animations: Array[HudAnimation] = []
@export_group("HUD Art / Transparent Textures")
@export var center_texture: Texture2D
@export var reticle_texture: Texture2D
@export var deadzone_texture: Texture2D
@export var roll_texture: Texture2D
@export var frame_texture: Texture2D
@export var lock_texture: Texture2D
@export var tracking_texture: Texture2D
@export var locked_reticle_texture: Texture2D
## 箭头素材默认朝上，运行时旋转指向目标。
@export var arrow_texture: Texture2D
@export_group("HUD Art / Size in Metres")
@export var center_size := Vector2(0.05, 0.05)
@export var reticle_size := Vector2(0.23, 0.23)
@export var roll_size := Vector2(0.6, 0.02)
@export var frame_size := Vector2(0.08, 0.07)
@export var lock_size := Vector2(0.2, 0.2)
@export var melee_lock_size := Vector2(0.5, 0.5)
@export var arrow_size := Vector2(0.12, 0.12)
@export var arrow_flash_color := Color("#FF5A5A")
@export_range(0.0, 12.0) var arrow_flash_hz := 3.0
var _arrow_phase := 0.0

var _mats: Dictionary = {}
var _markers: Array[TargetMarker] = []
var _primary: Node3D
var _double_v: MeshInstance3D
var _subject: Node3D
var _center: MeshInstance3D
var _reticle: MeshInstance3D
var _deadzone: MeshInstance3D
var _roll_scale: MeshInstance3D
var _deadzone_geometry_key := Vector3.ZERO
var _last_attitude := Basis.IDENTITY
var _pitch_deg := 0.0
var _anim_phase := PackedFloat32Array()
var _anim_frame := PackedInt32Array()


func _ready() -> void:
	var settings := _resolve_aim_settings()
	var half := Vector2.ZERO
	for path in ["SmSideWindowLDots", "SmSideWindowRDots"]:
		var dots := get_node_or_null(path) as MeshInstance3D
		if dots == null or dots.mesh == null:
			continue
		for vertex in dots.mesh.get_faces():
			var point := dots.transform * vertex
			if point.z < -0.001:
				half = half.max(screen_of(point).abs())
	if settings != null and half.x > 0.0 and half.y > 0.0:
		aim_settings = settings.duplicate()
		aim_settings.window_half = half
		if flight_input != null:
			flight_input.aim_settings = aim_settings
	var assets := GameAssets.default_assets()
	if assets != null and tracker != null:
		if reticle_texture == null:
			reticle_texture = assets.reticle_texture
		if frame_texture == null:
			frame_texture = assets.frame_texture
		if lock_texture == null:
			lock_texture = assets.lock_texture
		if tracking_texture == null:
			tracking_texture = assets.tracking_texture
		if locked_reticle_texture == null:
			locked_reticle_texture = assets.locked_reticle_texture
		if arrow_texture == null:
			arrow_texture = assets.arrow_texture
	_center = _quad(center_size, &"center", Color.WHITE)
	_reticle = _quad(reticle_size * (512.0 / 286.0), &"reticle", Color.WHITE)
	_roll_scale = _quad(roll_size, &"roll", Color.WHITE)
	_deadzone = MeshInstance3D.new()
	for node in [_center, _reticle, _roll_scale, _deadzone]:
		add_child(node)
	if tracker != null:
		_setup_targets()
	_update_art()
	_place(_center, Vector3.FORWARD)
	_update_roll_scale()
	if body != null:
		_last_attitude = body.global_basis.orthonormalized()
	_anim_phase.resize(animations.size())
	_anim_phase.fill(0.0)
	_anim_frame.resize(animations.size())
	_anim_frame.fill(-1)


func _process(delta: float) -> void:
	_arrow_phase = fposmod(_arrow_phase + delta * arrow_flash_hz, 1.0) if arrow_flash_hz > 0.0 else 0.0
	_update_art()
	_place(_center, Vector3.FORWARD)
	_update_roll_scale()
	var direction := flight_input.aim_direction if flight_input != null else aim_direction.normalized()
	var active := flight_input == null or (flight_input.controls_enabled and flight_input.saber_stance < 0.5
		and (not flight_input.xr_active or flight_input.aim_pose_valid))
	_reticle.visible = reticle_texture != null and active
	if tracker != null:
		_update_targets(delta, direction if active else Vector3.ZERO)
	_place(_reticle, current_aim_direction())
	_update_animations(delta)


## 按各层动画类型切换材质贴图：TIME 按秒、SPEED 按速度累积相位、PITCH 按俯仰角选帧。
func _update_animations(delta: float) -> void:
	var speed_ratio := body.linear_velocity.length() * 3.6 / 1000.0 if body != null else 0.0
	# 累积机体局部 X 轴转角，越过天顶不会倒放，座椅偏航不参与。
	if body != null:
		var attitude := body.global_basis.orthonormalized()
		var step := _last_attitude.transposed() * attitude
		_pitch_deg += rad_to_deg(atan2(-step.z.y, step.z.z))
		_last_attitude = attitude
	else:
		_pitch_deg = rad_to_deg(asin(clampf(-global_basis.z.y, -1.0, 1.0)))
	for i in animations.size():
		var anim: HudAnimation = animations[i]
		if anim == null or anim.material == null or anim.frames.is_empty():
			continue
		var count := anim.frames.size()
		var frame := 0
		match anim.playback:
			HudAnimation.Playback.TIME:
				_anim_phase[i] = fposmod(_anim_phase[i] + delta * anim.frame_rate, count)
				frame = floori(_anim_phase[i])
			HudAnimation.Playback.SPEED:
				_anim_phase[i] = fposmod(_anim_phase[i] + delta * anim.frame_rate * speed_ratio, count)
				frame = floori(_anim_phase[i])
			HudAnimation.Playback.PITCH:
				frame = HudAnimation.pitch_frame(_pitch_deg, anim.pitch_cycle_deg, count)
		if frame != _anim_frame[i]:
			_anim_frame[i] = frame
			anim.material.albedo_texture = anim.frames[frame]


func _setup_targets() -> void:
	for i in Tracker.MAX_TARGETS:
		var marker := TargetMarker.new()
		marker.setup(self)
		add_child(marker)
		_markers.append(marker)
	_primary = LockTransition.instantiate()
	add_child(_primary)
	for sprite in [_primary.melee, _primary.subject_mark, _primary.transition]:
		sprite.modulate = Color.WHITE
	_primary.melee.external_clock = true
	_primary.subject_mark.texture = tracking_texture
	_primary.hide()
	_double_v = _quad(lock_size * (0.48 * 512.0 / 146.0), &"tracking", Color.WHITE)
	_double_v.sorting_offset = 0.002
	add_child(_double_v)
	_double_v.hide()


func returning_to_range() -> bool:
	return not _primary.in_melee and _primary.transition.is_playing() and _primary.transition.animation != _primary.AIM


func _update_targets(delta: float, aim: Vector3) -> void:
	var half := _deadzone_half()
	var axis := flight_input.target_switch.x if flight_input != null else 0.0
	if flight_input != null and flight_input.aim_pose_valid and not aim.is_zero_approx() and (tracker.state == Tracker.State.LOCKED or tracker.switching):
		aim = flight_input.unbounded_aim
	tracker.advance(delta, self, aim, axis, _primary.melee.is_visible_in_tree(), returning_to_range())
	if _subject != tracker.subject or (tracker.subject == null and (_primary.is_locked or _primary.in_melee)):
		_primary.reset_ranged()
		_subject = tracker.subject
	_primary.set_melee(tracker.in_melee)
	var locked := tracker.state == Tracker.State.LOCKED
	if locked and not _primary.is_locked:
		if tracker.in_melee:
			_primary.complete_melee_lock()
		else:
			_primary.complete_ranged_lock()
	var animated: bool = tracker.in_melee or _primary.transition.is_playing()
	var show_primary := false
	var show_v := false
	for i in _markers.size():
		var entry := tracker.contacts[i]
		var marker := _markers[i]
		if entry.source == null or entry.direction.is_zero_approx():
			marker.hide()
			continue
		var primary := entry.source == tracker.subject
		marker.display(self, entry, primary, primary and animated, half)
		if not primary or entry.direction.z >= 0.0:
			continue
		show_primary = animated
		if animated:
			_place(_primary, entry.direction)
			_primary.scale = Vector3.ONE * (melee_lock_size.x / (386.0 * _primary.melee.pixel_size))
		# 主体双 V 独立于完成帧。远程追踪时仅在框内向下归位。
		show_v = not animated and tracking_texture != null
		if show_v:
			_place(_double_v, entry.direction)
			var progress := 1.0 if locked else clampf(tracker.elapsed / Tracker.HOLD, 0.0, 1.0)
			_double_v.position += _double_v.basis.y * lock_size.y * 0.1 * (1.0 - progress)
	_primary.visible = show_primary
	_double_v.visible = show_v
	_reticle.visible = _reticle.visible and not animated
	if locked and locked_reticle_texture != null:
		_mats[&"reticle"].albedo_texture = locked_reticle_texture


func begin_sweep() -> void:
	if tracker != null:
		tracker.sweeping = true


func end_sweep() -> void:
	if tracker != null:
		tracker.sweeping = false


## 准星射线上距离 distance 处的世界坐标，供武器弹道取第二点。
func get_aim_point(distance: float) -> Vector3:
	return global_position + global_basis * current_aim_direction() * distance


func current_aim_direction() -> Vector3:
	# 武器直接读取本物理步输入，不依赖 HUD 的渲染帧更新顺序。
	var aim := flight_input.aim_direction if flight_input != null else aim_direction.normalized()
	return tracker.assisted_direction(aim) if tracker != null else aim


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
	var settings := _resolve_aim_settings()
	return settings.deadzone_half() if settings != null else Vector2(0.48, 0.3)


## 与飞控共用同一份配置：显式优先，其次跟随 flight_input，最后取素材配置。
## 结果缓存到字段，保证 HUD 与飞控持有同一实例。
func _resolve_aim_settings() -> AimSettings:
	if aim_settings == null and flight_input != null:
		aim_settings = flight_input.resolve_aim_settings()
	if aim_settings == null:
		var source := GameAssets.default_assets()
		aim_settings = source.aim_settings as AimSettings if source != null else null
	return aim_settings


func _texture_for(key: StringName) -> Texture2D:
	match key:
		&"center": return center_texture
		&"reticle": return reticle_texture
		&"deadzone": return deadzone_texture
		&"roll": return roll_texture
		&"frame": return frame_texture
		&"lock": return lock_texture
		&"tracking": return tracking_texture
		&"arrow": return arrow_texture
	return null


func _update_art() -> void:
	for key in _mats:
		var mat: StandardMaterial3D = _mats[key]
		mat.albedo_texture = _texture_for(key)
		# 空资源必须透明，不能退回显示实心 Quad。
		var color: Color = mat.get_meta(&"tint")
		if key == &"arrow" and _arrow_phase >= 0.5:
			color = arrow_flash_color
		mat.albedo_color = color if mat.albedo_texture != null else Color(0, 0, 0, 0)
	_center.visible = center_texture != null
	_roll_scale.visible = roll_texture != null
	_deadzone.visible = show_deadzone and deadzone_texture != null
	var half := _deadzone_half()
	var geometry_key := Vector3(half.x, half.y, hud_radius)
	if _deadzone.mesh == null or geometry_key != _deadzone_geometry_key:
		_deadzone.mesh = _deadzone_mesh()
		_deadzone_geometry_key = geometry_key


## 滚转刻度：零点始终指向世界上方在座舱中的方向，刻度随机体倾斜转动。
func _update_roll_scale() -> void:
	var roll := roll_angle()
	if rotating_reticle != null:
		# roll 是世界上方在座舱内的角度。坡度线随实际机体滚转同向转动。
		rotating_reticle.rotation.z = -roll
	var pitch := deg_to_rad(25.0)
	var dir := Basis(Vector3.BACK, roll) * Vector3(0.0, sin(pitch), -cos(pitch))
	_place(_roll_scale, dir, roll)


func roll_angle() -> float:
	var up := (body.global_basis if body != null else global_basis).inverse() * Vector3.UP
	return atan2(-up.x, up.y)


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
