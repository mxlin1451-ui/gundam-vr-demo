@tool
class_name ArmController
extends Node3D
## Targets and public poses are in this node's cockpit space (metres).
## No input polling: the adapter supplies only two raw Transform3D values.

@export_group("素材")
## 集中素材配置；留空时从 resource/config/game_assets.tres 读取默认素材。
@export var assets: GameAssets:
	set(value):
		assets = value
		_watch_assets()
		_queue_editor_refresh()
@export_group("尺寸与安装")
## 手臂模型场景，需包含现有命名约定的 Skeleton3D、手臂、步枪和盾牌网格。
## 留空时从素材配置读取；更换后会重建骨架。
@export var model_scene: PackedScene:
	set(value):
		model_scene = value
		_queue_editor_refresh()
## 肩→肘→腕的总长度，单位：米。同步缩放骨架和蒙皮网格，保留上臂与前臂比例。
## 静止手腕偏移随臂长等比缩放；不改变肩点位置。手柄位移由 XR 适配器按玩家臂长换算。
@export_range(0.1, 2.0) var arm_length_m: float = 0.65:
	set(value):
		arm_length_m = value
		_queue_editor_refresh()
## 左肩关节在 ArmRig 局部空间的位置，单位：米；−X 向左、+Y 向上、−Z 向前。
## 改变左臂的安装位置，不改变臂长；右肩需单独设置。
@export var left_shoulder := Vector3(-0.2, -0.25, 0.0):
	set(value):
		left_shoulder = value
		_queue_editor_refresh()
## 右肩关节在 ArmRig 局部空间的位置，单位：米；+X 向右、+Y 向上、−Z 向前。
## 改变右臂的安装位置，不改变臂长；左肩需单独设置。
@export var right_shoulder := Vector3(0.2, -0.25, 0.0):
	set(value):
		right_shoulder = value
		_queue_editor_refresh()
@export_group("初始姿态")
## 静止手腕相对肩点的目标偏移，以臂长为单位：实际偏移 = 此值 × Arm Length M。
## 右臂使用原值，左臂镜像 X；X 为正时双手向外，Y 为负时向下，Z 越负越向前。
## 只用于静止姿态和编辑器预览；最终位置仍受 IK 和关节限位约束，追踪目标不使用此偏移。
@export var rest_wrist_ratio := Vector3(0.06, -0.15, -0.45) / 0.65:
	set(value):
		rest_wrist_ratio = value
		_queue_editor_refresh()
## 前臂模型在 IK 参考姿态下的中立扭转角，单位：度；绕前臂自身纵轴旋转。
## 左臂使用此值，右臂镜像符号；调节它可修正初始前臂/盾牌朝向，手部同步跟随。
## 手柄零扭转对应此姿态；Min/Max 是相对此姿态的增量，不是世界或骨骼 XYZ 欧拉角。
@export_range(-180.0, 180.0) var twist_neutral_degrees: float = 0.0:
	set(value):
		twist_neutral_degrees = value
		_queue_editor_refresh()

## 手掌的固定滚转偏移，单位：度；右手自动使用相反符号，−90° 使默认姿态的双掌朝内。
## 用于调整模型握持朝向，不是前臂扭转限位，也不会改变飞控 Roll 输入。
@export_range(-180.0, 180.0) var hand_roll_degrees: float = -90.0:
	set(value):
		hand_roll_degrees = value
		_rifle_alignment_valid = false
		_queue_editor_refresh()

## 初始手柄朝向（度），右手镜像 Y/Z；只影响初始姿态，不改追踪输入。
@export var rest_hand_degrees := Vector3.ZERO:
	set(value):
		rest_hand_degrees = value
		_queue_editor_refresh()

@export_group("关节限位")
@export_subgroup("肘与伸展")
## 成对设置肘部弯曲起止角；自动排序，避免最小值超过最大值。
@export var elbow_limits_degrees: Vector2:
	get: return Vector2(elbow_min_degrees, elbow_max_degrees)
	set(value):
		elbow_min_degrees = clampf(minf(value.x, value.y), 0.0, 170.0)
		elbow_max_degrees = clampf(maxf(value.x, value.y), elbow_min_degrees, 175.0)
## 成对设置肩腕距离/臂长的 Min/Max；最终范围同时受肘部限位约束，见预览读数。
@export var reach_limits_ratio: Vector2:
	get: return Vector2(reach_min_ratio, reach_max_ratio)
	set(value):
		reach_min_ratio = clampf(minf(value.x, value.y), 0.01, 0.99)
		reach_max_ratio = clampf(maxf(value.x, value.y), reach_min_ratio, 0.99)
## 肘部最小弯曲角，单位：度；0° 表示完全伸直。
## 增大后手臂始终保留一定弯曲，最远可达距离缩短；不得大于 Elbow Max Degrees。
@export_range(0.0, 170.0) var elbow_min_degrees: float = 0.0:
	set(value):
		elbow_min_degrees = value
		_queue_editor_refresh()
## 肘部最大弯曲角，单位：度；数值越大允许折叠得越紧，手腕可以更靠近肩点。
## 实际最近距离还受 Reach Min Ratio 限制；不得小于 Elbow Min Degrees。
@export_range(0.0, 175.0) var elbow_max_degrees: float = 150.0:
	set(value):
		elbow_max_degrees = value
		_queue_editor_refresh()
@export_subgroup("肩部活动锥")
## 左肘优先弯曲的方向，使用 ArmRig 局部坐标；右臂自动镜像 X。
## X 为负偏外、Y 为负偏下；例如 (−0.4, −1, 0) 为向下偏外。
## 只使用方向，不是肘点位置；向量长度无影响，不能为零。IK 会投影此方向并服从关节限位。
@export var left_elbow_pole := Vector3(-0.4, -1.0, 0.0):
	set(value):
		left_elbow_pole = value
		_queue_editor_refresh()

## 上臂相对 Shoulder Cone Axis 的最大偏离角（活动锥半角），单位：度。
## 增大可扩大上臂摆动范围；仍受肩点前半空间限制，不能仅靠此值开放向后伸臂。
@export_range(1.0, 179.0) var shoulder_cone_degrees: float = 110.0:
	set(value):
		shoulder_cone_degrees = value
		_queue_editor_refresh()
## 肩部活动锥的中心方向，使用 ArmRig 局部坐标；默认 (0, −1, 0) 指向下方。
## (0, 0, −1) 指向前方；改变它会改变上臂允许摆动的区域。左右共用此方向，不镜像 X。
## 只使用归一化方向，向量长度无影响，不能为零。
@export var shoulder_cone_axis := Vector3.DOWN:
	set(value):
		shoulder_cone_axis = value
		_queue_editor_refresh()
@export_subgroup("前臂与手腕")
## 相对中立角的扭转 Min/Max，自动排序并保留 0° 中立位。
@export var twist_limits_degrees: Vector2:
	get: return Vector2(twist_min_degrees, twist_max_degrees)
	set(value):
		twist_min_degrees = clampf(minf(value.x, value.y), -179.0, 0.0)
		twist_max_degrees = clampf(maxf(value.x, value.y), 0.0, 179.0)
## 手腕相对求解后的前臂参考姿态允许的俯仰角，范围为 ±此值，单位：度。
## 增大允许手掌上下弯曲更多；不改变手腕目标位置。
@export_range(0.0, 89.0) var wrist_pitch_degrees: float = 70.0:
	set(value):
		wrist_pitch_degrees = value
		_queue_editor_refresh()
## 手腕相对求解后的前臂参考姿态允许的偏航角，范围为 ±此值，单位：度。
## 增大允许手掌左右偏转更多；不改变手腕目标位置。
@export_range(0.0, 89.0) var wrist_yaw_degrees: float = 40.0:
	set(value):
		wrist_yaw_degrees = value
		_queue_editor_refresh()
## 相对前臂中立姿态的扭转下限，单位：度；越负允许负方向扭转更多。
## 例如中立角 30°、Min −45°，左前臂最终下限为 −15°。右臂中立角镜像，增量沿手柄轴取符号。
@export_range(-179.0, 0.0) var twist_min_degrees: float = -135.0:
	set(value):
		twist_min_degrees = value
		_queue_editor_refresh()
## 相对前臂中立姿态的扭转上限，单位：度；越大允许正方向扭转更多。
## 例如中立角 30°、Max 60°，左前臂最终上限为 90°。中立角不占用 Min/Max 活动范围。
@export_range(0.0, 179.0) var twist_max_degrees: float = 135.0:
	set(value):
		twist_max_degrees = value
		_queue_editor_refresh()
## 肩到腕的最远距离与总臂长之比；例如 0.98 表示最多伸到臂长的 98%。
## 减小后更早停止前伸；最终距离也受肘部最小弯曲角限制。不得小于 Reach Min Ratio。
@export_range(0.01, 0.99) var reach_max_ratio: float = 0.98:
	set(value):
		reach_max_ratio = value
		_queue_editor_refresh()
