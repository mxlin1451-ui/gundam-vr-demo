extends RefCounted

enum Mode { RIFLE, SABER }
const GreenPath := Color(0.09, 1.0, 0.23)
const PLAYER_FX := GreenPath
const ENEMY_FX := Color(1.0, 0.035, 0.38)
const ENEMY_LAYER := 1 << 28
const MAX_HP := 100
const RESPAWN_DELAY := 1.0
const MELEE_RANGE := 30.0
const SHIELD_LAYER := 1 << 29
const DAMAGE := [10, 20]


static func mode(saber: bool) -> Mode:
	return Mode.SABER if saber else Mode.RIFLE


static func spark_mesh(size: Vector2) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	var soft_edge := Gradient.new()
	soft_edge.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.0)])
	var texture := GradientTexture2D.new()
	texture.width = 16
	texture.height = 16
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.gradient = soft_edge
	material.albedo_texture = texture
	quad.material = material
	return quad


static func weapon_burst(color: Color) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.color = color
	process.spread = 180.0
	process.gravity = Vector3.ZERO
	process.initial_velocity_min = 3.0
	process.initial_velocity_max = 10.0
	process.scale_min = 0.4
	var sparks := GPUParticles3D.new()
	sparks.emitting = false
	sparks.one_shot = true
	sparks.top_level = true
	sparks.amount = 16
	sparks.explosiveness = 1.0
	sparks.lifetime = 0.14
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.process_material = process
	sparks.draw_pass_1 = spark_mesh(Vector2(0.24, 0.35))
	return sparks
