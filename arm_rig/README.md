# 手臂接入与验证（2026-11-30）

Godot MCP 已连接，`get_godot_version` 返回 `4.7.2.stable.official.ed1daf0bf`；已通过 MCP 查询项目、运行主场景、读取日志并停止本次启动的进程。MCP 无任意 `--script` 与截图接口，数值验证和 D3D12 截图使用命令行。

## 文件与接入

- `arm_controller.gd`：`set_targets(left: Transform3D, right: Transform3D)` 只接收座舱局部位姿。`raw_left_pose/raw_right_pose` 是武器判定可用的原始目标；`has_targets` 表示其有效性。`get_hand_pose()` 是受限后的显示骨骼位姿，包含模型手骨轴向校准。
- `arm_rig.tscn`：运行时从原始 FBX 实例提取 Skeleton3D 与整张 arm Mesh，保留原始 Mesh、Skin 及其 124 个绑定；完整保留 192 根骨骼。没有切分网格，没有修改源资源。
- `xr_arm_adapter.gd`：薄 XR 适配层，读取 grip Pose、检查双手 tracking，传入座舱局部 Transform3D；首次有效追踪将座椅基准对齐初始头位，可用导出参数关闭。追踪丢失回静态 rest。
- `tests/inspect_model.gd`：可重复运行的资源、ClassDB 与父子关系探测。
- `tests/arm_controller_test.gd`：合成目标、解析 IK、限位、骨点与蒙皮保留检查。
- `tests/desktop_integration_test.gd`：静态 rest、桌面相机、Jolt 继续积分检查。
- `tests/arm_visual_test.gd`：窗口渲染，保存中立位及 ±135° PNG。正常游戏不注入合成 Pose。
- `debug_flight/debug_flight.tscn`：刚体下新增 ArmRig、XROrigin3D/双控制器/XRCamera3D、局部座舱 OmniLight3D；桌面和 XR 相机 near=0.02 m。
- `project.godot`：仅新增 `[xr] openxr/enabled=true`、`shaders/enabled=true`，使引擎在启动时加载 OpenXR 与 XR 着色器。

XROrigin 与 ArmRig 是刚体的无物理子节点，不添加碰撞/质量/步行脚本。刚体、输入、推进力、相机原坐标均保留。桌面相机只有 OpenXR 初始化成功后才让位给 XR 相机。没有真实控制器时不生成移动目标，保持固定 rest。

## 解算与资源诊断

ClassDB 查证 `TwoBoneIK3D`、`SkeletonModifier3D`、`SkeletonIK3D` 都存在。给 TwoBoneIK3D 设置一个 setting 后查询实例属性，只有 target/pole/root/middle/end、轴向及虚拟末端参数，没有所需肘角、肩锥角、腕和前臂扭转限制。因此使用余弦定理两骨解析解与肘圆/约束平面交点；极端不可行目标通过有界二分调整显示方向。UpperArm 是 IK 根，Clavicle 只在建立 rig 时平移固定肩位，其他机甲骨骼和手指不直接参与 IK。

确认父子关系：shoulderL/R→Clavicle；armL/R→UpperArm；forearmL/R→Forearm；elbowL/R_missile1→forearmL/R。被动部件保留父级运动。

默认臂长 0.65 m、肩位 (±0.2, −0.25, 0) m；模型链长约 0.21714，缩放 2.993418。模型 pole 的偏移经导出校准转成下外方向。导出值的改动在场景建立时用于尺寸与肩位校准；修改这些结构参数后应重新实例化场景。

Godot 4 的 `set_bone_pose_*` 接收完整骨骼局部姿态；探测确认 `reset_bone_poses()` 后 pose 与 rest 相等，UpperArm 局部平移为 (0.071926, 0.055372, 0.000216)。目标局部姿态按 `parent_global.affine_inverse() * desired_global` 求得。若定义 rest 增量 delta，应为 `delta=rest^-1*local`，写 API 时仍需 `rest*delta=local`，不能只写 delta。没有使用 global pose override。

此前临时红色手网格的实现未保留，无法证明其唯一历史原因。本次证实以下可复现问题：

1. 原始 arm 顶点 AABB 中心为 (0.000033, 0.006080, +0.666167)。直接把裸网格放原点，Godot 相机看 −Z，它在相机后面，`is_position_behind()` 返回 true。改为红色、去掉 Skin 都不会改变这个位置。
2. FBX 的 Xi_ROOT 含 100 倍缩放、约 −90° X 旋转、平移 (0,0.605598,0.346465)，后级再乘 0.025。抽取 Mesh 后不能混用这些父变换与骨架局部坐标。本次保持 Mesh 与 Skin 原始关系，明确用骨架到座舱的单一变换取代导入根。
3. 原调试场景没有直接光源，第一次截图只有黑色双臂轮廓；随刚体移动的 OmniLight3D 使原始白/蓝材质可见。
4. 为移到座舱内的蒙皮设置覆盖完整活动范围的 custom_aabb，并把近裁面设为 0.02 m。两者是防御性修复，没有证据认定历史问题一定由剔除/近裁剪引起。

## 实际运行命令

工作目录 `E:\Projects_Godot\gundam-vr-demo`。以下为 Git Bash 中实际运行的命令；此执行器路径映射为 `/mnt/c`，不是 `/c`。未使用临时服务器。

