extends SceneTree

const BeamBolt = preload("res://weapons/beam/beam_bolt.gd")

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
	for frame in 10:
		await physics_frame
	check(bolt.active and not bolt._stopped, "free bolt keeps travelling")
	check(absf((bolt._head - bolt._tail) - bolt.length) < 0.01, "free bolt length capped at %f" % bolt.length)
	for frame in 25:
		await physics_frame
	check(not bolt.active, "free bolt expires after lifetime")

	print("BEAM_BOLT failures=", failures)
	quit(0 if failures == 0 else 1)
