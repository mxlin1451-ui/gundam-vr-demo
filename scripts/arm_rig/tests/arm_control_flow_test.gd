extends SceneTree
## Focused regression: vertical tracking, exclusive control, calibration and shot-space recoil.
const Adapter = preload("res://scripts/arm_rig/xr_arm_adapter.gd")
const Rifle = preload("res://scripts/weapons/beam/beam_rifle.gd")
const Sight = preload("res://scripts/cockpit/hud_sphere.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func connected(rig: ArmController) -> bool:
	for arm in rig.arms:
		var shoulder: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.upper)).origin
		var elbow: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.fore)).origin
		var wrist: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.hand)).origin
		if absf(shoulder.distance_to(elbow) - arm.upper_length) > 0.0001: return false
		if absf(elbow.distance_to(wrist) - arm.fore_length) > 0.0001: return false
	return true

func add_clip(player: AnimationPlayer, bone: StringName, rotation: Quaternion) -> void:
	var clip := Animation.new()
	clip.length = 1.0
	clip.loop_mode = Animation.LOOP_LINEAR
	var track := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(track, NodePath("AnimationPose:" + bone))
	clip.rotation_track_insert_key(track, 0, rotation)
	clip.rotation_track_insert_key(track, 1, rotation)
	if not player.has_animation_library(""): player.add_animation_library("", AnimationLibrary.new())
	player.get_animation_library("").add_animation("test_control", clip)
	player.play("test_control")

