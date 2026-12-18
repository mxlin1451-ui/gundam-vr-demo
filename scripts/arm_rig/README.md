# 手臂模型接入与验证

当前运行模型为 `res://resource/Model/arms.glb`，替换旧的全身 FBX。`ArmController` 保留导入骨架下的 `arm`、`riflea`、`shielda` 三张完整网格和原始 Mesh/Skin，不切分手部顶点。旧 `tools/build_hand_rig.gd` 及 `debug_rig/hand_*` 生成资源已删除；旧 FBX 不再作为运行模型依赖。

## 骨骼与坐标映射

- 骨架 58 根骨骼，每张 Skin 有 58 个绑定。左右主链按 `ValveBiped.Bip01_{L|R}_{Clavicle|UpperArm|Forearm|Hand}` 查找，避免依赖导入骨骼索引。
- 辅助 `forearmL/R` 已合并。`elbowL/R_missile*` 挂在对应 Forearm；`weaponR` 挂在右 Hand；`elbowL_shield` 挂在左 Forearm。
- GLB 为 Y-up，模型 +X 对应左臂。模型到座舱采用绕 Y 轴 180° 的旋转，将左臂放在座舱 −X。按肩→肘→腕的 rest 链长归一到 `arm_length_m`（默认 0.65 m），不复用 FBX 的 Z-up 转换或根缩放。
- 默认肩位 (±0.2, −0.25, 0) m。Clavicle 只平移到固定肩位；UpperArm、Forearm、Hand 接受两骨解析 IK 和关节限位；手指、装甲、武器骨保留局部 rest 并跟随父骨。
- 静止手腕目标 `rest_wrist_ratio` 以臂长为单位（默认 `(0.060, −0.150, −0.450) / 0.65`），实际偏移为 `rest_wrist_ratio × arm_length_m`。因此调整臂长时静止姿态整体等比缩放，手腕不会停在旧位置把手臂折进胸前。
- 手骨基准轴与手柄 −Z（指向）对齐，不再是手骨 +X 方向；`hand_roll_degrees`（默认 −90°，右手镜像）绕该轴滚转，使掌心朝向身体中线。手腕的 swing/twist 也绕手柄 −Z 分解：扭转量交给 Forearm，剩余 swing 作为手腕 pitch/yaw 限位。
- 新骨架没有 `IK_ElbowPole`。`left_elbow_pole` 在座舱局部空间定义左肘弯曲方向，默认 (−0.4, −1, 0)，右侧镜像 X。编辑器修改参数后更新预览；调整模型或臂长才重新实例化骨架。
- 三张蒙皮均设置覆盖活动范围的 custom AABB，避免姿态变化后被原始 rest 包围盒误剔除。

## 输入接口

`set_targets(left, right)` 接收座舱局部 Transform3D。`raw_left_pose/raw_right_pose` 保留未限位目标，`get_hand_pose()` 返回受限后的显示手骨位姿。`xr_arm_adapter.gd` 只从真实追踪数据接入目标；无追踪时固定 rest。桌面游戏不模拟手柄 Pose。

运行时先显示装甲初始姿态，等待有效追踪和右扳机确认，再以确认时的左右 grip 位姿匹配该姿态。之后目标位置 = 已确认机甲腕点 + rig_from_cockpit.basis ×（当前玩家 grip 位置 − 已确认玩家 grip 位置）× 臂长比；朝向保存独立的左右握持修正。它不改飞控 raw Pose，不把玩家位置直接当机甲位置，不积分输入。

`rebase_hand()` 保留为未校准的肩点映射工具和数值测试入口：以玩家肩点（`seat_shoulder`，默认 (±0.2, −0.25, 0)）平移到机甲肩位；当前运行跟随使用 `map_calibrated_hand()`。

手柄相对肩的位移按 arm_length_m / pilot_arm_length_m 缩放（玩家臂长默认 0.65 m），手柄朝向不缩放。2 m 机甲臂不再接收只有约 0.46 m 的未缩放目标，避免过度折叠。当前场景继承脚本的向下肩锥轴 (0, −1, 0)。肩锥轴是允许区域的方向，不是输入轴映射。开局校准核心与后续设计见 [校准方案](../docs/开局设备与姿态校准方案.md)。

枪盾当前跟随模型绑定骨运动；收枪、拔剑、手指握持的具体动画片段尚未制作。射击入口和当前场景装配缺失见下文。

## 当前飞行场景的 2 m 手臂姿态

