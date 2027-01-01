class_name VehicleController
extends RigidBody3D

## Custom 4-raycast 3D arcade off-road vehicle physics controller.
## Shared identically by Player and all AI racers via the decoupled VehicleInput contract.

const MPS_TO_MPH: float = 2.23694
const DRIVABLE_COLLISION_MASK: int = 1  # Layer 1 (world_drivable) ONLY

# --- Suspension & Geometry ---
@export_group("Suspension")
@export var suspension_rest_length: float = 0.56
@export var min_wheel_offset: float = 0.10
@export var wheel_radius: float = 0.39
@export var spring_stiffness: float = 26000.0
@export var spring_damping: float = 3400.0
@export var bump_stop_stiffness: float = 18000.0
@export var anti_roll_stiffness: float = 7500.0
@export var tire_force_height_offset: float = 0.22

# --- Engine, Braking & Speed ---
@export_group("Powertrain")
@export var max_engine_force: float = 14800.0
@export var max_speed_mps: float = 34.0  # ~76 mph base top speed
@export var max_reverse_speed_mps: float = 12.0  # ~27 mph reverse
@export var brake_force: float = 18500.0
@export var reverse_force: float = 9500.0
@export var handbrake_brake_force: float = 7200.0
@export var rolling_resistance: float = 240.0
@export var aero_drag: float = 1.65
@export var front_drive_bias: float = 0.38  # 38% front / 62% rear AWD off-road feel

# --- Steering & Tire Grip ---
@export_group("Steering & Grip")
@export var max_steer_angle_deg: float = 31.0
@export var min_steer_angle_deg: float = 11.5
@export var steer_speed_factor: float = 0.75
@export var steer_response_rate: float = 9.5
@export var steer_return_rate: float = 12.0
@export var front_lateral_grip: float = 9.2
@export var rear_lateral_grip: float = 8.8
@export var max_lateral_force_per_wheel: float = 6400.0
@export var handbrake_rear_grip_factor: float = 0.28
@export var handbrake_grip_recovery_rate: float = 4.2
@export var surface_grip_multiplier: float = 1.0

# --- Nitro Boost ---
@export_group("Nitro")
@export var nitro_force_multiplier: float = 1.68
@export var nitro_top_speed_multiplier: float = 1.24  # ~94 mph with nitro
@export var nitro_capacity: float = 100.0
@export var nitro_drain_rate: float = 34.0
@export var nitro_regen_rate: float = 11.0
@export var nitro_regen_delay: float = 1.25
@export var nitro_min_engage_threshold: float = 4.0

# --- Stability & Reset ---
@export_group("Stability & Reset")
@export var custom_center_of_mass: Vector3 = Vector3(0.0, -0.28, 0.05)
@export var air_angular_damping: float = 1.8
@export var air_upright_torque: float = 450.0
@export var reset_height_offset: float = 0.45

# Public control contract written by PlayerInput or AIRacerController
var control_input: VehicleInput = VehicleInput.new()
# Optional callback returning a Track-aligned Transform3D when Reset (R) is triggered
var custom_reset_provider: Callable = Callable()

# Runtime telemetry state
var current_steer_angle: float = 0.0
var nitro_amount: float = 100.0
var is_nitro_engaged: bool = false
var is_handbrake_engaged: bool = false
var grounded_wheel_count: int = 0
var last_safe_transform: Transform3D = Transform3D.IDENTITY

# Internal wheel data (Order: FL, FR, RL, RR)
var _wheel_raycasts: Array[RayCast3D] = []
var _wheel_visuals: Array[WheelVisual] = []
var _wheel_is_front: Array[bool] = [true, true, false, false]
var _prev_compressions: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _curr_compressions: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_grounded: Array[bool] = [false, false, false, false]
var _wheel_hit_points: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _wheel_hit_normals: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]

var _rear_grip_blend: float = 1.0
var _nitro_regen_timer: float = 0.0
var _nitro_locked_empty: bool = false
var _safe_pose_timer: float = 0.0


func _ready() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = custom_center_of_mass
	nitro_amount = nitro_capacity
	last_safe_transform = global_transform

	_cache_wheel_nodes()
	_configure_raycasts()