func _run() -> void:
	var scene = load("res://Tscn/flight/debug_flight.tscn").instantiate()
	root.add_child(scene)
	var rig: ArmController = scene.get_node("MechaPlayer/ArmRig")
	var xr: Adapter = scene.get_node("MechaPlayer/SeatYaw/XROrigin3D")
	var input = scene.get_node("MechaPlayer/FlightControlSystem")
	var eye = scene.get_node("MechaPlayer/SeatYaw/CockpitInterior/SeatEyeRef")
	var hud = scene.get_node("MechaPlayer/SeatYaw/CockpitInterior/HUD_Sphere")
	var camera := xr.xr_camera
	var seat := Vector3(0.0775, 0, -1.0269)
	check(eye.position.is_equal_approx(seat) and hud.position.is_equal_approx(seat) and rig.global_position.is_equal_approx(eye.global_position), "seat, rig and HUD share authored centre")
	check(camera.position == Vector3.ZERO and camera.global_position.is_equal_approx(eye.global_position), "camera starts centred")
	camera.transform = Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.1, 0.2, -0.3))
	for i in 12:
		var frame_pose := Transform3D(Basis(Vector3.RIGHT, i * 0.1), Vector3(i, 0, -i))
		eye.align_eye(frame_pose)
		check(camera.global_position.distance_to(frame_pose.origin) < 0.00001 and camera.global_basis.is_equal_approx(frame_pose.basis * camera.basis), "interpolated seat removes translation only")
	camera.transform = Transform3D.IDENTITY
	eye.align_eye(eye.global_transform)
	var pivot: Node3D = xr.get_parent()
	var body_pose: Transform3D = rig.get_parent().transform
	var rig_pose := rig.global_transform
	camera.rotation.y = deg_to_rad(170.0)
	eye._process(0.1)
	check(pivot.rotation == Vector3.ZERO, "desktop ignores camera yaw")
	for side in [-1.0, 1.0]:
		pivot.rotation = Vector3.ZERO
		for tick in 180:
			eye.follow_yaw(side * deg_to_rad(170.0), 1.0 / 90)
		check(absf(pivot.rotation_degrees.y - side * 20.0) < 0.01, "seat absorbs excess once")
		check(rig.global_transform.is_equal_approx(rig_pose) and rig.get_parent().transform == body_pose, "seat leaves rig and body fixed")
		check(eye.global_position.is_equal_approx(rig.global_position) and hud.global_position.is_equal_approx(eye.global_position), "yaw about eye")
	pivot.rotation = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	var follower := ArmController.WristFollower.new()
	follower.step(Transform3D.IDENTITY, 0.0, rig.tau_hand)
	var response := follower.step(Transform3D(Basis(Vector3.UP, 1.0), Vector3.RIGHT), rig.tau_hand, rig.tau_hand)
	var expected_step := 1.0 - 2.0 / exp(1.0)
	check(absf(response.origin.x - expected_step) < 0.00001 and absf(response.basis.get_euler().y - expected_step) < 0.00001, "critical wrist step at one time constant")
	rig.track_targets(rig.get_rest_target(true), rig.get_rest_target(false))
	rig.evaluate_pose(0.01)
	rig.rifle_forearm_align_weight = 0.2
	var max_error := 0.0
	var initial_barrel := Basis.IDENTITY
	for aim in [Vector3.FORWARD, Vector3(1, 0.5, -1), Vector3(-1, -1, -1), Vector3.FORWARD]:
		input.aim_direction = aim.normalized()
		rig.evaluate_pose(0.001)
		var axis := rig.skeleton.global_basis * -rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("weaponR")).basis.y
		var barrel_pose := rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("weaponR")).basis
		if aim == Vector3.FORWARD:
			if initial_barrel != Basis.IDENTITY:
				check(initial_barrel.is_equal_approx(barrel_pose), "closed aim path retains barrel roll")
			initial_barrel = barrel_pose
		max_error = maxf(max_error, rad_to_deg(axis.angle_to(hud.global_basis * input.aim_direction)))
	check(max_error < 0.5, "weapon bone follows immediate sight ray")
	print("BARREL max_error_deg=", max_error)
	var unrecoiled := rig.shot_origin()
	rig.trigger_recoil(false, Vector3.FORWARD)
	rig.evaluate_pose(0.0)
	check(unrecoiled.distance_to(rig.shot_origin()) < 0.0001 and unrecoiled.distance_to(rig.get_muzzle_position()) > 0.01, "visual recoil cannot move ballistic origin")
	rig.evaluate_pose(1.0)
	rig.rifle_forearm_align_weight = 1.0
	rig.reset_to_rest()
	rig.set_process(false)
	xr.set_process(false)
	input.inject_actions({})
	# This is physical grip translation; thumbsticks intentionally remain flight controls.
	var previous_elbow_y := INF
	for y in [-0.15, -0.3, -0.45]:
		var left := Transform3D(Basis.IDENTITY, Vector3(-0.25, y, -0.45))
		var right := Transform3D(Basis.IDENTITY, Vector3(0.25, y, -0.45))
		var scale := rig.arm_length_m / xr.pilot_arm_length_m
		var l := Adapter.rebase_hand(left, xr.seat_shoulder, rig.left_shoulder, Transform3D.IDENTITY, true, scale)
		var r := Adapter.rebase_hand(right, xr.seat_shoulder, rig.right_shoulder, Transform3D.IDENTITY, false, scale)
		rig.set_targets(l, r)
		check(rig.arms[0].elbow_position.y < previous_elbow_y - 0.001, "lower grip lowers upper arm at y=%s" % y)
		check(rig.get_hand_pose(true).origin.distance_to(l.origin) < 0.001 and connected(rig), "vertical tracking preserves reachable wrist and bone lengths")
		previous_elbow_y = rig.arms[0].elbow_position.y
	# Previously pre-softening the shoulder rotated this valid ray by about 7 mm.
	var extended := Transform3D(Basis.IDENTITY, Vector3(0.25, -0.3, -0.6))
	var mapped := Adapter.rebase_hand(extended, xr.seat_shoulder, rig.right_shoulder, Transform3D.IDENTITY, false, rig.arm_length_m / xr.pilot_arm_length_m)
	rig.weapon_first = false
	rig.set_targets(rig.raw_left_pose, mapped)
	check(rig.get_hand_pose(false).origin.distance_to(mapped.origin) < 0.001, "valid wrist ray is tried before shoulder soft limiting")
	rig.weapon_first = true
	# Feasible collinear case: the barrel line passes through an elbow at upper-arm distance.
	var shoulder: Vector3 = rig.arms[1].shoulder
	var elbow_dir := Vector3(0.1, -0.9, -0.4).normalized()
	var barrel_dir := Vector3(0.5, -0.2, -0.84).normalized()
	var grip: Vector3 = shoulder + elbow_dir * rig.arms[1].upper_length + barrel_dir * rig.arms[1].fore_length
	var weapon_basis := Basis(Quaternion(Vector3.DOWN, barrel_dir))
	rig.set_targets(rig.raw_left_pose, Transform3D(weapon_basis * rig._rifle_alignment.inverse(), grip))
	var forearm: Vector3 = (rig.arms[1].wrist_position - rig.arms[1].elbow_position).normalized()
	var barrel: Vector3 = (rig.get_hand_pose(false).basis * rig._rifle_mount.basis * Vector3.DOWN).normalized()
	check(forearm.dot(barrel_dir) > 0.9999 and barrel.dot(barrel_dir) > 0.99, "weapon-first rifle: forearm collinear with barrel, dot=%.6f" % forearm.dot(barrel_dir))
	# Infeasible case (rest pose with the tuned hand tilt): grip and barrel orientation are kept.
	var rest_target: Transform3D = rig.get_rest_target(false)
	rest_target.origin += Vector3(0.0, -0.05, 0.0)
	rig.set_targets(rig.raw_left_pose, rest_target)
	var desired := (rest_target.basis.orthonormalized() * rig._rifle_alignment * rig._rifle_mount.basis.orthonormalized().inverse()).get_rotation_quaternion()
	var actual := rig.get_hand_pose(false).basis.orthonormalized().get_rotation_quaternion()
	check(rig.get_hand_pose(false).origin.distance_to(rest_target.origin) < 0.001 and actual.angle_to(desired) < deg_to_rad(1.0), "weapon-first fallback keeps grip and barrel orientation, error=%.3f deg" % rad_to_deg(actual.angle_to(desired)))
	# Saber weapon-first: pitch/yaw beyond the anatomical wrist cone must still reach the blade target.
	var saved_gain: float = rig.saber_rotation_gain
	var saved_offset: float = rig.saber_pitch_offset_degrees
	rig.saber_rotation_gain = 1.0
	rig.saber_pitch_offset_degrees = 0.0
	rig.right_saber = true
	var saber_rest: Transform3D = rig.get_rest_target(false)
	var big: Basis = saber_rest.basis.orthonormalized() * Basis(Vector3.RIGHT, deg_to_rad(-70.0)) * Basis(Vector3.UP, deg_to_rad(75.0))
	rig.set_targets(rig.raw_left_pose, Transform3D(big, saber_rest.origin))
	var reached := rig.get_hand_pose(false).basis.orthonormalized()
	var saber_error := rad_to_deg(reached.get_rotation_quaternion().angle_to(big.get_rotation_quaternion()))
	check(saber_error < 0.5, "weapon-first saber: 70deg pitch + 75deg yaw reach the hand, error=%.3f deg (yaw limit is %.0f)" % [saber_error, rig.wrist_yaw_degrees])
	# The elbow must give way: alignment weight moves the elbow for the same wrist target.
	rig.saber_forearm_align_weight = 0.0
	rig.set_targets(rig.raw_left_pose, Transform3D(big, saber_rest.origin))
	var elbow_free: Vector3 = rig.arms[1].elbow_position
	rig.saber_forearm_align_weight = 0.6
	rig.set_targets(rig.raw_left_pose, Transform3D(big, saber_rest.origin))
	var elbow_aligned: Vector3 = rig.arms[1].elbow_position
	check(elbow_free.distance_to(elbow_aligned) > 0.01, "weapon-first saber: elbow gives way, moved=%.3f m" % elbow_free.distance_to(elbow_aligned))
	check(rig.get_hand_pose(false).basis.orthonormalized().get_rotation_quaternion().angle_to(big.get_rotation_quaternion()) < deg_to_rad(0.5), "weapon-first saber: blade target unaffected by elbow placement")
	# Grip pitch offset must be a hand-space tilt, not a wrist flex.
	rig.saber_pitch_offset_degrees = 0.0
	rig.set_targets(rig.raw_left_pose, Transform3D(saber_rest.basis, saber_rest.origin))
	var no_offset := rig.get_hand_pose(false).basis.orthonormalized()
	rig.saber_pitch_offset_degrees = -20.0
	rig.set_targets(rig.raw_left_pose, Transform3D(saber_rest.basis, saber_rest.origin))
	var offset_hand := rig.get_hand_pose(false).basis.orthonormalized()
	var expected_offset := no_offset * Basis(Vector3.RIGHT, deg_to_rad(-20.0))
	check(offset_hand.get_rotation_quaternion().angle_to(expected_offset.get_rotation_quaternion()) < deg_to_rad(0.5), "grip offset tilts the grip in hand space")
	rig.saber_pitch_offset_degrees = saved_offset
	rig.saber_rotation_gain = saved_gain
	rig.right_saber = false
	check(rig.is_weapon_switching(), "weapon switch locks fire and swing")
	rig.evaluate_pose(0.3)
	check(rig.is_weapon_switching() and absf(rig.weapon_switch_progress() - 0.6) < 0.001, "switch still locked at 0.3 s")
	rig.evaluate_pose(0.2)
	check(not rig.is_weapon_switching(), "switch unlocks after 0.5 s")
	# Explicit action ownership blocks IK and recoil on the whole connected chain.
	rig.reset_to_rest()
	var names := rig.get_chain_bones(false)
	var fore_name: StringName = names[2]
	var fore := rig.get_bone_target(fore_name)
	check(rig.claim_bones(&"ActionAnimation", [fore_name]), "claiming forearm acquires connected chain")
	check(rig.get_bone_owner(names[1]) == &"ActionAnimation", "chain ownership includes upper arm")
	check(not rig.claim_bones(&"other", [fore_name]), "competing owner rejected atomically")
	var action := rig.get_pose_player()
	var action_rotation := (fore.basis * Basis(Vector3.UP, 0.2)).get_rotation_quaternion()
	add_clip(action, fore_name, action_rotation)
	rig.evaluate_pose(0.0)
	var held := rig.get_hand_pose(false)
	rig.set_targets(rig.get_rest_target(true), Transform3D(Basis.IDENTITY, rig.right_shoulder + Vector3(0.2, 0.1, -1.6)))
	rig.trigger_recoil(false, Vector3.FORWARD)
	rig.evaluate_pose(0.05)
	check(rig.get_hand_pose(false).is_equal_approx(held) and rig._recoil_pulses.is_empty(), "exclusive action blocks IK and recoil")
	check(rig.skeleton.get_bone_pose_rotation(rig.arms[1].fore).is_equal_approx(action_rotation) and connected(rig), "owning player writes rotation while preserving chain")
	rig.action_weight = 0.5
	rig.evaluate_pose(0.0)
	var half_weight := rig.get_hand_pose(false)
	for i in 3: rig.evaluate_pose(0.0)
	check(rig.get_hand_pose(false).is_equal_approx(half_weight), "exclusive clip weight recomposes without accumulating toward full weight")
	rig.action_weight = 1.0
	rig.evaluate_pose(0.0)
	# Test external single-bone access on a finger independently of chain ownership.
	var finger_name: StringName = &""
	for bone in rig.skeleton.get_bone_count():
		if "R_Finger" in rig.skeleton.get_bone_name(bone):
			finger_name = rig.skeleton.get_bone_name(bone)
			break
	var finger_base := rig.get_bone_target(finger_name)
	var finger_pose := finger_base
	finger_pose.basis *= Basis(Vector3.RIGHT, 0.3)
	check(rig.claim_bones(&"external", [finger_name]) and rig.set_bone_target(&"external", finger_name, finger_pose), "external writer sets one finger")
	var gesture := rig.get_pose_player(false)
	add_clip(gesture, finger_name, (finger_base.basis * Basis(Vector3.UP, 0.2)).get_rotation_quaternion())
	rig.evaluate_pose(0.0)
	check(rig.get_bone_target(finger_name).is_equal_approx(finger_pose), "gesture cannot overwrite external finger")
	action.stop()
	gesture.stop()
	rig.release_bones(&"ActionAnimation")
	rig.release_bones(&"external")
	rig.evaluate_pose(0.0)
	check(rig.get_hand_pose(false).is_equal_approx(held), "release starts without snapping")
	rig.evaluate_pose(0.1)
	check(not rig.get_hand_pose(false).is_equal_approx(held) and connected(rig), "release blends back while retaining bone lengths")
	rig.evaluate_pose(0.11)
	var returned := rig.get_hand_pose(false)
	rig.evaluate_pose(0.0)
	check(rig.get_hand_pose(false).is_equal_approx(returned) and rig.get_bone_target(finger_name).is_equal_approx(finger_base), "release completes to fresh IK/rest without drift")
	check(not rig.set_bone_target(&"external", finger_name, finger_pose), "released writer cannot write")
	# Calibration captures arbitrary seated origins and grip orientations without moving the model.
	xr.begin_calibration()
	var left_ref := Transform3D(Basis.from_euler(Vector3(0.2, 0.4, -0.2)), Vector3(-0.4, -1.0, -0.2))
	var right_ref := Transform3D(Basis.from_euler(Vector3(-0.3, -0.2, 0.1)), Vector3(0.45, -0.9, -0.2))
	var frame := Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 2, 1))
	var initial_left := rig.get_hand_pose(true)
	xr.sample_calibration(left_ref, right_ref, true, true, 0.6, frame)
	xr.sample_calibration(left_ref, right_ref, true, true, 0.1, frame)
	check(xr.calibration_state == Adapter.CalibrationState.WAIT_CONFIRM and not input.controls_enabled, "already held trigger cannot confirm")
	xr.sample_calibration(left_ref, right_ref, true, false, 0, frame)
	xr.sample_calibration(left_ref, right_ref, true, true, 0, frame)
	check(xr.calibration_state == Adapter.CalibrationState.CAPTURE_BASELINE and not input.controls_enabled, "confirmation captures both references but keeps firing gated")
	input.fire_primary = 1.0
	input.calibrate_confirm = true
	input.translation_local = Vector3.ONE
	input._gate_controls()
	check(input.fire_primary == 0 and input.translation_local == Vector3.ZERO and input.calibrate_confirm, "gate suppresses gameplay while retaining raw confirmation")
	xr.sample_calibration(left_ref, right_ref, true, false, 0, frame)
	check(xr.calibration_state == Adapter.CalibrationState.FOLLOW and input.controls_enabled, "trigger release enters follow")
	check(rig.get_hand_pose(true).is_equal_approx(initial_left), "confirmed pose maps to displayed initial armor without jump")
	var changed := Transform3D(Basis(Vector3.UP, 0.6), Vector3.ZERO)
	var moved := xr.map_calibrated_hand(left_ref, true, changed)
	var yaw_delta := (changed.basis * left_ref.origin - frame.basis * left_ref.origin) * (rig.arm_length_m / xr.pilot_arm_length_m)
	check(moved.origin.is_equal_approx(xr.map_calibrated_hand(left_ref, true, frame).origin + yaw_delta), "yaw converts calibrated hand to body coordinates")
	var down := left_ref
	down.origin.y -= 0.08
	xr.sample_calibration(down, right_ref, true, false, 0.01, frame)
	var expected_delta := frame.basis * Vector3(0, -0.08, 0) * rig.arm_length_m / xr.pilot_arm_length_m
	check((rig.raw_left_pose.origin - xr._rig_reference[0].origin).is_equal_approx(expected_delta), "calibrated Y displacement uses arm-length ratio without translation contamination")
	rig.evaluate_pose(0.15)
	check(rig.get_hand_pose(true).origin.y < initial_left.origin.y - 0.05 and connected(rig), "calibrated downward movement lowers connected arm")
	var saved: Transform3D = xr._pilot_reference[0]
	xr.sample_calibration(left_ref, right_ref, false, true, 0.1, frame)
	check(xr.calibration_state == Adapter.CalibrationState.GUIDE and not input.controls_enabled and xr._pilot_reference[0] == saved, "tracking loss gates controls without overwriting confirmed samples")
	# Real rifle hold-to-fire entry, tested with a deliberately rotated rig and a sight aligned to it.
	input.controls_enabled = true
	rig.reset_to_rest()
	rig.rotation.y = PI * 0.5
	var sight := Sight.new()
	scene.add_child(sight)
	sight.global_basis = rig.global_basis.orthonormalized()
	var rifle := Rifle.new()
	rifle.flight_input = input
	rifle.sight = sight
	rifle.arm_controller = rig
	scene.add_child(rifle)
	rifle.set_physics_process(false)
	var shots: Array[Vector3] = []
	rifle.shot_fired.connect(func(_origin: Vector3, direction: Vector3) -> void: shots.append(direction))
	var before := rig.get_hand_pose(false)
	var origin := rig.get_muzzle_position()
	input.fire_primary = 1.0
	rifle._physics_process(0.1)
	check(shots.is_empty(), "trigger press starts charging")
	input.fire_primary = 0.0
	rifle._physics_process(0.0)
	rig.evaluate_pose(0.0)
	var expected := (sight.get_aim_point(rifle.aim_distance) - origin).normalized()
	check(shots.size() == 1 and rifle._bolts[0].active and rifle._bolts[0]._origin.is_equal_approx(origin) and rifle._bolts[0]._dir.is_equal_approx(expected), "release launches from muzzle toward the sight ray point")
	var recoil_delta := rig.get_hand_pose(false).origin - before.origin
	check(recoil_delta.dot(Vector3.BACK) > 0.01 and absf(recoil_delta.x) < 0.001 and connected(rig), "rotated rig converts shot direction before applying connected recoil")
	check(not rifle.try_fire(), "cooldown prevents duplicate shot")
	rifle._cooldown = 0
	input.controls_enabled = false
	check(not rifle.try_fire(), "calibration gate also blocks direct fire events")
	for arm in rig.arms:
		var elbow: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.fore)).origin
		var wrist: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.hand)).origin
		var upper: Vector3 = elbow - arm.shoulder
		check(rig._shoulder_allowed(upper), "shot retains shoulder constraint")
		var bend := rad_to_deg(PI - (arm.shoulder - elbow).angle_to(wrist - elbow))
		var reach := rig.effective_reach(arm)
		var distance := wrist.distance_to(arm.shoulder)
		check(bend >= rig.elbow_min_degrees - 0.001 and bend <= rig.elbow_max_degrees + 0.001 and distance >= reach.x - 0.001 and distance <= reach.y + 0.001, "shot retains elbow and reach limits")
	rig.evaluate_pose(1.0)
	check(rig.get_hand_pose(false).is_equal_approx(before), "shot pulse recovers exactly to base")
	scene.free()
	print("ARM_CONTROL_FLOW failures=", failures)
	quit(1 if failures else 0)
