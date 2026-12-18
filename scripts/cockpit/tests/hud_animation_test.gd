extends SceneTree

const HudSphere = preload("res://scripts/cockpit/hud_sphere.gd")
const HudAnimation = preload("res://scripts/cockpit/hud_animation.gd")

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


func _anim(count: int, playback: HudAnimation.Playback) -> HudAnimation:
	var anim := HudAnimation.new()
	anim.material = StandardMaterial3D.new()
	anim.playback = playback
	anim.frame_rate = 1.0
	for i in count:
		anim.frames.append(_texture(float(i) / count))
	return anim


func _run() -> void:
	check(HudAnimation.pitch_frame(0.0, 7.0, 24) == 0, "pitch zero is frame 0")
	check(HudAnimation.pitch_frame(3.5, 7.0, 24) == 12, "half cycle is frame 12")
	check(HudAnimation.pitch_frame(-1.75, 7.0, 24) == 18, "negative pitch wraps into cycle")
	check(HudAnimation.pitch_frame(7.0 - 0.01, 7.0, 24) == 0, "frame index wraps at cycle end")

	var hud := HudSphere.new()
	var speed := _anim(4, HudAnimation.Playback.SPEED)
	var pitch := _anim(24, HudAnimation.Playback.PITCH)
	var still := _anim(2, HudAnimation.Playback.STATIC)
	hud.animations = [speed, pitch, still]
	var body := RigidBody3D.new()
	body.freeze = true
	root.add_child(body)
	hud.body = body
	root.add_child(hud)
	hud.set_process(false)
	await process_frame

	check(still.material.albedo_texture == still.frames[0] or still.material.albedo_texture == null, "static layer untouched until updated")
	hud._update_animations(0.0)
	check(still.material.albedo_texture == still.frames[0], "static layer shows first frame")

	body.linear_velocity = Vector3(0, 0, -1000.0 / 3.6)
	hud._update_animations(0.5)
	check(speed.material.albedo_texture == speed.frames[0], "speed layer waits for phase 0.5 before advancing")
	hud._update_animations(0.6)
	check(speed.material.albedo_texture == speed.frames[1], "speed layer advances to frame 1 at 1000 km/h")
	body.linear_velocity = Vector3.ZERO
	hud._update_animations(5.0)
	check(speed.material.albedo_texture == speed.frames[1], "speed layer stops at zero speed")

	hud.body = null
	hud.global_basis = Basis(Vector3.RIGHT, deg_to_rad(3.5))
	hud._update_animations(0.0)
	var expected := HudAnimation.pitch_frame(rad_to_deg(asin(clampf((-hud.global_basis.z).y, -1.0, 1.0))), pitch.pitch_cycle_deg, 24)
	check(pitch.material.albedo_texture == pitch.frames[expected], "pitch layer follows aircraft pitch")

	hud.arrow_texture = _texture(0.8)
	var arrow := hud._mat(&"arrow", Color.WHITE)
	hud._process(0.17)
	check(arrow.albedo_color == Color("#FF5A5A") and arrow.albedo_texture == hud.arrow_texture, "red arrow half-cycle")
	hud._process(0.17)
	check(arrow.albedo_color == Color.WHITE, "3 Hz original arrow frame")
	hud.arrow_texture = null
	hud._process(0.17)
	check(arrow.albedo_color.a == 0, "empty arrow never flashes")
	print("HUD_ANIMATION failures=", failures)
	body.free()
	hud.free()
	quit(0 if failures == 0 else 1)