func _cache_wheel_nodes() -> void:
	_wheel_raycasts.clear()
	_wheel_visuals.clear()
	var names: Array[String] = ["FL", "FR", "RL", "RR"]
	for wheel_name in names:
		var ray: RayCast3D = get_node_or_null("SuspensionMounts/Ray_" + wheel_name) as RayCast3D
		var vis: WheelVisual = get_node_or_null("VisualPivot/Wheels/Wheel_" + wheel_name) as WheelVisual
		if ray != null:
			_wheel_raycasts.append(ray)
		if vis != null:
			vis.wheel_radius = wheel_radius
			vis.is_steerable = wheel_name.begins_with("F")
			_wheel_visuals.append(vis)


func _configure_raycasts() -> void:
	var max_ray_len: float = suspension_rest_length + wheel_radius
	for ray in _wheel_raycasts:
		ray.enabled = true
		ray.collision_mask = DRIVABLE_COLLISION_MASK
		ray.exclude_parent = true
		ray.hit_back_faces = false
		ray.hit_from_inside = false
		ray.target_position = Vector3(0.0, -max_ray_len, 0.0)


func _physics_process(delta: float) -> void:
	if delta <= 0.0:
		return

	if control_input.consume_reset():
		perform_reset()
		return

	_update_steering(delta)
	_update_nitro(delta)
	_update_handbrake_grip(delta)
	_simulate_suspension_and_tires(delta)
	_apply_aerodynamics_and_air_stability(delta)
	_record_safe_pose(delta)


func _update_steering(delta: float) -> void:
	var forward_speed: float = absf(get_forward_speed_mps())
	var speed_ratio: float = clampf(forward_speed / maxf(max_speed_mps, 1.0), 0.0, 1.0)
	var curved_ratio: float = pow(speed_ratio, steer_speed_factor)
	var max_angle_rad: float = deg_to_rad(lerpf(max_steer_angle_deg, min_steer_angle_deg, curved_ratio))

	var target_steer: float = clampf(control_input.steer, -1.0, 1.0) * max_angle_rad
	var rate: float = steer_response_rate if absf(control_input.steer) > 0.05 else steer_return_rate
	current_steer_angle = move_toward(current_steer_angle, target_steer, rate * delta)


func _update_nitro(delta: float) -> void:
	var wants_nitro: bool = control_input.nitro and control_input.throttle > 0.05
	if nitro_amount <= 0.01:
		_nitro_locked_empty = true
	elif nitro_amount >= nitro_min_engage_threshold:
		_nitro_locked_empty = false

	if wants_nitro and not _nitro_locked_empty and nitro_amount > 0.0:
		is_nitro_engaged = true
		nitro_amount = maxf(0.0, nitro_amount - nitro_drain_rate * delta)
		_nitro_regen_timer = nitro_regen_delay
		if nitro_amount <= 0.01:
			is_nitro_engaged = false
			_nitro_locked_empty = true
	else:
		is_nitro_engaged = false
		if _nitro_regen_timer > 0.0:
			_nitro_regen_timer = maxf(0.0, _nitro_regen_timer - delta)
		else:
			nitro_amount = minf(nitro_capacity, nitro_amount + nitro_regen_rate * delta)


func _update_handbrake_grip(delta: float) -> void:
	is_handbrake_engaged = control_input.handbrake
	var target_blend: float = handbrake_rear_grip_factor if is_handbrake_engaged else 1.0
	if is_handbrake_engaged:
		_rear_grip_blend = move_toward(_rear_grip_blend, target_blend, 14.0 * delta)
	else:
		_rear_grip_blend = move_toward(_rear_grip_blend, target_blend, handbrake_grip_recovery_rate * delta)


