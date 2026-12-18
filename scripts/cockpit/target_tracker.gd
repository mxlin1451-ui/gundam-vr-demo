extends Node3D
## 原点与机体中心重合。球面投影使用 HUD 的变换，不受座舱反馈位移影响距离。

const HeatSource = preload("res://scripts/cockpit/heat_source.gd")
const MAX_TARGETS := 20
const MAX_RANGED := 8
const HOLD := 1.0
enum Band { RADAR, RANGED, MELEE }
enum State { NONE, TRACKING, LOCKED }

class Contact:
	var source: HeatSource
	var distance := 0.0
	var direction := Vector3.ZERO
	var inside := false
	var band := Band.RADAR
	var missile_time := 0.0
	var missile_locked := false

@export var radar_range := 1000.0
@export var ranged_range := 800.0
@export var melee_range := 100.0
@export var refresh_seconds := 0.5
@onready var radar: Area3D = $RadarArea

var contacts: Array[Contact] = []
var subject: HeatSource
var state := State.NONE
var elapsed := 0.0
var in_melee := false
var _refresh_left := 0.0
var _switch_held := false
@export_range(0.0, 1.0) var snap_strength := 0.6
@export_range(0.01, 2.0) var switch_seconds := 0.5
@export_range(0.0, 1.0) var switch_threshold := 0.5
@export_range(1.0, 5.0) var release_widths := 2.0
@export_range(0.01, 2.0) var release_seconds := 0.3
var switching := false
var _switch_from := Vector3.ZERO
var _switch_time := 0.0
var _release_time := 0.0
var _switch_offset := Basis.IDENTITY
var _target_dir := Vector3.ZERO
var _snap_angle := 0.0


func _ready() -> void:
	radar.collision_layer = 0
	radar.collision_mask = HeatSource.LAYER
	radar.monitorable = false
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radar_range
	shape.shape = sphere
	radar.add_child(shape)
	for i in MAX_TARGETS:
		contacts.append(Contact.new())


func _valid(source: HeatSource) -> bool:
	return is_instance_valid(source) and source.is_inside_tree() and not source.is_queued_for_deletion() \
		and source.is_in_group(HeatSource.GROUP) and source.is_visible_in_tree() \
		and global_position.distance_squared_to(source.global_position) <= radar_range * radar_range


func _refresh() -> void:
	var found := radar.get_overlapping_areas()
	for entry in contacts:
		if is_instance_valid(entry.source) and found.has(entry.source) and _valid(entry.source):
			found.erase(entry.source)
		else:
			entry.source = null
	for entry in contacts:
		if entry.source != null:
			continue
		while not found.is_empty():
			var source := found.pop_back() as HeatSource
			if _valid(source):
				entry.source = source
				entry.missile_time = 0.0
				entry.missile_locked = false
				break


## 在目标的球面切平面检查准星中心是否落入倒三角内。width 为可见外框宽度。
static func contains_aim(dir: Vector3, aim: Vector3, radius: float, width: float) -> bool:
	var depth := dir.dot(aim)
	if depth <= 0.0:
		return false
	var basis := Basis.looking_at(dir, Vector3.FORWARD if absf(dir.y) >= 0.98 else Vector3.UP)
	var x := aim.dot(basis.x) * radius / depth
	var y := aim.dot(basis.y) * radius / depth
	var height := width * sqrt(3.0) * 0.5
	return y <= height / 3.0 and y >= absf(x) * sqrt(3.0) - 2.0 * height / 3.0


func _select(source: HeatSource, near: bool) -> void:
	if source != subject or source == null or near:
		switching = false
		_release_time = 0.0
		_switch_offset = Basis.IDENTITY
	if source != subject or source == null:
		state = State.TRACKING if source != null else State.NONE
		elapsed = 0.0
	elif near != in_melee:
		elapsed = 0.0
	subject = source
	in_melee = near


## HUD 每帧调用一次。melee_ready 表示同一目标的追踪图案已真正显示。
func advance(delta: float, hud, aim: Vector3, switch_axis: float, melee_ready: bool, returning: bool) -> void:
	_advance_sight(delta, hud, aim, switch_axis, melee_ready, returning)
	# 主准星仍只跟随一架。其余远程框在同一视窗内独立计时，出窗即清空。
	var ranging := not in_melee and subject != null and not aim.is_zero_approx()
	for entry in contacts:
		if not ranging or entry.source == null or entry.band != Band.RANGED or not entry.inside:
			entry.missile_time = 0.0
			entry.missile_locked = false
			continue
		entry.missile_time = minf(HOLD, entry.missile_time + delta)
		entry.missile_locked = state == State.LOCKED and not switching and (entry.source == subject or entry.missile_time + 1e-8 >= HOLD)


