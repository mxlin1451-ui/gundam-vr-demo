extends Area3D

const Commands = preload("res://scripts/debug_flight/flight_input.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
const MAX_DURABILITY := 100
var durability := MAX_DURABILITY
var holding := false
@onready var commands := get_node("../FlightControlSystem") as Commands
@onready var arms := get_node("../ArmRig") as ArmController


@onready var shape := $Shape as CollisionShape3D
@onready var field := $Shape/Shield_Shape as MeshInstance3D
var material := ShaderMaterial.new()
var _age := 1.0
var _broken := false
var _shards := GPUParticles3D.new()


func _ready() -> void:
	var span := (shape.shape as BoxShape3D).size
	var panel := QuadMesh.new()
	panel.size = Vector2(span.x, span.y)
	field.mesh = panel
	material.shader = preload("res://scripts/shader/energy_shield.gdshader")
	material.set_shader_parameter("span", panel.size)
	field.material_override = material
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = span * 0.45
	motion.direction = Vector3.FORWARD
	motion.spread = 80.0
	motion.gravity = Vector3(0, -4, 0)
	motion.initial_velocity_min = 1.5
	motion.initial_velocity_max = 6.0
	motion.particle_flag_rotate_y = true
	motion.angle_min = -180.0
	motion.angle_max = 180.0
	motion.angular_velocity_min = -430.0
	motion.angular_velocity_max = 430.0
	motion.scale_min = 0.28
	motion.scale_max = 1.25
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.colors = PackedColorArray([Color(0.6, 1, 1), Color(0.1, 0.46, 1, 0)])
	motion.color_ramp = ramp
	_shards.process_material = motion
	_shards.emitting = false
	_shards.one_shot = true
	_shards.amount = 88
	_shards.explosiveness = 1.0
	_shards.lifetime = 0.58
	_shards.local_coords = true
	_shards.visibility_aabb = AABB(Vector3(-7,-6,-6), Vector3(14,12,12))
	var shard := PrismMesh.new()
	shard.size = Vector3(0.095, 0.18, 0.025)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://scripts/shader/shield_fragment.gdshader")
	shard.material = glass
	_shards.draw_pass_1 = shard
	_shards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shape.add_child(_shards)


func _process(delta: float) -> void:
	if not field.visible:
		return
	_age = minf(_age + delta, 1.0)
	material.set_shader_parameter("age", _age)
	if _broken:
		material.set_shader_parameter("fracture", minf(1.0, _age / 0.48))
		if _age >= 0.48:
			field.hide()
			_broken = false


func _physics_process(_delta: float) -> void:
	set_guard(get_parent().hp > 0 and commands.controls_enabled and commands.shield >= 0.5)


func set_guard(pressed: bool) -> void:
	var next := pressed and durability > 0
	if holding == next:
		return
	holding = next
	field.visible = holding or _broken
	if holding:
		_broken = false
		_age = 1.0
		material.set_shader_parameter("fracture", 0.0)
		material.set_shader_parameter("integrity", float(durability) / MAX_DURABILITY)
	arms.holding_shield = holding
	collision_layer = Combat.SHIELD_LAYER if holding else 0
	monitoring = holding


func receive_hit(damage: int, point := Vector3.INF) -> void:
	if not holding or damage <= 0:
		return
	var local := shape.to_local(point) if point.is_finite() else Vector3.ZERO
	_age = 0.0
	durability = maxi(0, durability - damage)
	material.set_shader_parameter("impact", Vector2(local.x, -local.y))
	material.set_shader_parameter("age", 0.0)
	material.set_shader_parameter("integrity", float(durability) / MAX_DURABILITY)
	if durability == 0:
		_broken = true
		_shards.restart()
		set_guard(false)
