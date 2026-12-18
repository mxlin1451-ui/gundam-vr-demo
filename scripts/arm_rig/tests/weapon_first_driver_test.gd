extends SceneTree
## Driver-only checks: dt=0 passthrough, hover jitter suppression, and angular/linear speed caps.
const Driver = preload("res://scripts/arm_rig/weapon_first_driver.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func _run() -> void:
	var driver := Driver.new()
	var target := Transform3D(Basis.IDENTITY, Vector3(0.1, 0.2, -0.3))
	var passthrough := driver.step(target, 0.0, 1.0, 0.15, 240.0, 3.0)
	check(passthrough.is_equal_approx(target) and driver.step(target, 0.0, 1.0, 0.15, 240.0, 3.0).is_equal_approx(target), "dt=0 returns target without advancing state")

	# Hover: alternating +-5 mm jitter around a fixed point should be damped at the output.
	driver.reset()
	driver.step(target, 0.01, 1.0, 0.15, 240.0, 3.0)
	var raw_peak := 0.0
	var out_peak := 0.0
	for i in 200:
		var jitter := 0.005 if i % 2 == 0 else -0.005
		var raw := Transform3D(Basis.IDENTITY, target.origin + Vector3(jitter, 0.0, 0.0))
		var out := driver.step(raw, 0.01, 1.0, 0.15, 240.0, 3.0)
		if i > 100:
			raw_peak = maxf(raw_peak, absf(jitter))
			out_peak = maxf(out_peak, absf(out.origin.x - target.origin.x))
	check(out_peak < raw_peak * 0.5, "hover jitter damped: raw=%.4f out=%.4f" % [raw_peak, out_peak])

	# Angular speed cap: a 180 degree step at 240 deg/s must take at least 0.75 s at 60 Hz.
	driver.reset()
	driver.step(Transform3D(Basis.IDENTITY, Vector3.ZERO), 0.0166, 1.0, 0.0, 240.0, 100.0)
	var turned := Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	var previous := Quaternion.IDENTITY
	var max_step := 0.0
	for i in 200:
		var out := driver.step(turned, 1.0 / 60.0, 50.0, 0.0, 240.0, 100.0)
		var q := out.basis.orthonormalized().get_rotation_quaternion()
		max_step = maxf(max_step, rad_to_deg(previous.angle_to(q)))
		previous = q
	check(max_step <= 240.0 / 60.0 + 0.01, "angular speed cap: max step=%.3f deg/frame" % max_step)

	# Linear speed cap: a 1 m step at 3 m/s must not arrive in one 60 Hz frame.
	driver.reset()
	driver.step(Transform3D(Basis.IDENTITY, Vector3.ZERO), 0.0166, 50.0, 0.0, 240.0, 3.0)
	var moved := driver.step(Transform3D(Basis.IDENTITY, Vector3(1.0, 0.0, 0.0)), 1.0 / 60.0, 50.0, 0.0, 240.0, 3.0)
	check(moved.origin.length() <= 3.0 / 60.0 + 0.0001, "linear speed cap: moved=%.4f m" % moved.origin.length())

	print("WEAPON_DRIVER failures=", failures)
	quit(1 if failures else 0)