func missile_targets() -> Array[HeatSource]:
	var targets: Array[HeatSource] = []
	if in_melee or state != State.LOCKED or switching or not _valid(subject):
		return targets
	for entry in contacts:
		if not entry.missile_locked or not _valid(entry.source):
			continue
		var distance := global_position.distance_to(entry.source.global_position)
		if distance <= melee_range or distance > ranged_range:
			continue
		if entry.source == subject:
			targets.push_front(subject)
		else:
			targets.append(entry.source)
	return targets


func _advance_sight(delta: float, hud, aim: Vector3, switch_axis: float, melee_ready: bool, returning: bool) -> void:
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh()
		_refresh_left = refresh_seconds
	var half: Vector2 = hud._deadzone_half()
	var ranged_count := 0
	var near: Contact
	var current: Contact
	var candidate: Contact
	var best_dot := -1.0
	for entry in contacts:
		if not is_instance_valid(entry.source) or not _valid(entry.source):
			entry.source = null
			continue
		var pos := entry.source.global_position
		entry.distance = global_position.distance_to(pos)
		entry.direction = hud.to_local(pos).normalized()
		entry.inside = hud.in_deadzone(entry.direction, half)
		entry.band = Band.RADAR
		if not entry.source.can_lock() or entry.distance > ranged_range:
			continue
		if entry.distance <= melee_range:
			if near == null:
				near = entry
				entry.band = Band.MELEE
			continue
		if ranged_count >= MAX_RANGED:
			continue
		ranged_count += 1
		entry.band = Band.RANGED
		if entry.source == subject:
			current = entry
		if entry.inside and contains_aim(entry.direction, aim, hud.hud_radius, hud.lock_size.x):
			var score := entry.direction.dot(aim)
			if score > best_dot:
				best_dot = score
				candidate = entry

	_snap_angle = atan(0.5 * hud.lock_size.x / hud.hud_radius)
	var switch_pressed := absf(switch_axis) > switch_threshold
	var switch_now := switch_pressed and not _switch_held
	_switch_held = switch_pressed
	if near != null:
		var continuing := in_melee and subject == near.source
		_select(near.source, true)
		_accumulate(delta, continuing and melee_ready and near.direction.z < 0.0)
		return
	if aim.is_zero_approx() and not in_melee:
		_select(null, false)
		return
	if switch_now and current != null and state == State.LOCKED and not in_melee:
		var start := contacts.find(current)
		for step in range(1, MAX_TARGETS):
			var other := contacts[posmod(start + step * int(signf(switch_axis)), MAX_TARGETS)]
			if other.source != null and other.band == Band.RANGED and other.inside:
				_select(other.source, false)
				switching = true
				_switch_time = 0.0
				_switch_from = current.direction
				current = other
				break
	if current != null:
		_target_dir = current.direction
		if switching:
			_switch_time += delta
			if _switch_time + 1e-8 >= switch_seconds:
				switching = false
				state = State.LOCKED
				elapsed = HOLD
				# 切换后将当前握姿映射到新框，防止静止手柄立即触发脱离。
				_switch_offset = Basis(Quaternion(aim, _target_dir))
			return
		if state == State.LOCKED or in_melee or returning:
			_select(current.source, false)
			var displaced := (_switch_offset * aim).angle_to(_target_dir) > release_widths * _snap_angle
			_release_time = _release_time + delta if displaced and not returning else 0.0
			if _release_time + 1e-8 >= release_seconds:
				_select(null, false)
			return
		if current.inside and contains_aim(current.direction, aim, hud.hud_radius, hud.lock_size.x):
			candidate = current
	_select(candidate.source if candidate != null else null, false)
	if candidate != null:
		_target_dir = candidate.direction
	_accumulate(delta, candidate != null)


func assisted_direction(aim: Vector3) -> Vector3:
	if in_melee or not is_instance_valid(subject) or not _valid(subject):
		return aim
	if switching:
		return _switch_from.slerp(_target_dir, _switch_time / switch_seconds)
	if state == State.LOCKED:
		return _target_dir
	if state == State.TRACKING and aim.angle_to(_target_dir) <= _snap_angle:
		return aim.slerp(_target_dir, snap_strength)
	return aim


func _accumulate(delta: float, active: bool) -> void:
	if state != State.TRACKING:
		return
	elapsed = elapsed + delta if active else 0.0
	if elapsed + 1e-9 >= HOLD:
		state = State.LOCKED
