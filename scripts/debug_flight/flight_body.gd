extends RigidBody3D
## Force-only 6DoF controller; device input belongs in FlightControlSystem.
const Tracker = preload("res://scripts/cockpit/target_tracker.gd")
const Combat = preload("res://scripts/weapons/combat.gd")
const FlightInput = preload("res://scripts/debug_flight/flight_input.gd")
@export var assault_stop_distance := 12.0
@export var assault_timeout := 3.0
@export_range(0.1, 10.0) var assault_alignment_deg := 1.0
var assault_active := false
var assault_advancing := false
var assault_point := Vector3.ZERO
var _assault_time := 0.0
var _assault_enemy: Node3D

@export var flight_input: FlightInput
@export var a_max: float = 60.0
@export var v_max: float = 90.0
@export var a_brake: float = 80.0
@export var v_soft: float = 8.0
## 推力指令上升时间常数（秒）：起步快，接近满油。
@export var tau_spool: float = 0.15
## 推力指令衰减时间常数（秒）：松油后推力慢慢收回，形成拖尾。
@export var tau_spool_release: float = 0.15
@export var k_burst: float = 6.0 ## 爆发推力系数
@export var tau_burst: float = 0.1 ## 爆发推力上升时间常数（秒）
@export var t_burst: float = 0.2 ## 爆发推力持续时间（秒）
@export var E_burst: float = 20.0 ## 爆发推力能量（J）
@export var t_dodge_cooldown: float = 0.5
@export_range(0.0, 0.99) var translation_deadzone: float = 0.1
@export var translation_exponent: float = 1.5
@export var alpha_max: float = 6.0
@export var alpha_max_brake: float = 14.0
@export var tau_rot: float = 0.2
@export var tau_brake: float = 0.1
@export var tau_roll_coast := 0.8
@export var alpha_roll_coast := 2.0
@export var k_level := 1.2
@export var omega_level_max := 1.2
@export var level_tolerance_deg := 1.0
@export var level_stop_rate := 0.02
@export var energy_capacity: float = 100.0
@export var cruise_energy_per_second: float = 10.0
## 调试开关：关闭后能量每步回满，闪避与巡航不受能量限制（扣能逻辑保留，便于对比）。
@export var energy_limit_enabled: bool = true

var energy: float = 0.0
var v_burst: float:
	get:
		return 2.0 * v_max
var thrust_command := Vector3.ZERO
var applied_thrust_local := Vector3.ZERO
var applied_brake_force := Vector3.ZERO
var applied_angular_acceleration_local := Vector3.ZERO
var integration_count: int = 0
var dodge_remaining: float = 0.0
var dodge_cooldown_remaining: float = 0.0
var cruise_strength: float = 0.0
var _dodge_direction := Vector3.ZERO
var _dodge_held: bool = false
var _burst_strength: float = 0.0


signal attack_started
signal damaged(amount: int)
var hp := Combat.MAX_HP
var _spawn: Transform3D
@onready var tracker := get_node_or_null("TargetTracker") as Tracker


func receive_hit(damage: int) -> void:
	if hp <= 0 or damage <= 0 or (flight_input != null and not flight_input.controls_enabled):
		return
	hp = maxi(0, hp - damage)
	damaged.emit(damage)
	if hp == 0:
		get_tree().create_timer(Combat.RESPAWN_DELAY, false, true).timeout.connect(_respawn)


func _respawn() -> void:
	global_transform = _spawn
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	thrust_command = Vector3.ZERO
	dodge_remaining = 0.0
	dodge_cooldown_remaining = 0.0
	_burst_strength = 0.0
	energy = energy_capacity
	hp = Combat.MAX_HP
	if flight_input != null:
		flight_input.cancel_cruise()
	var shield := get_node_or_null("ShieldCollider")
	if shield != null:
		shield.durability = shield.MAX_DURABILITY
	reset_physics_interpolation()