## 肩到腕的最近距离与总臂长之比；例如 0.15 表示至少离肩点 15% 臂长。
## 增大后手腕不能收得太靠近肩点；最终距离也受肘部最大弯曲角限制。不得大于 Reach Max Ratio。
@export_range(0.01, 0.99) var reach_min_ratio: float = 0.15:
	set(value):
		reach_min_ratio = value
		_queue_editor_refresh()
## 角度限位末段的缓冲比例；例如 0.2 表示最后 20% 角度范围逐渐减弱响应。
## 0 表示直接截断；增大后更早进入缓冲，最终角度上限不变。此参数不软化伸展距离限制。
@export_range(0.0, 0.5) var soft_limit_fraction: float = 0.2:
	set(value):
		soft_limit_fraction = value
		_queue_editor_refresh()
@export_range(0.0, 1.0, 0.01) var tau_hand := 0.15
@export_group("武器优先")
## 开启后右手目标先作用于武器，再倒推手腕与手臂；关闭时保持手柄直接驱动手腕。
@export var weapon_first: bool = false
@export_subgroup("步枪")
## 悬停滤抖的基础截止频率（Hz）；越小越稳，越大越跟手。
@export_range(0.05, 10.0, 0.05) var rifle_min_cutoff: float = 0.6
## 速度自适应系数：移动越快截止频率越高，减少挥动延迟。
@export_range(0.0, 5.0, 0.01) var rifle_beta: float = 0.15
## 枪身角速度上限（度/秒），机械阻尼。
@export_range(1.0, 1440.0) var rifle_max_angular_speed_deg: float = 240.0
## 枪身线速度上限（米/秒）。
@export_range(0.1, 20.0) var rifle_max_linear_speed: float = 3.0
@export_subgroup("光剑")
@export_range(0.05, 10.0, 0.05) var saber_min_cutoff: float = 1.0
@export_range(0.0, 5.0, 0.01) var saber_beta: float = 0.85
## 光剑相对肩点的位移增益。
@export_range(0.5, 2.0, 0.05) var saber_reach_gain: float = 1.2
## 光剑相对校准姿态的旋转增益。
@export_range(0.5, 2.0, 0.05) var saber_rotation_gain: float = 1.15
@export_range(1.0, 1440.0) var saber_max_angular_speed_deg: float = 720.0
@export_range(0.1, 20.0) var saber_max_linear_speed: float = 6.0
## 前臂为手腕分担折角的权重：0 只用默认肘极向，1 尽量让前臂对齐握持自然方向。
@export_range(0.0, 1.0, 0.01) var saber_forearm_align_weight: float = 0.6
## 步枪前臂对齐枪轴的权重；1 表示可行时完全共线。
@export_range(0.0, 1.0, 0.01) var rifle_forearm_align_weight: float = 1.0
## 光剑握持前倾角，单位：度；负值让剑尖向下前方前倾（更易前点与下劈），正值上抬。
@export_range(-45.0, 45.0, 0.5) var saber_pitch_offset_degrees: float = -20.0
@export_group("高级设置")
## 渲染包围盒的额外余量，单位：米；用于防止运动中的手臂、步枪或盾牌被错误剔除。
## 增大可减少边缘消失，但会降低剔除效率；不改变模型尺寸、碰撞或关节活动范围。
@export_range(0.1, 10.0) var bounds_margin_m: float = 1.0:
	set(value):
		bounds_margin_m = value
		_queue_editor_refresh()

@export_group("姿态预览")
enum PreviewPose { REST, REACH_MIN, REACH_MAX, ELBOW_MIN, ELBOW_MAX, SHOULDER_UP, SHOULDER_DOWN, SHOULDER_OUT, TWIST_MIN, TWIST_MAX, PITCH_MIN, PITCH_MAX, YAW_MIN, YAW_MAX, RECOIL }
## 无需运行游戏；网格、骨架线、目标与限位使用实际运行求解器。
@export var debug_preview: bool = false:
	set(value):
		debug_preview = value
		_queue_editor_refresh()
## 选择初始姿态或某一限位；滑杆 0 为初始，1 为该端点。不可达处显示请求与实际偏差。
@export_enum("初始姿态", "最近伸展", "最远伸展", "肘最小弯曲", "肘最大弯曲", "肩部向上边界", "肩部向下边界", "肩部外展边界", "前臂扭转 Min", "前臂扭转 Max", "手腕俯仰 Min", "手腕俯仰 Max", "手腕偏航 Min", "手腕偏航 Max", "后座峰值") var preview_pose: int = PreviewPose.REST:
	set(value):
		preview_pose = value
		_queue_editor_refresh()
@export_range(0.0, 1.0) var preview_amount: float = 1.0:
	set(value):
		preview_amount = value
		_queue_editor_refresh()
## 骨骼线穿透网格显示；手指、武器骨也包含在内。
@export var preview_bones: bool = true:
	set(value):
		preview_bones = value
		_queue_editor_refresh()
## 显示肩部活动锥、有效伸展半径、扭转弧线，以及目标到实际腕点的误差线。
@export var preview_limits: bool = true:
	set(value):
		preview_limits = value
		_queue_editor_refresh()

@export_group("动画与后座")
## 手势层先应用，动作层后应用；只覆盖动画实际含有轨道的骨骼。
@export_range(0.0, 1.0) var gesture_weight: float = 1.0
@export_range(0.0, 1.0) var action_weight: float = 1.0
## 后座最大位移/臂长；沿射击方向反向施加到腕点，再求解肘部，保持骨段连接。
@export_range(0.0, 0.2) var recoil_distance_ratio: float = 0.04:
	set(value):
		recoil_distance_ratio = value
		_queue_editor_refresh()
## 单次脉冲恢复时间（秒）；连续射击可叠加，位移上限为上述比例。
@export_range(0.02, 1.0) var recoil_duration: float = 0.16

@export_group("高级设置")
## 把当前调参值写入 arm_controller.gd 的共享默认值，会修改脚本文件。
## 仅保存当前场景配置时使用正常场景保存；此按钮不会清除已有场景实例的参数覆盖。
@export_tool_button("Write parameters to script defaults", "Save")
var write_script_defaults: Callable = _write_script_defaults

const TUNABLE_PARAMETERS: Array[String] = ["arm_length_m", "left_shoulder", "right_shoulder", "rest_wrist_ratio", "rest_hand_degrees", "elbow_min_degrees", "elbow_max_degrees", "shoulder_cone_degrees", "shoulder_cone_axis", "wrist_pitch_degrees", "wrist_yaw_degrees", "twist_neutral_degrees", "twist_min_degrees", "twist_max_degrees", "reach_max_ratio", "reach_min_ratio", "soft_limit_fraction", "left_elbow_pole", "hand_roll_degrees", "bounds_margin_m"]
signal preview_changed
var _observed_assets: GameAssets
var _editor_refresh_pending: bool = false
var _built_shape: Array = []
var animation_pose: Skeleton3D
var _recoil_pulses: Array[Dictionary] = []
var _animation_bones: Array[int] = []
# Explicit exclusive ownership is opt-in; normal clips keep the existing layered path.
var _bone_owners: Dictionary = {}
var _released_bones: Dictionary = {}
const CONTROL_RETURN_SECONDS := 0.2
const RIFLE_BONE := &"weaponR"
## riflea 网格较窄的枪口端中心，位于 weaponR 局部（模型原始单位），枪身朝 −Y。
const RIFLE_MUZZLE_BONE_LOCAL := Vector3(0.0, -29.1, 5.7)

var skeleton: Skeleton3D
var arm_mesh: MeshInstance3D
var rifle_mesh: MeshInstance3D
var shield_mesh: MeshInstance3D
var holding_shield := false
var _guard_weight := 0.0
var raw_left_pose := Transform3D.IDENTITY
var raw_right_pose := Transform3D.IDENTITY
var has_targets: bool = false
var arms: Array[Dictionary] = []
var _model_to_cockpit := Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD)
const WeaponFirstDriver = preload("res://scripts/arm_rig/weapon_first_driver.gd")
## 武装切换时间；期间禁止射击与挥砍，并留给手部切换动画使用。
const WEAPON_SWITCH_SECONDS := 0.5
var _switch_remaining: float = 0.0
var right_saber: bool = false:
	set(value):
		if value != right_saber:
			_switch_remaining = WEAPON_SWITCH_SECONDS
		right_saber = value
var _rifle_mount := Transform3D.IDENTITY
var _rifle_alignment := Basis.IDENTITY
var _rifle_alignment_valid: bool = false
var _rifle_driver := WeaponFirstDriver.new()
var _saber_driver := WeaponFirstDriver.new()
var _last_right_saber: bool = false


func _ready() -> void:
	_watch_assets()
	if Engine.is_editor_hint():
		_queue_editor_refresh()
	else:
		_build_rig()
		reset_to_rest()
		# The XR adapter updates targets at priority 0; animation/recoil runs afterwards.
		process_priority = 100


