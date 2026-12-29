class_name PlayerInput
extends Node

## Reads player keyboard input actions and writes strictly to VehicleController.control_input.

@export var vehicle_path: NodePath = ^".."
@export var input_enabled: bool = true

var _vehicle: VehicleController = null
var _pending_reset: bool = false


func _ready() -> void:
	var target: Node = get_node_or_null(vehicle_path)
	if target is VehicleController:
		_vehicle = target as VehicleController


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event.is_action_pressed(&"reset_vehicle") and not event.is_echo():
		_pending_reset = true


func _physics_process(_delta: float) -> void:
	if _vehicle == null:
		return

	var inp: VehicleInput = _vehicle.control_input
	if not input_enabled:
		inp.throttle = 0.0
		inp.brake = 0.0
		inp.steer = 0.0
		inp.handbrake = false
		inp.nitro = false
		inp.reset = false
		_pending_reset = false
		return

	inp.throttle = Input.get_action_strength(&"accelerate")
	inp.brake = Input.get_action_strength(&"brake_reverse")
	# +1.0 = steer left (CCW around +Y), -1.0 = steer right (CW around +Y)
	inp.steer = Input.get_action_strength(&"steer_left") - Input.get_action_strength(&"steer_right")
	inp.handbrake = Input.is_action_pressed(&"handbrake")
	inp.nitro = Input.is_action_pressed(&"nitro")
	if _pending_reset:
		inp.reset = true
		_pending_reset = false
