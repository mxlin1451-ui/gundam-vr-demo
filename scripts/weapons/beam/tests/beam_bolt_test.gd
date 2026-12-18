extends SceneTree

const BeamBolt = preload("res://scripts/weapons/beam/beam_bolt.gd")
const Missile = preload("res://scripts/weapons/guided_missile.gd")
const Part = preload("res://scripts/cockpit/enemy_part.gd")
const Combat = preload("res://scripts/weapons/combat.gd")

class DummyUnit extends Area3D:
	var damage := 0
	var hp := 100
	var flight_input := {"controls_enabled": true}

	func receive_hit(amount: int) -> void:
		damage += amount

	func armor(point: Vector3, weight := 0.5) -> void:
		var part := Part.new()
		part.unit = self
		part.weight = weight
		part.collision_layer = Combat.ENEMY_LAYER
		part.position = point
		part.shape.shape = SphereShape3D.new()
		part.shape.shape.radius = 0.25
		part.add_child(part.shape)
		add_child(part)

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
	check(bolt.length == 50.0 and bolt.width == 1.5, "short beam diameter and length")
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
	await _test_intercept(bolt)
	await _test_sweep(bolt)
	await _test_occlusion(bolt)
	if DisplayServer.get_name() != "headless":
		await _test_render(bolt)
	print("BEAM_BOLT failures=", failures)
	quit(0 if failures == 0 else 1)


func _test_intercept(bolt: BeamBolt) -> void:
	var target := DummyUnit.new()
	target.position = Vector3(-100, 30, 0)
	root.add_child(target)
	var missile := Missile.new()
	missile.target = target
	missile.position = Vector3(2.0, 30, -3.4)
	missile.direction = Vector3.LEFT
	root.add_child(missile)
	check(is_equal_approx(missile.get_child(0).shape.radius, 0.825), "enlarged enemy missile collision")
	bolt.fire(Vector3(0, 30, 0), Vector3.FORWARD, [])
	await physics_frame
	check(missile.spent and bolt._stopped, "relative sweep hits moving missile missed by static sphere cast")
	check(missile.position.x > 0.4 and missile.position.x < 2.0, "interception occurs between physics ticks")
	var grazing := Missile.new()
	grazing.position = Vector3(1.55, 40, -10)
	root.add_child(grazing)
	grazing.set_physics_process(false)
	var near_miss := Missile.new()
	near_miss.position = Vector3(1.6, 40, -5)
	root.add_child(near_miss)
	near_miss.set_physics_process(false)
	bolt.fire(Vector3(0, 40, 0), Vector3.FORWARD, [])
	for frame in 4:
		await physics_frame
	check(grazing.spent and not near_miss.spent, "combined short shot and missile radii 1.575 m")
	var overlapping := DummyUnit.new()
	overlapping.armor(Vector3(0.6, 45, 0))
	root.add_child(overlapping)
	await physics_frame
	bolt.fire(Vector3(0, 45, 0), Vector3.FORWARD, [])
	await physics_frame
	check(overlapping.damage == 10, "initial overlap counts as a hit")


func _test_sweep(bolt: BeamBolt) -> void:
	var first := DummyUnit.new()
	first.armor(Vector3(0, 50, -700), 1.0)
	first.armor(Vector3(5, 50, -700))
	root.add_child(first)
	var second := DummyUnit.new()
	second.armor(Vector3(32, 50, -400))
	root.add_child(second)
	var third := DummyUnit.new()
	third.armor(Vector3(53, 50, -400), 0.2)
	root.add_child(third)
	var direction := Vector3(0.15, 0, -1).normalized()
	var far := DummyUnit.new()
	far.armor(Vector3(5, 50, 0) + direction * 801.0)
	root.add_child(far)
	await physics_frame
	bolt.damage = 80
	bolt.width = 3.8
	bolt.fire(Vector3(0, 50, 0), Vector3.FORWARD, [], 800.0)
	await physics_frame
	check(first.damage == 80 and second.damage == 0, "torso at 700 m takes full damage on the first tick")
	check(bolt.visible and bolt._head > 699.0 and bolt._head < 701.0, "armor clips the visible mesh")
	bolt.aim_sweep(Vector3(5, 50, 0), Vector3.FORWARD)
	for frame in 5:
		await physics_frame
	check(first.damage == 80, "same unit hit only once across multiple parts")
	bolt.aim_sweep(Vector3(5, 50, 0), direction)
	await physics_frame
	check(second.damage == 40 and third.damage == 16, "intermediate sweep hits weighted limbs and extremities")
	check(far.damage == 0 and bolt._head == 800.0, "unobstructed beam stops at 800 m")
	var base := bolt.to_global(Vector3(0, 0, 0.5))
	var tip := bolt.to_global(Vector3(0, 0, -0.5))
	check(base.distance_to(Vector3(5, 50, 0)) < 0.001 and tip.distance_to(base + direction * 800.0) < 0.001,
		"one straight mesh pivots immediately about the new muzzle")
	for frame in 26:
		await physics_frame
	check(bolt.active, "beam stays attached through the last tick of the 0.55 s exposure")
	await physics_frame
	check(not bolt.active and not bolt.visible, "beam ends with no independent projectiles")
	bolt.fire(Vector3(0, 60, 0), Vector3.FORWARD, [], 800.0)
	await physics_frame
	bolt.stop_sweep()
	check(not bolt.active and not bolt.visible, "cancel removes the entire mesh")


func _test_occlusion(bolt: BeamBolt) -> void:
	var hidden := DummyUnit.new()
	hidden.armor(Vector3(0, 5, -55), 1.0)
	root.add_child(hidden)
	var missiles: Array[Missile] = []
	for z in [-15, -21, -41]:
		var missile := Missile.new()
		missile.position = Vector3(2.7, 5, z)
		root.add_child(missile)
		missile.set_physics_process(false)
		missiles.append(missile)
	await physics_frame
	bolt.fire(Vector3(0, 5, 0), Vector3.FORWARD, [], 800.0)
	for frame in 4:
		await physics_frame
	check(bolt.active and absf(bolt._head - 39.0) < 0.1, "beam tip coincides with the wall")
	check(missiles[0].spent and missiles[1].spent, "charged shot intercepts multiple missiles at 2.7 m offset")
	check(not missiles[2].spent, "first wall occludes later missile on the same step")
	check(hidden.damage == 0, "beam cannot damage armor behind the wall")
	bolt.stop_sweep()


func _test_render(bolt: BeamBolt) -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(120, 100, -400)
	camera.rotation.y = PI / 2.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	root.add_child(camera)
	bolt.fire(Vector3(0, 100, 0), Vector3.FORWARD, [], 800.0)
	for frame in 25:
		await physics_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var bright_columns := 0
	for x in image.get_width():
		for y in range(image.get_height() / 2 - 4, image.get_height() / 2 + 4):
			if image.get_pixel(x, y).g > 0.35:
				bright_columns += 1
				break
	check(bright_columns > image.get_height() * 0.35, "charged shot is visible across the viewport: %d columns" % bright_columns)
