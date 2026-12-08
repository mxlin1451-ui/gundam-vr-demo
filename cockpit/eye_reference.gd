extends Marker3D
## Seat eye reference. Follows the XR camera position only; orientation stays with the body.

@export var xr_camera: XRCamera3D


func _process(_delta: float) -> void:
	if is_instance_valid(xr_camera):
		global_position = xr_camera.global_position
