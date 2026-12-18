extends Node3D

const Combat = preload("res://scripts/weapons/combat.gd")
const ARC := Color(0.25, 0.8, 2.4)
const HEAT := Color(2.0, 0.25, 0.02)
var _lines := ImmediateMesh.new()
var _arc_material := StandardMaterial3D.new()
var _age := 0.0
var _next_arc := 0.0


func start(parent: Node3D, point: Vector3, normal: Vector3) -> void:
	parent.add_child(self)
	global_position = point
	global_basis = Basis(Quaternion(Vector3.UP, normal.normalized()))
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.36
	torus.outer_radius = 0.43
	torus.rings = 24
	torus.ring_segments = 6
	var hot := StandardMaterial3D.new()
	hot.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hot.albedo_color = HEAT
	torus.material = hot
	ring.mesh = torus
	add_child(ring)
	var sparks := Combat.weapon_burst(HEAT)
	sparks.top_level = false
	sparks.lifetime = 0.5
	sparks.explosiveness = 0.75
	var process := sparks.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_radius = 0.43
	process.emission_ring_inner_radius = 0.36
	process.initial_velocity_min = 0.4
	process.initial_velocity_max = 2.0
	add_child(sparks)
	sparks.restart()
	var arc := MeshInstance3D.new()
	arc.mesh = _lines
	_arc_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_material.albedo_color = ARC
	add_child(arc)
	var flash := MeshInstance3D.new()
	var quad := Combat.spark_mesh(Vector2.ONE)
	var mat := quad.material as StandardMaterial3D
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = ARC
	flash.mesh = quad
	add_child(flash)
	var tween := create_tween()
	tween.tween_property(flash, "scale", Vector3.ONE * 2.8, 0.08)
	tween.tween_property(flash, "transparency", 1.0, 0.2)
	tween.parallel().tween_property(ring, "transparency", 1.0, 0.42)
	tween.tween_callback(queue_free)
	_process(0.0)


func _process(delta: float) -> void:
	_age += delta
	if _age < _next_arc:
		return
	_lines.clear_surfaces()
	if _age >= 0.4:
		set_process(false)
		return
	_next_arc += 0.05
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _arc_material)
	for i in randi_range(3, 4):
		var dir := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		var last := dir * 0.38
		for k in range(1, 6):
			var point := dir * (0.38 + k * 0.18) + Vector3(randf(), randf(), randf()) * 0.32 - Vector3.ONE * 0.16
			_lines.surface_add_vertex(last)
			_lines.surface_add_vertex(point)
			last = point
	_lines.surface_end()