func _watch_assets() -> void:
	var source: GameAssets = assets if assets != null else GameAssets.default_assets()
	if _observed_assets == source:
		return
	if _observed_assets != null and _observed_assets.changed.is_connected(_queue_editor_refresh):
		_observed_assets.changed.disconnect(_queue_editor_refresh)
	_observed_assets = source
	if _observed_assets != null:
		_observed_assets.changed.connect(_queue_editor_refresh)


func _queue_editor_refresh() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree() or _editor_refresh_pending:
		return
	_editor_refresh_pending = true
	_refresh_editor_preview.call_deferred()


func _refresh_editor_preview() -> void:
	_editor_refresh_pending = false
	if not is_inside_tree():
		return
	if not debug_preview or _model_resource() == null:
		_clear_rig()
		update_gizmos()
		preview_changed.emit()
		return
	if not is_instance_valid(skeleton) or _built_shape != [_model_resource(), arm_length_m, bounds_margin_m]:
		_build_rig()
	_configure_arms()
	apply_preview()
	update_gizmos()
	update_configuration_warnings()
	preview_changed.emit()


func _clear_rig() -> void:
	# Only remove generated, unowned skeletons, including those left by script reloads.
	for child in get_children():
		if child is Skeleton3D and child.owner == null:
			remove_child(child)
			child.queue_free()
	skeleton = null
	arm_mesh = null
	rifle_mesh = null
	shield_mesh = null
	arms.clear()
	animation_pose = null
	_animation_bones.clear()
	_bone_owners.clear()
	_released_bones.clear()


func _source_with_defaults(source: String) -> String:
	var lines := source.split("\n")
	for parameter in TUNABLE_PARAMETERS:
		var expression: String = var_to_str(get(parameter))
		var pattern := RegEx.new()
		pattern.compile(r"^(.*\bvar " + parameter + r"(?:\s*:[^=]+)?\s*(?::=|=)\s*).+(:)$")
		var found := false
		for i in lines.size():
			if not lines[i].begins_with("@export"):
				continue
			var matched := pattern.search(lines[i])
			if matched != null:
				lines[i] = matched.get_string(1) + expression + ":"
				found = true
				break
		if not found:
			push_error("Cannot locate script default: " + parameter)
			return ""
	return "\n".join(lines)


func _write_script_defaults() -> void:
	if not Engine.is_editor_hint():
		return
	var path: String = get_script().resource_path
	# Read from disk so unrelated saved source edits are preserved.
	var reader := FileAccess.open(path, FileAccess.READ)
	if reader == null:
		push_error("Cannot read arm controller script: " + path)
		return
	var source := reader.get_as_text()
	reader.close()
	var updated := _source_with_defaults(source)
	if updated.is_empty() or updated == source:
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write arm controller script: " + path)
		return
	file.store_string(updated)
	file.close()
	# Let the editor detect the file change and reload safely after this callback.
	print("ArmController: wrote shared script defaults to ", path)


## 实际使用的模型场景：显式赋值优先，否则从素材配置读取。
func _model_resource() -> PackedScene:
	var source: GameAssets = assets if assets != null else GameAssets.default_assets()
	return source.resolve_model(model_scene) if source != null else model_scene


func _build_rig() -> void:
	_clear_rig()
	var scene_to_build := _model_resource()
	if scene_to_build == null:
		push_error("ArmController: no arms model configured (set assets or model_scene).")
		return
	var imported := scene_to_build.instantiate()
	skeleton = _find_skeleton(imported)
	assert(skeleton != null, "Arm asset needs a Skeleton3D")
	arm_mesh = skeleton.get_node("arm") as MeshInstance3D
	rifle_mesh = skeleton.get_node("riflea") as MeshInstance3D
	shield_mesh = skeleton.get_node("shielda") as MeshInstance3D
	assert(rifle_mesh != null and shield_mesh != null, "Arm asset needs rifle and shield meshes")
	assert(arm_mesh != null and arm_mesh.skin != null, "Arm asset needs the whole skinned arm mesh")
	skeleton.get_parent().remove_child(skeleton)
	_clear_owner(skeleton)
	skeleton.name = "Skeleton3D"
	add_child(skeleton)
	# Keep all three meshes and their original Skin bind matrices together.
	imported.free()
	skeleton.reset_bone_poses()
	var upper := skeleton.find_bone("ValveBiped.Bip01_L_UpperArm")
	var elbow := skeleton.find_bone("ValveBiped.Bip01_L_Forearm")
	var hand := skeleton.find_bone("ValveBiped.Bip01_L_Hand")
	var original_length := skeleton.get_bone_global_rest(upper).origin.distance_to(skeleton.get_bone_global_rest(elbow).origin) + skeleton.get_bone_global_rest(elbow).origin.distance_to(skeleton.get_bone_global_rest(hand).origin)
	var scale_factor := arm_length_m / original_length
	skeleton.transform = Transform3D(_model_to_cockpit.scaled(Vector3.ONE * scale_factor), Vector3.ZERO)
	_rifle_mount = skeleton.get_bone_rest(skeleton.find_bone(RIFLE_BONE))
	_rifle_alignment_valid = false
	# Custom bounds cover the moved mesh, rather than its imported rest AABB.
	var radius := arm_length_m + maxf(left_shoulder.length(), right_shoulder.length()) + bounds_margin_m
	var extent := radius / scale_factor
	for mesh in [arm_mesh, rifle_mesh, shield_mesh]:
		mesh.custom_aabb = AABB(Vector3.ONE * -extent, Vector3.ONE * extent * 2.0)
		mesh.skeleton = NodePath("..")
	for side in ["L", "R"]:
		var prefix := "ValveBiped.Bip01_%s_" % side
		var u := skeleton.find_bone(prefix + "UpperArm")
		var f := skeleton.find_bone(prefix + "Forearm")
		var h := skeleton.find_bone(prefix + "Hand")
		var c := skeleton.find_bone(prefix + "Clavicle")
		assert(u >= 0 and f >= 0 and h >= 0 and c >= 0, "Missing arm chain: " + side)
		var pole := left_elbow_pole
		if side == "R":
			pole.x = -pole.x
		if pole.is_zero_approx():
			pole = Vector3(-0.4 if side == "L" else 0.4, -1.0, 0.0)
		var ur := skeleton.get_bone_global_rest(u)
		var fr := skeleton.get_bone_global_rest(f)
		var hr := skeleton.get_bone_global_rest(h)
		var original_fore_direction := (_model_to_cockpit * (hr.origin - fr.origin)).normalized()
		var hand_forward := (_model_to_cockpit * hr.basis.x).normalized()
		var hand_roll := Basis(Vector3.RIGHT, deg_to_rad(hand_roll_degrees) * (1.0 if side == "L" else -1.0))
		arms.append({
			"upper": u, "fore": f, "hand": h, "clavicle": c,
			"side_sign": 1.0 if side == "L" else -1.0,
			"shoulder": left_shoulder if side == "L" else right_shoulder,
			"upper_length": ur.origin.distance_to(fr.origin) * scale_factor,
			"fore_length": fr.origin.distance_to(hr.origin) * scale_factor,
			"upper_rest": ur, "fore_rest": fr,
			"upper_axis": (fr.origin - ur.origin).normalized(),
			"fore_axis": (hr.origin - fr.origin).normalized(),
			# Forearm direction expressed in the hand frame at rest; zero wrist flex means
			# the forearm keeps this fixed grip angle relative to the weapon.
			"fore_dir_in_hand": hr.basis.orthonormalized().inverse() * (hr.origin - fr.origin).normalized(),
			"fore_correction": Basis(Quaternion(Vector3.FORWARD, original_fore_direction)).inverse() * _model_to_cockpit * fr.basis.orthonormalized(),
			"hand_correction": Basis(Quaternion(Vector3.FORWARD, hand_forward)).inverse() * _model_to_cockpit * hr.basis.orthonormalized(),
			"hand_roll": hand_roll,
			"pole": pole.normalized(),
		})
	_built_shape = [scene_to_build, arm_length_m, bounds_margin_m]
	_configure_arms()
	# Separate animation sampling from the deformed skeleton; no write-order race with IK.
	animation_pose = Skeleton3D.new()
	animation_pose.name = "AnimationPose"
	for bone in skeleton.get_bone_count():
		animation_pose.add_bone(skeleton.get_bone_name(bone))
		animation_pose.set_bone_parent(bone, skeleton.get_bone_parent(bone))
		animation_pose.set_bone_rest(bone, skeleton.get_bone_rest(bone))
	animation_pose.reset_bone_poses()
	add_child(animation_pose)
	for player_name in ["GestureAnimation", "ActionAnimation"]:
		var player := get_node_or_null(NodePath(player_name)) as AnimationPlayer
		if player != null:
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			player.clear_caches()


