class_name WheelVisual
extends Node3D

## Controls a single wheel's suspension droop/compression offset, front steering yaw, and rolling spin.

@export var wheel_radius: float = 0.39
@export var is_steerable: bool = false

@onready var steer_pivot: Node3D = $SteerPivot
@onready var spin_pivot: Node3D = $SteerPivot/SpinPivot

var _spin_angle: float = 0.0


func update_visual(local_y_offset: float, steer_angle_rad: float, forward_speed_mps: float, delta: float) -> void:
	position.y = local_y_offset
	if steer_pivot != null:
		steer_pivot.rotation.y = steer_angle_rad if is_steerable else 0.0
	if spin_pivot != null and wheel_radius > 0.01:
		# Moving forward along -Z rolls wheel top forward (-X rotation in right-handed coords).
		var angular_vel: float = forward_speed_mps / wheel_radius
		_spin_angle = wrapf(_spin_angle - angular_vel * delta, -TAU, TAU)
		spin_pivot.rotation.x = _spin_angle


func reset_visual(rest_local_y: float) -> void:
	position.y = rest_local_y
	_spin_angle = 0.0
	if steer_pivot != null:
		steer_pivot.rotation.y = 0.0
	if spin_pivot != null:
		spin_pivot.rotation.x = 0.0
