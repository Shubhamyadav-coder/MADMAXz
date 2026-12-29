class_name ChaseCamera
extends Camera3D

## Spring-damped third-person chase camera with velocity-aligned heading,
## turn look-ahead, subtle nitro FOV response, wall obstruction avoidance,
## and Reduced Camera Motion accessibility support.

const OBSTRUCTION_MASK: int = 3  # Layer 1 (world_drivable) + Layer 2 (world_obstacles) ONLY

@export var target_path: NodePath
@export var follow_distance: float = 6.4
@export var follow_height: float = 2.55
@export var look_at_height: float = 1.15
@export var position_smooth_speed: float = 10.5
@export var heading_smooth_speed: float = 6.2
@export var turn_look_ahead_distance: float = 1.8
@export var speed_pullback_max: float = 0.85
@export var base_fov: float = 70.0
@export var speed_fov_max_add: float = 4.5
@export var nitro_fov_add: float = 7.5
@export var fov_smooth_speed: float = 6.5
@export var collision_margin: float = 0.45
@export var reduced_camera_motion: bool = false

var _target: VehicleController = null
var _smoothed_heading: Vector3 = Vector3.FORWARD
var _smoothed_look_ahead: float = 0.0
var _initialized: bool = false


func _ready() -> void:
	fov = base_fov
	set_target_from_path()


func set_target_from_path() -> void:
	if target_path.is_empty():
		return
	var node: Node = get_node_or_null(target_path)
	if node is VehicleController:
		set_target(node as VehicleController)


func set_target(vehicle: VehicleController) -> void:
	_target = vehicle
	_initialized = false
	if _target != null:
		snap_to_target()


func snap_to_target() -> void:
	if _target == null:
		return
	var fwd: Vector3 = _get_flat_forward(_target)
	_smoothed_heading = fwd
	_smoothed_look_ahead = 0.0
	var pivot: Vector3 = _target.global_position + Vector3(0.0, look_at_height, 0.0)
	var desired_pos: Vector3 = _target.global_position - _smoothed_heading * follow_distance + Vector3(0.0, follow_height, 0.0)
	global_position = _resolve_obstruction(pivot, desired_pos)
	look_at(pivot + _smoothed_heading * 3.0, Vector3.UP)
	fov = base_fov
	_initialized = true


func _physics_process(delta: float) -> void:
	if _target == null or delta <= 0.0:
		return
	if not _initialized:
		snap_to_target()
		return

	var chassis_fwd: Vector3 = _get_flat_forward(_target)
	var flat_vel: Vector3 = Vector3(_target.linear_velocity.x, 0.0, _target.linear_velocity.z)
	var flat_speed: float = flat_vel.length()
	var forward_speed: float = _target.get_forward_speed_mps()

	# Align camera heading toward velocity when driving forward; stay behind car when slow/reversing
	var desired_heading: Vector3 = chassis_fwd
	if forward_speed > 3.5 and flat_speed > 3.5:
		var vel_dir: Vector3 = flat_vel / flat_speed
		var blend: float = clampf((forward_speed - 3.5) / 14.0, 0.0, 0.72)
		desired_heading = chassis_fwd.lerp(vel_dir, blend).normalized()

	var heading_alpha: float = 1.0 - exp(-heading_smooth_speed * delta)
	_smoothed_heading = _smoothed_heading.slerp(desired_heading, heading_alpha).normalized()

	var speed_ratio: float = clampf(flat_speed / maxf(_target.max_speed_mps, 1.0), 0.0, 1.3)
	var pullback: float = 0.0 if reduced_camera_motion else (speed_pullback_max * minf(speed_ratio, 1.0))
	if not reduced_camera_motion and _target.is_nitro_engaged:
		pullback += 0.45

	var right_vec: Vector3 = Vector3.UP.cross(_smoothed_heading).normalized()
	# Note: steer > 0 is left (+right_vec is left in cross(UP, -Z) = -X)
	var target_look_ahead: float = 0.0
	if not reduced_camera_motion:
		target_look_ahead = clampf(_target.control_input.steer, -1.0, 1.0) * turn_look_ahead_distance * minf(speed_ratio + 0.25, 1.0)
	_smoothed_look_ahead = lerpf(_smoothed_look_ahead, target_look_ahead, 1.0 - exp(-5.0 * delta))

	var pivot: Vector3 = _target.global_position + Vector3(0.0, look_at_height, 0.0)
	var desired_pos: Vector3 = _target.global_position - _smoothed_heading * (follow_distance + pullback) + Vector3(0.0, follow_height, 0.0)
	var safe_pos: Vector3 = _resolve_obstruction(pivot, desired_pos)

	var pos_alpha: float = 1.0 - exp(-position_smooth_speed * delta)
	global_position = global_position.lerp(safe_pos, pos_alpha)

	var look_target: Vector3 = pivot + _smoothed_heading * 3.5 + right_vec * _smoothed_look_ahead
	if global_position.distance_squared_to(look_target) > 0.01:
		look_at(look_target, Vector3.UP)

	var target_fov: float = base_fov
	if not reduced_camera_motion:
		target_fov += speed_fov_max_add * minf(speed_ratio, 1.0)
		if _target.is_nitro_engaged:
			target_fov += nitro_fov_add
	fov = lerpf(fov, target_fov, 1.0 - exp(-fov_smooth_speed * delta))


func _get_flat_forward(vehicle: Node3D) -> Vector3:
	var fwd: Vector3 = -vehicle.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return Vector3.FORWARD
	return fwd.normalized()


func _resolve_obstruction(pivot: Vector3, desired_pos: Vector3) -> Vector3:
	var world: World3D = get_world_3d()
	if world == null:
		return desired_pos
	var space_state: PhysicsDirectSpaceState3D = world.direct_space_state
	if space_state == null:
		return desired_pos

	var query := PhysicsRayQueryParameters3D.create(pivot, desired_pos, OBSTRUCTION_MASK)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var pulled: Vector3 = hit_pos + hit_normal * collision_margin
		# Keep at least 1.5m from pivot so we never invert inside the car
		var to_pulled: Vector3 = pulled - pivot
		if to_pulled.length() < 1.5 and to_pulled.length() > 0.01:
			pulled = pivot + to_pulled.normalized() * 1.5
		return pulled
	return desired_pos
