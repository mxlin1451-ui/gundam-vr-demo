extends "res://cockpit/heat_source.gd"

const Difficulty = preload("res://config/enemy_difficulty.gd")
const Combat = preload("res://weapons/combat.gd")
const Bolt = preload("res://weapons/beam/beam_bolt.gd")
const FlightBody = preload("res://debug_flight/flight_body.gd")
enum State { IDLE, APPROACH, RIFLE, SABER, RECOVER }

@export var target: Node3D
@export var difficulty: Difficulty = preload("res://config/enemy_normal.tres")
var state := State.IDLE
var hp := Combat.MAX_HP
var _spawn: Transform3D
var _respawn_left := 0.0
var _hand: int
var _muzzle: Vector3
var _blade_tip: Vector3
var _sparks: GPUParticles3D
var _bolt: Bolt
@onready var model := get_node_or_null("Model") as Node3D
@onready var animation := get_node_or_null("Model/AnimationPlayer") as AnimationPlayer
@onready var skeleton := get_node_or_null("Model/DomRig/Skeleton3D") as Skeleton3D


func _ready() -> void:
	super()
	# Static HUD fixtures share the heat-source type, with no combat model.
	if model == null:
		set_physics_process(false)
		return
	_spawn = transform
	for part in skeleton.get_children():
		if part is MeshInstance3D:
			part.layers = 2
	_hand = skeleton.find_bone("Hand.R")
	# Convert the imported mesh's rest-space end point to the animated hand frame.
	var rifle := skeleton.get_node("Rifle") as MeshInstance3D
	var end := rifle.get_aabb().get_center()
	end.x = rifle.get_aabb().position.x
	end.y = 13.1225
	end.z = 0.1132
	var to_hand := skeleton.get_bone_global_rest(_hand).affine_inverse()
	_muzzle = to_hand * end
	var blade := skeleton.get_node("Blade") as MeshInstance3D
	var tip := blade.get_aabb().get_center()
	tip.x = blade.get_aabb().position.x
	_blade_tip = to_hand * tip
	_sparks = Combat.weapon_burst(Combat.ENEMY_FX)
	add_child(_sparks)
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.albedo_color = Combat.ENEMY_FX
	light.emission_enabled = true
	light.emission = Combat.ENEMY_FX
	light.emission_energy_multiplier = 1.2
	blade.material_override = light
	_bolt = Bolt.new()
	_bolt.hostile = true
	_bolt.tint = Combat.ENEMY_FX
	add_child(_bolt)
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for clip in [&"IDLE", &"APPROACH"]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	visibility_changed.connect(_sync_combat)
	_sync_combat()
	_enter(State.IDLE)


func _sync_combat() -> void:
	collision_layer = LAYER | Combat.ENEMY_LAYER if is_visible_in_tree() and hp > 0 else 0
	if collision_layer == 0:
		_bolt._deactivate()
		_enter(State.IDLE)


func receive_hit(damage: int) -> void:
	if model == null or hp <= 0 or not is_visible_in_tree() or damage <= 0:
		return
	hp = maxi(0, hp - damage)
	if hp == 0:
		_respawn_left = Combat.RESPAWN_DELAY
		hide()


func _valid_target() -> bool:
	if not is_visible_in_tree() or not is_instance_valid(target) or not target.is_visible_in_tree():
		return false
	if target is FlightBody and (target.hp <= 0 or not target.flight_input.controls_enabled):
		return false
	return global_position.distance_to(target.global_position) <= difficulty.sense_range


func _physics_process(delta: float) -> void:
	if hp == 0:
		_respawn_left -= delta
		if _respawn_left <= 0.0:
			transform = _spawn
			hp = Combat.MAX_HP
			reset_physics_interpolation()
			show()
		return
	if not _valid_target():
		if state != State.IDLE:
			_enter(State.IDLE)
		animation.advance(delta)
		return
	var offset := target.global_position - global_position
	if not offset.is_zero_approx():
		look_at(target.global_position, Vector3.RIGHT if absf(offset.normalized().y) > 0.99 else Vector3.UP)
	if state != State.RECOVER:
		var distance := offset.length()
		var next := State.APPROACH
		if distance <= difficulty.rifle_range:
			next = State.SABER if distance <= Combat.MELEE_RANGE else State.RIFLE
		if next != state:
			_enter(next)
		if state == State.APPROACH:
			global_position = global_position.move_toward(target.global_position, difficulty.speed * delta)
	# Only the current, uninterrupted clip may settle an attack.
	animation.advance(delta)
	if not animation.is_playing():
		if state == State.RIFLE or state == State.SABER:
			_strike()
		elif state == State.RECOVER:
			_enter(State.IDLE)


func _enter(next: State) -> void:
	var saber := next == State.SABER or (next == State.RECOVER and state == State.SABER)
	state = next
	skeleton.get_node("Rifle").visible = not saber
	skeleton.get_node("Blade").visible = saber
	skeleton.get_node("SaberGrip").visible = saber
	var clip: StringName
	var duration := 0.0
	match state:
		State.IDLE: clip = &"IDLE"
		State.APPROACH: clip = &"APPROACH"
		State.RIFLE:
			clip = &"RIFLE"
			duration = difficulty.windup
		State.SABER:
			clip = &"SABER"
			duration = difficulty.windup + 0.12
		State.RECOVER:
			clip = &"RECOVER_Saber" if saber else &"RECOVER_Rifle"
			duration = difficulty.recovery
	var speed := animation.get_animation(clip).length / duration if duration > 0.0 else 1.0
	animation.play(clip, 0.0 if state == State.RECOVER else 0.10, speed)
	animation.advance(0.0)


func _strike() -> void:
	if not _valid_target():
		_enter(State.IDLE)
		return
	var offset := target.global_position - global_position
	if state == State.RIFLE and offset.length() <= difficulty.rifle_range:
		var origin := skeleton.global_transform * (skeleton.get_bone_global_pose(_hand) * _muzzle)
		_bolt.fire(origin, target.global_position - origin, [get_rid()])
	elif state == State.SABER and offset.length() <= Combat.MELEE_RANGE:
		_sparks.global_position = skeleton.global_transform * (skeleton.get_bone_global_pose(_hand) * _blade_tip)
		_sparks.restart()
		var query := PhysicsRayQueryParameters3D.create(global_position, target.global_position, 1 | Combat.SHIELD_LAYER)
		query.collide_with_areas = true
		query.hit_from_inside = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit.collider.has_method("receive_hit"):
			hit.collider.receive_hit(Combat.DAMAGE[Combat.Mode.SABER])
	_enter(State.RECOVER)


func can_lock() -> bool:
	return true