func _simulate_suspension_and_tires(delta: float) -> void:
	var wheel_count: int = _wheel_raycasts.size()
	if wheel_count == 0:
		return

	var max_ray_len: float = suspension_rest_length + wheel_radius
	var chassis_up: Vector3 = global_basis.y
	var chassis_forward: Vector3 = -global_basis.z
	var forward_speed: float = linear_velocity.dot(chassis_forward)
	grounded_wheel_count = 0

	var susp_forces: Array[float] = [0.0, 0.0, 0.0, 0.0]

	# Pass 1: Raycast each wheel, compute compression, visual offset, and spring/damper force.
	for i in range(wheel_count):
		var ray: RayCast3D = _wheel_raycasts[i]
		ray.target_position = Vector3(0.0, -max_ray_len, 0.0)
		ray.force_raycast_update()

		var mount_global: Vector3 = ray.global_position
		var wheel_dist: float = suspension_rest_length

		if ray.is_colliding():
			var hit_point: Vector3 = ray.get_collision_point()
			var hit_normal: Vector3 = ray.get_collision_normal()
			var hit_dist: float = mount_global.distance_to(hit_point)

			if hit_dist <= max_ray_len + 0.001:
				_wheel_grounded[i] = true
				_wheel_hit_points[i] = hit_point
				_wheel_hit_normals[i] = hit_normal
				grounded_wheel_count += 1

				wheel_dist = clampf(hit_dist - wheel_radius, min_wheel_offset, suspension_rest_length)
				var compression: float = clampf(suspension_rest_length - wheel_dist, 0.0, suspension_rest_length)
				var comp_vel: float = (compression - _prev_compressions[i]) / delta
				comp_vel = clampf(comp_vel, -12.0, 12.0)

				var spring_f: float = spring_stiffness * compression
				# Progressive bump stop near full compression prevents bottoming out on big jumps.
				var max_travel: float = suspension_rest_length - min_wheel_offset
				var comp_ratio: float = compression / maxf(max_travel, 0.05)
				if comp_ratio > 0.78:
					var over: float = (comp_ratio - 0.78) / 0.22
					spring_f += bump_stop_stiffness * over * over

				var damp_f: float = spring_damping * comp_vel
				# Suspension only pushes upward, never glues the car to the ground.
				susp_forces[i] = maxf(0.0, spring_f + damp_f)

				_curr_compressions[i] = compression
				_prev_compressions[i] = compression
			else:
				_set_wheel_airborne(i)
		else:
			_set_wheel_airborne(i)

		# Update visual wheel position & rotation directly from raycast mount + wheel_dist
		if i < _wheel_visuals.size():
			var mount_local_y: float = ray.position.y
			var visual_local_y: float = mount_local_y - wheel_dist
			var steer_ang: float = current_steer_angle if _wheel_is_front[i] else 0.0
			_wheel_visuals[i].update_visual(visual_local_y, steer_ang, forward_speed, delta)

	# Anti-roll bar stabilization on front pair (0,1) and rear pair (2,3)
	if wheel_count == 4:
		_apply_anti_roll_pair(0, 1, susp_forces)
		_apply_anti_roll_pair(2, 3, susp_forces)

	# Pass 2: Apply suspension forces and tire longitudinal/lateral forces in global space.
	var effective_max_speed: float = max_speed_mps * (nitro_top_speed_multiplier if is_nitro_engaged else 1.0)
	var throttle_in: float = clampf(control_input.throttle, 0.0, 1.0)
	var brake_in: float = clampf(control_input.brake, 0.0, 1.0)

	for i in range(wheel_count):
		if not _wheel_grounded[i]:
			continue

		var hit_point: Vector3 = _wheel_hit_points[i]
		var hit_normal: Vector3 = _wheel_hit_normals[i]
		var susp_offset: Vector3 = hit_point - global_position
		var tire_force_point: Vector3 = hit_point + chassis_up * tire_force_height_offset
		var tire_offset: Vector3 = tire_force_point - global_position

		# 1) Suspension force along chassis up / surface normal blend
		var susp_dir: Vector3 = chassis_up.lerp(hit_normal, 0.35).normalized()
		apply_force(susp_dir * susp_forces[i], susp_offset)

		# Wheel orientation in world space (projected onto contact surface plane)
		var steer_ang: float = current_steer_angle if _wheel_is_front[i] else 0.0
		var wheel_basis: Basis = global_basis.rotated(chassis_up, steer_ang)
		var wheel_forward: Vector3 = (-wheel_basis.z).slide(hit_normal).normalized()
		var wheel_right: Vector3 = wheel_basis.x.slide(hit_normal).normalized()
		if wheel_forward.length_squared() < 0.01:
			wheel_forward = -wheel_basis.z
		if wheel_right.length_squared() < 0.01:
			wheel_right = wheel_basis.x

		# Contact patch velocity in world space
		var wheel_vel: Vector3 = linear_velocity + angular_velocity.cross(susp_offset)
		var long_vel: float = wheel_vel.dot(wheel_forward)
		var lat_vel: float = wheel_vel.dot(wheel_right)

		# Normalize load factor so lightly loaded wheels have realistically lower grip
		var nominal_wheel_load: float = (mass * 9.81) * 0.25
		var load_factor: float = clampf(susp_forces[i] / maxf(nominal_wheel_load, 1.0), 0.35, 1.65)

		# 2) Longitudinal force (drive, brake, reverse, handbrake, rolling resistance)
		var long_force: float = 0.0
		var drive_share: float = (front_drive_bias * 0.5) if _wheel_is_front[i] else ((1.0 - front_drive_bias) * 0.5)

		if throttle_in > 0.01:
			if forward_speed < -1.0:
				# Braking out of reverse before accelerating forward
				long_force += brake_force * 0.25 * throttle_in
			else:
				var speed_frac: float = clampf(forward_speed / maxf(effective_max_speed, 1.0), 0.0, 1.0)
				# Torque curve: strong off-the-line punch tapering cleanly to top speed
				var torque_curve: float = clampf(1.15 - 0.85 * speed_frac * speed_frac, 0.0, 1.15)
				if forward_speed >= effective_max_speed:
					torque_curve = 0.0
				var engine_mult: float = nitro_force_multiplier if is_nitro_engaged else 1.0
				long_force += max_engine_force * drive_share * throttle_in * torque_curve * engine_mult

		if brake_in > 0.01:
			if forward_speed > 0.75:
				long_force -= brake_force * 0.25 * brake_in
			else:
				if forward_speed > -max_reverse_speed_mps:
					var rev_frac: float = clampf(absf(forward_speed) / maxf(max_reverse_speed_mps, 1.0), 0.0, 1.0)
					var rev_curve: float = maxf(0.0, 1.0 - rev_frac)
					long_force -= reverse_force * drive_share * brake_in * rev_curve

		# Handbrake slows rear wheels
		if is_handbrake_engaged and not _wheel_is_front[i]:
			if absf(long_vel) > 0.25:
				long_force -= signf(long_vel) * handbrake_brake_force * 0.5

		# Rolling resistance + low-speed stop hold
		if absf(long_vel) > 0.15:
			long_force -= signf(long_vel) * rolling_resistance * 0.25
		elif throttle_in < 0.01 and brake_in < 0.01:
			long_force -= long_vel * (mass * 0.25) * 4.0

		# 3) Lateral tire grip force
		var base_grip: float = front_lateral_grip if _wheel_is_front[i] else (rear_lateral_grip * _rear_grip_blend)
		base_grip *= surface_grip_multiplier

		# Subtle slip softening at high lateral velocity for controllable off-road slides
		var slip_softening: float = 1.0 / (1.0 + absf(lat_vel) * 0.065)
		var wheel_mass_share: float = mass * 0.25
		var raw_lat_force: float = -lat_vel * wheel_mass_share * base_grip * slip_softening * load_factor
		var max_lat: float = max_lateral_force_per_wheel * load_factor * surface_grip_multiplier
		if not _wheel_is_front[i]:
			max_lat *= lerpf(0.42, 1.0, _rear_grip_blend)
		var clamped_lat_force: float = clampf(raw_lat_force, -max_lat, max_lat)

		# Apply combined tire horizontal force at roll-center height
		var total_tire_force: Vector3 = wheel_forward * long_force + wheel_right * clamped_lat_force
		apply_force(total_tire_force, tire_offset)


