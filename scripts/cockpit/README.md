# 右手瞄准与 HUD

## 调参入口

打开主场景的 MechaPlayer → FlightControlSystem → Aim Settings，或直接打开
resource/config/aim_settings.tres。HUD_Sphere 引用同一资源，修改后飞控判定和死区显示同步更新。

| 参数 | 默认值 | 用途 |
| --- | --- | --- |
| hud_half_fov | (0.8, 0.5) | 机体前向切平面的视野半宽/半高，值为 tan(半视场角)，不随头显转动 |
| deadzone_scale | 0.6 | 共用死区比例；越大越不易触发牵引 |
| deadzone_axis_scale | (1, 1) | 单独调节死区宽和高 |
| hand_turn_enabled | true | 关闭时仍能移动准星，只关闭右手牵引 |
| translation_gain | 1.0 | 校准后手柄位移对瞄准射线的每米增益；0 只读取旋转 |
| tau_pull | 0.25 s | 越界角除以该时间常数得到目标角速度，逐轴限幅 |

默认死区切平面半范围为 (0.48, 0.3)，约为水平 ±25.64°、垂直 ±16.70°。
这是座舱角度范围，不是随桌面窗口或 HMD 朝向变化的屏幕像素矩形。
最大角速度仍用 FlightControlSystem.omega_max，响应和刹停仍用 MechaPlayer 的现有力矩参数。

## 行为

- 右手瞄准基准与双臂校准同时记录。确认时的任意握姿都对应中心准星，松开确认扳机后启用。
- 右手相对校准姿态的旋转和位移产生准星方向；死区内不牵引机体，越界按轴输出 Pitch/Yaw，回到边界内通过原有力矩路径刹停。
- 右触控板与手柄牵引按轴相加，并限幅到 omega_max。Roll 继续来自左 Grip；右手不产生 Roll。
- 手柄越界时，准星停在死区边缘，机体实际转过的角度抵消越界量。手柄收回时逐轴释放补偿。
- 失追踪、失焦、校准期间清除本帧瞄准和牵引；双臂重新校准后恢复。持光剑时关闭步枪准星和右手牵引，右触控板仍能转向。
- HUD 和武器读取同一物理步的瞄准方向；弹道继续从实际枪口出发，汇向准星射线上 aim_distance 处的点。IK 限位与后座不反写瞄准输入。
- 正式桌面输入不模拟手柄 Pose；无手柄时准星方向为机体前方。

## 热源与主体标记

- 在敌机的标记点下添加一个 Area3D，挂 `scripts/cockpit/enemy_unit.gd`。敌方导弹挂其父类 `scripts/cockpit/heat_source.gd`。脚本自动设置第 31 层、检测形状及 `hud_target` 分组。父节点隐藏时释放名额。
- `MechaPlayer/TargetTracker` 每 0.5 s 扫描 1000 m 内热源，每帧更新距离和状态。共用 20 个名额，敌机在 800 m 内升级为远程框（最多 8 个），100 m 内优先切近战（最多 1 个）。导弹只有雷达图案，越过死区时隐藏。敌机越界有箭头，前方主体另保留图案。
- 准星进入倒三角持续 1 s 完成远程锁定。双 V 跟随主体并在完成后保留。左右方向键切换远程主体。双击 A、D、S 闪避，双击 W 进入巡航，松杆后任一方向越过 0.5 退出。Shift 独立加力。XR 完成锁定后读取右手 pitch_yaw.x 切换目标。
- 同一主体完成后跨档直接继承。未完成进入近战，从追踪图案出现起重新计时 1 s。切换片段可中途反播。追踪时准星向框中心吸附，完成后随目标移动。切换用时 0.5 s，偏离两倍框半宽持续 0.3 s 后脱离。
- 在 `Tscn/flight/debug_flight.tscn` 打开默认隐藏的 `HudTestTargets` 可预览敌机和导弹。单独运行 `Tscn/cockpit/lock_transition_preview.tscn` 可并排比较两种切换，空格重播。

## 素材替换

HUD_Sphere 的 HUD Art 分组可覆盖默认纹理与尺寸。接有 TargetTracker 时，静态标记默认取自 `resource/config/game_assets.tres`，近战与切换片段由 `Tscn/cockpit/lock_transition.tscn` 管理。空槽隐藏对应图形。

