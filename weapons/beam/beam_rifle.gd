extends Node3D
## Hold-to-fire beam rifle. Reads flight_input.fire_primary; each shot starts at the ArmRig muzzle
## and travels toward the sight's crosshair ray point at aim_distance.

const FlightInput = preload("res://debug_flight/flight_input.gd")
const BeamBolt = preload("res://weapons/beam/beam_bolt.gd")
const HudSphere = preload("res://cockpit/hud_sphere.gd")

@export var flight_input: FlightInput
@export var sight: HudSphere
@export var own_body: CollisionObject3D
@export var arm_controller: ArmController
@export_range(0.0, 1.0) var trigger_threshold: float = 0.5
@export_range(0.05, 2.0) var fire_interval: float = 0.6
@export_range(1, 8) var pool_size: int = 2
@export_range(10.0, 5000.0) var aim_distance: float = 1000.0

signal shot_fired(origin: Vector3, direction: Vector3)

var _bolts: Array[BeamBolt] = []
var _exclude: Array[RID] = []
var _cooldown: float = 0.0


func _ready() -> void:
	if arm_controller != null:
		arm_controller.rifle_sight = sight
		arm_controller.align_barrel()
	if own_body != null:
		_exclude.append(own_body.get_rid())
	for i in pool_size:
		var bolt := BeamBolt.new()
		if sight != null and sight.tracker != null:
			bolt.lifetime = sight.tracker.ranged_range / bolt.speed + 1.0 / Engine.physics_ticks_per_second
		add_child(bolt)
		_bolts.append(bolt)


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	if flight_input != null and flight_input.fire_primary >= trigger_threshold:
		try_fire()


## 可供武器开火事件直接调用。弹道两点为枪口与准星射线上的瞄准点；后座在此转到 ArmRig 局部。
func try_fire() -> bool:
	if arm_controller == null or sight == null or _cooldown > 0.0: return false
	if own_body != null and "hp" in own_body and own_body.hp <= 0: return false
	if arm_controller.is_weapon_switching(): return false
	if flight_input != null and not flight_input.controls_enabled: return false
	var bolt := _free_bolt()
	if bolt == null: return false
	var origin := arm_controller.shot_origin()
	var direction := (sight.get_aim_point(aim_distance) - origin).normalized()
	bolt.fire(origin, direction, _exclude)
	_cooldown = fire_interval
	arm_controller.trigger_recoil(false, arm_controller.global_basis.inverse() * direction)
	shot_fired.emit(origin, direction)
	return true


func _free_bolt() -> BeamBolt:
	for bolt in _bolts:
		if not bolt.active:
			return bolt
	return null
