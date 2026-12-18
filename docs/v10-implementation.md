# v10 第一轮实施与核查

共享检出基线为 `9256fbd`，未提交、推送或新建分支。阶段一至六完成。阶段七已通过命令行迁移 579 个文件，[逐文件清单](v10-moves.tsv) 记录旧路径和新路径。迁移后 24 个项目测试均通过，常规编辑器导入仍受插件占用影响。测试不含第三方插件。

## 执行环境与限制

- Godot MCP 的 `get_godot_version` 返回 `4.7.2.stable.mono.official.ed1daf0bf`，`get_project_info` 确认工作目录为 `E:\Projects_Godot\gundam-vr-demo`。headless 使用同版本 Mono 控制台，关闭 XR。
- 迁移重试时 `cockpit/hud_dashboard.tscn` 已恢复，一并迁入 `Tscn/cockpit/`。保留已有策划案改动、Audio 目录及插件临时文件。阶段一至六保留当时的路径，可按清单查找新路径。
- 项目原有警告 `Property not found: 'xr/openxr/extensions/hand_tracking'.` 仍在。最终测试日志没有脚本错误或引擎错误。headless 中视觉用例只检查节点、网格和属性，不输出截图。
- 下列每个阶段列出手改文件及对应测试编号，具体命令见文末。各阶段测试文件本身的改动也列在文件清单中。

## 一　眼位与双臂

`SeatYaw` 以眼位为转轴，承载座舱和 XR 追踪空间。虚拟座椅的转动不会改变 OpenXR 局部采样，控制器从头显局部偏航扣除已承担的角度，防止持续自转。固定 ±170° 输入收敛到座椅 ±20°。ArmRig 固定在机体，校准时和跟随时分别将手柄位置及朝向换算到机体坐标。XR 加速度视差只移动 Cockpit_Assembly，球面标记原点保持在眼位。

改动包括 `cockpit/{mecha_player.tscn,eye_reference.gd}`、`arm_rig/xr_arm_adapter.gd`、`debug_flight/{debug_flight.tscn,shield.gd}`、`arm_rig/tests/{arm_control_flow,arm_visual,desktop_integration}_test.gd`、`cockpit/tests/{target_tracker,right_hand_aim,dom_duel}_test.gd`、`debug_flight/tests/{flight_input,flight_feedback}_test.gd`。同时清除了原 arm_visual_test 文件尾的残缺语句。

## 二　HUD 原色与箭头

移除标记的绿色调制，保留近战锁定动画。共享箭头材质按 3 Hz 在原色与 #FF5A5A 间切换，边长 0.12 m。测试覆盖纹理、空槽、颜色和切换周期。

改动包括 `cockpit/{hud_sphere,hud_target_marker}.gd` 和 `cockpit/tests/{hud_sphere,hud_animation,target_tracker}_test.gd`。

## 三　绝对牵引

移除满偏角与指数映射。用越界角除以 0.25 s 并逐轴限幅，扣除机体实际转过的角度，显示准星保持在边界内。保留右摇杆常规转向。刚体测试覆盖固定手势收敛和失追踪制动。

改动包括 `cockpit/{aim_settings.gd,README.md}`、`debug_flight/flight_input.gd`、`cockpit/tests/{right_hand_aim,combat}_test.gd`。

## 四　持枪辅助与突击

追踪阶段按 0.6 吸附，完成后跟随。切换采用 5.1 的 0.5 s 直接完成规则，第六节仍有切换后重新计时的旧描述。切换结束时将当前握姿映射到新目标，避免静止手柄立即脱离。脱离判定用未裁剪的瞄准方向，持续阈值 0.3 s。手动切换使用右摇杆 X，桌面沿用左右方向键。

近战锁定加扳机按下沿记录固定位置，默认偏差不超过 1° 时向前施力，目标上限 180 m/s。进入 12 m、达到 3 s、松开 Grip、失控或目标失效时停止。对移动目标，抵达原锁定点的 12 m 范围也停止，避免冲过原位置。突击结束后恢复常规制动。受加速度和距离限制，短途突击通常达不到速度上限。持剑按住扳机不再替玩家挥剑。既有光剑切割与火花通过回归。

改动包括 `cockpit/{target_tracker.gd,hud_sphere.gd,README.md}`、`debug_flight/{flight_body,flight_input,debug_flight_input}.gd`、`weapons/saber/beam_saber.gd`、`cockpit/tests/{target_tracker,combat,dom_duel}_test.gd`。

## 五　滚转及飞控参数

滚转松离合按 0.8 s 滑行，角加速度上限 2 rad/s²。左 Grip 以 0.6/0.4 判断按下与松开，0.35 s 双击启动回正，再按取消。回正按机体上方向计算，与 HUD 指示一致。保留 Pitch/Yaw 的独立刹停验收。

