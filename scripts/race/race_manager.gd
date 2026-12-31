class_name RaceManager
extends Node3D

## Central race state machine (PRE_RACE -> COUNTDOWN -> RACING -> PAUSED -> FINISHED).
## Manages the 6-car staggered start grid, 3-2-1-GO countdown, 9 sequential checkpoints,
## continuous spline-based ranking, track-centerline resets, and clean restarts.

signal state_changed(new_state: int)
signal countdown_updated(display_text: String)
signal player_checkpoint_cleared(cleared_count: int, total_count: int)
signal standings_updated(standings: Array)
signal race_finished(player_rank: int, player_time: float, standings: Array)

enum RaceState {
	PRE_RACE,
	COUNTDOWN,
	RACING,
	PAUSED,
	FINISHED,
}

class RacerData:
	var racer_id: int = 0
	var display_name: String = ""
	var is_player: bool = false
	var livery_color: Color = Color.WHITE
	var grid_slot: int = 0
	var vehicle: VehicleController = null
	var player_input: PlayerInput = null
	var ai_controller: AIRacerController = null
	var completed_laps: int = 0
	var checkpoints_cleared: int = 0
	var finish_order: int = 0
	var finish_time: float = -1.0
	var current_spline_offset: float = 0.0
	var segment_progress: float = 0.0
	var last_valid_offset: float = 0.0
	var current_rank: int = 1
	var is_wrong_way: bool = false


@export var track_path: NodePath
@export var camera_path: NodePath
@export var vehicle_scene: PackedScene = preload("res://scenes/vehicles/vehicle_base.tscn")
@export var total_laps: int = 1
@export var total_checkpoints: int = 9  # 8 intermediate gates + 1 Finish Line gate
@export var player_grid_slot: int = 5   # 0=P1 .. 5=P6 (back-right)
@export var auto_start_countdown: bool = true
@export var countdown_duration_sec: float = 3.0

var state: RaceState = RaceState.PRE_RACE
var race_timer: float = 0.0
var racers: Array[RacerData] = []
var gates: Array[CheckpointGate] = []
var player_racer: RacerData = null

var _track: TrackSplineGenerator = null
var _camera: ChaseCamera = null
var _countdown_timer: float = 0.0
var _last_countdown_label: String = ""
var _go_banner_timer: float = 0.0
var _next_finish_order: int = 1
var _grid_transforms: Array[Transform3D] = []
var _racers_container: Node3D = null
var _gates_container: Node3D = null

const ROSTER_PROFILES: Array[Dictionary] = [
	{"name": "TROPHY #27", "color": Color(0.90, 0.72, 0.22), "lane": -3.1, "pace": 1.02},
	{"name": "BAJA SUV #15", "color": Color(0.78, 0.18, 0.16), "lane": 3.1, "pace": 1.00},
	{"name": "PICKUP #09", "color": Color(0.14, 0.62, 0.66), "lane": -1.5, "pace": 0.98},
	{"name": "RALLY #11", "color": Color(0.18, 0.44, 0.86), "lane": 1.6, "pace": 0.96},
	{"name": "HEAVY #88", "color": Color(0.42, 0.50, 0.30), "lane": 0.0, "pace": 0.94},
	{"name": "PLAYER #04", "color": Color(0.92, 0.40, 0.12), "lane": 0.0, "pace": 1.00},
]


func _ready() -> void:
	_track = get_node_or_null(track_path) as TrackSplineGenerator
	_camera = get_node_or_null(camera_path) as ChaseCamera
	if _track == null:
		push_error("RaceManager: track_path does not point to a TrackSplineGenerator.")
		return

	_track.ensure_curve_built()
	_build_checkpoints()
	_build_starting_grid()
	_spawn_racers()
	_position_all_racers_on_grid()
	_update_rankings()

	if auto_start_countdown:
		start_countdown()


func _build_checkpoints() -> void:
	_gates_container = Node3D.new()
	_gates_container.name = "Checkpoints"
	add_child(_gates_container)
	gates.clear()

	var track_len: float = _track.get_track_length()
	var start_off: float = _track.start_line_offset
	var interval: float = track_len / float(total_checkpoints)

	for i in range(total_checkpoints):
		var is_finish: bool = (i == total_checkpoints - 1)
		var off: float = start_off if is_finish else _track.wrap_offset(start_off + float(i + 1) * interval)
		var gate := CheckpointGate.new()
		gate.name = "FinishLineGate" if is_finish else "Checkpoint_%02d" % (i + 1)
		gate.checkpoint_index = i
		gate.spline_offset = off
		gate.is_finish_line = is_finish
		gate.transform = _track.sample_transform_at_offset(off)
		gate.vehicle_entered_gate.connect(_on_vehicle_entered_gate)
		_gates_container.add_child(gate)
		gates.append(gate)