`Tscn/cockpit/HUD_Sphere.tscn` 是球面 HUD 的固定场景，结构如下：

- 根节点 `HUD_Sphere` 挂 `hud_sphere.gd`，`animations` 中有 11 个 `HudAnimation`，每个引用一个层的材质并定义换帧方式。
- 12 个 HUD 网格共用 11 组材质和动画。两个 Reticle 网格共用同一个材质和原始图集 `T_Reticle.png`，网格节点不挂脚本。
- 每层材质是场景里的 StandardMaterial3D，已带上第一帧贴图；双面、叠加、不受光照、透明都在场景中设置。编辑器里直接可见。

`HudAnimation` 字段：

- `material`：该层网格上的材质，换帧时只改它的 `albedo_texture`。
- `frames`：该层的 PNG 帧序列。
- `playback`：Static 不换帧；Time 按 `frame_rate` 每秒帧数（Wave 为 12）；Speed 按机体速度 / 1000 km/h 累积（Motion 层，停止时不换帧）；Pitch 按机体俯仰每 `pitch_cycle_deg`（默认 7.1428571429°）完整循环一次（PitchTicks）。
- 速度来源是根节点的 `body`。在独立场景中留空时速度按 0 处理；接入飞控时需指向机体刚体。
- 色调：有色调的层，材质颜色为 `tint_scale` 灰度（如 0.62），其余层为白色。这是按说明文档的系数近似，真实色调要按 HUD_ColorMain 调整。

飞行场景中的球面 HUD 挂在 `MechaPlayer/SeatYaw/CockpitInterior` 下。两份 OBJ 按原始 `SM_Reticle.obj` 的独立网格片区拆分，保留原始 UV。

- `SmReticleStatic` 包含最外侧呈“（）”形的两排径向刻度和左右两条长横线，相对座舱固定。
- `SmReticleRotating` 包含中央准星、内侧双曲线刻度和下方点列，随机体同向滚转。父节点 `SmSlashes` 保持固定。
- 右手瞄准标记仍由 `CockpitInterior/HUD_Sphere` 控制。
`SideWindow_Dots` 的自转尚未实现。
材质保留贴图本身的颜色与透明度，同类标记共用材质。

- 建议使用透明底 PNG；准星和中心点的有效中心放在图片正中央，箭头默认朝上。
- 死区框图像的矩形边界应贴合画布四边，内侧透明；额外透明边距会使视觉边界与判定边界不同。
- 死区只生成承载贴图的 UV 球面网格，图案完全来自贴图。改死区宽高或半径时网格同步更新。
- 无素材时仍可进行数值与物理验证，但实际准星和死区框的显示验收要等素材补齐。

## 验证

使用 Godot_v4.7.2-stable_win64_console.exe，在项目目录运行：

	--headless --xr-mode off --path . --fixed-fps 90 --script res://scripts/cockpit/tests/target_tracker_test.gd
	--headless --xr-mode off --path . --script res://scripts/cockpit/tests/right_hand_aim_test.gd
	--headless --xr-mode off --path . --script res://scripts/cockpit/tests/hud_sphere_test.gd
	--headless --xr-mode off --path . --script res://scripts/cockpit/tests/hud_animation_test.gd
	--headless --xr-mode off --path . --script res://scripts/cockpit/tests/hud_sphere_scene_test.gd
	--headless --xr-mode off --path . --script res://scripts/debug_flight/tests/flight_input_test.gd
	--headless --xr-mode off --path . --script res://scripts/arm_rig/tests/arm_control_flow_test.gd

right_hand_aim_test 的数值 Pose 和内存纹理仅用于测试，不进入正式输入或保存为 UI 素材。
覆盖矩形边界、调参同步、转向符号/限幅、校准与失追踪、纹理空槽、球面位置、射击方向，以及刚体实际转动和刹停。
target_tracker_test 在主场景中验证热源、20/8/1 名额、方向箭头、距离边界、主体计时与释放。测试按 90 Hz 运行。项目仍有 hand_tracking 设置警告。
MCP 图形启动返回 OpenXR 创建实例失败（错误码 -2）；上述自动测试不能替代头显中的手感与可读性验收。

戴头显检查：校准后准星居中；死区内只移动准星；四边和四角越界的转向方向正确；回中刹停；转头不带动机体；右触控板与左 Grip 仍有效；切光剑和追踪丢失不残留牵引。
