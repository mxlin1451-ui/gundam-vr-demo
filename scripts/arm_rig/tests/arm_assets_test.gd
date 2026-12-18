extends SceneTree
## Asset Inspector edits must survive serialization and refresh the editor rig.
const Rig = preload("res://Tscn/arm/arm_rig.tscn")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok:
		failures += 1

func _run() -> void:
	var rig = Rig.instantiate()
	root.add_child(rig)
	await process_frame
	await process_frame
	check(rig.assets == GameAssets.default_assets(), "scene uses shared GameAssets resource")
	check(rig.debug_preview and is_instance_valid(rig.arm_mesh), "scene builds visible preview by default")
	var original_assets: GameAssets = rig.assets
	var edited := GameAssets.new()
	edited.arms_model = original_assets.arms_model
	edited.reticle_texture = original_assets.reticle_texture
	edited.aim_settings = original_assets.aim_settings.duplicate(true)
	edited.aim_settings.set("deadzone_scale", 0.42)
	rig.assets = edited
	check(not original_assets.changed.is_connected(rig._queue_editor_refresh), "replacing assets disconnects old resource")
	check(edited.changed.is_connected(rig._queue_editor_refresh), "replacement resource refreshes preview on change")
	# set() is also the property path used by the Inspector.
	edited.set("arms_model", null)
	if Engine.is_editor_hint():
		check(rig._editor_refresh_pending, "Inspector model edit queues preview refresh")
		await process_frame
		await process_frame
	else:
		rig._refresh_editor_preview()
	check(not is_instance_valid(rig.arm_mesh), "clearing configured model removes stale preview")
	edited.set("arms_model", original_assets.arms_model)
	if Engine.is_editor_hint():
		await process_frame
		await process_frame
	else:
		rig._refresh_editor_preview()
	check(is_instance_valid(rig.arm_mesh) and rig.arms.size() == 2, "restoring model rebuilds both arms")
	var path := "user://arm_assets_roundtrip_%d.tres" % OS.get_process_id()
	var saved := ResourceSaver.save(edited, path)
	check(saved == OK, "edited GameAssets saves to tres")
	if saved == OK:
		var restored := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GameAssets
		check(restored != null and restored.arms_model == edited.arms_model, "saved model reference reloads")
		check(restored != null and restored.reticle_texture == edited.reticle_texture, "saved texture reference reloads")
		check(restored != null and is_equal_approx(restored.aim_settings.get("deadzone_scale"), 0.42), "nested tuning edit reloads")
		check(DirAccess.remove_absolute(path) == OK, "temporary test resource removed")
	rig.queue_free()
	await process_frame
	print("ARM_ASSETS_TEST failures=", failures, " editor=", Engine.is_editor_hint())
	quit(0 if failures == 0 else 1)
