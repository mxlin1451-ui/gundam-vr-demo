extends SceneTree
## Numerical controller fixtures only; no Pose injection is exposed to gameplay.

class NumericalInput:
	extends "res://debug_flight/flight_input.gd"
	var scenario: String
	var time: float = 0.0

	func sample_input(delta: float) -> void:
		_reset_commands()
		attitude_clutch = false
		match scenario:
			"coast", "sas_full":
				actions[&"move_horizontal"] = Vector2(0, 1) if time < 8.0 - 0.00001 else Vector2.ZERO
			"early_release":
				actions[&"move_horizontal"] = Vector2(0, 1) if time < 1.0 - 0.00001 else Vector2.ZERO
			"mixed", "mixed_rotated", "mixed_soft", "mixed_overspeed":
				actions[&"move_horizontal"] = Vector2(0, 1)
			"raw_axes":
				actions[&"move_horizontal"] = Vector2(0.11, 0.11)
				actions[&"heave"] = 1.0
			"deadzone":
				actions[&"move_horizontal"] = Vector2(0.1, -0.1)
				actions[&"heave"] = 0.1
			"reverse":
				actions[&"move_horizontal"] = Vector2(0, -1)
			"cruise", "cruise_sas", "empty":
				actions[&"move_horizontal"] = Vector2(0, 1)
				actions[&"thruster_boost"] = 1.0
			"turn":
				if time < 1.5 - 0.00001:
					actions[&"pitch_yaw"] = Vector2(-1, 0)
			"decelerate":
				attitude_clutch = false
				actions[&"pitch_yaw"] = Vector2(-0.5, 0)
		if scenario.begins_with("dodge"):
			var tick := roundi(time / delta)
			var pressed := tick == (1 if scenario == "dodge_tap" else 0)
			if scenario == "dodge_cooldown":
				pressed = tick in [0, 10, 12, 22, 24, 58, 60, 82] or tick >= 84
			if pressed:
				actions[&"move_horizontal"] = Vector2.LEFT if scenario == "dodge_left" else (Vector2(0, -1) if scenario == "dodge_back" else Vector2.RIGHT)
			if scenario == "dodge_direction" and tick > 0 and tick < 24:
				actions[&"move_horizontal"] = Vector2.LEFT
		_resolve_actions(delta)
		time += delta

class MeasuredBody:
	extends "res://debug_flight/flight_body.gd"
	var samples: Array[Dictionary] = []
	var elapsed: float = 0.0
	var initial_velocity := Vector3.ZERO
	var angular_start: bool = false

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		if integration_count == 0:
			state.apply_central_impulse(state.transform.basis * initial_velocity * mass)
		if angular_start and integration_count == 0:
			state.apply_torque_impulse(state.inverse_inertia_tensor.inverse() * Vector3(0, 2.2, 0))
		super._integrate_forces(state)
		samples.append({"t": elapsed, "speed": state.linear_velocity.length(),
			"velocity_local": state.transform.basis.transposed() * state.linear_velocity,
			"thrust_local": applied_thrust_local / mass,
			"brake_local": state.transform.basis.transposed() * applied_brake_force / mass,
			"omega": state.angular_velocity.length(), "force": applied_thrust_local.length() / mass,
			"c": thrust_command.length(), "dodge": dodge_remaining, "cooldown": dodge_cooldown_remaining,
			"cruise": cruise_strength, "energy": energy, "brake": applied_brake_force.length() / mass})
		elapsed += state.step

var failures: int = 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

## SAS brake law: saturating a_brake * (1 - exp(-speed / v_soft)) opposing the free-axis velocity.
func expected_brake(body: MeasuredBody, free: Vector3, brake_speed: float) -> Vector3:
	if free.is_zero_approx():
		return Vector3.ZERO
	return -free.normalized() * body.a_brake * (1.0 - exp(-maxf(brake_speed, 0.0) / body.v_soft))

func at(body: MeasuredBody, seconds: float) -> Dictionary:
	return body.samples[roundi(seconds * 120.0)]