Arm Length M 保持 2.0 m，肩点保持 (±2, −0.25, −1)。Shoulder Cone Axis 当前继承脚本默认值 (0, −1, 0)，不要通过增大 Y 来提高肩点：该参数是方向，(0, 30, −1) 会让活动锥几乎朝上，并将低处目标向上推。肩点高度应调整 Left/Right Shoulder 的 Y。

Rest Wrist Ratio 校准为 (0.08, −0.3, −0.65)，对应静止手腕相对肩点向外 0.16 m、向下 0.60 m、向前 1.30 m；仅控制未追踪时的姿态。追踪使用玩家臂长 0.65 m 对应机甲 2.0 m 的位移比例，前臂中立角保留场景现值。桌面集成测试覆盖静止、自然握持、低位握持和前伸，检查双肘在肩点前下方、可达手腕不被抬高。

## 前臂中立角与相对扭转范围

在 ArmRig 检查器中先调整 **Twist Neutral Degrees**，修正静止前臂及盾牌的安装朝向；再用 **Twist Min Degrees / Twist Max Degrees** 设置相对此姿态的活动范围。启用 Debug Preview 时，中立角会立即反映到静止预览。中立角默认 0°，具体安装角度由模型外观确定，不预设未经实机确认的偏移。

左臂中立角取设置值，右臂取相反符号。Min/Max 沿各自手柄指向轴取带符号的增量，不因中立角而缩小：例如左臂中立角 30°、Min −45°、Max 60°，最终扭转范围为 −15° 到 90°；右臂中立角为 −30°，同一增量范围对应 −75° 到 30°。这是 IK 参考姿态下沿前臂纵轴的旋转，不是世界或父骨坐标的 XYZ 欧拉角。

算法先限制手柄相对扭转，再叠加模型中立角；前臂与手部一起旋转，手腕位置和肘肩位置不变。Hand Roll Degrees 仍只控制手掌相对模型的固定朝向，不用于修正前臂。原始 Pose 与飞控 Roll 不受这两个模型参数影响。运行诊断中 twist_degrees 保留相对角，twist_total_degrees 为加上左右中立角后的总角。

## 素材配置与保存

ArmRig 的 Assets 直接引用 `res://resource/config/game_assets.tres`。展开检查器中的 Assets，或打开该资源，可修改 Arms Model、HUD 贴图、武器着色器及 Aim Settings；保存该资源后写入 `.tres`，共享此资源的场景会一起使用新配置。需要单独配置时，先将 Assets 设为独立资源并保存。ArmRig 的 Model Scene 非空时优先使用该覆盖值。

替换 Assets 或修改其中的 Arms Model 会自动刷新编辑器预览；清空 Arms Model 且没有 Model Scene 覆盖时不显示模型。ArmRig 场景默认开启 Debug Preview；关闭该选项会隐藏编辑器预览，不影响运行时模型。臂长、肩点及关节限位仍是 ArmRig 节点参数，正常保存场景即可。

## 检查器调试（不运行）

项目已启用 Arm Pose Debugger 插件（addons/arm_debug）。打开飞行场景并选中 ArmRig，在 3D 视图中调节；若旧编辑器未刷新插件，重新打开项目。生成的骨架不保存进场景，调试线与拖动控制点由插件绘制，不需要单独选择内部 Mesh。

1. **尺寸与安装**：只用 Arm Length M 调节臂长；肩点控制安装位置，ArmRig 节点 Scale 保持 (1,1,1)。Skeleton 与三个蒙皮网格共用同一根变换，保存原始 Skin，不分别缩放 Mesh。臂长或模型改变才重建骨架，其余调节不重建。
2. **初始姿态**：Rest Wrist Ratio 为相对臂长的腕点，左右镜像；Rest Hand Degrees 为初始手柄参考朝向，右手镜像 Y/Z。Twist Neutral 控制前臂安装中立角，Hand Roll 只控制手掌安装角。它们都不覆盖真实追踪数据。
3. **关节限位**：肘角、伸展比例和前臂扭转均以一对 Min/Max 编辑并自动排序。原属性名继续保存和兼容已有场景，但不重复显示。肘角与伸展范围取交集，检查器顶部显示实际生效的米制范围；无交集会警告，并优先保持骨段长度和肘角。
4. **姿态预览**：开启 Debug Preview，Preview Pose 选择初始、最近/最远、肘端点、肩部上/下/外展边界、扭转/手腕端点或后座峰值。Preview Amount 从 0（初始）拖到 1（所选端点）；网格和骨架一起变化。请求与实际不同表示其他约束正在生效，不会为达到单个端点而偷偷放宽另一限位。