func _set_wheel_airborne(index: int) -> void:
	_wheel_grounded[index] = false
	_curr_compressions[index] = 0.0
	_prev_compressions[index] = 0.0


func _apply_anti_roll_pair(left_idx: int, right_idx: int, susp_forces: Array[float]) -> void:
	var comp_diff: float = _curr_compressions[left_idx] - _curr_compressions[right_idx]
	var anti_roll_f: float = comp_diff * anti_roll_stiffness
	if _wheel_grounded[left_idx]:
		susp_forces[left_idx] = maxf(0.0, susp_forces[left_idx] + anti_roll_f)
	if _wheel_grounded[right_idx]:
		susp_forces[right_idx] = maxf(0.0, susp_forces[right_idx] - anti_roll_f)


func _apply_aerodynamics_and_air_stability(delta: float) -> void:
	var speed: float = linear_velocity.length()
	if speed > 0.1:
		var drag_force: Vector3 = -linear_velocity.normalized() * aero_drag * speed * speed
		apply_central_force(drag_force)

	# Airborne attitude control: keeps jumps predictable and prevents chaotic tumbling
	if grounded_wheel_count == 0:
		angular_velocity = angular_velocity.lerp(Vector3(0.0, angular_velocity.y * 0.98, 0.0), clampf(air_angular_damping * delta, 0.0, 1.0))
		var up_axis: Vector3 = global_basis.y
		var correction_axis: Vector3 = up_axis.cross(Vector3.UP)
		if correction_axis.length_squared() > 0.0001:
			apply_torque(correction_axis * air_upright_torque)