基线代码的 k_burst 实际为 3。采用 4.3 与 M8 的 6，覆盖 4.1 中的旧值。按 4.1 和 4.3 将推力上升和衰减时间从 0.04/0.5 s 调整为 0.15/0.15 s，制动上限从 30 调至 80 m/s²。闪避解析增速为 `6 × 60 × (0.2 − 0.1 × (1 − exp(−2))) = 40.8721 m/s`，比旧上限 40 高 0.8721 m/s。120 Hz 离散实测 42.1511 m/s，比旧上限高 2.1511 m/s，与解析值相差 1.2790 m/s，小于单物理步容差 3 m/s。旧 25–40 m/s 区间没有通过，当前验收按公式执行。

改动包括 `debug_flight/{flight_body,flight_input,debug_flight_input}.gd`、`cockpit/hud_sphere.gd`、`debug_flight/tests/{flight_input,flight_physics}_test.gd`。

## 六　光束与粒子

光束长度采用工作区策划案 7.5 的 50 m，任务摘要写的是 32 m。宽度保持 1 m。光束命中敌机部件或导弹时在射线交点显示池化世界空间爆炸面，同一物理帧合并。默认直径 6 m，寿命 0.30 s，前 40% 放大，后 60% 淡出。敌机尾迹 0.12 s。座舱撞击单独开关，默认划痕 0.45 s，随机擦过率 0.045 次/s，敌方光束命中机体或护盾时触发。未用头显或实际渲染器判断外观。

改动包括 `weapons/beam/{beam_bolt,beam_rifle}.gd`、`weapons/beam/tests/beam_bolt_test.gd`、`cockpit/{heat_source.gd,enemy_unit.gd,impact_fx.gd,impact_fx.gd.uid,mecha_player.tscn}`、`cockpit/tests/dom_duel_test.gd`。

## 七　资源迁移与验证

按用户最新指示改用命令行。通过标准输入执行 Python，检查目标路径和重名后用 `Path.rename` 移动文件。未使用 Computer Use，未创建临时脚本。按 7.6 迁入 `Tscn/` 14 个、`resource/` 423 个、`scripts/` 142 个，含 205 个 `.import`、69 个 `.uid`。四份模块 README 随脚本移动。所有目标均可被 Git 识别，未暂存。旧空目录保留。