青色线是手臂、手指和武器骨架；绿色十字为实际腕点，橙色十字与连线为请求腕点及误差；蓝色线显示伸展半径参考、肩部活动锥和前臂扭转弧。蓝色半径圆只是距离参考，并不表示整圈都能到达，实际还受肩锥与身体前半空间约束。Preview Bones / Limits 可分别关闭以减少遮挡。

在“初始姿态”预览下，可直接拖动两个肩点、左右初始腕点和左肩处的锥轴端点；腕点调节左右镜像，锥轴左右共用，支持 Ctrl+Z。拖动沿当前视图平面进行，需要调整深度时换视角再拖。更改初始腕点不会自动更改飞控或玩家肩点。

所有预览均调用运行时 IK；顶部报告肘角、总扭转角和腕点误差。自然握持被上抬时，先看肩锥轴与误差线；改变高度应调肩点 Y，不能把锥轴当位置。

高级设置中的 Write parameters to script defaults 仍用于改写共享脚本默认值；日常只保存当前场景即可。预览模式不影响运行游戏的控制姿态。

## 动画与后座层

当前默认合成路径为 **手柄 IK / 初始姿态 → GestureAnimation → ActionAnimation → 后座**；不将覆盖顺序作为检查器参数或动画接入的固定契约。手柄仍保留 raw Pose；最终显示骨骼由同一入口 evaluate_pose 合成，XR 适配器之后在 process_priority=100 更新。

- **GestureAnimation**：只接管名称含 Finger 的骨骼，用于抓握。手臂继续跟随手柄。
- **ActionAnimation**：覆盖动画实际含轨道的骨骼，可用于换武器；同一骨骼优先于手势和 IK。没有轨道的骨骼或旋转/位置通道保留之前的层，Gesture Weight / Action Weight 控制混合。
- **后座**：trigger_recoil(left, direction, strength) 接收 ArmRig 局部射击前向，取其反方向施加位移。脉冲立即达到峰值，然后按 Recoil Duration 平滑归零；连发叠加但总位移不超过 Recoil Distance Ratio × 臂长。它在覆盖动作之后重新求解肘腕位置，带动 Forearm 和武器，保持上臂/前臂长度、手部朝向与手指动画，不单独平移 Forearm 造成关节脱开。

两只 AnimationPlayer 是 ArmRig 场景的真实子节点。打开 Tscn/arm/arm_rig.tscn 编辑它们，或在实例上开启 Editable Children；AnimationLibrary 可直接保存到对应节点。轨道需要指向临时采样骨架 **AnimationPose:骨骼名称**，例如 AnimationPose:ValveBiped.Bip01_R_Forearm；轨道类型用 Rotation3D / Position3D。采样骨架与变形 Skeleton3D 分开，避免 AnimationPlayer 与 IK 互相覆盖。现有动画若指向 Skeleton3D 或带额外根路径，需要把路径重定向到 AnimationPose，骨骼名称一致即可。

手臂主链的动画旋转优先；主链平移轨道和动画缩放被忽略，防止拉长骨段、破坏蒙皮和尺寸同步。手臂换武器位移应通过肩肘腕旋转表现；武器附件骨允许位置轨道。这里只建立动画兼容入口，没有新增具体抓握/换武器片段。射击脚本入口已连接后座，运行场景的枪口装配仍待补齐。

```gdscript
# 给 ActionAnimation 添加库后：
arm_rig.get_pose_player(true).play("switch_weapon")
# 握持：对应片段的轨道只含手指骨。
arm_rig.get_pose_player(false).play("grip")
# direction_world 来自枪口射击方向，冻结在开火这一刻。
var direction_local = arm_rig.global_basis.inverse() * direction_world
arm_rig.trigger_recoil(false, direction_local)
```

未独占接管时，停止动画后对应骨骼恢复 IK/初始姿态；不会将上一帧的后座累加到下一帧基础姿态。尺寸重建后播放器重新绑定采样骨架，动画库仍保留。后座方向不会因手柄后续转动而改变。


### 独占骨骼接口

