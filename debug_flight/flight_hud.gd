extends Label

@export var body: RigidBody3D


func _process(_delta: float) -> void:
	text = "6DoF FORCE FLIGHT / DESKTOP DEBUG\nSpeed: %.3f m/s   Angular speed: %.3f rad/s\n" % [body.linear_velocity.length(), body.angular_velocity.length()]
	text += "Local velocity: %s\nAngular velocity (local): %s\n" % [body.global_basis.transposed() * body.linear_velocity, body.global_basis.transposed() * body.angular_velocity]
	text += "Thrust command c: %s   Boost: %.0f%%\n" % [body.thrust_command, body.flight_input.boost * 100.0]
	text += "WASD translate | Space/C up/down | Shift boost\nLMB fire | RMB saber | Left/Right target | Rotation: XR left Grip + pose only"
