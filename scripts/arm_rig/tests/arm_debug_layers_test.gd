extends SceneTree
const Rig = preload("res://Tscn/arm/arm_rig.tscn")
const Geometry = preload("res://scripts/arm_rig/arm_debug_geometry.gd")
const Controller = preload("res://scripts/arm_rig/arm_controller.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func _clip(player: AnimationPlayer, name: String, bone: String, rotation: Quaternion) -> void:
	var clip := Animation.new()
	clip.length = 1.0
	clip.loop_mode = Animation.LOOP_LINEAR
	var track := clip.add_track(Animation.TYPE_ROTATION_3D)
	clip.track_set_path(track, NodePath("AnimationPose:" + bone))
	clip.rotation_track_insert_key(track, 0.0, rotation)
	clip.rotation_track_insert_key(track, 1.0, rotation)
	if not player.has_animation_library(""): player.add_animation_library("", AnimationLibrary.new())
	player.get_animation_library("").add_animation(name, clip)

func _run() -> void:
	var rig = Rig.instantiate()
	rig.arm_length_m = 2.0
	rig.shoulder_cone_axis = Vector3.FORWARD
	rig.rest_wrist_ratio = Vector3(0.08, -0.3, -0.65)
	root.add_child(rig)
	rig.set_process(false)
	var skin: Skin = rig.arm_mesh.skin
	var mesh: Mesh = rig.arm_mesh.mesh
	# All debug endpoints use the real solver and must retain chain lengths.
	for mode in Controller.PreviewPose.values():
		rig.preview_pose = mode
		for amount in [0.0, 0.5, 1.0]:
			rig.preview_amount = amount
			rig.apply_preview()
			var connected := true
			for arm in rig.arms:
				var shoulder: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.upper)).origin
				var elbow: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.fore)).origin
				var wrist: Vector3 = (rig.skeleton.transform * rig.skeleton.get_bone_global_pose(arm.hand)).origin
				connected = connected and shoulder.is_finite() and elbow.is_finite() and wrist.is_finite()
				connected = connected and absf(shoulder.distance_to(elbow) - arm.upper_length) < 0.00001 and absf(elbow.distance_to(wrist) - arm.fore_length) < 0.00001
			check(connected, "preview mode %d amount %.1f keeps connected skeleton" % [mode, amount])
	rig.elbow_limits_degrees = Vector2(140, 20)
	check(rig.elbow_limits_degrees == Vector2(20, 140), "paired limits sort safely")
	rig.elbow_limits_degrees = Vector2(0, 150)
	rig.preview_pose = Controller.PreviewPose.REST
	rig.apply_preview()
	# Same refresh path as inspector changes.
	rig.debug_preview = true
	rig._refresh_editor_preview()
	var original: Skeleton3D = rig.skeleton
	rig.twist_neutral_degrees = 45
	rig._refresh_editor_preview()
	check(original == rig.skeleton, "pose change does not rebuild bones")
	rig.arm_length_m = 1.0
	rig._refresh_editor_preview()
	check(rig.skeleton != original and rig.arm_mesh.skin == skin and rig.arm_mesh.mesh == mesh, "length rebuild preserves mesh and original skin")
	check(absf(rig.arms[0].upper_length + rig.arms[0].fore_length - 1.0) < 0.00001, "mesh/skeleton share one length scale")
	rig.arm_length_m = 2.0
	rig._refresh_editor_preview()
	rig.reset_to_rest()
	var left: Transform3D = rig._rest_target(0)
	var right: Transform3D = rig._rest_target(1)
	rig.set_targets(left, right)
	var arm: Dictionary = rig.arms[1]
	var finger_name := ""
	for bone in rig.skeleton.get_bone_count():
		if "R_Finger" in rig.skeleton.get_bone_name(bone):
			finger_name = rig.skeleton.get_bone_name(bone)
			break
	check(not finger_name.is_empty(), "model has finger animation bones")
	var finger: int = rig.skeleton.find_bone(finger_name)
	var finger_rest: Transform3D = rig.skeleton.get_bone_pose(finger)
	var gesture: AnimationPlayer = rig.get_pose_player(false)
	var action: AnimationPlayer = rig.get_pose_player(true)
	var grip_rotation: Quaternion = (finger_rest.basis * Basis(Vector3.RIGHT, 0.5)).get_rotation_quaternion()
	_clip(gesture, "grip", finger_name, grip_rotation)
	gesture.play("grip")
	rig.evaluate_pose(0.01)
	check(rig.skeleton.get_bone_pose_rotation(finger).is_equal_approx(grip_rotation), "grip overrides finger while arm remains tracked")
	var base_fore: Transform3D = rig.skeleton.get_bone_pose(arm.fore)
	var action_rotation := (base_fore.basis * Basis(Vector3.UP, 0.4)).get_rotation_quaternion()
	_clip(action, "switch", rig.skeleton.get_bone_name(arm.fore), action_rotation)
	action.play("switch")
	rig.set_targets(left, right)
	check(rig.skeleton.get_bone_pose_rotation(arm.fore).is_equal_approx(action_rotation), "weapon action rotation overrides tracked forearm")
	check(rig.skeleton.get_bone_pose_rotation(finger).is_equal_approx(grip_rotation), "unkeyed finger retains gesture through action")
	var animated_hand: Transform3D = rig.get_hand_pose(false)
	rig.trigger_recoil(false, Vector3.FORWARD)
	rig.evaluate_pose(0.0)
	var kicked: Transform3D = rig.get_hand_pose(false)
	check((kicked.origin - animated_hand.origin).dot(Vector3.BACK) > 0.01, "recoil adds opposite-shot displacement after action")
	check(kicked.basis.is_equal_approx(animated_hand.basis), "recoil preserves animated hand aim")
	check(rig.raw_right_pose == right, "layers never modify raw tracking target")
	for i in 3: rig.evaluate_pose(0.0)
	check(kicked.is_equal_approx(rig.get_hand_pose(false)), "recoil recomposes from base with no accumulated drift")
	rig.evaluate_pose(1.0)
	check(animated_hand.is_equal_approx(rig.get_hand_pose(false)), "recoil recovers to action pose")
	action.stop()
	gesture.stop()
	rig.evaluate_pose(0.0)
	check(rig.skeleton.get_bone_pose(finger).is_equal_approx(finger_rest) and rig.skeleton.get_bone_pose(arm.fore).is_equal_approx(base_fore), "stopping clips releases bones to IK/rest")
	# Position-only animation must not reset the unkeyed IK rotation.
	var position_clip := Animation.new()
	position_clip.length = 1.0
	var track := position_clip.add_track(Animation.TYPE_POSITION_3D)
	position_clip.track_set_path(track, NodePath("AnimationPose:" + rig.skeleton.get_bone_name(arm.fore)))
	position_clip.position_track_insert_key(track, 0, Vector3(9, 9, 9))
	action.get_animation_library("").add_animation("position_only", position_clip)
	action.play("position_only")
	rig.evaluate_pose(0.0)
	check(rig.skeleton.get_bone_pose(arm.fore).is_equal_approx(base_fore), "chain translation keys cannot stretch bones or replace unkeyed rotations")
	# Small endpoint ranges give a measurable twist; paired controls retain legacy storage.
	action.stop()
	rig.twist_limits_degrees = Vector2(-35, 55)
	for mode in [Controller.PreviewPose.TWIST_MIN, Controller.PreviewPose.TWIST_MAX]:
		rig.preview_pose = mode
		rig.preview_amount = 1.0
		rig.apply_preview()
		var expected := -35.0 if mode == Controller.PreviewPose.TWIST_MIN else 55.0
		check(absf(rig.arms[0].twist_degrees - expected) < 0.001, "twist endpoint preview reaches configured stop")
	var geometry := Geometry.new().build_geometry(rig)
	check(geometry.bones.size() > 30 and geometry.limits.size() > 100 and geometry.targets.size() > 0, "shared gizmo geometry includes bones, limits and targets")
	# Impossible user settings still retain bone lengths and surface a warning.
	rig.reach_limits_ratio = Vector2(0.01, 0.02)
	rig.apply_preview()
	var constrained: Dictionary = rig.arms[0]
	check(absf(constrained.shoulder.distance_to(constrained.elbow_position) - constrained.upper_length) < 0.00001 and absf(constrained.elbow_position.distance_to(constrained.wrist_position) - constrained.fore_length) < 0.00001, "conflicting reach settings cannot stretch bones")
	check(not rig._get_configuration_warnings().is_empty(), "conflicting reach/hinge limits produce inspector warning")
	rig.reach_limits_ratio = Vector2(0.15, 0.98)
	var packed := PackedScene.new()
	packed.pack(rig)
	var reloaded = packed.instantiate()
	check(reloaded.twist_limits_degrees == Vector2(-35, 55), "paired limits survive scene serialization")
	reloaded.free()
	rig.free()
	print("DEBUG_LAYERS failures=", failures)
	quit(1 if failures else 0)