- `get_bone_target(name)` 读取完整骨骼局部姿态（含 rest）；`set_bone_target(owner, name, pose)` 供已持有控制权的外部系统写入。输入不是世界变换或 rest 增量。主链只接受旋转，保留位置和骨段长度。
- `get_chain_bones(left)` 返回 Clavicle / UpperArm / Forearm / Hand 的名称；`claim_bones(owner, names)` 原子申请控制权，遇到其他 owner 时失败。申请主链任一骨会扩展到整条链，避免父骨 IK 间接覆盖子骨；手指可单独申请。
- owner 使用 `ActionAnimation` / `GestureAnimation` 时允许对应播放器写入；其他动画、IK 和该侧后座暂停写入被接管的链。已有后座脉冲被丢弃，接管期间的新脉冲不排队。未接管的手和手指仍沿原路径运行。
- 先停止对应播放器，再 `release_bones(owner)`；固定 0.2 秒平滑交回 IK/初始姿态，没有新增检查器参数。外部系统释放后不能继续写入。

```gdscript
var owner_id := &"ActionAnimation"
if arm_rig.claim_bones(owner_id, arm_rig.get_chain_bones(false)):
	arm_rig.get_pose_player().play("existing_clip")
# 动画完成时由接入方调用：
arm_rig.get_pose_player().stop()
arm_rig.release_bones(owner_id)
```

### 校准与输入

`xr_arm_adapter.gd` 管理 GUIDE → WAIT_CONFIRM → CAPTURE_BASELINE → FOLLOW。GUIDE 显示装甲初始姿态和头显内文字，双手有效追踪连续 0.5 秒后允许确认；预先按住扳机不能直接确认。右扳机确认记录基准，松开后进入跟随。失去任一手追踪时回到引导并屏蔽游戏命令，不用无效值覆盖已记录样本；可调用 `begin_calibration()` 重做。

复用 OpenXR 的 `fire_primary`（右 `/user/hand/right/input/trigger/value`）作为确认，阈值 0.5；桌面保留现有 `fire_primary` 鼠标左键，不产生合成手柄 Pose。没有新增 `project.godot` 映射，也未改动摇杆飞控含义。`FlightInput.calibrate_confirm` 在 `controls_enabled=false` 时仍保留原始扳机状态，其余游戏命令被清零，避免确认时同时开火。

本版只保存会话内姿态基准，不自动推算玩家肩点/臂长，不持久保存 profile；`pilot_arm_length_m` 仍用于米制位移缩放。实际头显的提示可读性、握持舒适度和失追踪体验待实测。

### 射击与枪口

`debug_flight.tscn` 中 `MechaPlayer/BeamRifle` 是独立的 BeamRifle 实例，绑定 `flight_input`、`sight`（HUD_Sphere）、`arm_controller`（ArmRig）和 `own_body`。`BeamRifle._physics_process()` 读取 `fire_primary` 后调用公开的 `try_fire()`；外部武器事件也可直接调用它。成功从池中发射 `BeamBolt` 后发出 `shot_fired`，并把世界射击方向转换到 ArmRig 局部，再调用右臂 `trigger_recoil(false, direction_local, 1.0)`。后座仍在默认合成末尾重新求解肩肘腕，保持骨段连接与 IK 限位；校准 gate 同时阻止直接开火调用。

弹道取两点：起点是 `ArmRig.get_muzzle_position()`，即 `weaponR` 骨上 riflea 网格较窄枪口端的估计点（`RIFLE_MUZZLE_BONE_LOCAL`），随右手 IK 与后座实时变化；第二点是 `HUD_Sphere.get_aim_point(aim_distance)`，即准星方向（`aim_direction`，默认前向）上 `aim_distance`（默认 1000 m）处的世界坐标。子弹方向为两点之差归一化。枪身没有做精确标定，只保证起点跟随右手。

准星目前是 HUD_Sphere 中的占位方块（QuadMesh），后续替换资源库素材时保持 `aim_direction` 为唯一瞄准源。Shield 仍是 ArmRig 蒙皮网格的一部分，未单独拆出。

枪身比例：在 `arm_length_m = 2` 下，`riflea` 沿 `weaponR` 的长度约 2.7 m（骨架空间约 40 单位，手臂链约 21.7 单位），枪口位于远端。这是资产比例问题，若需要真实尺寸，应调整资产或 `arm_length_m`。

当前 `debug_flight.tscn` 没有 BeamRifle 实例，也没有已标定的 Muzzle 节点。模型只有 `weaponR` 绑定骨，不能据此假定枪口位置和射击轴。需要在武器上标定随右手运动的枪口 Node3D（−Z 为枪口前向），实例化步枪脚本并绑定 `flight_input`、`muzzle`、`arm_controller` 和 `own_body`。本次没有伪造枪口坐标，因此直接运行现有场景仍不会发射子弹。

### 上下跟随排查结果

