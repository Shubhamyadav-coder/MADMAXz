class_name CheckpointGate
extends Area3D

## Ordered racing checkpoint / finish gate on Layer 4 (triggers), detecting Layer 3 (vehicles) only.

signal vehicle_entered_gate(gate_index: int, vehicle: VehicleController)

const LAYER_TRIGGERS: int = 8   # Layer 4 (bit 4 -> 1 << 3 = 8)
const MASK_VEHICLES: int = 4    # Layer 3 (bit 3 -> 1 << 2 = 4)

@export var checkpoint_index: int = 0
@export var spline_offset: float = 0.0
@export var is_finish_line: bool = false
@export var gate_width: float = 20.0
@export var gate_height: float = 7.5
@export var gate_depth: float = 4.5

var _beacon_mat: StandardMaterial3D = null


func _ready() -> void:
	collision_layer = LAYER_TRIGGERS
	collision_mask = MASK_VEHICLES
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	_build_trigger_and_visuals()


func _build_trigger_and_visuals() -> void:
	if get_node_or_null("TriggerShape") == null:
		var shape := BoxShape3D.new()
		shape.size = Vector3(gate_width, gate_height, gate_depth)
		var col := CollisionShape3D.new()
		col.name = "TriggerShape"
		col.shape = shape
		col.position = Vector3(0.0, gate_height * 0.5 - 0.5, 0.0)
		add_child(col)

	if get_node_or_null("GateVisuals") != null:
		return

	var visuals := Node3D.new()
	visuals.name = "GateVisuals"
	add_child(visuals)

	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.18, 0.19, 0.22) if is_finish_line else Color(0.32, 0.34, 0.38)
	post_mat.roughness = 0.65

	_beacon_mat = StandardMaterial3D.new()
	var base_col: Color = Color(1.0, 0.82, 0.16) if is_finish_line else Color(0.22, 0.85, 0.98)
	_beacon_mat.albedo_color = base_col
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = base_col
	_beacon_mat.emission_energy_multiplier = 2.0 if is_finish_line else 1.2

	var post_h: float = 6.8 if is_finish_line else 5.2
	var post_x: float = 7.6
	for side in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.55, post_h, 0.55)
		post.mesh = pm
		post.material_override = post_mat
		post.position = Vector3(side * post_x, post_h * 0.5, 0.0)
		visuals.add_child(post)

	# Overhead crossbar (Finish Arch is thicker & checkered-inspired; checkpoints have sleek beacon bar)
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(post_x * 2.0 + 0.6, 1.1 if is_finish_line else 0.45, 0.7 if is_finish_line else 0.35)
	bar.mesh = bm
	bar.material_override = _beacon_mat
	bar.position = Vector3(0.0, post_h + (0.2 if is_finish_line else -0.2), 0.0)
	visuals.add_child(bar)


func set_highlighted_as_next(is_next: bool) -> void:
	if _beacon_mat == null:
		return
	if is_finish_line:
		_beacon_mat.emission_energy_multiplier = 3.0 if is_next else 1.4
	else:
		_beacon_mat.emission_energy_multiplier = 2.6 if is_next else 0.45


func _on_body_entered(body: Node3D) -> void:
	if body is VehicleController:
		emit_signal("vehicle_entered_gate", checkpoint_index, body as VehicleController)
