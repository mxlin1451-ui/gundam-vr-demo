extends SceneTree

const BeamBolt = preload("res://scripts/weapons/beam/beam_bolt.gd")

var failures: int = 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 20, 2)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -40)
	root.add_child(wall)
	var bolt := BeamBolt.new()
	root.add_child(bolt)
	await physics_frame
	await physics_frame

	bolt.fire(Vector3.ZERO, Vector3.FORWARD, [])
	check(bolt.active, "bolt active after fire")
	await physics_frame
	await physics_frame
	await physics_frame
	check(bolt.active and bolt.visible, "bolt visible while travelling")
	for frame in 20:
		await physics_frame
	check(bolt._stopped, "bolt stops at wall")
	check(absf(bolt._head - 39.0) < 0.05, "head stops at wall front face: %f" % bolt._head)
	check(not bolt.active, "bolt released after tail reaches stopped head")

	bolt.fire(Vector3.ZERO, Vector3.UP, [])
	check(bolt.length == 50.0 and bolt.width == 1.0, "v10 beam dimensions")
	for frame in 16:
		await physics_frame
	check(bolt.active and not bolt._stopped, "free bolt keeps travelling")
	check(absf((bolt._head - bolt._tail) - bolt.length) < 0.01, "free bolt length capped at %f" % bolt.length)
	for frame in 25:
		await physics_frame
	check(not bolt.active, "free bolt expires after lifetime")

	var rifle = load("res://scripts/weapons/beam/beam_rifle.gd").new()
	root.add_child(rifle)
	var missile = load("res://scripts/cockpit/heat_source.gd").new()
	missile.position = Vector3(0, 0, -10)
	root.add_child(missile)
	await physics_frame
	await physics_frame
	var exclude: Array[RID] = []
	for shot in rifle._bolts:
		shot.fire(Vector3.ZERO, Vector3.FORWARD, exclude)
	for frame in 5:
		await physics_frame
	var fx: MeshInstance3D = rifle._explosions[0]
	check(fx.visible and not rifle._explosions[1].visible and absf(fx.global_position.z + 9.9) < 0.02, "same-tick missile hits share one world disc")
	check(fx.top_level and fx.mesh.material.billboard_mode == BaseMaterial3D.BILLBOARD_ENABLED, "world billboard")
	rifle._process(0.15)
	check(fx.scale.x == rifle.explosion_diameter and fx.material_override.albedo_color.a < 1, "expanded disc fades")
	rifle._process(0.2)
	check(not fx.visible, "disc retired")
	rifle._show_explosion(Vector3.RIGHT)
	await physics_frame
	rifle._show_explosion(Vector3.LEFT)
	check(fx.visible and fx.global_position == Vector3.LEFT and fx.material_override.albedo_color.a == 1.0, "reuse clears fade")
	print("BEAM_BOLT failures=", failures)
	quit(0 if failures == 0 else 1)