func _configure_arms() -> void:
	for i in arms.size():
		var arm := arms[i]
		arm.shoulder = left_shoulder if i == 0 else right_shoulder
		var pole := left_elbow_pole if not left_elbow_pole.is_zero_approx() else Vector3(-0.4, -1.0, 0.0)
		if i == 1: pole.x = -pole.x
		arm.pole = pole.normalized()
		arm.hand_roll = Basis(Vector3.RIGHT, deg_to_rad(hand_roll_degrees) * float(arm.side_sign))
		if _chain_owned(arm): continue
		skeleton.reset_bone_pose(arm.clavicle)
		var clavicle_global := skeleton.get_bone_global_pose(arm.clavicle)
		clavicle_global.origin += skeleton.transform.affine_inverse() * arm.shoulder - arm.upper_rest.origin
		_set_global_pose(arm.clavicle, clavicle_global)


func _clear_owner(node: Node) -> void:
	# Generated preview nodes must not be saved into the edited scene.
	node.owner = null
	for child in node.get_children():
		_clear_owner(child)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


class WristFollower:
	var pose: Transform3D
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	var initialized := false

	func step(target: Transform3D, dt: float, tau: float) -> Transform3D:
		if not initialized or tau <= 0.0:
			initialized = true
			pose = target
			velocity = Vector3.ZERO
			spin = Vector3.ZERO
			return pose
		if dt <= 0.0:
			return pose
		# 位置与最短弧旋转向量共用临界阻尼解析解。
		var decay := exp(-dt / tau)
		var error := pose.origin - target.origin
		var slope := velocity + error / tau
		pose.origin = target.origin + (error + slope * dt) * decay
		velocity = (velocity - slope * dt / tau) * decay
		var rotation := (pose.basis * target.basis.inverse()).orthonormalized().get_rotation_quaternion()
		if rotation.w < 0.0:
			rotation = -rotation
		var axis := Vector3(rotation.x, rotation.y, rotation.z)
		error = axis.normalized() * (2.0 * atan2(axis.length(), rotation.w))
		slope = spin + error / tau
		error = (error + slope * dt) * decay
		spin = (spin - slope * dt / tau) * decay
		pose.basis = target.basis
		if not error.is_zero_approx():
			pose.basis = Basis(error.normalized(), error.length()) * pose.basis
		return pose


var _wrists := [WristFollower.new(), WristFollower.new()]
var rifle_sight: Node3D
var _visual_recoil := Vector3.ZERO


## 实时输入只写原始目标，显示在 _process 中每帧推进一次。
func track_targets(left: Transform3D, right: Transform3D) -> void:
	raw_left_pose = left
	raw_right_pose = right
	has_targets = true


## 编辑器与离散姿态采样需要立即求解。
func set_targets(left: Transform3D, right: Transform3D) -> void:
	track_targets(left, right)
	for wrist in _wrists:
		wrist.initialized = false
	evaluate_pose(0.0)


func reset_to_rest() -> void:
	has_targets = false
	for wrist in _wrists:
		wrist.initialized = false
	_rifle_driver.reset()
	_saber_driver.reset()
	evaluate_pose(0.0)


func _rest_target(index: int) -> Transform3D:
	var offset := rest_wrist_ratio * arm_length_m
	var degrees := rest_hand_degrees
	if index == 0:
		offset.x = -offset.x
	else:
		degrees.y = -degrees.y
		degrees.z = -degrees.z
	return Transform3D(Basis.from_euler(degrees * PI / 180.0), arms[index].shoulder + offset)


func get_hand_pose(left: bool) -> Transform3D:
	var arm := arms[0 if left else 1]
	var result := skeleton.transform * skeleton.get_bone_global_pose(arm.hand)
	result.basis = result.basis.orthonormalized()
	return result


## 校准/引导使用的初始目标（ArmRig 局部空间），朝向仍是控制器目标朝向。
func get_rest_target(left: bool) -> Transform3D:
	return _rest_target(0 if left else 1)


## 枪口世界坐标；随右手 IK、后座与动画覆盖实时变化。
func get_muzzle_position() -> Vector3:
	if skeleton == null: return global_position
	var bone := skeleton.find_bone(RIFLE_BONE)
	if bone < 0: return global_position
	return skeleton.global_transform * (skeleton.get_bone_global_pose(bone) * RIFLE_MUZZLE_BONE_LOCAL)


## 只修正武器骨，手臂阻尼、肘部让位和动画均不能改变瞄准轴。
func align_barrel() -> void:
	if right_saber or not is_instance_valid(rifle_sight) or skeleton == null:
		return
	var bone := skeleton.find_bone(RIFLE_BONE)
	var pose := skeleton.get_bone_global_pose(bone)
	var aim: Vector3 = rifle_sight.global_basis * rifle_sight.current_aim_direction()
	var local := (skeleton.global_basis.inverse() * aim).normalized()
	if local.is_zero_approx():
		return
	pose.basis = Basis(Quaternion((-pose.basis.y).normalized(), local)) * pose.basis
	_set_global_pose(bone, pose)


func shot_origin() -> Vector3:
	align_barrel()
	return get_muzzle_position() - global_basis * _visual_recoil


func get_bone_target(bone_name: StringName) -> Transform3D:
	var bone := skeleton.find_bone(bone_name) if skeleton != null else -1
	return skeleton.get_bone_pose(bone) if bone >= 0 else Transform3D.IDENTITY


func get_bone_owner(bone_name: StringName) -> StringName:
	var bone := skeleton.find_bone(bone_name) if skeleton != null else -1
	return _bone_owners[bone].owner if _bone_owners.has(bone) else &""


func get_chain_bones(left: bool) -> Array[StringName]:
	var result: Array[StringName] = []
	if arms.is_empty(): return result
	var arm := arms[0 if left else 1]
	for bone in [arm.clavicle, arm.upper, arm.fore, arm.hand]:
		result.append(skeleton.get_bone_name(bone))
	return result


## 主链任一骨被接管时扩展到整个肩肘腕链，避免 IK 经父骨间接覆盖已接管骨。
## owner 可用 ActionAnimation/GestureAnimation，使对应播放器成为独占写入者。
func claim_bones(owner_id: StringName, bone_names: Array[StringName]) -> bool:
	if owner_id.is_empty() or skeleton == null or bone_names.is_empty(): return false
	var indices: Array[int] = []
	for bone_name in bone_names:
		var bone := skeleton.find_bone(bone_name)
		if bone < 0: return false
		if bone not in indices: indices.append(bone)
	for arm in arms:
		var chain: Array[int] = [arm.clavicle, arm.upper, arm.fore, arm.hand]
		if indices.any(func(b: int) -> bool: return b in chain):
			for bone in chain:
				if bone not in indices: indices.append(bone)
	for bone in indices:
		if _bone_owners.has(bone) and _bone_owners[bone].owner != owner_id: return false
	for bone in indices:
		_bone_owners[bone] = {"owner": owner_id, "pose": skeleton.get_bone_pose(bone)}
		_released_bones.erase(bone)
	for i in arms.size():
		if _chain_owned(arms[i]):
			_recoil_pulses = _recoil_pulses.filter(func(p: Dictionary) -> bool: return p.side != i)
	return true


## 独占写入；主链只接受旋转，保持本地骨段长度与缩放。
func set_bone_target(owner_id: StringName, bone_name: StringName, pose: Transform3D) -> bool:
	var bone := skeleton.find_bone(bone_name) if skeleton != null else -1
	if not _bone_owners.has(bone) or _bone_owners[bone].owner != owner_id: return false
	if not pose.origin.is_finite() or not pose.basis.is_finite(): return false
	var result := pose
	if _is_chain_bone(bone): result.origin = _bone_owners[bone].pose.origin
	result.basis = result.basis.orthonormalized()
	_bone_owners[bone].pose = result
	return true


## 先停止对应动画再释放；在固定 0.2 秒内平滑交回 IK/握持层，无检查器顺序配置。
func release_bones(owner_id: StringName) -> void:
	for bone in _bone_owners.keys():
		if _bone_owners[bone].owner != owner_id: continue
		_released_bones[bone] = {"pose": skeleton.get_bone_pose(bone), "age": 0.0}
		_bone_owners.erase(bone)


func _is_chain_bone(bone: int) -> bool:
	for arm in arms:
		if bone in [arm.clavicle, arm.upper, arm.fore, arm.hand]: return true
	return false


func _chain_owned(arm: Dictionary) -> bool:
	return _bone_owners.has(arm.upper)


func _apply_control_return(delta: float) -> void:
	for bone in _released_bones.keys():
		var returning: Dictionary = _released_bones[bone]
		returning.age += maxf(delta, 0.0)
		var amount := smoothstep(0.0, CONTROL_RETURN_SECONDS, returning.age)
		var target := skeleton.get_bone_pose(bone)
		var previous: Transform3D = returning.pose
		var result := previous.interpolate_with(target, amount)
		if _is_chain_bone(bone): result.origin = target.origin
		skeleton.set_bone_pose(bone, result)
		if returning.age >= CONTROL_RETURN_SECONDS: _released_bones.erase(bone)


