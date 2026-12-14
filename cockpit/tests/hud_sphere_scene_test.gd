extends SceneTree

var failures: int = 0


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _covers(mesh: Mesh, direction: Vector3) -> bool:
	var faces := mesh.get_faces()
	for i in range(0, faces.size(), 3):
		if Geometry3D.ray_intersects_triangle(Vector3.ZERO, direction, faces[i], faces[i + 1], faces[i + 2]) != null:
			return true
	return false


func _run() -> void:
	var hud = load("res://XiGundam_HUD_Meshes/HUD_Sphere.tscn").instantiate()
	hud.set_process(false)
	root.add_child(hud)
	await process_frame
	var meshes = hud.find_children("Sm*", "MeshInstance3D")
	check(meshes.size() == 12, "scene has 12 HUD meshes, got %d" % meshes.size())
	check(hud.animations.size() == 11, "scene has 11 animations, got %d" % hud.animations.size())
	var seen := {}
	for node in meshes:
		var mat := node.material_override as StandardMaterial3D
		check(node.get_script() == null, "%s has no script" % node.name)
		check(node.mesh != null, "%s has OBJ mesh" % node.name)
		check(mat != null and mat.albedo_texture != null, "%s material carries its first frame in the scene" % node.name)
		check(mat != null and mat.cull_mode == BaseMaterial3D.CULL_DISABLED, "%s renders double-sided" % node.name)
		check(mat != null and mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "%s is additive" % node.name)
		check(mat != null and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "%s is unshaded" % node.name)
		seen[mat] = true
	check(seen.size() == 11, "11 distinct HUD materials")
	var fixed: MeshInstance3D = hud.get_node("SmReticleStatic")
	var slashes: MeshInstance3D = hud.get_node("SmSlashes")
	var rotating: MeshInstance3D = slashes.get_node("SmReticleRotating")
	check(fixed.material_override == rotating.material_override, "reticle halves share the atlas material")
	check(fixed.mesh != rotating.mesh, "reticle geometry is split")
	# 从球心向两侧对应的网格片区发射射线，检查图案实际归属。
	for side in [-1.0, 1.0]:
		var arc := Vector3(side * 0.32, 0.063, -1.0)
		var bar := Vector3(side * 0.235, 0.004, -1.0)
		var ladder := Vector3(side * 0.155, 0.093, -1.0)
		check(_covers(fixed.mesh, arc) and not _covers(rotating.mesh, arc), "outer arc ticks are fixed")
		check(_covers(fixed.mesh, bar) and not _covers(rotating.mesh, bar), "side bars are fixed")
		check(_covers(rotating.mesh, ladder) and not _covers(fixed.mesh, ladder), "inner ladder rotates")
	for angle in [0.5, -0.7, 2.6, 0.0]:
		hud.rotation = Vector3(0.25, -0.4, angle)
		hud._update_roll_scale()
		check(fixed.global_basis.is_equal_approx(hud.global_basis), "side ticks stay with cockpit")
		check(rotating.basis.is_equal_approx(Basis(Vector3.BACK, angle)), "bank marks follow aircraft roll in cockpit space")
		check(slashes.global_basis.is_equal_approx(hud.global_basis), "slashes stay with cockpit")
	var wave_node = hud.get_node("SmWaveTiles")
	var wave = null
	for anim in hud.animations:
		if anim.material == wave_node.material_override:
			wave = anim
	check(wave != null, "wave animation drives SmWaveTiles material")
	hud._anim_phase.fill(0.0)
	hud._update_animations(0.1)
	var index: int = hud.animations.find(wave)
	check(wave.material.albedo_texture == wave.frames[1], "wave advances to frame 1 after 0.1 s at 12 fps, index %d" % index)
	print("HUD_SPHERE_SCENE failures=", failures)
	hud.free()
	quit(0 if failures == 0 else 1)
