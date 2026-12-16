extends "res://cockpit/heat_source.gd"

const Difficulty = preload("res://config/enemy_difficulty.gd")
const Combat = preload("res://weapons/combat.gd")
const Bolt = preload("res://weapons/beam/beam_bolt.gd")
const FlightBody = preload("res://debug_flight/flight_body.gd")
const Part = preload("res://cockpit/enemy_part.gd")
const TorsoCut = preload("res://weapons/saber/torso_cut.gd")
const SeverFx = preload("res://weapons/saber/sever_fx.gd")
const WEAPONS := [&"Rifle", &"Blade", &"SaberGrip"]
var parts: Dictionary[StringName, Part] = {}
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
			if part.name not in WEAPONS:
				var hitbox := Part.new()
				hitbox.bind(self, skeleton, part)
				parts[part.name] = hitbox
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
	collision_layer = LAYER if is_visible_in_tree() and hp > 0 else 0
	for part in parts.values():
		part.sync(collision_layer != 0)
	if collision_layer == 0:
		_bolt._deactivate()
		_enter(State.IDLE)


func receive_hit(damage: int, part: Part = null, weight := 1.0, point := Vector3.ZERO, normal := Vector3.ZERO) -> bool:
	if model == null or hp <= 0 or not is_visible_in_tree() or damage <= 0:
		return false
	if part != null and (part.unit != self or part.detached):
		return false
	var separated := false
	if part != null and part.weight > 0.2:
		separated = _separate(part, point, normal)
	hp = maxi(0, hp - roundi(damage * weight))
	if hp == 0:
		_respawn_left = Combat.RESPAWN_DELAY
		hide()
	return separated


func _separate(part: Part, point: Vector3, normal: Vector3) -> bool:
	var joint := part.attachment.global_position
	if part.skin_mesh.name == &"Torso":
		if normal.is_zero_approx():
			return false
		var plane := Plane(skeleton.global_basis.transposed() * normal.normalized(), skeleton.to_local(point))
		var halves := TorsoCut.split(Part.bake(part.skin_mesh, skeleton), plane)
		if halves.is_empty():
			return false
		for half in halves:
			var debris := _fragment(point, part.velocity.slide(normal.normalized()))
			_add_mesh(debris, half)
			_add_shape(debris, half.create_convex_shape(true, true), skeleton.global_transform)
		part.detached = true
		part.sync(false)
		joint = point
	else:
		var axis := part.shape.to_global(part.skin_mesh.get_aabb().get_center()) - joint
		normal = axis.normalized() if not axis.is_zero_approx() else Vector3.UP
		var debris := _fragment(joint, part.velocity.slide(normal))
		for segment: Part in parts.values():
			if segment.detached or not _in_branch(segment.attachment.bone_idx, part.attachment.bone_idx):
				continue
			_add_mesh(debris, Part.bake(segment.skin_mesh, skeleton))
			_add_shape(debris, segment.shape.shape, segment.shape.global_transform)
			segment.detached = true
			segment.sync(false)
			if segment.skin_mesh.name == &"Hand_R":
				for weapon in WEAPONS:
					var held := skeleton.get_node(NodePath(weapon)) as MeshInstance3D
					if held.visible:
						_add_mesh(debris, Part.bake(held, skeleton))
						held.hide()
	SeverFx.new().start(part.attachment, joint, normal)
	return true


func _in_branch(bone: int, ancestor: int) -> bool:
	while bone >= 0:
		if bone == ancestor:
			return true
		bone = skeleton.get_bone_parent(bone)
	return false


func _fragment(joint: Vector3, velocity: Vector3) -> RigidBody3D:
	var debris := RigidBody3D.new()
	debris.gravity_scale = 0.0
	debris.collision_layer = 0
	debris.collision_mask = 1
	debris.linear_velocity = velocity
	debris.angular_velocity = Vector3(randf_range(-0.7, 0.7), randf_range(-0.7, 0.7), randf_range(-0.7, 0.7))
	get_parent().add_child(debris)
	debris.global_position = joint
	debris.reset_physics_interpolation()
	var tween := debris.create_tween()
	tween.tween_interval(4.0)
	tween.tween_method(func(value: float):
		for node in debris.get_children():
			if node is MeshInstance3D:
				node.transparency = value
	, 0.0, 1.0, 0.5)
	tween.tween_callback(debris.queue_free)
	return debris


func _add_mesh(debris: RigidBody3D, mesh: ArrayMesh) -> void:
	var visual := MeshInstance3D.new()
	visual.layers = 2
	visual.mesh = mesh
	debris.add_child(visual)
	visual.global_transform = skeleton.global_transform


func _add_shape(debris: RigidBody3D, shape: Shape3D, pose: Transform3D) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	debris.add_child(collider)
	collider.global_transform = pose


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
			for part in parts.values():
				part.detached = false
			_enter(State.IDLE)
			reset_physics_interpolation()
			show()
		return
	for part in parts.values():
		part.sample(delta)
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
	var armed := not parts[&"Hand_R"].detached
	skeleton.get_node("Rifle").visible = armed and not saber
	skeleton.get_node("Blade").visible = armed and saber
	skeleton.get_node("SaberGrip").visible = armed and saber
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
	if not _valid_target() or parts[&"Hand_R"].detached:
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