func _build_starting_grid() -> void:
	_grid_transforms.clear()
	# 2x3 staggered starting grid behind start_line_offset (32m):
	# Row 0 (P1, P2): 25m / 23.5m; Row 1 (P3, P4): 16.5m / 15.0m; Row 2 (P5, P6): 8.0m / 6.5m
	var start_off: float = _track.start_line_offset
	for slot in range(6):
		var row: int = slot / 2
		var is_right: bool = (slot % 2 == 1)
		var back_dist: float = 7.0 + float(row) * 8.5 + (1.5 if is_right else 0.0)
		var lat: float = 2.8 if is_right else -2.8
		var off: float = _track.wrap_offset(start_off - back_dist)
		var xf: Transform3D = _track.get_reset_transform_for_offset(off, lat)
		_grid_transforms.append(xf)


func _spawn_racers() -> void:
	_racers_container = Node3D.new()
	_racers_container.name = "Racers"
	add_child(_racers_container)
	racers.clear()
	player_racer = null

	var ai_profile_idx: int = 0
	for slot in range(6):
		var is_player: bool = (slot == clampi(player_grid_slot, 0, 5))
		var profile: Dictionary = ROSTER_PROFILES[5] if is_player else ROSTER_PROFILES[ai_profile_idx]
		if not is_player:
			ai_profile_idx += 1

		var veh: VehicleController = vehicle_scene.instantiate() as VehicleController
		veh.name = "PlayerVehicle" if is_player else "AIVehicle_%d" % slot
		veh.custom_reset_provider = Callable(self, "_provide_track_reset_transform")
		_racers_container.add_child(veh)
		_apply_livery_color(veh, profile["color"])

		var data := RacerData.new()
		data.racer_id = slot
		data.display_name = profile["name"]
		data.is_player = is_player
		data.livery_color = profile["color"]
		data.grid_slot = slot
		data.vehicle = veh

		if is_player:
			var pin := PlayerInput.new()
			pin.name = "PlayerInput"
			pin.vehicle_path = NodePath("..")
			pin.input_enabled = false
			veh.add_child(pin)
			data.player_input = pin
			player_racer = data
			if _camera != null:
				_camera.set_target(veh)
		else:
			var ai := AIRacerController.new()
			ai.name = "AIRacerController"
			ai.vehicle_path = NodePath("..")
			ai.ai_enabled = false
			veh.add_child(ai)
			ai.setup(
				veh,
				_track,
				float(profile["lane"]),
				float(profile["pace"]),
				1000 + slot * 97,
				Callable(self, "_reset_vehicle_to_track")
			)
			data.ai_controller = ai

		racers.append(data)


func _apply_livery_color(vehicle: VehicleController, col: Color) -> void:
	var body_mesh: MeshInstance3D = vehicle.get_node_or_null("VisualPivot/BodyRoot/BodyMesh") as MeshInstance3D
	if body_mesh != null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.42
		mat.metallic = 0.16
		body_mesh.material_override = mat


func _position_all_racers_on_grid() -> void:
	for r in racers:
		var grid_xf: Transform3D = _grid_transforms[r.grid_slot]
		r.completed_laps = 0
		r.checkpoints_cleared = 0
		r.finish_order = 0
		r.finish_time = -1.0
		r.is_wrong_way = false
		r.vehicle.control_input.clear()
		r.vehicle.nitro_amount = r.vehicle.nitro_capacity
		r.vehicle.perform_reset(grid_xf, true)
		var off: float = _track.get_closest_offset_world(r.vehicle.global_position)
		r.current_spline_offset = off
		r.last_valid_offset = off
		if r.ai_controller != null:
			r.ai_controller.reset_ai_state()
			r.ai_controller.ai_enabled = false
		if r.player_input != null:
			r.player_input.input_enabled = false

	_update_next_gate_highlight()
	if _camera != null:
		_camera.snap_to_target()