func _update_assault(delta: float, pose: Transform3D) -> void:
	if not assault_active and flight_input.assault_requested and tracker != null and tracker.in_melee and tracker.state == Tracker.State.LOCKED:
		var enemy := tracker.subject
		if is_instance_valid(enemy) and enemy.is_visible_in_tree() and enemy.can_lock() and pose.origin.distance_to(enemy.global_position) <= tracker.melee_range:
			_assault_enemy = enemy
			assault_point = enemy.global_position
			_assault_time = 0.0
			assault_active = true
			assault_advancing = false
			flight_input.cancel_cruise()
			thrust_command = Vector3.ZERO
	if not assault_active:
		return
	_assault_time += delta
	var offset := pose.affine_inverse() * assault_point
	if hp <= 0 or not flight_input.controls_enabled or flight_input.saber_stance < 0.5 or _assault_time >= assault_timeout 			or not is_instance_valid(_assault_enemy) or not _assault_enemy.is_visible_in_tree() 			or pose.origin.distance_to(_assault_enemy.global_position) <= assault_stop_distance or offset.length() <= assault_stop_distance:
		assault_active = false
		assault_advancing = false
		return
	assault_advancing = assault_advancing or offset.angle_to(Vector3.FORWARD) <= deg_to_rad(assault_alignment_deg)
	var rate := flight_input.omega_max
	var tau := flight_input.resolve_aim_settings().tau_pull
	flight_input.target_angular_velocity.y = 0.0 if assault_advancing else clampf(atan2(-offset.x, -offset.z) / tau, -rate, rate)
	flight_input.target_angular_velocity.x = 0.0 if assault_advancing else clampf(asin(offset.normalized().y) / tau, -rate, rate)
	flight_input.translation_local = Vector3.FORWARD if assault_advancing else Vector3.ZERO
	flight_input.translation_raw_local = flight_input.translation_local
	flight_input.dodge = Vector2.ZERO
	flight_input.dodge_up = false


func _ready() -> void:
	_spawn = global_transform
	gravity_scale = 0.0
	can_sleep = false
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	energy = maxf(energy_capacity, 0.0)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	integration_count += 1
	if not is_instance_valid(flight_input):
		return
	flight_input.sample_input(state.step)
	_update_assault(state.step, state.transform)
	if hp <= 0:
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		return
	if not assault_active and tracker != null and not tracker.in_melee and (tracker.switching or tracker.state == Tracker.State.LOCKED):
		var stick: Vector2 = flight_input.actions.get(&"pitch_yaw", Vector2.ZERO)
		flight_input.target_angular_velocity.y = 0.0 if tracker.switching or flight_input.xr_active else -stick.limit_length().x * flight_input.omega_max
		flight_input.target_angular_velocity.x = 0.0 if tracker.switching else stick.limit_length().y * flight_input.omega_max
	if not energy_limit_enabled:
		energy = maxf(energy_capacity, 0.0)
	var local_basis := state.transform.basis.orthonormalized()
	var velocity_local := local_basis.transposed() * state.linear_velocity
	_update_dodge(state.step)
	cruise_strength = clampf(flight_input.boost, 0.0, 1.0) if energy > 0.0 else 0.0
	energy = maxf(0.0, energy - cruise_strength * maxf(cruise_energy_per_second, 0.0) * state.step)
	if energy <= 0.0:
		cruise_strength = 0.0
		flight_input.cancel_cruise()
	var dodging := dodge_remaining > 0.0 and not assault_active
	if dodging:
		_burst_strength += (1.0 - _burst_strength) * (1.0 - exp(-state.step / maxf(tau_burst, 0.0001)))
		thrust_command = _dodge_direction * _burst_strength
		var acceleration := maxf(k_burst * a_max, 0.0) * _burst_strength
		# Limit the force for this step rather than clamping velocity after integration.
		var available_acceleration := maxf(0.0, v_burst - velocity_local.dot(_dodge_direction)) / state.step
		applied_thrust_local = mass * _dodge_direction * minf(acceleration, available_acceleration)
	elif assault_active:
		var acceleration := clampf((2.0 * v_max + velocity_local.z) / state.step, 0.0, a_max)
		applied_thrust_local = Vector3.FORWARD * mass * acceleration if assault_advancing else Vector3.ZERO
	else:
		var shaped := _shape_translation(flight_input.translation_local)
		# Asymmetric spool: throttle rises quickly and bleeds off slowly.
		var tau := tau_spool if shaped.length() > thrust_command.length() else tau_spool_release
		thrust_command += (shaped - thrust_command) * (1.0 - exp(-state.step / maxf(tau, 0.0001)))
		# Cruise changes only the speed ceiling; its intensity controls energy use.
		var speed_limit := maxf(v_max, 0.0001) * (2.0 if cruise_strength > 0.0 else 1.0)
		var parallel_speed := velocity_local.dot(thrust_command.normalized())
		var falloff := 1.0 - pow(clampf(parallel_speed / speed_limit, 0.0, 1.0), 2.0)
		applied_thrust_local = mass * a_max * thrust_command * falloff
	state.apply_central_force(local_basis * applied_thrust_local)
	var free_velocity := velocity_local
	# Compare at Vector3 precision so an input exactly on the deadzone stays idle.
	var input_deadzone := Vector3.ONE * translation_deadzone
	# Input presence is measured before normalization and thrust shaping.
	for axis in 3:
		if absf(flight_input.translation_raw_local[axis]) > input_deadzone[axis] or (dodging and not is_zero_approx(_dodge_direction[axis])):
			free_velocity[axis] = 0.0
	# Snap idle axes to rest below 1 m/s instead of waiting on the exponential tail.
	if not dodging and free_velocity.length() < 1.0:
		state.linear_velocity = local_basis * (velocity_local - free_velocity)
		free_velocity = Vector3.ZERO
	var brake_speed := free_velocity.length()
	# Saturating brake: near-constant deceleration fades in smoothly, so the slowdown stays gentle.
	applied_brake_force = local_basis * (-mass * maxf(a_brake, 0.0) * free_velocity.normalized() * (1.0 - exp(-brake_speed / maxf(v_soft, 0.0001))))
	state.apply_central_force(applied_brake_force)

	var omega_local := local_basis.transposed() * state.angular_velocity
	var target := flight_input.target_angular_velocity
	if flight_input.leveling:
		var up := local_basis.transposed() * Vector3.UP
		var roll := atan2(up.x, up.y)
		if absf(roll) < deg_to_rad(level_tolerance_deg) and absf(omega_local.z) < level_stop_rate:
			flight_input.leveling = false
			target.z = 0.0
		else:
			target.z = clampf(-k_level * roll, -omega_level_max, omega_level_max)
	elif not flight_input.attitude_clutch:
		target.z = 0.0
	for axis in 3:
		var braking := is_zero_approx(target[axis]) or absf(target[axis]) < absf(omega_local[axis])
		var limit := alpha_max_brake if braking else alpha_max
		var response := tau_brake if braking else tau_rot
		if axis == 2 and not flight_input.attitude_clutch and not flight_input.leveling:
			limit = alpha_roll_coast
			response = tau_roll_coast
		if assault_active and axis != 2:
			limit = alpha_max
		applied_angular_acceleration_local[axis] = clampf((target[axis] - omega_local[axis]) / maxf(response, 0.0001), -limit, limit)
	# Diagonal approximation of inertia in body axes, independent of world attitude.
	var inertia_local := local_basis.transposed() * state.inverse_inertia_tensor.inverse() * local_basis
	var inertia_diagonal := Vector3(inertia_local.x.x, inertia_local.y.y, inertia_local.z.z)
	state.apply_torque(local_basis * (inertia_diagonal * applied_angular_acceleration_local))


