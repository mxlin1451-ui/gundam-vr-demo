extends SceneTree
## Desktop 2D reticle overlay: wiring, texture, and projection onto a test camera.
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func _run() -> void:
	var scene: Node = load("res://debug_flight/debug_flight.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	var overlay: CanvasLayer = scene.get_node("HudOverlay")
	check(overlay.sight != null and overlay.sight.name == "HUD_Sphere", "overlay sight points at HUD_Sphere")
	check(overlay.reticle != null and overlay.reticle.texture != null, "overlay reticle has Aim.png texture")
	var camera := Camera3D.new()
	camera.position = Vector3.ZERO
	scene.add_child(camera)
	camera.make_current()
	await process_frame
	await process_frame
	var world: Vector3 = overlay.sight.get_aim_point(overlay.aim_distance)
	var expected: Vector2 = camera.unproject_position(world) - overlay.reticle.size * 0.5
	check(overlay.reticle.visible and overlay.reticle.position.distance_to(expected) < 0.5, "reticle follows projected aim point: pos=%s expected=%s" % [overlay.reticle.position, expected])
	scene.free()
	print("HUD_OVERLAY failures=", failures)
	quit(1 if failures else 0)
