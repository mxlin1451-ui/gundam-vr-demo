extends SceneTree
## 数值 Pose 只存在于测试中；正式桌面输入不伪造追踪。
const Settings = preload("res://scripts/cockpit/aim_settings.gd")
const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")
const Hud = preload("res://scripts/cockpit/hud_sphere.gd")
const FlightBody = preload("res://scripts/debug_flight/flight_body.gd")

class PoseInput extends FlightInput:
	var sample_pose := Transform3D.IDENTITY
	var sample_valid: bool = true
	func sample_input(_delta: float) -> void:
		_reset_commands()
		right_hand_pose = sample_pose
		right_hand_pose_valid = sample_valid
		_update_right_aim()
		_gate_controls()

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var settings := Settings.new()
	var reference := Transform3D(Basis.from_euler(Vector3(0.3, -0.5, 0.2)), Vector3(0.3, -0.3, -0.4))
	check(settings.direction_from_hand(reference, reference).is_equal_approx(Vector3.FORWARD), "arbitrary calibration grip maps to body forward")
	check(settings.deadzone_half().is_equal_approx(Vector2(0.48, 0.3)), "default shared rectangular deadzone")
	for point in [Vector2.ZERO, Vector2(0.2, -0.1), Vector2(0.48, 0.3)]:
		check(settings.turn_input(Hud.dir_from_screen(point), 2.2).is_zero_approx(), "inside and exact boundary never pull body: %s" % point)
	var right := settings.turn_input(Hud.dir_from_screen(Vector2(0.8, 0.1)), 2.2)
	check(right.x > 0.0 and right.y == 0.0, "right overflow pulls yaw only")
	var upper_left := settings.turn_input(Hud.dir_from_screen(Vector2(-0.8, 0.7)), 2.2)
	check(upper_left.x < 0.0 and upper_left.y > 0.0, "corner overflow has independent pitch and yaw")
	var near := settings.turn_input(Hud.dir_from_screen(Vector2(0.481, 0.0)), 2.2)
	check(is_equal_approx(near.x, (atan(0.481) - atan(0.48)) / 0.25), "smooth onset immediately outside boundary")
	var far := settings.turn_input(Hud.dir_from_screen(Vector2(100, 100)), 2.2)
	check(far.is_equal_approx(Vector2.ONE * 2.2), "large excursions saturate")
	settings.deadzone_scale = 1.0
	check(settings.turn_input(Hud.dir_from_screen(Vector2(0.7, 0.0)), 2.2).is_zero_approx(), "editing deadzone scale updates turn logic immediately")
	settings.deadzone_scale = 0.6
	settings.deadzone_axis_scale = Vector2(2.0, 1.0)
	check(settings.turn_input(Hud.dir_from_screen(Vector2(0.8, 0.0)), 2.2).is_zero_approx(), "independent width scaling")
	settings.deadzone_axis_scale = Vector2.ONE
	settings.hand_turn_enabled = false
	check(settings.turn_input(Hud.dir_from_screen(Vector2(1, 1)), 2.2).is_zero_approx(), "turn switch suppresses pull")
	settings.hand_turn_enabled = true
	var moved := reference
	moved.origin.x += 0.2
	check(settings.direction_from_hand(moved, reference).x > 0.1, "hand translation moves sight")
	settings.translation_gain = 0.0
	check(settings.direction_from_hand(moved, reference).is_equal_approx(Vector3.FORWARD), "translation sensitivity can be disabled")
	var rotated := reference
	rotated.basis = Basis(Vector3.UP, -0.8) * reference.basis
	check(settings.direction_from_hand(rotated, reference).x > 0.5, "cockpit-local wrist rotation moves sight")
	rotated.basis = Basis(Vector3.UP, PI) * reference.basis
	check(settings.direction_from_hand(rotated, reference).is_finite() and settings.direction_from_hand(rotated, reference).z < 0.0, "backward pose remains finite on front hemisphere")

	var input := FlightInput.new()
	input.aim_settings = settings
	input.right_hand_pose_valid = true
	input.right_hand_pose = reference
	input._update_right_aim()
	check(not input.aim_pose_valid, "uncalibrated pose cannot aim or turn")
	input.set_aim_reference(reference)
	input._update_right_aim()
	check(input.aim_pose_valid and input.aim_direction.is_equal_approx(Vector3.FORWARD), "confirmed pose starts centred")
	input.right_hand_pose.basis = Basis.from_euler(Vector3(0.7, -0.8, 0.0)) * reference.basis
	input.target_angular_velocity = Vector3(0.0, 0.0, 0.7)
	input._update_right_aim()
	check(input.target_angular_velocity.x > 0 and input.target_angular_velocity.y < 0 and is_equal_approx(input.target_angular_velocity.z, 0.7), "up-right hand pull preserves left-hand roll")
	input.target_angular_velocity = Vector3(input.omega_max, -input.omega_max, 0.7)
	input._update_right_aim()
	check(input.target_angular_velocity.is_equal_approx(Vector3(input.omega_max, -input.omega_max, 0.7)), "stick and hand sum is bounded per axis")
	input._reset_commands()
	input.right_hand_pose_valid = true
	input.saber_stance = 1.0
	input._update_right_aim()
	check(not input.aim_pose_valid and input.target_angular_velocity == Vector3.ZERO, "saber cannot pull body")
	input.saber_stance = 0.0
	input.controls_enabled = false
	input._update_right_aim()
	check(not input.aim_pose_valid and input.hand_turn_input == Vector2.ZERO, "calibration gate suppresses aim")
	input.controls_enabled = true
	input.right_hand_pose_valid = false
	input._update_right_aim()
	check(input.aim_direction == Vector3.FORWARD and input.hand_turn_input == Vector2.ZERO, "tracking loss clears sight and pull")
	input.reset_tracking()
	input.right_hand_pose_valid = true
	input._update_right_aim()
	check(not input.aim_pose_valid, "tracking reset requires a new calibration")
	input.free()

	var scene = load("res://Tscn/flight/debug_flight.tscn").instantiate()
	var body = scene.get_node("MechaPlayer")
	body.freeze = true
	root.add_child(scene)
	var commands = body.flight_input
	var hud: Hud = body.get_node("SeatYaw/CockpitInterior/HUD_Sphere")
	check(hud.flight_input == commands and hud.aim_settings == commands.aim_settings, "scene shares the same input and deadzone resource")
	check(not hud._center.visible and not hud._deadzone.visible, "missing art is hidden")
	# 内存测试纹理只验证资源接线，不作为产品 UI 素材保存。
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var fixture := ImageTexture.create_from_image(image)
	hud.reticle_texture = fixture
	hud.deadzone_texture = fixture
	commands.aim_direction = Hud.dir_from_screen(Vector2(0.2, 0.1))
	hud._process(0.0)
	check(hud._reticle.visible and hud._deadzone.visible, "assigned textures enable UI")
	check(hud._reticle.position.is_equal_approx(commands.aim_direction * hud.hud_radius), "reticle follows input on HUD sphere")
	commands.aim_direction = Vector3(0.3, 0.2, -1.0).normalized()
	check(hud.get_aim_point(100.0).is_equal_approx(hud.global_position + hud.global_basis * commands.aim_direction * 100.0), "weapon reads current input before HUD render update")
	var mesh_before := hud._deadzone.mesh
	var saved_scale: float = hud.aim_settings.deadzone_scale
	hud.aim_settings.deadzone_scale = 0.4
	hud._process(0.0)
	check(hud._deadzone.mesh == mesh_before and hud.aim_settings.window_half != Vector2.ZERO and hud._deadzone_half().is_equal_approx(commands.aim_settings.deadzone_half()), "window geometry overrides legacy scale for both HUD and flight")
	var vertices: PackedVector3Array = hud._deadzone.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex in vertices:
		check(is_equal_approx(vertex.length(), hud.hud_radius), "deadzone texture carrier stays on sphere")
	hud.aim_settings.deadzone_scale = saved_scale
	hud.reticle_texture = null
	hud.deadzone_texture = null
	hud._process(0.0)
	check(not hud._reticle.visible and not hud._deadzone.visible, "removing art hides UI without solid fallback")
	var adapter = body.get_node("SeatYaw/XROrigin3D")
	adapter.set_process(false)
	adapter.begin_calibration()
	adapter.sample_calibration(reference, reference, true, false, 0.6)
	adapter.sample_calibration(reference, reference, true, true, 0.0)
	check(commands._aim_reference_valid and not commands.controls_enabled, "arm confirmation also captures aim baseline")
	adapter.sample_calibration(reference, reference, true, false, 0.0)
	check(commands.controls_enabled, "trigger release enables calibrated controls")
	adapter.sample_calibration(reference, reference, false, false, 0.0)
	check(not commands._aim_reference_valid and not commands.controls_enabled, "arm tracking loss invalidates aim baseline")
	scene.free()

	# 真实 RigidBody3D 验证输出经已有力矩路径转动，不直接赋值角速度。
	var pose_input := PoseInput.new()
	pose_input.aim_settings = settings
	pose_input.set_aim_reference(Transform3D.IDENTITY)
	pose_input.sample_pose.basis = Basis(Vector3.UP, -0.9)
	var flight := FlightBody.new()
	flight.flight_input = pose_input
	flight.add_child(pose_input)
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	flight.add_child(collider)
	root.add_child(flight)
	for frame in 30:
		await physics_frame
	check(flight.angular_velocity.y < -0.01 and flight.rotation.y < -0.001, "right hand overflow physically turns body right")
	for frame in 180:
		await physics_frame
	check(absf(flight.angular_velocity.y) < 0.01 and absf(flight.rotation.y + 0.9 - atan(0.48)) < 0.08, "held hand converges to boundary")
	check(Hud.screen_of(pose_input.aim_direction).x <= 0.48001, "sight stays inside while pulling")
	pose_input.sample_valid = false
	for frame in 90:
		await physics_frame
	check(flight.angular_velocity.length() < 0.001, "tracking loss brakes residual rotation through torque")
	flight.free()
	print("RIGHT_HAND_AIM failures=", failures)
	quit(1 if failures else 0)