```bash
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path 'E:\Projects_Godot\gundam-vr-demo' --script res://arm_rig/tests/inspect_model.gd
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path 'E:\Projects_Godot\gundam-vr-demo' --script res://arm_rig/tests/arm_controller_test.gd
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --headless --path 'E:\Projects_Godot\gundam-vr-demo' --script res://arm_rig/tests/desktop_integration_test.gd
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --path 'E:\Projects_Godot\gundam-vr-demo' --script res://arm_rig/tests/desktop_integration_test.gd
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --xr-mode off --path 'E:\Projects_Godot\gundam-vr-demo' --rendering-driver d3d12 --rendering-method mobile --script res://arm_rig/tests/arm_visual_test.gd
'/mnt/c/Users/12118/Documents/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off --fixed-fps 60 --path 'E:\Projects_Godot\gundam-vr-demo' --script res://debug_flight/tests/flight_model_test.gd
grep -RInE 'Input|KEY_|MOUSE_|_input\(' arm_rig --include='*.gd'
```

最后一条 grep 无匹配，退出码 1 表示无匹配。运行期脚本与测试中均没有 Input/键鼠读取；测试只调用已有飞控注入接口保持静止。

## 数值输出

| 检查 | 实际结果 |
| --- | --- |
| 原始/交付 Skeleton3D 骨数 | 192 / 192 |
| 原始/交付 Skin 绑定数 | 124 / 124，Mesh 和 Skin 为原资源引用 |
| 检查被动/手指/辅助骨局部姿态 | 180 根保持 rest |
| 可达点 | 54 样本，最大实际手骨目标误差 0.000000133 m |
| 超长目标 | 半径 0.636999965 m，期望 0.637 m，方向误差 0.000002121° |
| 最近→最远、肩后/身体内侧扫描 | 4000 样本；肘角 [23.020970°,150.000020°] |
| 极向量侧 | 最小点积余量 +0.000443291 m；未翻到另一半球 |
| 躯干平面 | 最大后穿量 0.000000052 m（浮点误差） |
| 肩锥角 | 最大 110.000053°（浮点误差） |
| 实际肩/肘骨点与解析解最大误差 | 0.000000122 m |
| 上/下臂长 | 0.281261902 / 0.368738098 m |
| 扫描骨段长度最大误差 | 0.000000293 m |
| 最小实际肩腕距离 | 0.188259438 m，由 150° 肘角约束决定，比 0.0975 m 更严格 |
| 零距离/六个轴向奇异目标 | 双手 14 样本通过，无无效值 |
| 腕 ±100° 输入 | 俯仰停在约 ±69.99998°、偏航约 ±40°，腕横滚绝对值 <0.00001° |
| 无目标 | 静态 rest、has_targets=false |
| 桌面集成 | current_camera=/root/DebugFlight/FlightBody/Camera3D，rest_static=true，integration_count=12，xr_active=false |

扭转扫描（实际手骨，已去除模型轴向校准）：

| 输入° | 实际° |
| ---: | ---: |
| −180 | −135.000000 |
| −150 | −135.000014 |
| −135 | −135.000000 |
| −120 | −122.962967 |
| −90 | −89.999996 |
| −45 | −45.000008 |
| 0 | +0.000006 |
| +45 | +45.000001 |
| +90 | +90.000009 |
| +120 | +122.962967 |
| +135 | +135.000000 |
| +150 | +134.999987 |
| +180 | +135.000000 |

±180° 是同一个 Transform3D；在这个精确反向点采用上一帧接近方向选择限位侧。软限位带使用末端斜率为零的三次曲线，因此接近限位时数值不完全线性。

## 窗口目视与 12.5 验收

D3D12 输出 `Forward Mobile`，RTX 4060 Laptop GPU，1280×900，PNG 保存均返回 0。目视检查正常目标、−135°、0°、+135° 截图：双臂位于画面前下方，白色装甲、蓝色腕部、手指清晰可见；没有其他身体/武器网格。手腕实测 (−0.30,−0.32,−0.52)/(+0.30,−0.32,−0.52) m。两端前臂未见明显 Candy-wrapper。截图与日志验证后按任务要求删除，可用保留测试脚本复现。

| 12.5 条目 | 结论 |
| --- | --- |
| 静止移动到可达边缘，不翻转、不穿身、肘沿极向量 | 合成骨点扫描通过极向量侧、肩锥角和躯干平面；没有真实手柄测试，也未做全网格/躯干碰撞验收，不能宣称完整通过 |
| 超长停在 0.98×臂长并指向目标 | 正前方合成超长目标数值通过；若目标同时违反肩限位，显示方向会受肩约束 |
| −135°～+135° 无明显 Candy-wrapper，超出停止 | 数值限位通过；0°及两端截图未见明显问题；完整动态头显扫转仍待实测 |
| arm 网格与全部骨骼数量一致 | 通过：整 Mesh、192 骨架骨、124 Skin 绑定全部保留 |

## 已知待验证项

- 当前机器错误 `RuntimeManifestFile::FindManifestFiles - failed to find active runtime file in registry`，继而 `OpenXR: Failed to enumerate number of extension properties`；引擎继续 normal mode。没有修改认证、运行时注册或其他环境设置。真实 Pose、座椅居中、舒适度/追踪丢失的头显测试尚未执行。
- 已有 `xr/openxr/extensions/hand_tracking` 属性缺失警告，本任务不改 addons 或其配置。
- 飞控回归输出 `implementation_failures=0 acceptance_failures=6`。三个轴均 steady95=0.633333 s（测试要求 0.3 s）、停到 0.1 rad/s=0.616667 s（要求 0.5 s），本次未调整飞控参数。
- 弱限位只影响显示。没有引入躯干碰撞求解、手指手势、武器命中或键鼠 Pose 模拟。