func _soft_limit(value: float, lower: float, upper: float) -> float:
	var bound := upper if value >= 0.0 else -lower
	var amount := absf(value)
	var band := bound * soft_limit_fraction
	if band < 0.000001 or amount <= bound - band:
		return clampf(value, lower, upper)
	# f(t)=t+t²-t³: derivative 1 at the band start and 0 at the stop.
	var t := clampf((amount - bound + band) / band, 0.0, 1.0)
	return signf(value) * (bound - band + band * (t + t * t - t * t * t))


func _limit_swing(direction: Vector3, axis: Vector3, limit: float) -> Vector3:
	var angle := axis.angle_to(direction)
	if angle < 0.000001:
		return direction
	var tangent := direction - axis * axis.dot(direction)
	if tangent.length_squared() < 0.000001:
		var reference := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
		tangent = axis.cross(reference)
	return axis * cos(_soft_limit(angle, -limit, limit)) + tangent.normalized() * sin(_soft_limit(angle, -limit, limit))


func _triangle(arm: Dictionary, direction: Vector3, distance: float) -> Dictionary:
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(0.0, a * a - along * along))
	var pole: Vector3 = arm.pole - direction * arm.pole.dot(direction)
	if pole.length_squared() < 0.000001:
		pole = Vector3.DOWN - direction * Vector3.DOWN.dot(direction)
	if pole.length_squared() < 0.000001:
		pole = Vector3.RIGHT - direction * Vector3.RIGHT.dot(direction)
	pole = pole.normalized()
	return {"elbow_offset": direction * along + pole * height, "pole": pole}


func _feasible_triangle(arm: Dictionary, direction: Vector3, distance: float) -> Dictionary:
	var triangle := _triangle(arm, direction, distance)
	var elbow: Vector3 = triangle.elbow_offset
	if _shoulder_allowed(elbow):
		return triangle
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(0.0, a * a - along * along))
	# Intersect the elbow circle with the torso half-plane and shoulder cone.
	# Feasible boundaries are A*cos(theta)+B*sin(theta)=C; no iterative IK.
	var pole_axis: Vector3 = triangle.pole
	var tangent := direction.cross(pole_axis)
	var candidates: Array[float] = [-PI * 0.5, PI * 0.5]
	var cone_axis := _cone_axis()
	for axis in [Vector3.BACK, cone_axis]:
		var threshold := 0.0 if axis == Vector3.BACK else a * cos(deg_to_rad(shoulder_cone_degrees))
		var av: float = height * pole_axis.dot(axis)
		var bv: float = height * tangent.dot(axis)
		var cv: float = threshold - direction.dot(axis) * along
		var magnitude := sqrt(av * av + bv * bv)
		if magnitude > 0.0000001 and absf(cv) <= magnitude:
			var phase := atan2(bv, av)
			var deviation := acos(clampf(cv / magnitude, -1.0, 1.0))
			for value in [phase - deviation, phase + deviation]:
				var wrapped := wrapf(value, -PI, PI)
				if absf(wrapped) <= PI * 0.5 + 0.000001:
					candidates.append(wrapped)
	candidates.sort_custom(func(x: float, y: float) -> bool: return absf(x) < absf(y))
	for value in candidates:
		var pole := pole_axis * cos(value) + tangent * sin(value)
		elbow = direction * along + pole * height
		if _shoulder_allowed(elbow):
			return {"elbow_offset": elbow, "pole": pole}
	return {}


func _shoulder_allowed(elbow: Vector3) -> bool:
	return elbow.z <= 0.0000001 and elbow.normalized().dot(_cone_axis()) >= cos(deg_to_rad(shoulder_cone_degrees)) - 0.000001


func _solve_positions(arm: Dictionary, target_position: Vector3) -> Dictionary:
	var shoulder: Vector3 = arm.shoulder
	var offset := target_position - shoulder
	var direction := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.FORWARD
	# The torso plane is z=shoulder.z. Ease the desired ray into its front hemisphere.
	direction = _limit_swing(direction, Vector3.FORWARD, PI * 0.5)
	var reach := effective_reach(arm)
	var min_d := reach.x
	var max_d := reach.y
	var distance := clampf(offset.length(), min_d, max_d)
	# Preserve a reachable wrist ray. A preferred elbow pole near the soft cone
	# boundary must not rotate the wrist before trying the other valid bend planes.
	var triangle := _feasible_triangle(arm, direction, distance)
	if triangle.is_empty():
		var initial := _triangle(arm, direction, distance)
		var upper_direction: Vector3 = initial.elbow_offset.normalized()
		var limited_upper := _limit_swing(upper_direction, _cone_axis(), deg_to_rad(shoulder_cone_degrees))
		direction = Basis(Quaternion(upper_direction, limited_upper.normalized())) * direction
		direction = _limit_swing(direction, Vector3.FORWARD, PI * 0.5)
		triangle = _feasible_triangle(arm, direction, distance)
	if triangle.is_empty():
		# Some wrist rays have no possible elbow inside the shoulder cone. Find the
		# closest frontward ray with a valid circle; lengths and hinge stay exact.
		var original_direction := direction
		var low := 0.0
		var high := 1.0
		for iteration in 16:
			var middle := (low + high) * 0.5
			var candidate := original_direction.slerp(_fallback_ray(), middle).normalized()
			var candidate_triangle := _feasible_triangle(arm, candidate, distance)
			if candidate_triangle.is_empty():
				low = middle
			else:
				high = middle
		direction = original_direction.slerp(_fallback_ray(), high).normalized()
		triangle = _feasible_triangle(arm, direction, distance)
	if triangle.is_empty():
		# Invalid/no feasible intersection: keep a connected chain and report via warnings.
		direction = Vector3.FORWARD
		triangle = _triangle(arm, direction, distance)
	return {"elbow": shoulder + triangle.elbow_offset, "wrist": shoulder + direction * distance}


## hand_override 为座舱空间的手骨朝向；给定时手骨精确等于该朝向，武器不受腕部限位截断，
## 残余折角由前臂分担（twist 仍受限位约束）。
func _solve(arm: Dictionary, target: Transform3D, positions: Dictionary = {}, hand_override = null) -> void:
	var shoulder: Vector3 = arm.shoulder
	if positions.is_empty():
		positions = _solve_positions(arm, target.origin)
	var elbow_position: Vector3 = positions.elbow
	var wrist_position: Vector3 = positions.wrist
	var elbow_offset := elbow_position - shoulder
	var wrist_offset := wrist_position - shoulder
	var fore_direction := (wrist_position - elbow_position).normalized()
	var neutral := Basis(Quaternion(Vector3.FORWARD, fore_direction))
	var target_basis := target.basis.orthonormalized()
	var local_rotation := (neutral.inverse() * target_basis).get_rotation_quaternion().normalized()
	# Swing/twist decomposition about the controller's -Z (aiming) axis. The twist
	# belongs to the Forearm; the remaining swing is wrist pitch/yaw on the Hand.
	var aim_axis := (neutral.inverse() * -target_basis.z).normalized()
	var twist_scalar := Vector3(local_rotation.x, local_rotation.y, local_rotation.z).dot(aim_axis)
	var twist_vector := aim_axis * twist_scalar
	var twist_q := Quaternion(twist_vector.x, twist_vector.y, twist_vector.z, local_rotation.w)
	if twist_q.length_squared() < 0.000001:
		twist_q = Quaternion.IDENTITY
	else:
		twist_q = twist_q.normalized()
	var raw_twist := wrapf(2.0 * atan2(twist_scalar, local_rotation.w), -PI, PI)
	var lower := deg_to_rad(twist_min_degrees)
	var upper := deg_to_rad(twist_max_degrees)
	# In range the raw angle is the joint angle. Beyond a stop, the previous limited
	# angle decides which side the wrap belongs to, so the arm holds at that stop
	# instead of snapping to the other end when the raw angle crosses ±180°.
	var previous: float = arm.get("limited_twist", 0.0)
	var twist := raw_twist
	if raw_twist < lower or raw_twist > upper:
		twist = clampf(previous + wrapf(raw_twist - previous, -PI, PI), lower, upper)
	arm["limited_twist"] = twist
	var swing := Basis(twist_q.inverse() * local_rotation)
	# Extract yaw/pitch without Euler's +/-90 pitch branch (which adds a false
	# 180-degree yaw when a controller pitches beyond the wrist stop).
	var pitch_requested := atan2(-swing.z.y, swing.y.y)
	var yaw_requested := atan2(-swing.x.z, swing.x.x)
	twist = _soft_limit(twist, deg_to_rad(twist_min_degrees), deg_to_rad(twist_max_degrees))
	var pitch := _soft_limit(pitch_requested, -deg_to_rad(wrist_pitch_degrees), deg_to_rad(wrist_pitch_degrees))
	var yaw := _soft_limit(yaw_requested, -deg_to_rad(wrist_yaw_degrees), deg_to_rad(wrist_yaw_degrees))
	if hand_override is Basis:
		# Weapon-first bends the wrist as far as the weapon needs; report the real flex.
		pitch = pitch_requested
		yaw = yaw_requested
	var upper_basis: Basis = Basis(Quaternion(arm.upper_axis, (_model_to_cockpit.inverse() * elbow_offset).normalized())) * arm.upper_rest.basis.orthonormalized()
	# Model alignment is an output offset. Do not subtract it from the raw controller
	# twist: doing so consumes the relative limits and cancels the editable rest angle.
	var neutral_twist := deg_to_rad(twist_neutral_degrees) * float(arm.side_sign)
	var display_neutral := neutral * Basis(Vector3.FORWARD, neutral_twist)
	var fore_basis: Basis = _model_to_cockpit.inverse() * display_neutral * Basis(Vector3.FORWARD, twist) * arm.fore_correction
	var hand_twist := Basis(Quaternion(aim_axis, twist))
	var hand_basis: Basis
	var exact := hand_override is Basis
	if exact:
		hand_basis = hand_override
	else:
		hand_basis = display_neutral * hand_twist * Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ) * arm.hand_correction * arm.hand_roll
	_set_global_pose(arm.upper, Transform3D(upper_basis, skeleton.transform.affine_inverse() * shoulder))
	_set_global_pose(arm.fore, Transform3D(fore_basis, skeleton.transform.affine_inverse() * elbow_position))
	_set_global_pose(arm.hand, Transform3D(_model_to_cockpit.inverse() * hand_basis, skeleton.transform.affine_inverse() * wrist_position))
	arm["elbow_position"] = elbow_position
	arm["wrist_position"] = wrist_position
	arm["elbow_degrees"] = rad_to_deg(PI - (shoulder - elbow_position).angle_to(wrist_position - elbow_position))
	arm["twist_degrees"] = rad_to_deg(twist)  # Relative to the editable neutral.
	arm["twist_neutral_degrees"] = rad_to_deg(neutral_twist)
	arm["twist_total_degrees"] = rad_to_deg(neutral_twist + twist)
	arm["pitch_degrees"] = rad_to_deg(pitch)
	arm["yaw_degrees"] = rad_to_deg(yaw)
	arm["neutral_basis"] = neutral
	arm["pole_side"] = elbow_offset.dot(arm.pole - wrist_offset.normalized() * arm.pole.dot(wrist_offset.normalized()))