func make_body(scenario: String) -> MeasuredBody:
	var body := MeasuredBody.new()
	body.mass = 1000.0
	body.collision_layer = 0
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2, 2, 4)
	collision.shape = shape
	body.add_child(collision)
	var commands := NumericalInput.new()
	commands.scenario = scenario
	body.add_child(commands)
	body.flight_input = commands
	body.initial_velocity.z = -150.0 if scenario in ["reverse", "overspeed"] else (-90.0 if scenario == "sas_stop" else 0.0)
	body.sas_enabled = scenario in ["sas_stop", "sas_full", "cruise_sas", "mixed", "mixed_rotated", "mixed_soft", "raw_axes", "deadzone"]
	if scenario in ["mixed", "mixed_rotated", "mixed_overspeed", "raw_axes", "deadzone"]:
		body.initial_velocity = Vector3(30, 40, -90)
	if scenario == "mixed_soft":
		body.initial_velocity = Vector3(3, 4, -80)
	if scenario == "mixed_rotated":
		body.basis = Basis.from_euler(Vector3(0.3, 0.7, -0.4))
	if scenario in ["coast", "early_release", "sas_full", "mixed", "mixed_rotated", "mixed_soft", "mixed_overspeed"]:
		# Isolate the normal speed ceiling from automatic forward-hold cruise.
		body.energy_capacity = 0.0
	body.angular_start = scenario in ["brake", "decelerate"]
	if scenario == "empty":
		body.energy_capacity = 0.5
	if scenario.begins_with("dodge"):
		body.sas_enabled = scenario in ["dodge_sas", "dodge_sas_fast", "dodge_rotated", "dodge_cap_sas"]
		if scenario in ["dodge_sas_fast", "dodge_coast_fast"]:
			body.initial_velocity.x = 100.0
		if scenario in ["dodge_cap", "dodge_cap_sas"]:
			body.initial_velocity.x = 175.0
		if scenario == "dodge_at_cap":
			body.initial_velocity.x = 180.0
		if scenario == "dodge_above_cap":
			body.initial_velocity.x = 185.0
		if scenario == "dodge_scaled_cap":
			body.v_max = 40.0
			body.initial_velocity.x = 75.0
		if scenario == "dodge_rotated":
			body.basis = Basis.from_euler(Vector3(0.3, 0.7, -0.4))
		if scenario == "dodge_insufficient":
			body.energy_capacity = body.E_burst - 0.01
		if scenario == "dodge_exact_energy":
			body.energy_capacity = body.E_burst
		# 采样从第二次按下开始，保留原来的爆冲时间基准。
		var direction := Vector2.LEFT if scenario == "dodge_left" else (Vector2.UP if scenario == "dodge_back" else Vector2.RIGHT)
		commands.actions = {&"move_horizontal": direction}
		commands._resolve_actions(0.01)
		commands.actions.clear()
		commands._resolve_actions(0.01)
	root.add_child(body)
	return body

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	_run.call_deferred()

