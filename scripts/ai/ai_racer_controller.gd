class_name AIRacerController
extends Node

## Waypoint + curvature-braking + avoidance AI controller driving the exact same
## VehicleController via VehicleInput. Zero teleportation or fake rubber-banding.

const AVOIDANCE_MASK: int = 6  # Layer 2 (world_obstacles) + Layer 3 (vehicles)

@export var vehicle_path: NodePath = ^".."
@export var ai_enabled: bool = false
@export var preferred_lane_offset: float = 0.0  # meters from centerline (-3.5..+3.5)
@export var pace_factor: float = 1.0            # subtle per-AI pace personality (0.93..1.03)
@export var corner_aggression: float = 1.0      # slightly different corner entry speeds
@export var look_ahead_min: float = 10.0
@export var look_ahead_max: float = 25.0
@export var stuck_timeout_sec: float = 2.8

var _vehicle: VehicleController = null
var _track: TrackSplineGenerator = null
var _reset_callback: Callable = Callable()

var _dynamic_lane_offset: float = 0.0
var _lane_shift_timer: float = 0.0
var _stuck_timer: float = 0.0
var _flipped_timer: float = 0.0
var _last_progress_offset: float = 0.0
var _recovery_count: int = 0
var _rng := RandomNumberGenerator.new()


func setup(vehicle: VehicleController, track: TrackSplineGenerator, lane_offset: float, pace: float, seed_val: int, reset_cb: Callable = Callable()) -> void:
	_vehicle = vehicle
	_track = track
	preferred_lane_offset = lane_offset
	_dynamic_lane_offset = lane_offset
	pace_factor = pace
	corner_aggression = clampf(0.92 + (pace - 0.93) * 1.4, 0.90, 1.08)
	_reset_callback = reset_cb
	_rng.seed = seed_val
	reset_ai_state()


func _ready() -> void:
	if _vehicle == null:
		var node: Node = get_node_or_null(vehicle_path)
		if node is VehicleController:
			_vehicle = node as VehicleController


func reset_ai_state() -> void:
	_dynamic_lane_offset = preferred_lane_offset
	_lane_shift_timer = _rng.randf_range(2.5, 5.5)
	_stuck_timer = 0.0
	_flipped_timer = 0.0
	if _vehicle != null and _track != null:
		_last_progress_offset = _track.get_closest_offset_world(_vehicle.global_position)
	if _vehicle != null:
		_vehicle.control_input.clear()


func get_recovery_count() -> int:
	return _recovery_count


func _physics_process(delta: float) -> void:
	if _vehicle == null or _track == null or delta <= 0.0:
		return

	var inp: VehicleInput = _vehicle.control_input
	if not ai_enabled:
		inp.throttle = 0.0
		inp.brake = 0.0
		inp.steer = 0.0
		inp.handbrake = false
		inp.nitro = false
		inp.reset = false
		return

	var current_offset: float = _track.get_closest_offset_world(_vehicle.global_position)
	var forward_speed: float = _vehicle.get_forward_speed_mps()
	var abs_speed: float = absf(forward_speed)

	# 1) Stuck / flipped recovery check (uses clean track reset, never teleports forward)
	if _check_and_handle_stuck(delta, current_offset):
		return

	# 2) Periodic gentle lane personality variation + active car/wall avoidance shift
	_lane_shift_timer -= delta
	if _lane_shift_timer <= 0.0:
		_lane_shift_timer = _rng.randf_range(3.0, 6.0)
		_dynamic_lane_offset = clampf(preferred_lane_offset + _rng.randf_range(-1.2, 1.2), -3.8, 3.8)

	var avoidance_shift: float = _compute_avoidance_shift(current_offset)
	var target_lane: float = clampf(_dynamic_lane_offset + avoidance_shift, -4.4, 4.4)

	# 3) Dynamic look-ahead point along closed spline
	var look_ahead: float = clampf(look_ahead_min + abs_speed * 0.48, look_ahead_min, look_ahead_max)
	var target_offset: float = _track.wrap_offset(current_offset + look_ahead)
	var target_xf: Transform3D = _track.sample_transform_at_offset(target_offset)
	var target_world: Vector3 = target_xf.origin + target_xf.basis.x * target_lane

	# Convert target into vehicle local coordinates (-Z forward, +X right, -X left)
	var local_target: Vector3 = _vehicle.to_local(target_world)
	var angle_to_target: float = atan2(-local_target.x, maxf(-local_target.z, 0.5))
	# +1.0 = steer left (+Y yaw), -1.0 = steer right (-Y yaw)
	var steer_gain: float = 1.85
	var raw_steer: float = clampf(angle_to_target * steer_gain, -1.0, 1.0)
	inp.steer = raw_steer

	# 4) Upcoming corner curvature speed regulation
	var curve_near: float = _track.get_curvature_ahead(current_offset, 24.0)
	var curve_far: float = _track.get_curvature_ahead(current_offset, 48.0)
	var curve_severity: float = maxf(curve_near, curve_far * 0.85)

	var max_cruise: float = _vehicle.max_speed_mps * pace_factor
	var corner_ratio: float = clampf(curve_severity / 1.25, 0.0, 1.0)
	var min_hairpin_speed: float = 11.5 * corner_aggression
	var target_speed: float = lerpf(max_cruise, min_hairpin_speed, pow(corner_ratio, 0.78))

	# Slow slightly if badly misaligned with spline heading
	if absf(angle_to_target) > 0.55:
		target_speed = minf(target_speed, 13.5)

	# 5) Throttle, Braking, Handbrake & Nitro decisions
	if forward_speed > target_speed + 3.0:
		inp.throttle = 0.0
		inp.brake = clampf((forward_speed - target_speed) / 8.0, 0.25, 1.0)
		inp.handbrake = (curve_severity > 0.85 and absf(raw_steer) > 0.75 and forward_speed > 15.0)
		inp.nitro = false
	elif forward_speed > target_speed + 0.6:
		inp.throttle = 0.25
		inp.brake = 0.0
		inp.handbrake = false
		inp.nitro = false
	else:
		var speed_gap: float = clampf((target_speed - forward_speed) / 6.0, 0.45, 1.0)
		inp.throttle = speed_gap
		inp.brake = 0.0
		inp.handbrake = false
		# Use nitro on clear straights when aligned and meter has healthy charge
		var on_straight: bool = curve_far < 0.22 and absf(raw_steer) < 0.22 and forward_speed > 14.0
		inp.nitro = on_straight and _vehicle.get_nitro_ratio() > 0.35


