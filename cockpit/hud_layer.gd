class_name HudLayer
extends Resource
## 球面 HUD 的一层：一个 Mesh 对应一个材质，frames 非空时由 HUD_Sphere 运行时切换纹理实现动画。
## 参数依据 XiGundam_HUD_Meshes/HUD_网格贴图对应表.csv 与 XiCockpitV8.lua。

enum Animation { STATIC, TIME, SPEED, PITCH }

@export var layer_name: StringName
@export var mesh: Mesh
@export var frames: Array[Texture2D] = []
@export var animation: Animation = Animation.STATIC
## TIME：每秒帧数；SPEED：速度 1000 km/h 时每秒帧数，0 km/h 停止。
@export var frame_rate: float = 12.0
## PITCH：机体俯仰每变化该角度（度）完整循环一次全部帧。
@export var pitch_cycle_deg: float = 7.1428571429
@export var tinted: bool = false
@export var tint: Color = Color.WHITE
@export var tint_scale: float = 1.0
@export var sort_priority: int = 0
@export var additive: bool = true
@export var cull_mode: BaseMaterial3D.CullMode = BaseMaterial3D.CULL_DISABLED


static func pitch_frame(pitch_deg: float, cycle_deg: float, count: int) -> int:
	var fraction := fposmod(pitch_deg, cycle_deg) / cycle_deg
	return posmod(roundi(fraction * count), count)
