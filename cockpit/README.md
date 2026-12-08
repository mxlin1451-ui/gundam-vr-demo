# 右手瞄准与 HUD

## 调参入口

打开主场景的 MechaPlayer → FlightControlSystem → Aim Settings，或直接打开
cockpit/aim_settings.tres。HUD_Sphere 引用同一资源，修改后飞控判定和死区显示同步更新。

| 参数 | 默认值 | 用途 |
| --- | --- | --- |
| hud_half_fov | (0.8, 0.5) | 机体前向切平面的视野半宽/半高，值为 tan(半视场角)，不随头显转动 |
| deadzone_scale | 0.6 | 共用死区比例；越大越不易触发牵引 |
| deadzone_axis_scale | (1, 1) | 单独调节死区宽和高 |
| hand_turn_enabled | true | 关闭时仍能移动准星，只关闭右手牵引 |
| translation_gain | 1.0 | 校准后手柄位移对瞄准射线的每米增益；0 只读取旋转 |
| turn_full_deflection_deg | (25, 25) | 从死区边界向外再偏转多少度达到满速，X 对应 Yaw、Y 对应 Pitch |
| turn_exponent | 2.0 | 越界牵引曲线指数 |

默认死区切平面半范围为 (0.48, 0.3)，约为水平 ±25.64°、垂直 ±16.70°。
这是座舱角度范围，不是随桌面窗口或 HMD 朝向变化的屏幕像素矩形。
最大角速度仍用 FlightControlSystem.omega_max，响应和刹停仍用 MechaPlayer 的现有力矩参数。

## 行为

- 右手瞄准基准与双臂校准同时记录。确认时的任意握姿都对应中心准星，松开确认扳机后启用。
- 右手相对校准姿态的旋转和位移产生准星方向；死区内不牵引机体，越界按轴输出 Pitch/Yaw，回到边界内通过原有力矩路径刹停。
- 右触控板与手柄牵引按轴相加，并限幅到 omega_max。Roll 继续来自左 Grip；右手不产生 Roll。
- 保持右手越界会持续转向。回中须把手柄带回校准姿态附近，并非机体自动转到手指方向后停下。
- 失追踪、失焦、校准期间清除本帧瞄准和牵引；双臂重新校准后恢复。持光剑时关闭步枪准星和右手牵引，右触控板仍能转向。
- HUD 和武器读取同一物理步的瞄准方向；弹道继续从实际枪口出发，汇向准星射线上 aim_distance 处的点。IK 限位与后座不反写瞄准输入。
- 正式桌面输入不模拟手柄 Pose；无手柄时准星方向为机体前方。

## 后续素材替换

HUD_Sphere Inspector 的 HUD Art 分组提供中心锚点、准星、死区框、滚转刻度、雷达框、锁定框、边缘箭头七个 Texture2D 槽，以及各标记的米制尺寸。
默认不填素材，对应图形隐藏；不使用实心 Quad、线条或运行时绘制作为替代图案。
材质保留贴图本身的颜色与透明度，同类标记共用材质。

- 建议使用透明底 PNG；准星和中心点的有效中心放在图片正中央，箭头默认朝上。
- 死区框图像的矩形边界应贴合画布四边，内侧透明；额外透明边距会使视觉边界与判定边界不同。
- 死区只生成承载贴图的 UV 球面网格，图案完全来自贴图。改死区宽高或半径时网格同步更新。
- 仪表板背景在 cockpit/hud_dashboard.tscn 的 Panel（TextureRect）→ Texture 替换；动态文字继续由 Label 排版。
- 无素材时仍可进行数值与物理验证，但实际准星和死区框的显示验收要等素材补齐。

## 验证

使用 Godot_v4.7.2-stable_win64_console.exe，在项目目录运行：

    --headless --xr-mode off --path . --script res://cockpit/tests/right_hand_aim_test.gd
    --headless --xr-mode off --path . --script res://cockpit/tests/hud_sphere_test.gd
    --headless --xr-mode off --path . --script res://cockpit/tests/hud_scene_test.gd
    --headless --xr-mode off --path . --script res://debug_flight/tests/flight_input_test.gd
    --headless --xr-mode off --path . --script res://arm_rig/tests/arm_control_flow_test.gd

right_hand_aim_test 的数值 Pose 和内存纹理仅用于测试，不进入正式输入或保存为 UI 素材。
覆盖矩形边界、调参同步、转向符号/限幅、校准与失追踪、纹理空槽、球面位置、射击方向，以及刚体实际转动和刹停。
当前实例化 XR Tools 仪表板时会报 Viewport Texture must be set to use it，另有已有 hand_tracking 设置警告。
MCP 图形启动返回 OpenXR 创建实例失败（错误码 -2）；上述自动测试不能替代头显中的手感与可读性验收。

戴头显检查：校准后准星居中；死区内只移动准星；四边和四角越界的转向方向正确；回中刹停；转头不带动机体；右触控板与左 Grip 仍有效；切光剑和追踪丢失不残留牵引。
