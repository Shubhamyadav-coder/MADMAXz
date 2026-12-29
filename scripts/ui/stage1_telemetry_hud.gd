class_name Stage1TelemetryHUD
extends CanvasLayer

## Stage 1 greybox HUD: live speedometer, nitro bar, suspension telemetry,
## frame-time monitor, Reduced Camera Motion toggle (M), and Pause menu (Esc).

@export var vehicle_path: NodePath
@export var camera_path: NodePath

@onready var _speed_label: Label = $Root/BottomRight/VBox/SpeedLabel
@onready var _speed_sub_label: Label = $Root/BottomRight/VBox/SubLabel
@onready var _nitro_bar: ProgressBar = $Root/BottomLeft/VBox/NitroBar
@onready var _nitro_label: Label = $Root/BottomLeft/VBox/NitroLabel
@onready var _telemetry_label: Label = $Root/TopLeft/VBox/TelemetryLabel
@onready var _perf_label: Label = $Root/TopRight/VBox/PerfLabel
@onready var _pause_overlay: PanelContainer = $Root/PauseOverlay
@onready var _resume_btn: Button = $Root/PauseOverlay/Margin/VBox/ResumeButton
@onready var _reset_btn: Button = $Root/PauseOverlay/Margin/VBox/ResetButton

var _vehicle: VehicleController = null
var _camera: ChaseCamera = null
var _max_frame_ms: float = 0.0
var _frame_warmup_frames: int = 120


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not vehicle_path.is_empty():
		_vehicle = get_node_or_null(vehicle_path) as VehicleController
	if not camera_path.is_empty():
		_camera = get_node_or_null(camera_path) as ChaseCamera
	if _pause_overlay != null:
		_pause_overlay.visible = false
	if _resume_btn != null:
		_resume_btn.pressed.connect(_toggle_pause)
	if _reset_btn != null:
		_reset_btn.pressed.connect(_on_reset_pressed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") and not event.is_echo():
		_toggle_pause()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		if _camera != null:
			_camera.reduced_camera_motion = not _camera.reduced_camera_motion


func _toggle_pause() -> void:
	var paused: bool = not get_tree().paused
	get_tree().paused = paused
	if _pause_overlay != null:
		_pause_overlay.visible = paused


func _on_reset_pressed() -> void:
	if _vehicle != null:
		_vehicle.perform_reset()
	if get_tree().paused:
		_toggle_pause()


func _process(delta: float) -> void:
	var frame_ms: float = delta * 1000.0
	if _frame_warmup_frames > 0:
		_frame_warmup_frames -= 1
	else:
		_max_frame_ms = maxf(_max_frame_ms, frame_ms)

	if _perf_label != null:
		var fps: float = Engine.get_frames_per_second()
		_perf_label.text = "FPS: %3.0f | Frame: %5.2f ms\nPeak Spike: %5.2f ms" % [fps, frame_ms, _max_frame_ms]

	if _vehicle == null:
		return

	var mph: float = _vehicle.get_speed_mph()
	var fwd_mps: float = _vehicle.get_forward_speed_mps()
	if _speed_label != null:
		_speed_label.text = "%3d MPH" % int(round(mph))
	if _speed_sub_label != null:
		var gear: String = "REV" if fwd_mps < -0.5 else ("DRIFT" if _vehicle.is_handbrake_engaged else ("NITRO" if _vehicle.is_nitro_engaged else "FWD"))
		_speed_sub_label.text = "%5.1f m/s  |  %s" % [fwd_mps, gear]

	var nitro_pct: float = _vehicle.get_nitro_ratio() * 100.0
	if _nitro_bar != null:
		_nitro_bar.value = nitro_pct
	if _nitro_label != null:
		_nitro_label.text = "NITRO: %3d%%%s" % [int(round(nitro_pct)), " [BOOST]" if _vehicle.is_nitro_engaged else ""]

	if _telemetry_label != null:
		var comps: Array[float] = _vehicle.get_wheel_compressions()
		var fl: float = comps[0] if comps.size() > 0 else 0.0
		var fr: float = comps[1] if comps.size() > 1 else 0.0
		var rl: float = comps[2] if comps.size() > 2 else 0.0
		var rr: float = comps[3] if comps.size() > 3 else 0.0
		var cam_mode: String = "REDUCED" if (_camera != null and _camera.reduced_camera_motion) else "DYNAMIC"
		_telemetry_label.text = (
			"STAGE 1 — GREYBOX PHYSICS\n"
			+ "Grounded: %d/4  |  Roll: %+4.1f°  Pitch: %+4.1f°\n" % [_vehicle.get_grounded_wheel_count(), _vehicle.get_roll_degrees(), _vehicle.get_pitch_degrees()]
			+ "Susp (m): FL %.2f  FR %.2f  RL %.2f  RR %.2f\n" % [fl, fr, rl, rr]
			+ "Camera [M]: %s  |  Steer: %+4.1f°" % [cam_mode, rad_to_deg(_vehicle.current_steer_angle)]
		)