func _set_global_pose(bone: int, desired: Transform3D) -> void:
	var parent := skeleton.get_bone_parent(bone)
	var local := desired
	if parent >= 0:
		local = skeleton.get_bone_global_pose(parent).affine_inverse() * desired
	# Godot 4 Skeleton3D stores the full local pose (reset_bone_pose copies rest).
	# If expressing an increment: delta=rest^-1*local, then pose=rest*delta=local.
	# Feeding delta alone discards the rest translation/rotation and collapses the skin.
	skeleton.set_bone_pose_position(bone, local.origin)
	skeleton.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())
	skeleton.set_bone_pose_scale(bone, Vector3.ONE)


func _validate_property(property: Dictionary) -> void:
	# Keep old scene overrides/API working, but edit each pair as one ordered control.
	if property.name in ["elbow_limits_degrees", "reach_limits_ratio", "twist_limits_degrees"]:
		property.usage = int(property.usage) & ~PROPERTY_USAGE_STORAGE
	if property.name in ["elbow_min_degrees", "elbow_max_degrees", "reach_min_ratio", "reach_max_ratio", "twist_min_degrees", "twist_max_degrees"]:
		property.usage = int(property.usage) & ~PROPERTY_USAGE_EDITOR


func _cone_axis() -> Vector3:
	return shoulder_cone_axis.normalized() if not shoulder_cone_axis.is_zero_approx() else Vector3.FORWARD


func _fallback_ray() -> Vector3:
	var axis := _cone_axis()
	axis.z = minf(axis.z, -0.001)
	return axis.normalized()


func effective_reach(arm: Dictionary) -> Vector2:
	var a: float = arm.upper_length
	var b: float = arm.fore_length
	var hinge_min := clampf(minf(elbow_min_degrees, elbow_max_degrees), 0.0, 175.0)
	var hinge_max := clampf(maxf(elbow_min_degrees, elbow_max_degrees), hinge_min, 175.0)
	var hinge_inner := sqrt(maxf(0.0, a * a + b * b + 2.0 * a * b * cos(deg_to_rad(hinge_max))))
	var hinge_outer := sqrt(maxf(0.0, a * a + b * b + 2.0 * a * b * cos(deg_to_rad(hinge_min))))
	var inner := maxf(arm_length_m * minf(reach_min_ratio, reach_max_ratio), hinge_inner)
	var outer := minf(arm_length_m * maxf(reach_min_ratio, reach_max_ratio), hinge_outer)
	if inner > outer:
		# Conflicting settings cannot all hold. Preserve anatomical lengths and hinge,
		# collapse to its nearest endpoint, and expose the conflict in the inspector.
		var fallback := clampf(outer, hinge_inner, hinge_outer)
		return Vector2(fallback, fallback)
	return Vector2(maxf(inner, 0.0001), maxf(outer, 0.0001))


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if shoulder_cone_axis.is_zero_approx() or left_elbow_pole.is_zero_approx():
		warnings.append("肩部锥轴/肘极向不能为零；当前使用安全默认方向。")
	if _cone_axis().y > 0.9:
		warnings.append("肩部活动锥几乎朝上，可能把自然握持姿态抬高。安装高度请调整肩点 Y。")
	if rest_wrist_ratio.length() > reach_max_ratio:
		warnings.append("初始腕点超过伸展上限；橙色误差线表示被限位截断的距离。")
	if not arms.is_empty():
		var arm := arms[0]
		var a: float = arm.upper_length
		var b: float = arm.fore_length
		var hinge_inner := sqrt(maxf(0.0, a*a+b*b+2.0*a*b*cos(deg_to_rad(elbow_max_degrees))))
		var hinge_outer := sqrt(maxf(0.0, a*a+b*b+2.0*a*b*cos(deg_to_rad(elbow_min_degrees))))
		if maxf(hinge_inner, arm_length_m * reach_min_ratio) > minf(hinge_outer, arm_length_m * reach_max_ratio):
			warnings.append("肘角与伸展范围没有交集；请先减小 Reach Min 或放宽肘限位。")
	if not scale.is_equal_approx(Vector3.ONE):
		warnings.append("请用 Arm Length M 调整臂长，ArmRig 节点缩放保持 (1,1,1)，以免米制映射和蒙皮尺寸不一致。")
	return warnings


## 无 XR 的同源预览；运行测试也调用此入口。不会写入真实手柄原始 Pose。
func apply_preview() -> void:
	if arms.is_empty(): return
	for index in 2:
		var arm := arms[index]
		var initial := _rest_target(index)
		_solve(arm, initial)
		var target := initial
		var direction: Vector3 = (initial.origin - arm.shoulder).normalized()
		if direction.is_zero_approx(): direction = Vector3.FORWARD
		var reach := effective_reach(arm)
		match preview_pose:
			PreviewPose.REACH_MIN, PreviewPose.REACH_MAX:
				target.origin = arm.shoulder + direction * (reach.x if preview_pose == PreviewPose.REACH_MIN else reach.y)
			PreviewPose.ELBOW_MIN, PreviewPose.ELBOW_MAX:
				var angle := elbow_min_degrees if preview_pose == PreviewPose.ELBOW_MIN else elbow_max_degrees
				var a: float = arm.upper_length
				var b: float = arm.fore_length
				target.origin = arm.shoulder + direction * sqrt(maxf(0.0, a*a+b*b+2.0*a*b*cos(deg_to_rad(angle))))
			PreviewPose.SHOULDER_UP, PreviewPose.SHOULDER_DOWN, PreviewPose.SHOULDER_OUT:
				var towards := Vector3.UP if preview_pose == PreviewPose.SHOULDER_UP else Vector3.DOWN
				if preview_pose == PreviewPose.SHOULDER_OUT: towards = Vector3.LEFT if index == 0 else Vector3.RIGHT
				var axis := _cone_axis()
				var tangent := towards - axis * towards.dot(axis)
				if tangent.is_zero_approx(): tangent = Vector3.FORWARD
				var angle := deg_to_rad(shoulder_cone_degrees)
				target.origin = arm.shoulder + (axis * cos(angle) + tangent.normalized() * sin(angle)) * reach.y
			PreviewPose.TWIST_MIN, PreviewPose.TWIST_MAX:
				var angle := twist_min_degrees if preview_pose == PreviewPose.TWIST_MIN else twist_max_degrees
				target.basis = arm.neutral_basis * Basis(Vector3.FORWARD, deg_to_rad(angle))
			PreviewPose.PITCH_MIN, PreviewPose.PITCH_MAX:
				target.basis = arm.neutral_basis * Basis(Vector3.RIGHT, deg_to_rad(wrist_pitch_degrees) * (-1.0 if preview_pose == PreviewPose.PITCH_MIN else 1.0))
			PreviewPose.YAW_MIN, PreviewPose.YAW_MAX:
				target.basis = arm.neutral_basis * Basis(Vector3.UP, deg_to_rad(wrist_yaw_degrees) * (-1.0 if preview_pose == PreviewPose.YAW_MIN else 1.0))
		var requested := initial.interpolate_with(target, preview_amount)
		_solve(arm, requested)
		arm["preview_target"] = requested.origin
		if preview_pose == PreviewPose.RECOIL:
			_apply_recoil(arm, -initial.basis.z * -recoil_distance_ratio * arm_length_m * preview_amount)


