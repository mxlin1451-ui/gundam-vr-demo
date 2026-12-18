@tool
class_name GameAssets
extends Resource
## 游戏素材集中配置。脚本只引用此资源，不写死 res:// 素材路径。
## 在编辑器中打开 resource/config/game_assets.tres 替换模型、贴图、着色器和调参资源。

@export_group("模型")
@export var arms_model: PackedScene:
	set(value):
		arms_model = value
		emit_changed()

@export_group("HUD 素材")
@export var center_texture: Texture2D
@export var reticle_texture: Texture2D
@export var deadzone_texture: Texture2D
@export var roll_texture: Texture2D
@export var frame_texture: Texture2D
@export var lock_texture: Texture2D
@export var tracking_texture: Texture2D
@export var locked_reticle_texture: Texture2D
@export var arrow_texture: Texture2D

@export_group("武器素材")
@export var bolt_shader: Shader

@export_group("调参资源")
@export var aim_settings: Resource


static var _default: GameAssets


## 全局默认素材配置；测试或场景可自行赋值覆盖。
static func default_assets() -> GameAssets:
	if _default == null:
		_default = load("res://resource/config/game_assets.tres") as GameAssets
	return _default


## 取模型：优先显式赋值，其次默认配置。
func resolve_model(override: PackedScene) -> PackedScene:
	if override != null:
		return override
	return arms_model


## 取调参资源：优先显式赋值，其次默认配置。
func resolve_aim_settings(override: Resource) -> Resource:
	if override != null:
		return override
	return aim_settings


## 取着色器：优先显式赋值，其次默认配置。
func resolve_bolt_shader(override: Shader) -> Shader:
	if override != null:
		return override
	return bolt_shader