func start_countdown() -> void:
	_set_state(RaceState.COUNTDOWN)
	race_timer = 0.0
	_next_finish_order = 1
	_countdown_timer = countdown_duration_sec
	_last_countdown_label = ""
	_go_banner_timer = 0.0
	_set_controls_enabled(false)
	_emit_countdown_if_changed("3")


func restart_race() -> void:
	if get_tree().paused:
		get_tree().paused = false
	_position_all_racers_on_grid()
	_update_rankings()
	start_countdown()


func toggle_pause() -> void:
	if state == RaceState.RACING or state == RaceState.COUNTDOWN:
		get_tree().paused = true
		_set_state(RaceState.PAUSED)
	elif state == RaceState.PAUSED:
		get_tree().paused = false
		_set_state(RaceState.COUNTDOWN if _countdown_timer > 0.0 else RaceState.RACING)


func _set_state(new_state: RaceState) -> void:
	state = new_state
	emit_signal("state_changed", int(state))


func _set_controls_enabled(enabled: bool) -> void:
	for r in racers:
		if r.player_input != null:
			r.player_input.input_enabled = enabled
		if r.ai_controller != null:
			r.ai_controller.ai_enabled = enabled and (r.completed_laps < total_laps)


func _emit_countdown_if_changed(label: String) -> void:
	if label != _last_countdown_label:
		_last_countdown_label = label
		emit_signal("countdown_updated", label)


func _physics_process(delta: float) -> void:
	if delta <= 0.0 or _track == null:
		return

	match state:
		RaceState.COUNTDOWN:
			_countdown_timer -= delta
			# Hold all 6 vehicles parked cleanly on grid with handbrake (not reverse pedal)
			for r in racers:
				r.vehicle.control_input.throttle = 0.0
				r.vehicle.control_input.brake = 0.0
				r.vehicle.control_input.steer = 0.0
				r.vehicle.control_input.handbrake = true
				r.vehicle.control_input.nitro = false
			if _countdown_timer > 2.0:
				_emit_countdown_if_changed("3")
			elif _countdown_timer > 1.0:
				_emit_countdown_if_changed("2")
			elif _countdown_timer > 0.0:
				_emit_countdown_if_changed("1")
			else:
				for r in racers:
					r.vehicle.control_input.handbrake = false
				_emit_countdown_if_changed("GO!")
				_go_banner_timer = 0.9
				_set_state(RaceState.RACING)
				_set_controls_enabled(true)

		RaceState.RACING:
			race_timer += delta
			if _go_banner_timer > 0.0:
				_go_banner_timer -= delta
				if _go_banner_timer <= 0.0:
					_emit_countdown_if_changed("")
			_update_racer_progress()
			_update_rankings()

		RaceState.FINISHED:
			race_timer += delta
			# Let remaining AI racers finish their lap while cleanly braking already-finished cars to a stop
			for r in racers:
				if r.completed_laps >= total_laps:
					r.vehicle.control_input.throttle = 0.0
					r.vehicle.control_input.brake = 0.0
					r.vehicle.control_input.steer = 0.0
					r.vehicle.control_input.handbrake = true
					r.vehicle.control_input.nitro = false
			_update_racer_progress()
			_update_rankings()


func _update_racer_progress() -> void:
	var track_len: float = _track.get_track_length()
	for r in racers:
		var s: float = _track.get_closest_offset_world(r.vehicle.global_position)
		r.current_spline_offset = s

		# Compute continuous forward distance within the racer's current checkpoint segment
		var k: int = r.checkpoints_cleared
		if k <= 0:
			# Segment 0: Starting grid (near 6..32m) -> CP 0 (~145m)
			var seg_d: float = s
			if seg_d > track_len - 50.0:
				seg_d -= track_len
			r.segment_progress = seg_d
		elif k < total_checkpoints:
			var prev_off: float = gates[k - 1].spline_offset
			var seg_d: float = fposmod(s - prev_off, track_len)
			if seg_d > track_len * 0.65:
				seg_d -= track_len
			r.segment_progress = seg_d
		else:
			r.segment_progress = track_len

		# Track last valid upright spline offset for clean R reset (never advances past current segment)
		if r.vehicle.get_grounded_wheel_count() >= 3 and r.vehicle.global_basis.y.y > 0.85:
			r.last_valid_offset = s

		# Wrong-way detection for HUD accessibility feedback
		var xf: Transform3D = _track.sample_transform_at_offset(s)
		var track_fwd: Vector3 = -xf.basis.z
		var car_fwd: Vector3 = -r.vehicle.global_basis.z
		var moving_speed: float = r.vehicle.get_speed_mps()
		r.is_wrong_way = (
			r.completed_laps < total_laps
			and moving_speed > 2.5
			and car_fwd.dot(track_fwd) < -0.35
		)