func preview_report() -> String:
	if arms.is_empty(): return "开启 Debug Preview 以显示模型与骨骼。"
	var reach := effective_reach(arms[0])
	var report := "有效肩腕距离 %.3f–%.3f m（肘角与伸展比例的交集）" % [reach.x, reach.y]
	for i in 2:
		var arm := arms[i]
		var actual := get_hand_pose(i == 0).origin
		var requested: Vector3 = arm.get("preview_target", actual)
		report += "\n%s：肘 %.1f°，扭转 %.1f°，目标误差 %.3f m" % ["左" if i == 0 else "右", arm.elbow_degrees, arm.twist_total_degrees, requested.distance_to(actual)]
	return report


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or arms.is_empty(): return
	evaluate_pose(delta)


## 确定顺序：IK 基础 → 手势动画 → 动作动画 → 后座。每次从基础重算，不累积漂移。
func evaluate_pose(delta: float) -> void:
	if arms.is_empty(): return
	_switch_remaining = maxf(0.0, _switch_remaining - maxf(delta, 0.0))
	# 每帧从安装姿态重算，防止上一帧瞄准修正累积为枪身滚转。
	if is_instance_valid(rifle_sight) and not right_saber:
		var rifle := skeleton.find_bone(RIFLE_BONE)
		if not _bone_owners.has(rifle):
			skeleton.reset_bone_pose(rifle)
	# Restore previously animated passive bones, so stopping a clip releases its mask.
	for bone in _animation_bones:
		if not _bone_owners.has(bone): skeleton.reset_bone_pose(bone)
	# Released passive bones also need a fresh base each frame (no decay feedback).
	for bone in _released_bones:
		if not _is_chain_bone(bone): skeleton.reset_bone_pose(bone)
	_animation_bones.clear()
	_configure_arms()
	_guard_weight = move_toward(_guard_weight, float(holding_shield), delta * 6.0)
	if not _chain_owned(arms[0]):
		var left: Transform3D = _wrists[0].step(raw_left_pose, delta, tau_hand) if has_targets else _rest_target(0)
		if _guard_weight > 0.0:
			var guard := _rest_target(0)
			guard.origin = left_shoulder + Vector3(0.58, -0.46, -0.53) * arm_length_m
			# 盾随左前臂，肘向前送使前臂横跨座舱。
			arms[0].pole = arms[0].pole.lerp(Vector3(-1, -0.39, -1).normalized(), _guard_weight)
			guard.basis = Basis(Vector3.FORWARD, PI / 2.0) * guard.basis
			left = left.interpolate_with(guard, _guard_weight)
		_solve(arms[0], left)
		_align_guard()
	if not _chain_owned(arms[1]): _solve_right(delta)
	for bone in _bone_owners:
		skeleton.set_bone_pose(bone, _bone_owners[bone].pose)
	_apply_animation(get_node_or_null("GestureAnimation") as AnimationPlayer, gesture_weight, true, delta)
	_apply_animation(get_node_or_null("ActionAnimation") as AnimationPlayer, action_weight, false, delta)
	_apply_control_return(delta)
	align_barrel()
	_visual_recoil = Vector3.ZERO
	var offsets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for pulse in _recoil_pulses:
		pulse.age += maxf(delta, 0.0)
		var phase: float = clampf(pulse.age / pulse.duration, 0.0, 1.0)
		# Immediate impulse with a smooth return; immutable shot direction per pulse.
		offsets[pulse.side] += pulse.offset * (1.0 - phase) * (1.0 - phase)
	_recoil_pulses = _recoil_pulses.filter(func(p: Dictionary) -> bool: return p.age < p.duration)
	for i in 2:
		if not _chain_owned(arms[i]) and not offsets[i].is_zero_approx():
			var before := get_hand_pose(i == 0).origin
			_apply_recoil(arms[i], offsets[i].limit_length(recoil_distance_ratio * arm_length_m))
			if i == 1:
				_visual_recoil = get_hand_pose(false).origin - before


func _align_guard() -> void:
	var bone := skeleton.find_bone("elbowL_shield")
	if bone < 0 or _bone_owners.has(bone) or _animation_bones.has(bone):
		return
	# 盾面朝安装骨的 +Z，长边沿 X。先转动前臂，再让关节补偿肘部倾角。
	skeleton.reset_bone_pose(bone)
	if _guard_weight <= 0.0:
		return
	var fore: int = arms[0].fore
	var axis: Vector3 = (arms[0].wrist_position - arms[0].elbow_position).normalized()
	var normal := (skeleton.transform * skeleton.get_bone_global_pose(bone)).basis.z
	var angle := normal.slide(axis).signed_angle_to(Vector3.FORWARD.slide(axis), axis)
	var pose := skeleton.get_bone_global_pose(fore)
	pose.basis = Basis(_model_to_cockpit.inverse() * axis, angle * _guard_weight) * pose.basis
	_set_global_pose(fore, pose)
	var mount := skeleton.get_bone_global_pose(bone)
	var facing := _model_to_cockpit.inverse() * Basis(Vector3.RIGHT, PI)
	mount.basis = mount.basis.orthonormalized().slerp(facing, _guard_weight).scaled(mount.basis.get_scale())
	_set_global_pose(bone, mount)


func _solve_right(delta: float) -> void:
	var arm := arms[1]
	if not has_targets:
		_solve(arm, _rest_target(1))
		return
	var target: Transform3D = _wrists[1].step(raw_right_pose, delta, tau_hand)
	if not weapon_first:
		_solve(arm, target)
		return
	if right_saber != _last_right_saber:
		_rifle_driver.reset()
		_saber_driver.reset()
		_last_right_saber = right_saber
	if right_saber:
		var saber := _saber_driver.step(_saber_command(target), delta, saber_min_cutoff, saber_beta, saber_max_angular_speed_deg, saber_max_linear_speed)
		_solve_weapon(arm, saber.basis, saber.origin, saber_forearm_align_weight)
	else:
		var weapon := _rifle_driver.step(_rifle_command(target), delta, rifle_min_cutoff, rifle_beta, rifle_max_angular_speed_deg, rifle_max_linear_speed)
		_solve_rifle(arm, _rifle_hand_target(weapon))


## 光剑：手柄位移绕肩放大，旋转相对校准姿态放大；握把前倾让剑尖更容易前点。
func _saber_command(target: Transform3D) -> Transform3D:
	var shoulder: Vector3 = arms[1].shoulder
	var reference := _rest_target(1).basis.orthonormalized()
	var delta_rotation := (reference.inverse() * target.basis.orthonormalized()).get_rotation_quaternion()
	var basis := reference * Basis(Quaternion.IDENTITY.slerp(delta_rotation, saber_rotation_gain))
	if not is_zero_approx(saber_pitch_offset_degrees):
		# Post-multiplied in hand space: tilts the grip, not the wrist.
		basis *= Basis(Vector3.RIGHT, deg_to_rad(saber_pitch_offset_degrees))
	return Transform3D(basis, shoulder + (target.origin - shoulder) * saber_reach_gain)


## 武装切换锁定中：射击、挥砍不可用；手部切换动画可读取剩余时间。
func is_weapon_switching() -> bool:
	return _switch_remaining > 0.000001


func weapon_switch_progress() -> float:
	return 1.0 - _switch_remaining / WEAPON_SWITCH_SECONDS


## 步枪：把手柄朝向映射为枪身朝向；校准姿态下枪身恰好保持默认朝向。
func _rifle_command(target: Transform3D) -> Transform3D:
	if not _rifle_alignment_valid:
		_measure_rifle_alignment()
	return Transform3D(target.basis.orthonormalized() * _rifle_alignment, target.origin)


## 由枪身朝向倒推手腕朝向；位置仍是手柄映射的手腕点，枪身围绕它以固定安装姿态挂在手上。
func _rifle_hand_target(weapon: Transform3D) -> Transform3D:
	return Transform3D(weapon.basis.orthonormalized() * _rifle_mount.basis.orthonormalized().inverse(), weapon.origin)


## 步枪武器优先：枪身朝向精确保持，前臂尽量对齐枪轴（可行时完全共线）。
func _solve_rifle(arm: Dictionary, hand: Transform3D) -> void:
	var barrel := (hand.basis * _rifle_mount.basis * Vector3.DOWN).normalized()
	_solve_weapon(arm, hand.basis, hand.origin, rifle_forearm_align_weight, barrel)


