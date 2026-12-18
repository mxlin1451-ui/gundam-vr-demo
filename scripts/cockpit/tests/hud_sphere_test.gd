extends SceneTree

const HudSphere = preload("res://scripts/cockpit/hud_sphere.gd")

var failures: int = 0


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var half := Vector2(0.48, 0.3)
	check(HudSphere.in_deadzone(Vector3(0.2, 0.0, -1.0), half), "front target inside deadzone")
	check(not HudSphere.in_deadzone(Vector3(1.0, 0.0, -1.0), half), "front target outside deadzone")
	check(not HudSphere.in_deadzone(Vector3(0.0, 0.0, 1.0), half), "behind target outside deadzone")
	check(HudSphere.edge_point(Vector3(1.0, 0.0, -1.0), half).is_equal_approx(Vector2(0.48, 0.0)), "right edge intersection")
	check(HudSphere.edge_point(Vector3(0.3, 0.5, -1.0), half).is_equal_approx(Vector2(0.18, 0.3)), "top edge intersection")
	check(HudSphere.edge_point(Vector3(0.0, 0.6, 1.0), half).is_equal_approx(Vector2(0.0, 0.3)), "behind uses screen direction")
	check(HudSphere.dir_from_screen(Vector2.ZERO).is_equal_approx(Vector3(0, 0, -1)), "screen centre is forward")

	var hud = HudSphere.new()
	hud.hud_radius = 2.0
	check(hud.arrow_size == Vector2(0.12, 0.12), "arrow size in metres")
	var marker := Node3D.new()
	hud._place(marker, Vector3(0.0, 0.0, -1.0))
	check(marker.position.is_equal_approx(Vector3(0, 0, -2)), "marker sits on sphere radius")
	check(marker.basis.z.is_equal_approx(Vector3(0, 0, 1)), "marker normal faces sphere centre")
	hud._place(marker, Vector3(0.0, 1.0, 0.0))
	check(marker.basis.z.is_equal_approx(Vector3(0, -1, 0)), "pole fallback faces centre")
	hud._place(marker, Vector3(0.0, 0.0, -1.0), -PI * 0.5)
	check(marker.basis.y.is_equal_approx(Vector3.RIGHT), "arrow spin points right")

	root.add_child(hud)
	hud.global_basis = Basis(Vector3.BACK, 0.3)
	check(is_equal_approx(hud.roll_angle(), -0.3), "roll scale reports body roll, got %f" % hud.roll_angle())
	hud._update_roll_scale()
	var pitch := deg_to_rad(25.0)
	var rolled: Vector3 = Vector3(sin(pitch) * sin(0.3), sin(pitch) * cos(0.3), -cos(pitch)) * hud.hud_radius
	check(hud._roll_scale.position.is_equal_approx(rolled), "roll scale moves to the world-up point on the arc, got %s" % hud._roll_scale.position)
	hud.global_basis = Basis.IDENTITY
	hud._update_roll_scale()
	check(hud._roll_scale.position.is_equal_approx(hud.hud_radius * Vector3(0.0, sin(deg_to_rad(25.0)), -cos(deg_to_rad(25.0)))), "level roll scale sits above forward")

	hud.free()
	marker.free()
	print("HUD_SPHERE failures=", failures)
	quit(0 if failures == 0 else 1)
