extends SceneTree

const HudSphere = preload("res://cockpit/hud_sphere.gd")
const HudLayer = preload("res://cockpit/hud_layer.gd")

var failures: int = 0


func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_run.call_deferred()


func _texture(value: float) -> ImageTexture:
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color(value, value, value, 1.0))
	return ImageTexture.create_from_image(image)


func _layer(name: StringName, count: int, animation: HudLayer.Animation) -> HudLayer:
	var layer := HudLayer.new()
	layer.layer_name = name
	layer.mesh = QuadMesh.new()
	layer.animation = animation
	layer.frame_rate = 1.0
	for i in count:
		layer.frames.append(_texture(float(i) / count))
	return layer


func _run() -> void:
	check(HudLayer.pitch_frame(0.0, 7.0, 24) == 0, "pitch zero is frame 0")
	check(HudLayer.pitch_frame(3.5, 7.0, 24) == 12, "half cycle is frame 12")
	check(HudLayer.pitch_frame(-1.75, 7.0, 24) == 18, "negative pitch wraps into cycle")
	check(HudLayer.pitch_frame(7.0 - 0.01, 7.0, 24) == 0, "frame index wraps at cycle end")

	var hud := HudSphere.new()
	var still := _layer(&"Still", 2, HudLayer.Animation.STATIC)
	still.cull_mode = BaseMaterial3D.CULL_BACK
	var speed := _layer(&"Speed", 4, HudLayer.Animation.SPEED)
	var pitch := _layer(&"Pitch", 24, HudLayer.Animation.PITCH)
	var empty := HudLayer.new()
	empty.layer_name = &"Empty"
	hud.layers = [still, speed, pitch, empty, null]
	root.add_child(hud)
	await process_frame

	var mats := hud._layer_mats
	check(mats.size() == 5, "one material slot per configured layer, got %d" % mats.size())
	check(mats[0] != null and mats[1] != null and mats[0] != mats[1], "each mesh layer gets its own material")
	check(mats[0].cull_mode == BaseMaterial3D.CULL_BACK, "layer cull mode follows setting")
	check(mats[1].cull_mode == BaseMaterial3D.CULL_DISABLED, "default layer renders double-sided")
	check(mats[1].blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "layer material is additive")
	check(mats[3] == null and mats[4] == null, "empty and null layers get no material")
	check(hud.get_node("Still").material_override == mats[0], "layer node uses its material")
	check(mats[0].albedo_texture == still.frames[0], "static layer shows first frame")

	hud.body = RigidBody3D.new()
	hud.body.linear_velocity = Vector3(0, 0, -1000.0 / 3.6)
	hud._process(0.5)
	check(mats[1].albedo_texture == speed.frames[0], "speed layer waits for phase 0.5 before advancing")
	hud._process(0.6)
	check(mats[1].albedo_texture == speed.frames[1], "speed layer advances to frame 1 at 1000 km/h")
	hud.body.linear_velocity = Vector3.ZERO
	hud._process(5.0)
	check(mats[1].albedo_texture == speed.frames[1], "speed layer stops at zero speed")

	hud.body = null
	hud.global_basis = Basis(Vector3.RIGHT, deg_to_rad(3.5))
	hud._process(0.0)
	var expected_pitch := HudLayer.pitch_frame(rad_to_deg(asin(clampf((-hud.global_basis.z).y, -1.0, 1.0))), pitch.pitch_cycle_deg, 24)
	check(mats[2].albedo_texture == pitch.frames[expected_pitch], "pitch layer follows aircraft pitch")

	print("HUD_LAYER failures=", failures)
	hud.free()
	quit(0 if failures == 0 else 1)
