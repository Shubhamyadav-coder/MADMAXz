class_name VehicleVisualFeedback
extends Node

## Drives simple primitive brake-light and nitro-exhaust visual feedback from VehicleController state.

@export var vehicle_path: NodePath = ^".."
@export var brake_light_paths: Array[NodePath] = []
@export var nitro_flare_paths: Array[NodePath] = []

var _vehicle: VehicleController = null
var _brake_mats: Array[StandardMaterial3D] = []
var _nitro_nodes: Array[Node3D] = []


func _ready() -> void:
	var target: Node = get_node_or_null(vehicle_path)
	if target is VehicleController:
		_vehicle = target as VehicleController

	for p in brake_light_paths:
		var mesh_inst: MeshInstance3D = get_node_or_null(p) as MeshInstance3D
		if mesh_inst != null:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.55, 0.06, 0.06)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.12, 0.08)
			mat.emission_energy_multiplier = 0.25
			mesh_inst.material_override = mat
			_brake_mats.append(mat)

	for p in nitro_flare_paths:
		var node: Node3D = get_node_or_null(p) as Node3D
		if node != null:
			node.visible = false
			_nitro_nodes.append(node)


func _process(_delta: float) -> void:
	if _vehicle == null:
		return

	var braking: bool = _vehicle.control_input.brake > 0.1 or _vehicle.is_handbrake_engaged
	var brake_energy: float = 2.6 if braking else 0.25
	for mat in _brake_mats:
		mat.emission_energy_multiplier = brake_energy

	var nitro_on: bool = _vehicle.is_nitro_engaged
	for flare in _nitro_nodes:
		flare.visible = nitro_on
		if nitro_on:
			var pulse: float = 0.85 + 0.3 * sin(Time.get_ticks_msec() * 0.045)
			flare.scale = Vector3(1.0, 1.0, pulse)
