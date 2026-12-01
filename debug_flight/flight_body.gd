extends RigidBody3D
## Force-only 6DoF controller; no device input belongs in this script.
const FlightInput = preload("res://debug_flight/flight_input.gd")

@export var flight_input: FlightInput
@export var a_max: float = 60.0
@export var v_max: float = 90.0
@export var tau_spool: float = 0.15
@export var a_brake: float = 80.0
@export var v_soft: float = 8.0
@export_range(0.0, 0.99) var translation_deadzone: float = 0.1
@export var translation_exponent: float = 1.5
@export var boost_acceleration_multiplier: float = 2.0
@export var boost_speed_multiplier: float = 1.5
@export var alpha_max: float = 6.0
@export var alpha_max_brake: float = 14.0
@export var tau_rot: float = 0.2

var thrust_command := Vector3.ZERO
var applied_thrust_local := Vector3.ZERO
var applied_brake_local := Vector3.ZERO
var applied_angular_acceleration_local := Vector3.ZERO
var integration_count: int = 0


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	integration_count += 1
	if not is_instance_valid(flight_input):
		return
	flight_input.sample_input(state.step)
	var local_basis := state.transform.basis.orthonormalized()
	var velocity_local := local_basis.transposed() * state.linear_velocity
	var raw_input := flight_input.translation_local.limit_length()
	var magnitude := raw_input.length()
	var shaped := Vector3.ZERO
	if magnitude > translation_deadzone:
		var amount := (magnitude - translation_deadzone) / (1.0 - translation_deadzone)
		shaped = raw_input.normalized() * pow(amount, translation_exponent)
	# Exact first-order lag, independent of the physics tick length.
	thrust_command += (shaped - thrust_command) * (1.0 - exp(-state.step / tau_spool))
	var boost_amount := clampf(flight_input.boost, 0.0, 1.0)
	var acceleration_limit := a_max * lerpf(1.0, boost_acceleration_multiplier, boost_amount)
	var speed_limit := v_max * lerpf(1.0, boost_speed_multiplier, boost_amount)
	var parallel_speed := velocity_local.dot(thrust_command.normalized())
	var falloff := maxf(0.0, 1.0 - pow(parallel_speed / speed_limit, 2.0))
	applied_thrust_local = mass * acceleration_limit * thrust_command * falloff
	applied_brake_local = Vector3.ZERO
	if shaped == Vector3.ZERO:
		applied_brake_local = -mass * a_brake * velocity_local.normalized() * minf(1.0, velocity_local.length() / v_soft)
	state.apply_central_force(local_basis * (applied_thrust_local + applied_brake_local))

	var omega_local := local_basis.transposed() * state.angular_velocity
	var target := flight_input.target_angular_velocity
	var error_response := (target - omega_local) / tau_rot
	# Each released axis uses the stronger attitude braking limit.
	var limits := Vector3(
		alpha_max_brake if is_zero_approx(target.x) else alpha_max,
		alpha_max_brake if is_zero_approx(target.y) else alpha_max,
		alpha_max_brake if is_zero_approx(target.z) else alpha_max
	)
	applied_angular_acceleration_local = error_response.clamp(-limits, limits)
	# Godot exposes the world inverse inertia tensor; invert it to obtain I * alpha.
	var inertia_world := state.inverse_inertia_tensor.inverse()
	state.apply_torque(inertia_world * (local_basis * applied_angular_acceleration_local))
