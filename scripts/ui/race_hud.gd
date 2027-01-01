class_name RaceHUD
extends CanvasLayer

## Full 1080p native Godot racing HUD (Section 11):
## Top-Left: Position (1/6..6/6), Top-Right: Lap + Checkpoint + Timer + Perf,
## Bottom-Left: Nitro Bar, Bottom-Right: Digital MPH Speedometer,
## Center: 3-2-1-GO Countdown, Checkpoint Toast, Wrong-Way Alert, Pause & Finish Overlays.

@export var race_manager_path: NodePath
@export var camera_path: NodePath

@onready var _rank_label: Label = $Root/TopLeft/Margin/VBox/RankLabel
@onready var _rank_sub_label: Label = $Root/TopLeft/Margin/VBox/RankSubLabel
@onready var _lap_label: Label = $Root/TopRight/Margin/VBox/LapLabel
@onready var _cp_label: Label = $Root/TopRight/Margin/VBox/CheckpointLabel
@onready var _timer_label: Label = $Root/TopRight/Margin/VBox/TimerLabel
@onready var _perf_label: Label = $Root/TopRight/Margin/VBox/PerfLabel
@onready var _nitro_label: Label = $Root/BottomLeft/Margin/VBox/NitroLabel
@onready var _nitro_bar: ProgressBar = $Root/BottomLeft/Margin/VBox/NitroBar
@onready var _speed_label: Label = $Root/BottomRight/Margin/VBox/SpeedLabel
@onready var _gear_label: Label = $Root/BottomRight/Margin/VBox/GearLabel
@onready var _countdown_label: Label = $Root/CenterBanner/CountdownLabel
@onready var _toast_label: Label = $Root/CenterBanner/ToastLabel
@onready var _wrong_way_label: Label = $Root/CenterBanner/WrongWayLabel

@onready var _pause_overlay: PanelContainer = $Root/PauseOverlay
@onready var _pause_resume_btn: Button = $Root/PauseOverlay/Margin/VBox/ResumeButton
@onready var _pause_restart_btn: Button = $Root/PauseOverlay/Margin/VBox/RestartButton
@onready var _reduced_motion_btn: Button = $Root/PauseOverlay/Margin/VBox/ReducedMotionButton

@onready var _finish_overlay: PanelContainer = $Root/FinishOverlay
@onready var _finish_rank_label: Label = $Root/FinishOverlay/Margin/VBox/FinishRankLabel
@onready var _finish_time_label: Label = $Root/FinishOverlay/Margin/VBox/FinishTimeLabel
@onready var _finish_board_label: Label = $Root/FinishOverlay/Margin/VBox/LeaderboardLabel
@onready var _finish_restart_btn: Button = $Root/FinishOverlay/Margin/VBox/RestartRaceButton

var _race_manager: RaceManager = null
var _camera: ChaseCamera = null
var _toast_timer: float = 0.0
var _last_rank: int = -1
var _rank_flash_timer: float = 0.0
var _max_frame_ms: float = 0.0
var _warmup_frames: int = 120


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_race_manager = get_node_or_null(race_manager_path) as RaceManager
	_camera = get_node_or_null(camera_path) as ChaseCamera

	if _pause_overlay != null:
		_pause_overlay.visible = false
	if _finish_overlay != null:
		_finish_overlay.visible = false
	if _toast_label != null:
		_toast_label.visible = false
	if _wrong_way_label != null:
		_wrong_way_label.visible = false

	if _pause_resume_btn != null:
		_pause_resume_btn.pressed.connect(_on_resume_pressed)
	if _pause_restart_btn != null:
		_pause_restart_btn.pressed.connect(_on_restart_pressed)
	if _finish_restart_btn != null:
		_finish_restart_btn.pressed.connect(_on_restart_pressed)
	if _reduced_motion_btn != null:
		_reduced_motion_btn.pressed.connect(_on_toggle_reduced_motion)

	if _race_manager != null:
		_race_manager.countdown_updated.connect(_on_countdown_updated)
		_race_manager.player_checkpoint_cleared.connect(_on_player_checkpoint_cleared)
		_race_manager.state_changed.connect(_on_state_changed)
		_race_manager.race_finished.connect(_on_race_finished)

	_refresh_reduced_motion_label()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") and not event.is_echo():
		if _race_manager != null and _race_manager.state != RaceManager.RaceState.FINISHED:
			_race_manager.toggle_pause()
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		_on_toggle_reduced_motion()


func _on_resume_pressed() -> void:
	if _race_manager != null and _race_manager.state == RaceManager.RaceState.PAUSED:
		_race_manager.toggle_pause()


func _on_restart_pressed() -> void:
	if _finish_overlay != null:
		_finish_overlay.visible = false
	if _pause_overlay != null:
		_pause_overlay.visible = false
	_last_rank = -1
	_max_frame_ms = 0.0
	_warmup_frames = 60
	if _race_manager != null:
		_race_manager.restart_race()


func _on_toggle_reduced_motion() -> void:
	if _camera != null:
		_camera.reduced_camera_motion = not _camera.reduced_camera_motion
		_refresh_reduced_motion_label()


func _refresh_reduced_motion_label() -> void:
	if _reduced_motion_btn != null:
		var enabled: bool = (_camera != null and _camera.reduced_camera_motion)
		_reduced_motion_btn.text = "Reduced Camera Motion [M]: %s" % ("ON" if enabled else "OFF")