## 武器优先求解：手骨朝向精确等于 hand_basis，肘部按对齐权重让位。
## align_dir 为空时取握持自然前臂方向（零腕折角）。
func _solve_weapon(arm: Dictionary, hand_basis: Basis, wrist: Vector3, align_weight: float, align_dir: Vector3 = Vector3.ZERO) -> void:
	var basis := hand_basis.orthonormalized()
	var ideal := align_dir if not align_dir.is_zero_approx() else _ideal_forearm_dir(arm, basis)
	var positions := _hint_positions(arm, wrist, ideal, align_weight)
	if positions.is_empty():
		positions = _solve_positions(arm, wrist)
	_solve(arm, Transform3D(basis, positions.wrist), positions, basis)


## 保持静止握持关系时前臂应指向的方向：把手骨朝向作用到静止前臂方向上。
func _ideal_forearm_dir(arm: Dictionary, hand_basis: Basis) -> Vector3:
	var fore_dir: Vector3 = arm.fore_dir_in_hand
	return (hand_basis * fore_dir).normalized()


## 在满足骨长的肘部圆周上选相位，使前臂方向尽量接近 ideal_dir。
## 圆周参数化保证 |肘-肩| = 上臂长、|腕-肘| = 前臂长，不迭代。
## 理想相位超出肩锥时沿圆周二分退到最近的可行相位，让肘部能让多少让多少。
func _hint_positions(arm: Dictionary, wrist: Vector3, ideal_dir: Vector3, weight: float) -> Dictionary:
	var natural := _solve_positions(arm, wrist)
	if natural.is_empty():
		return {}
	var shoulder: Vector3 = arm.shoulder
	var wrist_point: Vector3 = natural.wrist
	var offset := wrist_point - shoulder
	var distance := offset.length()
	if distance < 0.000001:
		return {}
	var n := offset / distance
	var upper: float = arm.upper_length
	var fore: float = arm.fore_length
	var cos_theta := clampf((distance * distance + fore * fore - upper * upper) / (2.0 * distance * fore), -1.0, 1.0)
	var theta := acos(cos_theta)
	# Orthonormal frame on the elbow circle: u follows the requested direction.
	var u := ideal_dir - n * n.dot(ideal_dir)
	if u.length_squared() < 0.0000001:
		u = arm.pole - n * n.dot(arm.pole)
	if u.length_squared() < 0.0000001:
		u = Vector3.RIGHT - n * n.dot(Vector3.RIGHT)
	if u.length_squared() < 0.0000001:
		return {}
	u = u.normalized()
	var v := n.cross(u)
	var natural_dir: Vector3 = (wrist_point - natural.elbow).normalized()
	var natural_phase := atan2(natural_dir.dot(v), natural_dir.dot(u))
	var target_phase := natural_phase * (1.0 - clampf(weight, 0.0, 1.0))
	var phase := natural_phase
	if not _elbow_allowed_at(arm, wrist_point, n, theta, u, v, natural_phase):
		return {}
	if _elbow_allowed_at(arm, wrist_point, n, theta, u, v, target_phase):
		phase = target_phase
	else:
		# Natural is feasible, the wanted phase is not: keep the closest feasible phase.
		var step := wrapf(target_phase - natural_phase, -PI, PI)
		var low := 0.0
		var high := 1.0
		for iteration in 8:
			var middle := (low + high) * 0.5
			if _elbow_allowed_at(arm, wrist_point, n, theta, u, v, natural_phase + step * middle):
				low = middle
			else:
				high = middle
		phase = natural_phase + step * low
	var direction := (n * cos(theta) + (u * cos(phase) + v * sin(phase)) * sin(theta)).normalized()
	return {"elbow": wrist_point - direction * fore, "wrist": wrist_point}


func _elbow_allowed_at(arm: Dictionary, wrist_point: Vector3, n: Vector3, theta: float, u: Vector3, v: Vector3, phase: float) -> bool:
	var direction := (n * cos(theta) + (u * cos(phase) + v * sin(phase)) * sin(theta)).normalized()
	var elbow := wrist_point - direction * float(arm.fore_length)
	return _shoulder_allowed(elbow - arm.shoulder)


func _measure_rifle_alignment() -> void:
	var arm := arms[1]
	var had_state := arm.has("limited_twist")
	var saved: float = arm.get("limited_twist", 0.0)
	_solve(arm, _rest_target(1))
	var rest_hand := get_hand_pose(false).basis.orthonormalized()
	if had_state:
		arm["limited_twist"] = saved
	else:
		arm.erase("limited_twist")
	_rifle_alignment = _rest_target(1).basis.orthonormalized().inverse() * rest_hand * _rifle_mount.basis.orthonormalized()
	_rifle_alignment_valid = true


func _apply_animation(player: AnimationPlayer, weight: float, fingers_only: bool, delta: float) -> void:
	if player == null or not player.is_playing() or animation_pose == null: return
	var clip := player.get_animation(player.assigned_animation)
	if clip == null: return
	animation_pose.reset_bone_poses()
	player.advance(maxf(delta, 0.0))
	var affected: Dictionary = {}
	for track in clip.get_track_count():
		if not clip.track_is_enabled(track) or clip.track_get_key_count(track) == 0: continue
		var type := clip.track_get_type(track)
		if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]: continue
		var path := clip.track_get_path(track)
		if String(path.get_concatenated_names()) != "AnimationPose" or path.get_subname_count() != 1: continue
		var bone := skeleton.find_bone(path.get_subname(0))
		if bone < 0: continue
		if fingers_only and "Finger" not in skeleton.get_bone_name(bone): continue
		if not affected.has(bone): affected[bone] = []
		affected[bone].append(type)
	for bone: int in affected:
		if _bone_owners.has(bone) and _bone_owners[bone].owner != StringName(player.name): continue
		var base := skeleton.get_bone_pose(bone)
		var sampled := animation_pose.get_bone_pose(bone)
		var name := skeleton.get_bone_name(bone)
		var chain := "_Clavicle" in name or "_UpperArm" in name or "_Forearm" in name or "_Hand" in name
		var result := base
		var blend := clampf(weight, 0.0, 1.0)
		# Unkeyed channels retain IK/earlier layers; animation scale never distorts the skin.
		if Animation.TYPE_ROTATION_3D in affected[bone]:
			var rotation := base.basis.orthonormalized().get_rotation_quaternion().slerp(sampled.basis.orthonormalized().get_rotation_quaternion(), blend)
			result.basis = Basis(rotation).scaled(base.basis.get_scale())
		if not chain and Animation.TYPE_POSITION_3D in affected[bone]:
			result.origin = base.origin.lerp(sampled.origin, blend)
		skeleton.set_bone_pose(bone, result)
		if bone not in _animation_bones: _animation_bones.append(bone)


## 动画库轨道指向 AnimationPose:骨骼名；不要向变形 Skeleton3D 直接写骨。
## GestureAnimation 只接管 Finger 骨，ActionAnimation 可接管全部旋转/附件位移。
func get_pose_player(action: bool = true) -> AnimationPlayer:
	return get_node_or_null("ActionAnimation" if action else "GestureAnimation") as AnimationPlayer


## direction 是 ArmRig 局部空间的射击前向，不是手柄输入；世界方向先乘 global_basis.inverse()。
func trigger_recoil(left: bool, direction: Vector3, strength: float = 1.0) -> void:
	if direction.is_zero_approx() or not direction.is_finite() or not is_finite(strength) or strength <= 0.0: return
	if not arms.is_empty() and _chain_owned(arms[0 if left else 1]): return
	_recoil_pulses.append({"side": 0 if left else 1, "offset": -direction.normalized() * recoil_distance_ratio * arm_length_m * strength, "age": 0.0, "duration": maxf(recoil_duration, 0.02)})


func _apply_recoil(arm: Dictionary, offset: Vector3) -> void:
	if offset.is_zero_approx(): return
	var upper := skeleton.transform * skeleton.get_bone_global_pose(arm.upper)
	var fore := skeleton.transform * skeleton.get_bone_global_pose(arm.fore)
	var hand := skeleton.transform * skeleton.get_bone_global_pose(arm.hand)
	# Re-solve the positional chain after animation, preserving its bend plane and wrist orientation.
	var recoil_arm := arm.duplicate()
	recoil_arm.shoulder = upper.origin
	recoil_arm.pole = (fore.origin - upper.origin).normalized()
	var positions := _solve_positions(recoil_arm, hand.origin + offset)
	var upper_delta := Basis(Quaternion((fore.origin - upper.origin).normalized(), (positions.elbow - upper.origin).normalized()))
	var fore_delta := Basis(Quaternion((hand.origin - fore.origin).normalized(), (positions.wrist - positions.elbow).normalized()))
	upper.basis = upper_delta * upper.basis
	fore.basis = fore_delta * fore.basis
	fore.origin = positions.elbow
	hand.origin = positions.wrist
	var to_skeleton := skeleton.transform.affine_inverse()
	_set_global_pose(arm.upper, to_skeleton * upper)
	_set_global_pose(arm.fore, to_skeleton * fore)
	_set_global_pose(arm.hand, to_skeleton * hand)
