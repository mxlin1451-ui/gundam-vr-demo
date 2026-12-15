extends Area3D

const Commands = preload("res://debug_flight/flight_input.gd")
const Combat = preload("res://weapons/combat.gd")
const MAX_DURABILITY := 100
var durability := MAX_DURABILITY
var holding := false
@onready var commands := get_node("../FlightControlSystem") as Commands
@onready var arms := get_node("../CockpitInterior/SeatEyeRef/ArmRig") as ArmController


func _physics_process(_delta: float) -> void:
	set_guard(get_parent().hp > 0 and commands.controls_enabled and commands.shield >= 0.5)


func set_guard(pressed: bool) -> void:
	holding = pressed and durability > 0
	arms.holding_shield = holding
	collision_layer = Combat.SHIELD_LAYER if holding else 0
	monitoring = holding


func receive_hit(damage: int) -> void:
	if holding:
		durability = maxi(0, durability - damage)
		if durability == 0:
			set_guard(false)