func _shape_translation(raw: Vector3) -> Vector3:
	var shaped := raw.limit_length()
	for axis in 3:
		var amount := maxf(0.0, (absf(shaped[axis]) - translation_deadzone) / (1.0 - translation_deadzone))
		shaped[axis] = signf(shaped[axis]) * pow(amount, translation_exponent)
	return shaped


func _update_dodge(delta: float) -> void:
	if dodge_remaining > 0.0:
		dodge_remaining = maxf(0.0, dodge_remaining - delta)
		if dodge_remaining <= 0.000001:
			dodge_remaining = 0.0
			dodge_cooldown_remaining = maxf(0.0, t_dodge_cooldown)
			# Burst thrust ends immediately, without a normal-spool tail.
			thrust_command = Vector3.ZERO
			_burst_strength = 0.0
	else:
		dodge_cooldown_remaining = maxf(0.0, dodge_cooldown_remaining - delta)
	var requested := flight_input.dodge_up or not flight_input.dodge.is_zero_approx()
	var cost := maxf(E_burst, 0.0)
	if requested and not _dodge_held and dodge_remaining <= 0.0 and dodge_cooldown_remaining <= 0.000001 and energy >= cost and t_burst > 0.0:
		_dodge_direction = Vector3.UP if flight_input.dodge_up else Vector3(flight_input.dodge.x, 0.0, -flight_input.dodge.y).normalized()
		dodge_remaining = t_burst
		_burst_strength = 0.0
		energy = maxf(0.0, energy - cost)
	_dodge_held = requested
