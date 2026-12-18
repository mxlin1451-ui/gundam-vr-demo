extends Label

@export var body: RigidBody3D
@onready var enemy := get_node_or_null("../../EnemyMS")
@onready var shield := body.get_node_or_null("ShieldCollider")


func _process(_delta: float) -> void:
	text = "6DoF FORCE FLIGHT / DESKTOP DEBUG\nSpeed: %.3f m/s   Angular speed: %.3f rad/s\n" % [body.linear_velocity.length(), body.angular_velocity.length()]
	text += "Local velocity: %s\nAngular velocity (local): %s\n" % [body.global_basis.transposed() * body.linear_velocity, body.global_basis.transposed() * body.angular_velocity]
	text += "Thrust command c: %s   Boost: %.0f%%\n" % [body.thrust_command, body.flight_input.boost * 100.0]
	if is_instance_valid(enemy) and shield != null:
		text += "HP %d    SHIELD %d    DOM %d\n" % [body.hp, shield.durability, enemy.hp]
	text += "WASD translate | I/K heave | Double I up dash | M missiles | Up/Down pitch | J/L yaw | Double WASD cruise/dash\nLMB release: tap/charge | RMB saber | RMB + LMB melee assist | Ctrl shield | XR left Grip + wrist roll"