func _on_countdown_updated(text_val: String) -> void:
	if _countdown_label == null:
		return
	_countdown_label.text = text_val
	_countdown_label.visible = not text_val.is_empty()
	if text_val == "GO!":
		_countdown_label.modulate = Color(0.32, 1.0, 0.45)
	else:
		_countdown_label.modulate = Color(1.0, 0.85, 0.22)


func _on_player_checkpoint_cleared(cleared: int, total: int) -> void:
	if _toast_label == null:
		return
	if cleared < total:
		_toast_label.text = "CHECKPOINT  %d / %d" % [cleared, total]
		_toast_label.visible = true
		_toast_timer = 1.35


func _on_state_changed(new_state: int) -> void:
	if _pause_overlay != null:
		_pause_overlay.visible = (new_state == RaceManager.RaceState.PAUSED)
	if _finish_overlay != null and new_state != RaceManager.RaceState.FINISHED:
		_finish_overlay.visible = false


func _on_race_finished(player_rank: int, player_time: float, standings: Array) -> void:
	if _finish_overlay == null:
		return
	_finish_overlay.visible = true
	if _countdown_label != null:
		_countdown_label.visible = false
	if _wrong_way_label != null:
		_wrong_way_label.visible = false
	if _finish_rank_label != null:
		_finish_rank_label.text = "FINISHED  %s  (%d / 6)" % [_ordinal(player_rank), player_rank]
	if _finish_time_label != null:
		_finish_time_label.text = "TIME:  %s" % RaceManager.format_race_time(player_time)
	if _finish_board_label != null:
		var lines: PackedStringArray = PackedStringArray()
		for r in standings:
			var t_str: String = RaceManager.format_race_time(r.finish_time) if r.finish_time >= 0.0 else "RACING"
			var marker: String = "  <-- YOU" if r.is_player else ""
			lines.append("%d. %-14s  %s%s" % [r.current_rank, r.display_name, t_str, marker])
		_finish_board_label.text = "\n".join(lines)


func _process(delta: float) -> void:
	var frame_ms: float = delta * 1000.0
	if _warmup_frames > 0:
		_warmup_frames -= 1
	else:
		_max_frame_ms = maxf(_max_frame_ms, frame_ms)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false

	if _rank_flash_timer > 0.0:
		_rank_flash_timer -= delta
		if _rank_label != null:
			_rank_label.modulate = Color(1.0, 0.90, 0.30).lerp(Color.WHITE, 1.0 - clampf(_rank_flash_timer / 0.55, 0.0, 1.0))

	if _perf_label != null:
		_perf_label.text = "%.0f FPS  |  %.1f ms  (Max %.1f)" % [Engine.get_frames_per_second(), frame_ms, _max_frame_ms]

	if _race_manager == null or _race_manager.player_racer == null:
		return

	var pr: RaceManager.RacerData = _race_manager.player_racer
	var veh: VehicleController = pr.vehicle

	# Top-Left: Position (1/6 .. 6/6)
	if _rank_label != null:
		if _last_rank != -1 and pr.current_rank != _last_rank:
			_rank_flash_timer = 0.55
		_last_rank = pr.current_rank
		_rank_label.text = "%d / 6" % pr.current_rank
	if _rank_sub_label != null:
		_rank_sub_label.text = "POS  (%s)" % _ordinal(pr.current_rank)

	# Top-Right: Lap, Checkpoint, Timer
	if _lap_label != null:
		var shown_lap: int = mini(pr.completed_laps + 1, _race_manager.total_laps)
		_lap_label.text = "LAP  %d / %d" % [shown_lap, _race_manager.total_laps]
	if _cp_label != null:
		_cp_label.text = "CP  %d / %d" % [pr.checkpoints_cleared, _race_manager.total_checkpoints]
	if _timer_label != null:
		var shown_time: float = pr.finish_time if pr.finish_time >= 0.0 else _race_manager.race_timer
		_timer_label.text = RaceManager.format_race_time(shown_time)

	# Bottom-Left: Nitro Bar
	var nitro_pct: float = veh.get_nitro_ratio() * 100.0
	if _nitro_bar != null:
		_nitro_bar.value = nitro_pct
		_nitro_bar.modulate = Color(0.25, 0.88, 1.0) if veh.is_nitro_engaged else Color(1.0, 0.65, 0.18)
	if _nitro_label != null:
		_nitro_label.text = "NITRO  %3d%%%s" % [int(round(nitro_pct)), "  [BOOST]" if veh.is_nitro_engaged else ""]

	# Bottom-Right: Digital MPH Speedometer
	var mph: float = veh.get_speed_mph()
	var fwd_mps: float = veh.get_forward_speed_mps()
	if _speed_label != null:
		_speed_label.text = "%3d MPH" % int(round(mph))
	if _gear_label != null:
		var state_tag: String = "REV" if fwd_mps < -0.6 else ("DRIFT" if veh.is_handbrake_engaged else ("NITRO" if veh.is_nitro_engaged else "DRIVE"))
		_gear_label.text = "%s   |   [R] RESET" % state_tag

	# Center Wrong-Way Indicator (high contrast, legible with audio muted)
	if _wrong_way_label != null:
		_wrong_way_label.visible = (_race_manager.state == RaceManager.RaceState.RACING and pr.is_wrong_way)


func _ordinal(n: int) -> String:
	match n:
		1: return "1ST"
		2: return "2ND"
		3: return "3RD"
		_: return "%dTH" % n