func _compute_avoidance_shift(current_offset: float) -> float:
	var world: World3D = _vehicle.get_world_3d()
	if world == null:
		return 0.0
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return 0.0

	var origin: Vector3 = _vehicle.global_position + _vehicle.global_basis.y * 0.45
	var fwd: Vector3 = -_vehicle.global_basis.z
	var left_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(22.0))
	var right_dir: Vector3 = fwd.rotated(Vector3.UP, deg_to_rad(-22.0))
	var exclude: Array[RID] = [_vehicle.get_rid()]

	var hit_c: Dictionary = _cast_ray(space, origin, origin + fwd * 12.5, exclude)
	var hit_l: Dictionary = _cast_ray(space, origin, origin + left_dir * 9.5, exclude)
	var hit_r: Dictionary = _cast_ray(space, origin, origin + right_dir * 9.5, exclude)

	var shift: float = 0.0
	if not hit_l.is_empty():
		shift += 2.2  # Wall/car on left -> nudge right (+X)
	if not hit_r.is_empty():
		shift -= 2.2  # Wall/car on right -> nudge left (-X)
	if not hit_c.is_empty():
		# Car directly ahead -> pick whichever side is clearer (or toward road center)
		if hit_l.is_empty() and not hit_r.is_empty():
			shift -= 3.2
		elif hit_r.is_empty() and not hit_l.is_empty():
			shift += 3.2
		else:
			var lat: float = _track.get_signed_lateral_offset(_vehicle.global_position, current_offset)
			shift += (-3.0 if lat >= 0.0 else 3.0)
	return shift


func _cast_ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, exclude: Array[RID]) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, AVOIDANCE_MASK)
	q.exclude = exclude
	q.collide_with_areas = false
	q.collide_with_bodies = true
	return space.intersect_ray(q)


func _check_and_handle_stuck(delta: float, current_offset: float) -> bool:
	var track_len: float = _track.get_track_length()
	var delta_s: float = current_offset - _last_progress_offset
	if delta_s < -track_len * 0.5:
		delta_s += track_len
	elif delta_s > track_len * 0.5:
		delta_s -= track_len

	if delta_s > 1.2:
		_last_progress_offset = current_offset
		_stuck_timer = 0.0
	else:
		_stuck_timer += delta

	if _vehicle.global_basis.y.y < 0.35:
		_flipped_timer += delta
	else:
		_flipped_timer = 0.0

	if _stuck_timer >= stuck_timeout_sec or _flipped_timer >= 1.25:
		_stuck_timer = 0.0
		_flipped_timer = 0.0
		_recovery_count += 1
		if _reset_callback.is_valid():
			_reset_callback.call(_vehicle)
		else:
			var safe_xf: Transform3D = _track.get_reset_transform_for_offset(_last_progress_offset, clampf(preferred_lane_offset, -2.5, 2.5))
			_vehicle.perform_reset(safe_xf, true)
		_last_progress_offset = _track.get_closest_offset_world(_vehicle.global_position)
		return true
	return false
