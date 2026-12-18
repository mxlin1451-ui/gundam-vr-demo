extends MeshInstance3D
## Pooled beam bolt: one draw call, moves in world space, stops at the first ray hit.

## 显式指定优先，否则取素材配置。
@export var bolt_shader: Shader
static var _unit_mesh: ArrayMesh
static var _material: ShaderMaterial
static var _default_shader: Shader

@export var speed: float = 220.0
@export var length: float = 50.0
@export var lifetime: float = 0.48
@export var width: float = 1.0
signal heat_hit(point: Vector3)
const Heat = preload("res://scripts/cockpit/heat_source.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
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


static func _default_bolt_shader() -> Shader:
	if _default_shader == null:
		var source := GameAssets.default_assets()
		_default_shader = source.bolt_shader if source != null else null
	return _default_shader


func _ready() -> void:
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


func fire(origin: Vector3, direction: Vector3, exclude: Array[RID]) -> void:
	_origin = origin
	_dir = direction.normalized()
	_exclude = exclude
	_head = 0.0
	_tail = 0.0
	_age = 0.0
	_stopped = false
	_flash.global_position = origin
	_flash.restart()
	active = true
	set_physics_process(true)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		_deactivate()
		return
	var step := speed * delta
	if _stopped:
		_tail = minf(_tail + step, _head)
	else:
		var next_head := _head + step
		var query := PhysicsRayQueryParameters3D.create(_origin + _dir * _head, _origin + _dir * next_head)
		query.exclude = _exclude
		query.collide_with_areas = true
		query.collision_mask = 1 | (Combat.SHIELD_LAYER if hostile else (Combat.ENEMY_LAYER | Heat.MISSILE_LAYER))
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			if hostile:
				var player: Node = hit.collider.get_parent() if hit.collider.collision_layer & Combat.SHIELD_LAYER else hit.collider
				var impact := player.get_node_or_null("SeatYaw/CockpitInterior/ImpactFX")
				if impact != null:
					impact.trigger()
			elif hit.collider.collision_layer & (Combat.ENEMY_LAYER | Heat.MISSILE_LAYER):
				heat_hit.emit(hit.position)
			if hit.collider.collision_layer & Combat.SHIELD_LAYER:
				hit.collider.receive_hit(damage, hit.position)
			elif hit.collider.has_method("receive_hit"):
				hit.collider.receive_hit(damage)
			next_head = (hit.position - _origin).dot(_dir)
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
