# 统一输入层

flight_input.gd 由 flight_body.gd 每个物理步调用一次 sample_input(delta)。父节点是座舱刚体 FlightBody，左右控制器由场景导出引用接入。

- 桌面：debug_flight_input.gd 通过 InputMap 读取 WASD 平移、I/K 升降、Shift 加力、鼠标左右键、Ctrl 持盾。双击 I 上冲，M 齐射。
- XR：通过 OpenXR Action Map 读取同名逻辑动作。保留原有 XR Tools 动作、Pose 和 haptic；新增游戏动作沿用各 profile 支持的物理路径。纯手追踪没有摇杆和 X/Y，不能提供完整飞控。
- Vive 按住左 Menu 上升，0.35 s 内双击向机体上方冲刺。右 Menu 齐射，Touch 用右 B。远程框出现即可分配导弹，无需等待准星锁定。单次按下发射 8 枚，装填 4 s。
- XR 会话启用后不混入桌面输入。会话失焦或对应手失追踪时清空指令，桌面窗口失焦也清空指令。
- 左 Grip 按下记录局部朝向，使用 5° 死区、40° 饱和、平方曲线。松开或失追踪停止转向，恢复后须先松开再握下。Grip 有 0.6/0.4 滞回阈值。
- 不提供键鼠转向和键鼠 Pose。inject_controls() 只保留给数值测试，不影响 Pose 有效性。

## 输出

translation_local、target_angular_velocity、boost 供现有飞控读取。
fire_primary、saber_stance、target_switch、missile_requested、recenter_requested 分别供武器、索敌、齐射与回正逻辑读取。光剑状态屏蔽步枪开火输出。recenter_requested 是按住状态。

left_hand_pose、right_hand_pose 是相对于座舱刚体的原始 Transform3D，使用前必须检查对应的 left_hand_pose_valid / right_hand_pose_valid。无效时 Pose 数值保留，消费者不得使用。
right_hand_local_velocity 由座舱局部位置差分得到，首次追踪和恢复首帧为零。手臂适配层读取同一组原始 Pose，显示限位不改输入。
重新校准座舱时调用 reset_tracking()，清空历史，避免校准跳变成为转向或挥动。

平移死区和幂曲线仍由 flight_body.gd 处理。SAS 固定开启，只对无输入的平移轴制动。爆冲期间不制动冲刺轴。

## 巡航与武装状态

- 巡航：前向（左摇杆 ≥0.95，松开滞回至低于 0.8；桌面 W）**双击**进入 `cruising`。两次按下间隔不超过 `cruise_double_tap_window`（0.35 s）即进入巡航。按住不算双击。巡航不再依赖按住，松杆不退出，再次输入方向或按上升键退出，能量耗尽或失追踪时取消。`thruster_boost` 仍是独立的原始加力，与巡航取最大值。
- 持盾：`shield` 模拟量，XR 为左扳机，桌面为 Ctrl。
- `motion_states.gd` 挂在 `FlightControlSystem` 下，只读飞控数值，输出移动层（normal/cruising）与武装层两个槽，右槽 rifle/saber，左槽 none/shield。两槽与移动层互不约束，持盾时仍可开火。状态变化通过 `state_changed` 信号输出。
- `flight_feedback.gd` 根据实际运动状态控制桌面 FOV、尘埃和视野边缘遮罩。普通移动、巡航、冲刺的 FOV 增幅上限分别为 3°、8°、12°，取各档最大值。直线巡航和冲刺分别遮暗边缘 30% 和 65%，中央 70° 保持清晰。
- XR 沿用头显投影。`eye_reference.gd` 将追踪原点与父级变换分离，按 `SeatEyeRef` 的渲染姿态补偿一次头显平移。运动只让座舱模型产生最多 2 mm 视差，受击单独震动座舱模型。
- 光剑开启时 `fire_primary` 会被清零，因此右槽为 saber 时步枪无法开火；这一屏蔽在飞控层完成，武器不需要重复判断。

## 验证

Godot MCP 用于版本检查、主场景启动、日志收集与停止。MCP 不支持任意 --script，因此定向测试使用 CLI（在项目目录执行）：

    Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/debug_flight/tests/flight_input_test.gd
    Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path . --script res://scripts/arm_rig/tests/desktop_integration_test.gd

以下两项以每秒 90 帧模拟桌面和合成头显位移。使用实际渲染器时还会检查画面中心偏移与遮罩像素，加上 `--headless` 可只跑数值断言。

    Godot_v4.7.2-stable_mono_win64_console.exe --xr-mode off --path . --fixed-fps 90 --resolution 640x360 --script res://scripts/debug_flight/tests/eye_stability_test.gd
    Godot_v4.7.2-stable_mono_win64_console.exe --xr-mode off --path . --fixed-fps 90 --resolution 640x360 --script res://scripts/debug_flight/tests/flight_feedback_test.gd

测试覆盖桌面动作、归一化、武器互斥、离合曲线与重新握持、动作资源和场景接线；合成旋转测试不能替代实机手感验证。
主场景识别到 SteamVR/OpenXR 2.18.4，但返回 XR_ERROR_FORM_FACTOR_UNAVAILABLE，未完成头显验证。插件还报告缺少 xr/openxr/extensions/hand_tracking 设置的警告。首次编辑器导入出现 Vendors DLL 复制/加载错误，后续测试与主场景日志未重现。

戴头显验收：三轴平移、模拟量加力、Grip 中立位与三轴转向、松开刹停、机身转动时局部输入稳定性、失追踪/菜单后旧指令不会恢复。静止右手随机身推进时局部挥动速度应接近零。
