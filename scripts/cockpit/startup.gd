extends Node3D
## 开机只在出击场景运行。飞行测试场景仍可直接进入控制。
const HATCH = preload("res://scripts/shader/hatch.gdshader")
const PANEL = preload("res://scripts/shader/instrument_panel.gdshader")
const SCREENS = {
	"CP_05": preload("res://resource/texture/cockpit/PanelCenter.png"),
	"CP_08": preload("res://resource/texture/cockpit/PanelLeft.png"),
	"CP_09": preload("res://resource/texture/cockpit/PanelRight.png"),
}
const CUT := 2.38
const END := 5.4
@onready var player := $MechaPlayer as RigidBody3D
@onready var seat := $MechaPlayer/SeatYaw as Node3D
@onready var hud := $MechaPlayer/SeatYaw/CockpitInterior/HUD_Sphere as Node3D
@onready var camera := $MechaPlayer/SeatYaw/XROrigin3D/XRCamera3D as Camera3D
@onready var light := hud.get_node("CockpitLight") as OmniLight3D
@onready var eye := $MechaPlayer/SeatYaw/CockpitInterior/SeatEyeRef
@onready var home := seat.basis
@onready var camera_home := camera.basis
@onready var light_home := light.light_color
@onready var light_energy := light.light_energy
var elapsed := 0.0
var panels: Array[ShaderMaterial] = []
var _shell := Node3D.new()
var _rear := Camera3D.new()
var _layers: Array[Node3D] = []
var _shell_mat := ShaderMaterial.new()
var _last_frame := -1
var _loop := 0.0
var _guide: Node3D


func _ready() -> void:
	var cockpit := hud.get_node("Cockpit_Assembly/SM_XiCockpitV8") as MeshInstance3D
	for i in cockpit.mesh.get_surface_count():
		var key := cockpit.mesh.surface_get_material(i).resource_name
		if not SCREENS.has(key):
			continue
		var panel := ShaderMaterial.new()
		panel.shader = PANEL
		panel.set_shader_parameter("central", key == "CP_05")
		panel.set_shader_parameter("atlas", SCREENS[key])
		cockpit.set_surface_override_material(i, panel)
		panels.append(panel)
	# 暂停本场战斗，保留 XR 设备自身的追踪和校准状态。
	player.freeze = true
	for actor in [player, $EnemyMS, $WingLeft, $WingRight, $MissileLauncher]:
		actor.process_mode = PROCESS_MODE_DISABLED
	$HUD.hide()
	_guide = camera.get_node_or_null("CalibrationGuide")
	if _guide:
		_guide.hide()
	if has_node("InputDebugPrint"):
		$InputDebugPrint._set_enabled(false)
	for child in hud.get_children():
		if child is Node3D and child.name != "Cockpit_Assembly" and child != light and child.visible:
			_layers.append(child)
			child.hide()
	player.get_node("ArmRig").hide()
	player.add_child(_shell)
	_shell.position = seat.position
	var seams := hud.get_node("Cockpit_Assembly/SM_XiPanoramicSeams") as Node3D
	if seams.visible:
		_layers.append(seams)
		seams.hide()
	_rear.near = 0.025
	_rear.fov = 44.0
	_rear.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	player.add_child(_rear)
	if not get_viewport().use_xr:
		_rear.make_current()
	var sphere := SphereMesh.new()
	sphere.radius = 2.6
	sphere.height = 5.2
	_shell_mat.shader = HATCH
	var wall := MeshInstance3D.new()
	wall.mesh = sphere
	wall.material_override = _shell_mat
	wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shell.add_child(wall)
	_animate(0.0)


func _unhandled_input(event: InputEvent) -> void:
	if elapsed >= END and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		$HUD.visible = not $HUD.visible
	if elapsed < END and event.is_action_pressed("ui_accept"):
		_finish()


func _process(delta: float) -> void:
	if elapsed < END:
		elapsed += delta
		_animate(elapsed)
		if elapsed >= END:
			_finish()
	else:
		_loop = fposmod(_loop + delta, 4.0)
		var frame := floori(_loop * 24.0)
		if frame != _last_frame:
			for panel in panels:
				panel.set_shader_parameter("frame_index", float(frame))
			_last_frame = frame


func _animate(t: float) -> void:
	var turn := smoothstep(0.24, 2.22, t)
	var travel := smoothstep(0.0, CUT, t)
	var seal := smoothstep(0.23, 0.62, t)
	seat.basis = Basis(Vector3.UP, deg_to_rad(-64.0) * (1.0 - turn)) * home
	# 后机位独立于座椅，回转至椅背中线后直接切到 SeatEyeRef，避免穿过头枕。
	_rear.position = seat.position + Vector3(0.18 * (1.0 - travel), -0.105, 1.02 + 0.09 * travel)
	_rear.basis = Basis.looking_at(seat.position + Vector3(0.05 * (1.0 - travel), -0.14, 0.0) - _rear.position)
	if get_viewport().use_xr:
		eye.align_eye(_rear.global_transform if t < CUT else eye.global_transform)
	elif t >= CUT:
		if not camera.current:
			camera.make_current()
		var tilt := smoothstep(CUT + 0.12, 3.52, t) - smoothstep(4.25, END, t)
		camera.basis = camera_home * Basis(Vector3.RIGHT, deg_to_rad(-32.0 * tilt))
	_shell_mat.set_shader_parameter("seal", seal)
	_shell_mat.set_shader_parameter("latch", smoothstep(0.62, 0.93, t))
	_shell_mat.set_shader_parameter("reveal", smoothstep(4.3, END, t))
	light.light_color = Color("#ff401a").lerp(light_home, smoothstep(2.7, 4.7, t))
	light.light_energy = lerpf(0.38, light_energy, smoothstep(2.7, 4.7, t))
	for i in panels.size():
		panels[i].set_shader_parameter("power", smoothstep(2.78 + 0.12*i, 4.28 + 0.12*i, t))


func _finish() -> void:
	elapsed = END
	_animate(END)
	_shell.queue_free()
	_rear.queue_free()
	for layer in _layers:
		layer.show()
	_layers.clear()
	player.get_node("ArmRig").show()
	if _guide:
		_guide.show()
	for actor in [player, $EnemyMS, $WingLeft, $WingRight, $MissileLauncher]:
		actor.process_mode = PROCESS_MODE_INHERIT
	player.freeze = false
	player.reset_physics_interpolation()
