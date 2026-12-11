extends SceneTree
## Shift+arrow dash mapping: forward cruise on Shift+Up, edge-triggered dodge on Shift+Left/Right/Down.
const DebugInput = preload("res://debug_flight/debug_flight_input.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ", description)
	if not ok: failures += 1

func keys(up := false, left := false, right := false, down := false) -> Dictionary:
	return {KEY_UP: up, KEY_LEFT: left, KEY_RIGHT: right, KEY_DOWN: down}

func _run() -> void:
	var previous := {}
	var none := Vector2.ZERO
	var step := DebugInput.dash_step(false, keys(false, true), previous, Vector2(-1, 0))
	check(step.dodge == Vector2.ZERO and step.pitch_enabled and step.move == Vector2(-1, 0), "without Shift arrows keep normal behaviour")

	previous = {}
	step = DebugInput.dash_step(true, keys(false, true), previous, none)
	check(step.dodge == Vector2.LEFT and step.move == Vector2.LEFT and not step.pitch_enabled, "Shift+Left dodges left once on press")
	step = DebugInput.dash_step(true, keys(false, true), previous, none)
	check(step.dodge == Vector2.ZERO, "holding Shift+Left does not retrigger dodge")
	step = DebugInput.dash_step(true, keys(false, false), previous, none)
	step = DebugInput.dash_step(true, keys(false, false, true), previous, none)
	check(step.dodge == Vector2.RIGHT, "Shift+Right after release dodges right")

	previous = {}
	step = DebugInput.dash_step(true, keys(false, false, false, true), previous, none)
	check(step.dodge == Vector2(0, -1) and step.move == Vector2(0, -1), "Shift+Down dodges backward (move.y < 0)")

	previous = {}
	step = DebugInput.dash_step(true, keys(true), previous, none)
	check(step.dodge == Vector2.ZERO and step.move == Vector2(0, 1) and not step.pitch_enabled, "Shift+Up cruises forward without dodge or pitch")
	step = DebugInput.dash_step(true, keys(true), previous, Vector2(0.5, 0))
	check(step.move == Vector2(0.5, 1.0), "Shift+Up keeps lateral WASD input")

	previous = {}
	step = DebugInput.dash_step(true, keys(), previous, Vector2(0, 1))
	check(step.move == Vector2(0, 1) and step.dodge == Vector2.ZERO, "Shift with WASD only passes movement through")

	print("DASH_INPUT failures=", failures)
	quit(1 if failures else 0)
