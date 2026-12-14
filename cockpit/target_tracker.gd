extends Node3D
## 原点与机体中心重合。球面投影使用 HUD 的变换，不受座舱反馈位移影响距离。

const HeatSource = preload("res://cockpit/heat_source.gd")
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
var _manual := false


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
	if source != subject or source == null:
		_manual = false
		state = State.TRACKING if source != null else State.NONE
		elapsed = 0.0
	elif near != in_melee:
		elapsed = 0.0
	subject = source
	in_melee = near


## HUD 每帧调用一次。melee_ready 表示同一目标的追踪图案已真正显示。
func advance(delta: float, hud, aim: Vector3, switch_axis: float, melee_ready: bool, returning: bool) -> void:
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

	var switch_pressed := absf(switch_axis) >= 0.5
	var switch_now := switch_pressed and not _switch_held
	_switch_held = switch_pressed
	if near != null:
		_manual = false
		var continuing := in_melee and subject == near.source
		_select(near.source, true)
		_accumulate(delta, continuing and melee_ready and near.direction.z < 0.0)
		return
	if switch_now and current != null:
		var start := contacts.find(current)
		for step in range(1, MAX_TARGETS):
			var other := contacts[posmod(start + step * int(signf(switch_axis)), MAX_TARGETS)]
			if other.source != null and other.band == Band.RANGED and other.inside:
				_select(other.source, false)
				_manual = true
				return
	if current != null and (state == State.LOCKED or in_melee or returning):
		_select(current.source, false)
		return
	if current != null and current.inside and contains_aim(current.direction, aim, hud.hud_radius, hud.lock_size.x):
		# 重叠的三角框内优先维持当前主体，避免进度来回重置。
		_manual = false
		candidate = current
	elif current != null and _manual:
		return
	_select(candidate.source if candidate != null else null, false)
	_accumulate(delta, candidate != null)


func _accumulate(delta: float, active: bool) -> void:
	if state != State.TRACKING:
		return
	elapsed = elapsed + delta if active else 0.0
	if elapsed + 1e-9 >= HOLD:
		state = State.LOCKED
