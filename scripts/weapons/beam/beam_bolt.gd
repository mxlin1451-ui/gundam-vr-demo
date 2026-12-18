extends MeshInstance3D
## 短射按速度飞行，长照射从枪口到首个遮挡物只用一个直束网格。

## 显式指定优先，否则取素材配置。
@export var bolt_shader: Shader
static var _unit_mesh: ArrayMesh
static var _material: ShaderMaterial
static var _default_shader: Shader

@export var speed: float = 220.0
@export var length: float = 50.0
@export var lifetime: float = 0.48
@export var width: float = 1.5
signal heat_hit(point: Vector3)
const Heat = preload("res://scripts/cockpit/heat_source.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
const BeamCollision = preload("res://scripts/weapons/beam/beam_collision.gd")
const Part = preload("res://scripts/cockpit/enemy_part.gd")
@export var tint: Color = Combat.PLAYER_FX
var hostile := false
var damage: int = Combat.DAMAGE[Combat.Mode.RIFLE]
var active: bool = false
var _origin := Vector3.ZERO
var _dir := Vector3.FORWARD
var _exclude: Array[RID] = []
var _head: float = 0.0
var _tail: float = 0.0
var _age: float = 0.0
var _stopped: bool = false
var _flash: GPUParticles3D
var _collision := BeamCollision.new()
const SWEEP_SECONDS := 0.55
var _damaged := {}
var _previous_origin: Vector3
var _previous_dir: Vector3
var sweeping := false


static func _default_bolt_shader() -> Shader:
	if _default_shader == null:
		var source := GameAssets.default_assets()
		_default_shader = source.bolt_shader if source != null else null
	return _default_shader


func _ready() -> void:
	if hostile:
		width = 1.0
	if _unit_mesh == null:
		_unit_mesh = _build_unit_mesh()
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = bolt_shader if bolt_shader != null else _default_bolt_shader()
	top_level = true
	mesh = _unit_mesh
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	set_instance_shader_parameter("tint", tint)
	_flash = Combat.weapon_burst(tint)
	add_child(_flash)
	_deactivate()


func fire(origin: Vector3, direction: Vector3, exclude: Array[RID], sweep_range := 0.0) -> void:
	_origin = origin
	_dir = direction.normalized()
	_exclude = exclude
	_head = 0.0
	_tail = 0.0
	_age = 0.0
	_stopped = false
	sweeping = sweep_range > 0.0
	_damaged.clear()
	top_level = not sweeping
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF if sweeping else Node.PHYSICS_INTERPOLATION_MODE_ON
	set_instance_shader_parameter("continuous", sweeping)
	if sweeping:
		length = sweep_range
		_previous_origin = origin
		_previous_dir = _dir
	_flash.global_position = origin
	_flash.restart()
	active = true
	set_physics_process(true)
	reset_physics_interpolation()


func aim_sweep(origin: Vector3, direction: Vector3) -> void:
	_origin = origin
	_dir = direction.normalized()


func attach_to_muzzle(muzzle: Vector3) -> void:
	if sweeping and visible:
		global_position = muzzle - global_basis.z * 0.5


func stop_sweep() -> void:
	if sweeping:
		_deactivate()


func _advance_sweep() -> void:
	var space := get_world_3d().direct_space_state
	# 按远端扫过的弧长补查中间姿态。每个姿态只取最近遮挡，最终姿态决定可见长度。
	var travel := _previous_origin.distance_to(_origin) + length * _previous_dir.angle_to(_dir)
	var steps := clampi(ceili(travel / (width * 0.5)), 1, 128)
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var start := _previous_origin.lerp(_origin, t)
		var axis := _previous_dir.slerp(_dir, t) if i < steps else _dir
		var hit := _collision.sweep(space, start, axis * length, t)
		if not hit.is_empty():
			_player_hit(hit)
		if i == steps:
			_head = length if hit.is_empty() else clampf((hit.position - start).dot(axis), 0.0, length)
	_previous_origin = _origin
	_previous_dir = _dir
	_update_transform()


func _player_hit(hit: Dictionary) -> void:
	var collider: CollisionObject3D = hit.collider
	if (collider.collision_layer & (Combat.ENEMY_LAYER | Heat.MISSILE_LAYER)) == 0:
		return
	var target: CollisionObject3D = collider.unit if collider is Part else collider
	var id := target.get_instance_id()
	if _damaged.has(id):
		return
	_damaged[id] = true
	heat_hit.emit(hit.position)
	if collider.has_method("receive_hit"):
		# 首次接触决定整次照射的部位倍率，沿用步枪命中路径，避免触发光剑切断。
		var amount := roundi(damage * collider.weight) if sweeping and collider is Part else damage
		collider.receive_hit(amount)


func _physics_process(delta: float) -> void:
	if sweeping:
		if _age + 1e-8 >= SWEEP_SECONDS:
			_deactivate()
			return
		_collision.prepare(get_tree(), 0.0, width * 0.5, _exclude)
		_advance_sweep()
		_age += delta
		return
	_age += delta
	if _age >= lifetime:
		_deactivate()
		return
	var step := speed * delta
	if _stopped:
		_tail = minf(_tail + step, _head)
	else:
		var next_head := _head + step
		var start := _origin + _dir * _head
		var space := get_world_3d().direct_space_state
		var hit: Dictionary
		if hostile:
			var query := PhysicsRayQueryParameters3D.create(start, start + _dir * step, 1 | Combat.SHIELD_LAYER, _exclude)
			query.collide_with_areas = true
			hit = space.intersect_ray(query)
		else:
			_collision.prepare(get_tree(), delta, width * 0.5, _exclude)
			hit = _collision.sweep(space, start, _dir * step)
		if not hit.is_empty():
			if hostile:
				var player: Node = hit.collider.get_parent() if hit.collider.collision_layer & Combat.SHIELD_LAYER else hit.collider
				var impact := player.get_node_or_null("SeatYaw/CockpitInterior/ImpactFX")
				if impact != null:
					impact.trigger()
				if hit.collider.collision_layer & Combat.SHIELD_LAYER:
					hit.collider.receive_hit(damage, hit.position)
				elif hit.collider.has_method("receive_hit"):
					hit.collider.receive_hit(damage)
			else:
				_player_hit(hit)
			next_head = maxf(0.0, (hit.position - _origin).dot(_dir))
			_stopped = true
		_head = next_head
		_tail = maxf(_head - length, 0.0)
	if _tail >= _head:
		_deactivate()
		return
	_update_transform()


func _update_transform() -> void:
	var visible_length := _head - _tail
	visible = visible_length > 0.0
	if not visible:
		return
	var up := Vector3.UP if absf(_dir.y) < 0.99 else Vector3.RIGHT
	var bolt_basis := Basis.looking_at(_dir, up)
	bolt_basis.x *= width
	bolt_basis.y *= width
	bolt_basis.z *= visible_length
	global_transform = Transform3D(bolt_basis, _origin + _dir * (_head + _tail) * 0.5)
	set_instance_shader_parameter("dims", Vector3(width, width, visible_length))


func _deactivate() -> void:
	active = false
	sweeping = false
	visible = false
	set_physics_process(false)


static func _build_unit_mesh() -> ArrayMesh:
	# Two crossed quads (XZ and YZ) so the bolt reads from any viewing angle, unit size, head at -Z.
	var vertices := PackedVector3Array([
		Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, -0.5), Vector3(0.5, 0, 0.5), Vector3(-0.5, 0, 0.5),
		Vector3(0, -0.5, -0.5), Vector3(0, 0.5, -0.5), Vector3(0, 0.5, 0.5), Vector3(0, -0.5, 0.5),
	])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var unit := ArrayMesh.new()
	unit.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return unit