func _update_rankings() -> void:
	var sorted: Array[RacerData] = racers.duplicate()
	sorted.sort_custom(func(a: RacerData, b: RacerData) -> bool:
		var a_fin: bool = a.finish_order > 0
		var b_fin: bool = b.finish_order > 0
		if a_fin != b_fin:
			return a_fin
		if a_fin and b_fin:
			return a.finish_order < b.finish_order
		if a.completed_laps != b.completed_laps:
			return a.completed_laps > b.completed_laps
		if a.checkpoints_cleared != b.checkpoints_cleared:
			return a.checkpoints_cleared > b.checkpoints_cleared
		if not is_equal_approx(a.segment_progress, b.segment_progress):
			return a.segment_progress > b.segment_progress
		return a.grid_slot < b.grid_slot
	)

	for idx in range(sorted.size()):
		sorted[idx].current_rank = idx + 1

	emit_signal("standings_updated", sorted)


func _on_vehicle_entered_gate(gate_index: int, vehicle: VehicleController) -> void:
	if state != RaceState.RACING and state != RaceState.FINISHED:
		return

	var racer: RacerData = _find_racer_by_vehicle(vehicle)
	if racer == null or racer.completed_laps >= total_laps:
		return

	# STRICT sequential checkpoint validation: cannot skip gates or loop finish line early!
	if gate_index != racer.checkpoints_cleared:
		return

	racer.checkpoints_cleared += 1
	racer.last_valid_offset = gates[gate_index].spline_offset

	if racer.is_player:
		emit_signal("player_checkpoint_cleared", racer.checkpoints_cleared, total_checkpoints)
		_update_next_gate_highlight()

	if racer.checkpoints_cleared >= total_checkpoints:
		racer.completed_laps += 1
		racer.finish_time = race_timer
		racer.finish_order = _next_finish_order
		_next_finish_order += 1

		if racer.ai_controller != null:
			racer.ai_controller.ai_enabled = false
		if racer.is_player:
			if racer.player_input != null:
				racer.player_input.input_enabled = false
			_update_rankings()
			_set_state(RaceState.FINISHED)
			emit_signal("race_finished", racer.current_rank, racer.finish_time, get_sorted_standings())


func _update_next_gate_highlight() -> void:
	var next_idx: int = player_racer.checkpoints_cleared if player_racer != null else 0
	for i in range(gates.size()):
		gates[i].set_highlighted_as_next(i == next_idx)


func _find_racer_by_vehicle(vehicle: VehicleController) -> RacerData:
	for r in racers:
		if r.vehicle == vehicle:
			return r
	return null


func _provide_track_reset_transform(vehicle: VehicleController) -> Transform3D:
	var racer: RacerData = _find_racer_by_vehicle(vehicle)
	if racer == null:
		return _track.get_reset_transform_for_offset(_track.get_closest_offset_world(vehicle.global_position))
	# Reset strictly upright on centerline at last_valid_offset (never advances checkpoint credit!)
	return _track.get_reset_transform_for_offset(racer.last_valid_offset, 0.0)


func _reset_vehicle_to_track(vehicle: VehicleController) -> void:
	var xf: Transform3D = _provide_track_reset_transform(vehicle)
	vehicle.perform_reset(xf, true)


func get_sorted_standings() -> Array[RacerData]:
	var sorted: Array[RacerData] = racers.duplicate()
	sorted.sort_custom(func(a: RacerData, b: RacerData) -> bool:
		return a.current_rank < b.current_rank
	)
	return sorted


func get_ai_racers() -> Array[RacerData]:
	var list: Array[RacerData] = []
	for r in racers:
		if not r.is_player:
			list.append(r)
	return list


static func format_race_time(seconds: float) -> String:
	var clamped: float = maxf(0.0, seconds)
	var mins: int = int(clamped) / 60
	var secs: int = int(clamped) % 60
	var centis: int = int(floor((clamped - floor(clamped)) * 100.0))
	return "%02d:%02d.%02d" % [mins, secs, centis]