func _run() -> void:
	var sas_full := make_body("sas_full")
	var mixed := make_body("mixed")
	var mixed_rotated := make_body("mixed_rotated")
	var mixed_soft := make_body("mixed_soft")
	var mixed_overspeed := make_body("mixed_overspeed")
	var raw_axes := make_body("raw_axes")
	var deadzone := make_body("deadzone")
	var coast := make_body("coast")
	var early := make_body("early_release")
	var reverse := make_body("reverse")
	var cruise := make_body("cruise")
	var empty := make_body("empty")
	var sas_stop := make_body("sas_stop")
	var overspeed := make_body("overspeed")
	var cruise_sas := make_body("cruise_sas")
	var dodges := {}
	for scenario in ["dodge", "dodge_sas", "dodge_sas_fast", "dodge_coast_fast", "dodge_rotated", "dodge_cap", "dodge_cap_sas", "dodge_at_cap", "dodge_above_cap", "dodge_scaled_cap", "dodge_insufficient", "dodge_exact_energy", "dodge_cooldown", "dodge_left", "dodge_back", "dodge_direction", "dodge_tap"]:
		dodges[scenario] = make_body(scenario)
	var turn := make_body("turn")
	var brake := make_body("brake")
	var decelerate := make_body("decelerate")
	while coast.elapsed < 16.1:
		await process_frame
	var speeds := []
	for seconds in [0.1, 0.5, 1.0, 3.0, 8.0, 10.0, 12.0]:
		speeds.append([seconds, at(coast, seconds).speed])
	print("COAST time_s/speed_mps=", speeds)
	check(at(coast, 0.1).speed < 6.0, "spool starts below constant acceleration")
	check(at(coast, 1.0).speed > 40.0 and at(coast, 8.0).speed < 90.01 and at(coast, 8.0).speed > 89.0, "nonlinear convergence to vmax")
	check(absf(at(coast, 12.0).speed - at(coast, 10.0).speed) < 0.001, "zero damping after spool tail")
	check(at(coast, 10.0).speed >= at(coast, 8.0).speed, "release never auto brakes")
	print("EARLY_RELEASE t=1 speed=", at(early, 1.0).speed, " t=3 speed=", at(early, 3.0).speed, " t=12 speed=", at(early, 12.0).speed)
	check(at(early, 3.0).speed > at(early, 1.0).speed and absf(at(early, 12.0).speed - at(early, 8.0).speed) < 0.01, "coast at submax speed after residual thrust tail")
	print("REVERSE t=0.5 speed=", at(reverse, 0.5).speed, " acceleration=", at(reverse, 0.5).force, " command=", at(reverse, 0.5).c)
	check(at(reverse, 0.5).speed > 90.0 and absf(at(reverse, 0.5).force / at(reverse, 0.5).c - 60.0) < 0.001, "reverse thrust full above vmax")
	print("CRUISE t=8 speed=", at(cruise, 8.0).speed, " start acceleration=", at(cruise, 0.0).force, " normal=", at(coast, 0.0).force, " empty t=0.1=", at(empty, 0.1))
	check(at(cruise, 8.0).speed > 177.0 and at(cruise, 8.0).speed < 180.01 and at(cruise, 8.0).brake == 0.0, "held forward cruise approaches twice vmax without overspeed braking")
	print("CRUISE_SAS t=8 speed=", at(cruise_sas, 8.0).speed)
	check(absf(at(cruise_sas, 8.0).speed - at(cruise, 8.0).speed) < 0.001 and at(cruise_sas, 8.0).brake == 0.0, "SAS leaves held forward cruise unaffected")
	print("SAS_FULL t=8 speed=", at(sas_full, 8.0).speed, " t=10 speed=", at(sas_full, 10.0).speed, " t=12 speed=", at(sas_full, 12.0).speed)
	check(at(sas_full, 8.0).speed > 89.0 and at(sas_full, 8.0).speed < 90.01, "SAS permits full stick to reach normal vmax")
	var release_stop_time := -1.0
	for sample in sas_full.samples:
		if sample.t < 8.0 - 0.00001:
			check(sample.brake == 0.0, "SAS never brakes the driven axis")
		elif sample.speed < 0.01:
			release_stop_time = sample.t - 8.0
			break
	print("SAS_RELEASE tolerance=0.01 time_after_release=", release_stop_time)
	check(release_stop_time > 0.0 and release_stop_time < 6.0 and at(sas_full, 16.0).speed < 0.0001, "released axis stops despite residual spool thrust")
	var mixed_stop_time := -1.0
	for sample in mixed.samples:
		if Vector2(sample.velocity_local.x, sample.velocity_local.y).length() < 0.01:
			mixed_stop_time = sample.t
			break
	print("MIXED free_axes_stop_time=", mixed_stop_time, " t=3 local_velocity=", at(mixed, 3.0).velocity_local, " rotated=", at(mixed_rotated, 3.0).velocity_local)
	check(mixed_stop_time > 0.0 and mixed_stop_time < 4.5, "SAS stops idle sway and heave while surge remains held")
	for body in [mixed, mixed_rotated]:
		for sample in body.samples:
			check(absf(sample.brake_local.z) < 0.0001, "no braking along held local surge at any attitude")
		check(absf(at(body, 6.0).velocity_local.z + 90.0) < 0.001 and Vector2(at(body, 6.0).velocity_local.x, at(body, 6.0).velocity_local.y).length() < 0.05, "idle axes stop without reducing held surge")
	var mixed_free := Vector3(mixed.initial_velocity.x, mixed.initial_velocity.y, 0.0)
	check(at(mixed, 0.0).brake_local.is_equal_approx(expected_brake(mixed, mixed_free, mixed_free.length())), "free axes share one normalized brake vector")
	var soft_free := Vector3(mixed_soft.initial_velocity.x, mixed_soft.initial_velocity.y, 0.0)
	check(at(mixed_soft, 0.0).brake_local.is_equal_approx(expected_brake(mixed_soft, soft_free, soft_free.length())), "SAS soft braking uses free-axis speed, not total speed")
	var over_free := Vector3(mixed_overspeed.initial_velocity.x, mixed_overspeed.initial_velocity.y, 0.0)
	check(at(mixed_overspeed, 0.0).brake_local.is_equal_approx(expected_brake(mixed_overspeed, over_free, mixed_overspeed.initial_velocity.length() - mixed_overspeed.v_max)), "SAS-off overspeed uses total speed but brakes only idle axes")
	print("MIXED_OVERSPEED t=3=", at(mixed_overspeed, 3.0).velocity_local, " t=12=", at(mixed_overspeed, 12.0).velocity_local, " speed=", at(mixed_overspeed, 12.0).speed)
	check(absf(at(mixed_overspeed, 16.0).velocity_local.z + 90.0) < 0.001 and absf(at(mixed_overspeed, 16.0).speed - 90.0) < 0.05, "mixed overspeed approaches vmax without touching driven axis")
	check(at(raw_axes, 0.0).brake == 0.0 and at(raw_axes, 3.0).brake == 0.0, "raw 0.11 inputs remain active despite normalization and power curve")
	check(absf(at(deadzone, 0.0).brake - deadzone.a_brake * (1.0 - exp(-deadzone.initial_velocity.length() / deadzone.v_soft))) < 0.01 and at(deadzone, 15.0).speed < 0.00001, "input exactly at deadzone does not suppress SAS")
	var stop_time := -1.0
	var cap_time := -1.0
	for sample in sas_stop.samples:
		if sample.speed < 0.01:
			stop_time = sample.t
			break
	for sample in overspeed.samples:
		if absf(sample.speed - overspeed.v_max) < 0.01:
			cap_time = sample.t
			break
	print("SAS_STOP from=90 tolerance=0.01 time=", stop_time, " t=3 speed=", at(sas_stop, 3.0).speed, " t=12 speed=", at(sas_stop, 12.0).speed)
	print("OVERSPEED from=150 target=90 tolerance=0.01 time=", cap_time, " t=3 speed=", at(overspeed, 3.0).speed, " t=12 speed=", at(overspeed, 12.0).speed, " brake=", at(overspeed, 12.0).brake)
	check(stop_time > 0.0 and stop_time < 6.0 and at(sas_stop, 15.0).speed < 0.00001, "SAS asymptotically stops within numerical tolerance")
	check(cap_time > 0.0 and cap_time < 5.0, "disabled SAS brakes overspeed back to vmax")
	check(absf(at(overspeed, 12.0).speed - 90.0) < 0.001 and at(overspeed, 15.0).speed >= 89.99, "overspeed braking does not slow below vmax")
	check(at(overspeed, 12.0).brake < 0.001 and at(early, 12.0).brake == 0.0, "braking vanishes at vmax and below with SAS off")
	check(is_equal_approx(at(cruise, 0.0).force, at(coast, 0.0).force), "cruise does not change amax")
	check(at(empty, 0.1).energy == 0.0 and at(empty, 0.1).cruise == 0.0, "empty energy exits cruise")
	_check_dodges(dodges)
	var steady_time := -1.0
	for sample in turn.samples:
		if sample.omega >= 2.2 * 0.95:
			steady_time = sample.t
			break
	print("TURN t=0.6 omega=", at(turn, 0.6).omega, " 95% time=", steady_time, " release+0.5 omega=", at(turn, 2.0).omega, " release+0.6 omega=", at(turn, 2.1).omega, " release+0.625 omega=", at(turn, 2.125).omega)
	check(steady_time > 0.6 and steady_time <= 0.7, "acceleration-limited 95% settling")
	check(at(turn, 2.0).omega < 0.1, "right stick release brakes within half a second")
	print("BRAKE initial omega=", at(brake, 0.0).omega, " t=0.5 omega=", at(brake, 0.5).omega)
	check(is_equal_approx(at(brake, 0.0).omega, 2.2), "braking fixture starts at 2.2 rad/s")
	check(at(brake, 0.5).omega < 0.1, "tau_brake stops 2.2 rad/s within half a second")
	print("DECELERATE target=1.1 t=0.5 omega=", at(decelerate, 0.5).omega)
	check(absf(at(decelerate, 0.5).omega - 1.1) < 0.01, "right stick deceleration uses tau_brake without Grip")
	print("FLIGHT_PHYSICS failures=", failures)
	for body in [coast, early, reverse, cruise, empty, turn, brake, decelerate, sas_stop, overspeed, cruise_sas, sas_full, mixed, mixed_rotated, mixed_soft, mixed_overspeed, raw_axes, deadzone] + dodges.values():
		body.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _check_dodges(dodges: Dictionary) -> void:
	var body: MeasuredBody = dodges.dodge
	var delta_v: float = at(body, 0.2).velocity_local.x - at(body, 0.0).velocity_local.x
	var continuous_delta := body.k_burst * body.a_max * (body.t_burst - body.tau_burst * (1.0 - exp(-body.t_burst / body.tau_burst)))
	print("DODGE_BURST duration=", body.t_burst, " delta_v=", delta_v, " continuous_first_order_delta_v=", continuous_delta, " end_acceleration=", body.samples[23].force)
	check(absf(delta_v - continuous_delta) < body.k_burst * body.a_max / 120.0, "burst follows first-order target within one physics step")
	check(delta_v >= 25.0 and delta_v <= 40.0, "design acceptance: 0.2 s burst adds 25 to 40 m/s (conflicts with k=3, tau=0.1, amax=60)")
	for scenario in ["dodge", "dodge_sas", "dodge_sas_fast", "dodge_coast_fast", "dodge_rotated", "dodge_direction"]:
		var measured: MeasuredBody = dodges[scenario]
		var start: float = measured.initial_velocity.x
		check(absf(at(measured, 0.2).velocity_local.x - start - delta_v) < 0.001, "burst ignores normal falloff and SAS: " + scenario)
		for tick in 24:
			var sample: Dictionary = measured.samples[tick]
			var expected := body.k_burst * body.a_max * (1.0 - exp(-(tick + 1) / (120.0 * body.tau_burst)))
			check(absf(sample.force - expected) < 0.001, "burst exponential rise: " + scenario)
			check(absf(sample.brake_local.x) < 0.0001 and sample.dodge > 0.0, "burst axis remains driven after stick release: " + scenario)
		check(at(measured, 0.2).dodge == 0.0 and at(measured, 0.2).force == 0.0, "burst ends without spool tail: " + scenario)
	check(at(dodges.dodge_left, 0.2).velocity_local.is_equal_approx(Vector3(-delta_v, 0, 0)), "left burst direction")
	check(at(dodges.dodge_back, 0.2).velocity_local.is_equal_approx(Vector3(0, 0, delta_v)), "backward burst direction")
	check(at(dodges.dodge_tap, 0.0).dodge == 0.0 and dodges.dodge_tap.samples[1].dodge > 0.0 and at(dodges.dodge_tap, 0.3).energy == 80.0, "second tap triggers and pays for one burst")
	for scenario in ["dodge_cap", "dodge_cap_sas", "dodge_at_cap", "dodge_above_cap", "dodge_scaled_cap"]:
		var capped: MeasuredBody = dodges[scenario]
		var expected_speed := maxf(capped.initial_velocity.x, capped.v_burst)
		check(absf(at(capped, 0.2).velocity_local.x - expected_speed) < 0.001, "burst force respects directional cap: " + scenario)
		for tick in 24:
			var sample: Dictionary = capped.samples[tick]
			check(sample.velocity_local.x <= expected_speed + 0.001 and absf(sample.brake_local.x) < 0.0001, "no cap overshoot or burst-axis overspeed brake: " + scenario)
			if sample.velocity_local.x >= capped.v_burst:
				check(sample.force < 0.001, "no burst thrust at or above v_burst: " + scenario)
	for scenario in ["dodge_sas", "dodge_sas_fast", "dodge_coast_fast"]:
		var falling: MeasuredBody = dodges[scenario]
		var target := 0.0 if falling.sas_enabled else falling.v_max
		var settle_time := -1.0
		for sample in falling.samples:
			if sample.t >= falling.t_burst and absf(sample.velocity_local.x - target) < 0.01:
				settle_time = sample.t - falling.t_burst
				break
		print("DODGE_RETURN scenario=", scenario, " burst_end_speed=", at(falling, 0.2).velocity_local.x, " tolerance=0.01 time_after_burst=", settle_time, " t=3 speed=", at(falling, 3.0).velocity_local.x)
		check(settle_time > 0.0 and settle_time < 8.0 and absf(at(falling, 15.0).velocity_local.x - target) < 0.001, "released burst axis returns to SAS target: " + scenario)
	check(absf(at(body, 3.0).velocity_local.x - delta_v) < 0.001, "SAS off preserves burst speed below vmax")
	check(at(dodges.dodge_insufficient, 0.0).dodge == 0.0 and at(dodges.dodge_insufficient, 0.2).energy == dodges.dodge_insufficient.energy_capacity, "insufficient energy rejects burst without charging")
	check(at(dodges.dodge_exact_energy, 0.0).dodge > 0.0 and at(dodges.dodge_exact_energy, 0.0).energy == 0.0 and absf(at(dodges.dodge_exact_energy, 0.2).velocity_local.x - delta_v) < 0.001, "exact burst energy pays to zero and completes burst")
	check(at(body, 0.0).energy == body.energy_capacity - body.E_burst and at(body, 3.0).energy == 80.0, "burst charges exactly once")
	var cooldown: MeasuredBody = dodges.dodge_cooldown
	check(at(cooldown, 0.2).dodge == 0.0 and is_equal_approx(at(cooldown, 0.2).cooldown, 0.5), "cooldown starts when burst ends")
	check(at(cooldown, 0.5).dodge == 0.0 and cooldown.samples[82].dodge == 0.0 and cooldown.samples[83].energy == 80.0, "active and cooldown presses cannot restart or consume energy")
	check(at(cooldown, 0.7).dodge > 0.0 and at(cooldown, 0.7).energy == 60.0, "new press succeeds exactly 0.5 seconds after burst ends")
	check(at(cooldown, 2.0).dodge == 0.0 and at(cooldown, 2.0).energy == 60.0, "held direction cannot repeat after another cooldown")
	print("DODGE_ENERGY before=", body.energy_capacity, " after=", at(body, 0.0).energy, " exact_energy_after=", at(dodges.dodge_exact_energy, 0.0).energy, " cooldown_s=", at(cooldown, 0.2).cooldown, " second_trigger_t=0.7 energy=", at(cooldown, 0.7).energy)