手臂位置来自 XR grip 位姿，不来自 `project.godot` 的桌面轴或 OpenXR 的摇杆 Vector2；摇杆上下仍用于移动/俯仰。未发现把手臂上下误映射为左右的代码，也没有手臂位置积分或米/角度混用。当前场景数值扫描中，降低 grip 高度会降低肘点，不能据此声称已复现实机的“始终最大限位”。

发现并修复 `_solve_positions()` 的可复现问题：先软化首选肘方向会在尝试其他弯曲平面之前旋转本来可达的腕点。现改为先检查原腕点的可行肘圆，确实不可行才调整目标。原桌面前伸样本约 7 mm 的误差消失，现有姿态回归通过。新校准消除玩家初始握持点和机甲初始姿态之间的绝对偏差；是否完全解决实机现象仍需头显确认。

## 渲染检查

scripts/arm_rig/tests/arm_debug_visual_test.gd 使用与编辑器完全相同的调试线几何，渲染初始、伸展、扭转和后座四种姿态到系统 Temp，供检查网格与骨架的一致性。无头模式只检查调试网格。arm_preview_test.gd 直接实例化 arm_rig.tscn，检查伸展和扭转预览。

## 验证

Godot 4.7.2，命令中的程序路径按本机安装位置替换：

```text
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/arm_rig/tests/arm_controller_test.gd
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/arm_rig/tests/desktop_integration_test.gd
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/arm_rig/tests/arm_debug_layers_test.gd
Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/arm_rig/tests/arm_control_flow_test.gd
Godot_v4.7.2-stable_win64_console.exe --xr-mode off --rendering-method gl_compatibility --path . --script res://scripts/arm_rig/tests/arm_debug_visual_test.gd
```

新增测试覆盖 15 种预览 × 3 个进度、重建与蒙皮保留、成对限位和保存恢复、限位冲突、动画遮罩/优先级/停止恢复、后座方向/恢复/不漂移。已有 arm_controller_test 保留 4000 次 IK 扫描。桌面场景的空 ViewportTexture 报错及 hand_tracking 项目设置警告与本调试器无关；尚未进行头显验证或实际编辑器拖动验收。

## UV 与拓扑修复（2026-12-04）

Blender 源为 `resource/Model/source/arms_riflea_shield_trimmed.blend`，修复前备份为同目录 `arms_before_uv_topology_20261204_205950.blend/.glb`。已重新展开唯一的 `UVMap`，并将原配色烘焙到三张 2048² BaseColor 图（`resource/Model/source/textures/`），保留原金属度、粗糙度。GLB 内嵌贴图；Godot 已完成重新导入。

清理退化面、零长边和重复面，分离多面共边，重算法线；仅合并权重一致的重合点。5 个共面装甲岛错开约 4.3 mm，以消除检测到的 Z-fighting。骨骼、蒙皮权重和枪盾父子关系保留。

| 网格 | 三角面 | 退化面 | 多于两面共边 | 法线绕向错误边 | 零面积 UV |
| --- | ---: | ---: | ---: | ---: | ---: |
| arm | 9278 | 0 | 0 | 0 | 0 |
| riflea | 2012 | 0 | 0 | 0 | 0 |
| shielda | 3252 | 0 | 0 | 0 | 0 |

`resource/Model/source/uv_topology_qa.json` 的 game 检查通过，errors 为空。保留装甲接缝重合顶点、开放边界及背靠背接触面，避免破坏独立运动部件；模型悬空符合座舱用途。UV 粗栅格重叠估计为 arm 0.24%、riflea 0%、shielda 0.37%，不代表严格几何重叠为零。

重新导入后再次通过 inspect_model、4000 样本 arm_controller_test（failures=0）、desktop_integration_test；D3D12 Mobile 中立与扭转渲染截图已目视检查。导入进程曾报告 OpenXR vendors DLL 复制/加载失败及 debugger 插件未附加，进程最终退出码 0 且资源导入完成；后续测试未复现这些错误。上述验证未覆盖头显运行。

## 贴图整理（2026-12-04）

`Model/` 只保留 `arms.glb` 及其导入器提取的三张 BaseColor 贴图（`arms_arms_*_basecolor.png`）。这些图由 GLB 导入设置 `gltf/embedded_image_handling=1` 生成，导入后的场景直接引用，不能手工删除；重新导入 GLB 会重建。

已删除旧全身模型遗留的 `Model/body.png`、`Model/arms_body.png`，以及与之重复的 `Model/textures/` 源贴图。烘焙源图保留在 `resource/Model/source/textures/`；当前 Blender 文件内也打包了同一组贴图，`Model/textures/` 的旧路径引用不再需要。
