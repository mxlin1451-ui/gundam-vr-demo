class_name HudAnimation
extends Resource
## 球面 HUD 某一层的换帧配置。material 是该层网格上已固定的材质，HUD_Sphere 只切换它的 albedo_texture。
## 参数依据 XiGundam_HUD_Meshes/HUD_网格贴图对应表.csv 与 XiCockpitV8.lua。

enum Playback { STATIC, TIME, SPEED, PITCH }

@export var material: StandardMaterial3D
@export var frames: Array[Texture2D] = []
@export var playback: Playback = Playback.STATIC
## TIME：每秒帧数；SPEED：速度 1000 km/h 时每秒帧数，0 km/h 停止。
@export var frame_rate: float = 12.0
## PITCH：机体俯仰每变化该角度（度）完整循环一次全部帧。
@export var pitch_cycle_deg: float = 7.1428571429


static func pitch_frame(pitch_deg: float, cycle_deg: float, count: int) -> int:
	var fraction := fposmod(pitch_deg, cycle_deg) / cycle_deg
	return posmod(roundi(fraction * count), count)
