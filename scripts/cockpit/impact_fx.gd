extends GPUParticles3D
## 两组粒子共用玻璃的切平面。局部 Z 指向眼位，Y 沿划痕。
@export var enabled := true:
	set(value):
		enabled = value
		visible = value
		set_process(value)
@export_range(0.0, 1.0) var graze_rate := 0.045
@export_range(0.3, 0.6) var streak_lifetime := 0.45
@export var streak_color := Color("#ee75ff")
@export var spark_color := Color("#ffebf8")
@onready var hud := get_node("../HUD_Sphere") as Node3D
var _sparks := GPUParticles3D.new()


func _ready() -> void:
	add_child(_sparks)
	_configure(self, streak_color, Vector2(0.008, 0.115), 11, 7.0)
	_configure(_sparks, spark_color, Vector2(0.006, 0.055), 20, 180.0)
	_sparks.lifetime = 0.3
	enabled = enabled


func _configure(fx: GPUParticles3D, tint: Color, size: Vector2, count: int, spread: float) -> void:
	fx.emitting = false
	fx.one_shot = true
	fx.local_coords = true
	fx.amount = count
	fx.explosiveness = 0.92
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.visibility_aabb = AABB(Vector3.ONE * -3.0, Vector3.ONE * 6.0)
	var motion := ParticleProcessMaterial.new()
	motion.particle_flag_disable_z = true
	motion.particle_flag_align_y = true
	motion.direction = Vector3.UP
	motion.gravity = Vector3.ZERO
	motion.spread = spread
	motion.initial_velocity_min = 0.8
	motion.initial_velocity_max = 3.8 if fx == self else 1.4
	var fade := GradientTexture1D.new()
	fade.gradient = Gradient.new()
	fade.gradient.colors = PackedColorArray([tint, Color(tint, 0.0)])
	motion.color_ramp = fade
	fx.process_material = motion
	var dash := QuadMesh.new()
	dash.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dash.material = mat
	fx.draw_pass_1 = dash


func _process(delta: float) -> void:
	if graze_rate > 0.0 and randf() < 1.0 - exp(-graze_rate * delta):
		trigger()


func trigger() -> void:
	if not enabled:
		return
	var normal := Vector3(randf_range(-0.85, 0.85), randf_range(-0.55, 0.55), -1).normalized()
	position = hud.position + normal * hud.hud_radius
	basis = Basis.looking_at(normal, Vector3.UP) * Basis(Vector3.BACK, randf_range(2.2, 2.6))
	lifetime = streak_lifetime
	reset_physics_interpolation()
	restart()
	_sparks.restart()
