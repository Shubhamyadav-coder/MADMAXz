class_name VehicleInput
extends RefCounted

## Standardized control contract shared identically by PlayerInput and AIRacerController.

var throttle: float = 0.0
var brake: float = 0.0
var steer: float = 0.0  # +1.0 = steer left (+Y yaw), -1.0 = steer right (-Y yaw)
var handbrake: bool = false
var nitro: bool = false
var reset: bool = false


func clear() -> void:
	throttle = 0.0
	brake = 0.0
	steer = 0.0
	handbrake = false
	nitro = false
	reset = false


func consume_reset() -> bool:
	if reset:
		reset = false
		return true
	return false