func _record_safe_pose(delta: float) -> void:
	if grounded_wheel_count == 4 and global_basis.y.y > 0.85:
		_safe_pose_timer += delta
		if _safe_pose_timer >= 0.4:
			_safe_pose_timer = 0.0
			var flat_forward: Vector3 = -global_basis.z
			flat_forward.y = 0.0
			if flat_forward.length_squared() > 0.01:
				flat_forward = flat_forward.normalized()
				var upright_basis: Basis = Basis.looking_at(flat_forward, Vector3.UP)
				last_safe_transform = Transform3D(upright_basis, global_position)


func perform_reset(override_transform: Transform3D = Transform3D.IDENTITY, use_override: bool = false) -> void:
	var target: Transform3D = last_safe_transform
	if use_override:
		target = override_transform
	elif custom_reset_provider.is_valid():
		target = custom_reset_provider.call(self)
	var flat_forward: Vector3 = -target.basis.z
	flat_forward.y = 0.0
	if flat_forward.length_squared() < 0.01:
		flat_forward = Vector3.FORWARD
	else:
		flat_forward = flat_forward.normalized()

	var clean_basis: Basis = Basis.looking_at(flat_forward, Vector3.UP)
	var clean_pos: Vector3 = target.origin + Vector3(0.0, reset_height_offset, 0.0)

	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = Transform3D(clean_basis, clean_pos)
	current_steer_angle = 0.0
	is_nitro_engaged = false
	is_handbrake_engaged = false
	_rear_grip_blend = 1.0
	for i in range(_prev_compressions.size()):
		_prev_compressions[i] = 0.0
		_curr_compressions[i] = 0.0
		_wheel_grounded[i] = false
	grounded_wheel_count = 0

	reset_physics_interpolation()


# --- Telemetry Getters ---

func get_forward_speed_mps() -> float:
	return linear_velocity.dot(-global_basis.z)


func get_speed_mps() -> float:
	return linear_velocity.length()


func get_speed_mph() -> float:
	return linear_velocity.length() * MPS_TO_MPH


func get_lateral_speed_mps() -> float:
	return linear_velocity.dot(global_basis.x)


func get_grounded_wheel_count() -> int:
	return grounded_wheel_count


func get_nitro_ratio() -> float:
	return clampf(nitro_amount / maxf(nitro_capacity, 1.0), 0.0, 1.0)


func get_wheel_compressions() -> Array[float]:
	return _curr_compressions.duplicate()


func get_wheel_contact_errors() -> Array[float]:
	# Returns signed vertical distance between visual wheel bottom and raycast hit point for grounded wheels.
	var errors: Array[float] = []
	for i in range(mini(_wheel_raycasts.size(), _wheel_visuals.size())):
		if not _wheel_grounded[i]:
			errors.append(0.0)
			continue
		var vis_center_global: Vector3 = _wheel_visuals[i].global_position
		var wheel_bottom_global: Vector3 = vis_center_global - global_basis.y * wheel_radius
		var err: float = (wheel_bottom_global - _wheel_hit_points[i]).dot(global_basis.y)
		errors.append(err)
	return errors


func get_roll_degrees() -> float:
	var right: Vector3 = global_basis.x
	return rad_to_deg(asin(clampf(right.y, -1.0, 1.0)))


func get_pitch_degrees() -> float:
	var forward: Vector3 = -global_basis.z
	return rad_to_deg(asin(clampf(forward.y, -1.0, 1.0)))