- 更新 `project.godot` 主场景、脚本的加载路径、场景及资源依赖、着色器、导入元数据和 HUD 材质的相对贴图路径。`addons/arm_debug/` 仅更新 `arm_gizmo.gd` 和 `arm_inspector.gd` 中的三处预加载路径。autoload 继续使用 UID，动作映射和导出预设无需改动。
- 保留模型、贴图和源文件的原始字节。`resource/Model/source/dom.glb.2026-12-17.bak` 的迁移前后 SHA-256 均为 `19a50b976a43a29f6d4beef3adc698b34aba86edb63013879cc4d6bc0b888ee0`。
- 为避免重新导入时在模型旁重复提取 PNG，手臂、光剑、座舱和空间站四个 GLB 的 `gltf/embedded_image_handling` 从 1 改成 2，采用 [Godot 内嵌 Basis Universal 纹理](https://docs.godotengine.org/en/stable/classes/class_gltfstate.html#enum-gltfstate-handlebinaryimagemode)。原 PNG 保存在 `resource/texture/`。压缩后的外观和显存占用还需在实际渲染器验证。
- 项目已禁用 Blender 导入。五份历史 Blender 导入缓存按新路径复制到本机 `.godot/imported/`，保留原缓存。更新本机 `.godot/editor/` 的布局、项目元数据和脚本缓存中的旧路径。未验证全新检出上的 Blender 源文件导入。
- 迁移后扫描 856 项项目引用（含敌机三档动态路径）、653 项导入引用及 11 项 MTL 贴图引用，缺失 0。286 个已有 UID 全部保留，场景及资源中 313 项带 UID 的外部引用全部匹配。`git diff --check -- project.godot addons/arm_debug` 通过。
- 迁移期间已有的 Godot 窗口显示 `(*) mecha_player.tscn`，未关闭该窗口。以下结果仅针对磁盘版本。请先把需要保留的未保存改动另存为副本，再重新打开项目并核对 `Tscn/cockpit/mecha_player.tscn`，避免直接保存到旧路径。

### 迁移后的命令与结果

在项目根目录使用 Git Bash。下列命令按顺序分别用于常规导入、恢复模式导入、恢复模式编辑器检查、主场景启动和离线地图构建脚本语法检查。

```bash
g=/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe
"$g" --headless --xr-mode off --path . --import
"$g" --headless --xr-mode off --path . --import --recovery-mode
"$g" --headless --xr-mode off --path . --editor --recovery-mode --quit-after 120
"$g" --headless --xr-mode off --path . --fixed-fps 90 --quit-after 10
"$g" --headless --xr-mode off --path . --check-only --script res://scripts/space/rebuild.gd
```

上述进程退出码均为 0。常规导入日志报错，已有编辑器进程占用 `~libgodotopenxrvendors.dll`，并出现旧着色器路径。修正本机缓存路径后，恢复模式复查未再报告缺失依赖，仍出现 `Unable to start the timer because it's not inside the scene tree`，调用栈指向 `GodotTools.HotReloadAssemblyWatcher.RestartTimer()`。常规编辑器无错误导入尚未确认。主场景与地图脚本检查通过，保留原有手部追踪设置警告。

迁移后逐个运行以下 24 条命令，各进程退出码均为 0，无脚本或引擎错误。编号沿用下方阶段表。

```bash
g=/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/space/clearance_test.gd  # 1
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_assets_test.gd  # 2
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_control_flow_test.gd  # 3
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_controller_test.gd  # 4
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_debug_layers_test.gd  # 5
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_debug_visual_test.gd  # 6
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_preview_test.gd  # 7
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/arm_visual_test.gd  # 8
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/desktop_integration_test.gd  # 9
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/arm_rig/tests/weapon_first_driver_test.gd  # 10
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/combat_test.gd  # 11
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/dom_duel_test.gd  # 12
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/hud_animation_test.gd  # 13
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/hud_sphere_scene_test.gd  # 14
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/hud_sphere_test.gd  # 15
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/right_hand_aim_test.gd  # 16
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/saber_parts_test.gd  # 17
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/target_tracker_test.gd  # 18
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/debug_flight/tests/dash_input_test.gd  # 19
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/debug_flight/tests/flight_feedback_test.gd  # 20
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/debug_flight/tests/flight_input_test.gd  # 21
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/debug_flight/tests/flight_physics_test.gd  # 22
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/debug_flight/tests/motion_states_test.gd  # 23
"$g" --headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/weapons/beam/tests/beam_bolt_test.gd  # 24
```

## 待头显验证与决定

- 双眼视差及物理插值下的眼位稳定性、座椅偏航手感、回头及重新校准、ArmRig 坐标换算和手腕阻尼。
- 准星边界、吸附与切换手感、目标脱离、突击路径和刹车距离、挥剑切割与震动。
- 滚转惯性、双击回正、命中特效、尾迹、撞击粒子、FOV 舒适度和一体机帧率。
- 仍需确定闪避增速的实机验收范围，并核对旧窗口中有无需要合并的未保存编辑。

## 迁移前的阶段测试命令与结果

下表编号对应后面的命令。阶段测试均已通过，无剩余失败用例。此节保留原始命令，当前路径的复跑命令见第七节。测试开发时修正过变量重名、参数位置、RID 数组类型、缩进和脱离场景树的测试刚体。最终复跑按进程退出码及错误日志共同核查。

| 阶段 | 通过用例编号 |
| --- | --- |
| 1 | 3、9、8、21、20、16 |
| 2 | 15、13、14、18 |
| 3 | 16、11、21 |
| 4 | 18、11、12、17、16、21 |
| 5 | 21、22、19、20、12、15 |
| 6 | 24、12、11、17、18、20 |
| 迁移前复验 | 1–24 |

```bash
# 1
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://Scene/kepler_rift/clearance_test.gd
# 2
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_assets_test.gd
# 3
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_control_flow_test.gd
# 4
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_controller_test.gd
# 5
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_debug_layers_test.gd
# 6
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_debug_visual_test.gd
# 7
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_preview_test.gd
# 8
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/arm_visual_test.gd
# 9
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/desktop_integration_test.gd
# 10
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://arm_rig/tests/weapon_first_driver_test.gd
# 11
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/combat_test.gd
# 12
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/dom_duel_test.gd
# 13
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/hud_animation_test.gd
# 14
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/hud_sphere_scene_test.gd
# 15
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/hud_sphere_test.gd
# 16
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/right_hand_aim_test.gd
# 17
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/saber_parts_test.gd
# 18
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://cockpit/tests/target_tracker_test.gd
# 19
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://debug_flight/tests/dash_input_test.gd
# 20
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://debug_flight/tests/flight_feedback_test.gd
# 21
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://debug_flight/tests/flight_input_test.gd
# 22
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://debug_flight/tests/flight_physics_test.gd
# 23
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://debug_flight/tests/motion_states_test.gd
# 24
/c/Users/12118/Documents/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe --headless --xr-mode off --path . --fixed-fps 90 --quit-after 3000 --script res://weapons/beam/tests/beam_bolt_test.gd
```
