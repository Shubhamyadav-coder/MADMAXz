extends SceneTree

## Stage 1 Automated Physics Telemetry Suite
## Runs the real GreyboxArena + VehicleBase + ChaseCamera through all 9 Section 6 acceptance tests
## at fixed 60 Hz simulation steps (no mocked physics).

var _arena: Node3D = null
var _car: VehicleController = null
var _dummy: VehicleController = null
var _cam: ChaseCamera = null

var _phase: int = 0
var _tick: int = 0
var _failures: Array[String] = []

# Per-phase accumulators
var _baseline_accel_speed: float = 0.0
var _accel_pitch_max: float = -99.0
var _brake_pitch_min: float = 99.0
var _max_roll_flat_turn: float = 0.0
var _max_bump_comp: float = 0.0
var _min_bump_comp: float = 999.0
var _saw_airborne: bool = false
var _peak_jump_y: float = 0.0
var _barrier_closest_z: float = 999.0
var _max_yaw_normal: float = 0.0
var _max_yaw_handbrake: float = 0.0
var _nitro_start_amount: float = 0.0
var _nitro_after_drain: float = 0.0
var _nitro_accel_speed: float = 0.0
var _nitro_spam_peak_speed: float = 0.0
var _dummy_start_pos: Vector3 = Vector3.ZERO
var _cam_normal_fov: float = 0.0
var _cam_nitro_fov: float = 0.0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] ", msg)
	else:
		print("[FAIL] ", msg)
		_failures.append(msg)


func _initialize() -> void:
	print("=== STAGE 1 VEHICLE PHYSICS TELEMETRY SUITE ===")
	var packed: PackedScene = load("res://scenes/levels/greybox_arena.tscn")
	if packed == null:
		_check(false, "Load greybox_arena.tscn")
		quit(1)
		return

	_arena = packed.instantiate() as Node3D
	root.add_child(_arena)

	_car = _arena.get_node("PlayerVehicle") as VehicleController
	_dummy = _arena.get_node("TestDummyVehicle") as VehicleController
	_cam = _arena.get_node("ChaseCamera") as ChaseCamera

	# Disable keyboard PlayerInput so the automated harness drives control_input deterministically
	var pin: PlayerInput = _car.get_node_or_null("PlayerInput") as PlayerInput
	if pin != null:
		pin.input_enabled = false

	_phase = 1
	_tick = 0


func _place_car(pos: Vector3, yaw_deg: float = 0.0) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	_car.control_input.clear()
	_car.perform_reset(Transform3D(basis, pos - Vector3(0.0, _car.reset_height_offset, 0.0)), true)
	_car.nitro_amount = _car.nitro_capacity


func _physics_process(_delta: float) -> bool:
	if _car == null:
		return true

	_tick += 1

	match _phase:
		# PHASE 1: Rest Settlement & Wheel Ground Contact Accuracy (70 ticks)
		1:
			_car.control_input.clear()
			if _tick == 70:
				var grounded: int = _car.get_grounded_wheel_count()
				var comps: Array[float] = _car.get_wheel_compressions()
				var errs: Array[float] = _car.get_wheel_contact_errors()
				var max_err: float = 0.0
				for e in errs:
					max_err = maxf(max_err, absf(e))
				_check(grounded == 4, "Test 1a: Rest grounded wheels == 4 (actual: %d)" % grounded)
				_check(comps[0] > 0.05 and comps[0] < 0.40, "Test 1b: Static suspension sag realistic (FL=%.3fm)" % comps[0])
				_check(max_err < 0.025, "Test 1c: Visual wheel tire contact error < 0.025m (actual: %.4fm)" % max_err)
				_check(absf(_car.linear_velocity.y) < 0.15, "Test 1d: Settled vertical velocity near 0 (actual: %.3f m/s)" % _car.linear_velocity.y)
				_next_phase(2)

		# PHASE 2: Acceleration (150 ticks = 2.5s), Braking (90 ticks), Reverse (80 ticks)
		2:
			if _tick <= 150:
				_car.control_input.throttle = 1.0
				_car.control_input.brake = 0.0
				if _tick > 5:
					_accel_pitch_max = maxf(_accel_pitch_max, _car.get_pitch_degrees())
				if _tick == 150:
					_baseline_accel_speed = _car.get_forward_speed_mps()
					_check(_baseline_accel_speed > 20.0, "Test 2a: Full throttle 2.5s speed > 20 m/s (actual: %.2f m/s / %.1f mph)" % [_baseline_accel_speed, _baseline_accel_speed * 2.23694])
					_check(_car.global_position.z < 40.0, "Test 2b: Significant forward displacement along -Z (z=%.2f)" % _car.global_position.z)
			elif _tick <= 240:
				_car.control_input.throttle = 0.0
				_car.control_input.brake = 1.0
				if _tick < 200:
					_brake_pitch_min = minf(_brake_pitch_min, _car.get_pitch_degrees())
				if _tick == 240:
					var spd: float = _car.get_forward_speed_mps()
					_check(spd < 2.0, "Test 2c: Braking slows car cleanly (fwd=%.2f m/s, squat=%+.2f deg, dive=%+.2f deg)" % [spd, _accel_pitch_max, _brake_pitch_min])
					_check(_accel_pitch_max > 0.2 and _brake_pitch_min < -0.2, "Test 2e: Observable weight-transfer pitch (throttle %+.2f deg / brake %+.2f deg)" % [_accel_pitch_max, _brake_pitch_min])
			elif _tick <= 320:
				_car.control_input.throttle = 0.0
				_car.control_input.brake = 1.0
				if _tick == 320:
					var rev_spd: float = _car.get_forward_speed_mps()
					_check(rev_spd < -4.0, "Test 2d: Continued brake enters reverse smoothly (fwd=%.2f m/s)" % rev_spd)
					# Setup Phase 3: Steering & High-Speed Anti-Flip on open flat pad
					_place_car(Vector3(0.0, 0.85, 85.0), 0.0)
					_max_roll_flat_turn = 0.0
					_next_phase(3)

		# PHASE 3: Steering Yaw Response (Left & Right) + Anti-Flip Stability at Speed
		3:
			if _tick <= 30:
				_car.control_input.clear()
			elif _tick <= 130:
				_car.control_input.throttle = 1.0
				_car.control_input.steer = 0.0
			elif _tick <= 210:
				# Hard left turn at ~45-55 mph
				_car.control_input.throttle = 0.85
				_car.control_input.steer = 1.0
				_max_roll_flat_turn = maxf(_max_roll_flat_turn, absf(_car.get_roll_degrees()))
				if _tick == 210:
					_check(_car.global_position.x < -4.0, "Test 3a: Steer left (+1.0) turns car toward -X (x=%.2f)" % _car.global_position.x)
					_check(_car.angular_velocity.y > 0.25, "Test 3b: Steer left produces positive yaw rate (ang_y=%.2f rad/s)" % _car.angular_velocity.y)
					_check(_max_roll_flat_turn < 22.0, "Test 3c: Hard flat high-speed turn does NOT flip (max roll=%.1f deg)" % _max_roll_flat_turn)
			elif _tick <= 290:
				# Counter-steer right (-1.0)
				_car.control_input.throttle = 0.8
				_car.control_input.steer = -1.0
				if _tick == 290:
					_check(_car.angular_velocity.y < -0.20, "Test 3d: Steer right (-1.0) produces negative yaw rate (ang_y=%.2f rad/s)" % _car.angular_velocity.y)
					# Setup Phase 4: Washboard bumps along x = -18m
					_place_car(Vector3(-18.0, 0.85, 34.0), 0.0)
					_max_bump_comp = 0.0
					_min_bump_comp = 999.0
					_next_phase(4)

		# PHASE 4: Washboard Bumps Suspension Compression Tracking
		4:
			if _tick <= 25:
				_car.control_input.clear()
			elif _tick <= 210:
				_car.control_input.throttle = 0.72
				for c in _car.get_wheel_compressions():
					_max_bump_comp = maxf(_max_bump_comp, c)
					if c > 0.0:
						_min_bump_comp = minf(_min_bump_comp, c)
				if _tick == 210:
					_check(_max_bump_comp > 0.20, "Test 4a: Washboard bumps compress suspension > 0.20m (max=%.3fm)" % _max_bump_comp)
					_check(absf(_car.get_roll_degrees()) < 22.0 and _car.global_basis.y.y > 0.85, "Test 4b: Vehicle remains upright over bumps (up.y=%.2f)" % _car.global_basis.y.y)
					# Setup Phase 5: Jump Ramp along x = +18m (ramp spans z = 11.2 down to 4.8)
					_place_car(Vector3(18.0, 0.85, 36.0), 0.0)
					_saw_airborne = false
					_peak_jump_y = 0.0
					_next_phase(5)

		# PHASE 5: Jump Ramp Airborne Trajectory & Clean Grounded Landing
		5:
			if _tick <= 25:
				_car.control_input.clear()
			elif _tick <= 270:
				# Full throttle up the ramp (z > 4.5), then coast through air and landing settle
				_car.control_input.throttle = 1.0 if _car.global_position.z > 4.5 else 0.0
				if _tick > 50:
					if _car.get_grounded_wheel_count() == 0:
						_saw_airborne = true
					_peak_jump_y = maxf(_peak_jump_y, _car.global_position.y)
				if _tick == 270:
					_check(_saw_airborne and _peak_jump_y > 1.85, "Test 5a: Launch ramp produces airborne jump (airborne=%s, peak_y=%.2fm)" % [str(_saw_airborne), _peak_jump_y])
					_check(_car.get_grounded_wheel_count() == 4, "Test 5b: Lands cleanly on all 4 wheels (grounded=%d, y=%.2fm)" % [_car.get_grounded_wheel_count(), _car.global_position.y])
					_check(_car.global_basis.y.y > 0.90 and _car.global_position.y > 0.3 and _car.global_position.y < 1.2, "Test 5c: Upright grounded landing with zero terrain clip (up.y=%.2f, y=%.2fm)" % [_car.global_basis.y.y, _car.global_position.y])
					# Setup Phase 6: Static Barrier (front face z = -8.8) + Vehicle-to-Vehicle Collision
					_place_car(Vector3(-42.0, 0.85, 14.0), 0.0)
					_barrier_closest_z = 999.0
					_next_phase(6)

		# PHASE 6: Static Barrier & Vehicle-to-Vehicle Collision
		6:
			if _tick <= 20:
				_car.control_input.clear()
			elif _tick <= 170:
				# Drive straight into CrashBarrierBlock at z = -10 (front face z = -8.8 -> center reaches ~ -6.7)
				_car.control_input.throttle = 1.0
				_barrier_closest_z = minf(_barrier_closest_z, _car.global_position.z)
				if _tick == 170:
					_check(_barrier_closest_z < -5.8 and _car.global_position.z > -9.2, "Test 6a: Car impacts barrier and stops without tunneling (closest_z=%.2f, final_z=%.2f)" % [_barrier_closest_z, _car.global_position.z])
					_check(_car.global_basis.y.y > 0.75, "Test 6b: Barrier collision does not explode/flip car (up.y=%.2f)" % _car.global_basis.y.y)
					# Position car 14m directly behind TestDummyVehicle
					_dummy_start_pos = _dummy.global_position
					_place_car(Vector3(_dummy_start_pos.x, 0.85, _dummy_start_pos.z + 14.0), 0.0)
			elif _tick <= 190:
				_car.control_input.clear()
			elif _tick <= 330:
				_car.control_input.throttle = 1.0 if _tick < 295 else 0.0
				if _tick == 330:
					var dummy_moved: float = _dummy.global_position.distance_to(_dummy_start_pos)
					_check(dummy_moved > 2.5, "Test 6c: Vehicle-to-vehicle impact transfers momentum (dummy moved %.2fm)" % dummy_moved)
					_check(_car.global_basis.y.y > 0.75 and _dummy.global_basis.y.y > 0.75, "Test 6d: Both cars remain upright after collision")
					# Setup Phase 7: Handbrake Drift & Recovery
					_place_car(Vector3(70.0, 0.85, 85.0), 0.0)
					_max_yaw_normal = 0.0
					_max_yaw_handbrake = 0.0
					_next_phase(7)

		# PHASE 7: Handbrake Drift & Smooth Recovery
		7:
			if _tick <= 20:
				_car.control_input.clear()
			elif _tick <= 120:
				# Accelerate to ~45 mph
				_car.control_input.throttle = 1.0
			elif _tick <= 165:
				# Turn left WITHOUT handbrake (baseline yaw)
				_car.control_input.throttle = 0.7
				_car.control_input.steer = 1.0
				_car.control_input.handbrake = false
				_max_yaw_normal = maxf(_max_yaw_normal, absf(_car.angular_velocity.y))
			elif _tick <= 215:
				# Engage handbrake mid-turn -> stronger yaw/drift rotation
				_car.control_input.throttle = 0.6
				_car.control_input.steer = 1.0
				_car.control_input.handbrake = true
				_max_yaw_handbrake = maxf(_max_yaw_handbrake, absf(_car.angular_velocity.y))
			elif _tick <= 285:
				# Release handbrake and straighten -> verify smooth grip recovery without spin-out
				_car.control_input.throttle = 0.65
				_car.control_input.steer = 0.0
				_car.control_input.handbrake = false
				if _tick == 285:
					_check(_max_yaw_handbrake > _max_yaw_normal * 1.10, "Test 7a: Handbrake increases yaw/drift response (hb=%.2f vs norm=%.2f rad/s)" % [_max_yaw_handbrake, _max_yaw_normal])
					_check(absf(_car.angular_velocity.y) < 0.45 and absf(_car.get_lateral_speed_mps()) < 3.0, "Test 7b: Releasing handbrake recovers straight traction smoothly (ang_y=%.2f, lat=%.2f)" % [_car.angular_velocity.y, _car.get_lateral_speed_mps()])
					# Setup Phase 8: Nitro Boost, Drain, Cutoff & Anti-Spam
					_place_car(Vector3(0.0, 0.85, 95.0), 0.0)
					_cam.snap_to_target()
					_next_phase(8)

		# PHASE 8: Nitro Boost, Drain, Immediate Stop, Anti-Spam & Camera FOV
		8:
			if _tick <= 25:
				_car.control_input.clear()
				if _tick == 25:
					_nitro_start_amount = _car.nitro_amount
					_cam_normal_fov = _cam.fov
			elif _tick <= 175:
				# Same 150-tick acceleration as Test 2a, now with Nitro ON
				_car.control_input.throttle = 1.0
				_car.control_input.nitro = true
				_cam_nitro_fov = maxf(_cam_nitro_fov, _cam.fov)
				if _tick == 175:
					_nitro_accel_speed = _car.get_forward_speed_mps()
					_nitro_after_drain = _car.nitro_amount
					_check(_nitro_accel_speed > _baseline_accel_speed * 1.15, "Test 8a: Nitro accelerates faster than baseline (nitro=%.2f vs base=%.2f m/s)" % [_nitro_accel_speed, _baseline_accel_speed])
					_check(_nitro_after_drain < _nitro_start_amount - 50.0, "Test 8b: Nitro drains cleanly (%.1f -> %.1f)" % [_nitro_start_amount, _nitro_after_drain])
					_check(_cam_nitro_fov > _cam_normal_fov + 3.0, "Test 8c: ChaseCamera widens FOV during nitro (%.1f -> %.1f deg)" % [_cam_normal_fov, _cam_nitro_fov])
			elif _tick <= 220:
				# Release nitro -> must stop immediately & rapid spam cannot exceed nitro cap
				_car.control_input.throttle = 1.0
				_car.control_input.nitro = false
				if _tick == 177:
					_check(not _car.is_nitro_engaged, "Test 8d: Nitro stops immediately on release")
			elif _tick <= 260:
				# Rapid nitro spam (toggling every tick)
				_car.control_input.throttle = 1.0
				_car.control_input.nitro = (_tick % 2 == 0)
				_nitro_spam_peak_speed = maxf(_nitro_spam_peak_speed, _car.get_forward_speed_mps())
				if _tick == 260:
					var hard_cap: float = _car.max_speed_mps * _car.nitro_top_speed_multiplier + 2.5
					_check(_nitro_spam_peak_speed <= hard_cap, "Test 8e: Rapid nitro spam cannot stack duplicate speed (peak=%.2f <= %.2f)" % [_nitro_spam_peak_speed, hard_cap])
					_next_phase(9)

		# PHASE 9: Reset Recovery + Camera Reduced Motion & Wall Obstruction Check
		9:
			if _tick == 1:
				# Artificially flip and spin car violently, then trigger input.reset
				_car.global_transform = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(145.0)), Vector3(12.0, 2.2, 20.0))
				_car.linear_velocity = Vector3(18.0, 6.0, -14.0)
				_car.angular_velocity = Vector3(4.0, 5.0, 6.0)
				_car.control_input.clear()
				_car.control_input.reset = true
			elif _tick == 3:
				_check(absf(_car.get_roll_degrees()) < 2.0, "Test 9a: Reset restores upright orientation (roll=%.2f deg)" % _car.get_roll_degrees())
				_check(_car.linear_velocity.length() < 0.8 and _car.angular_velocity.length() < 0.2, "Test 9b: Reset zeros velocity without explosion (lin=%.2f, ang=%.2f)" % [_car.linear_velocity.length(), _car.angular_velocity.length()])
			elif _tick <= 55:
				# Verify car is immediately drivable after reset
				_car.control_input.throttle = 1.0
				if _tick == 55:
					_check(_car.get_forward_speed_mps() > 6.0, "Test 9c: Car immediately drivable after reset (fwd=%.2f m/s)" % _car.get_forward_speed_mps())
					# Test ChaseCamera wall obstruction avoidance beside North Wall (z = -139, inner face = -138)
					_place_car(Vector3(0.0, 0.85, -135.5), 180.0)  # Facing +Z, rear toward North Wall at z=-138
					_cam.reduced_camera_motion = true
					_cam.snap_to_target()
			elif _tick == 75:
				_check(_cam.global_position.z > -138.0, "Test 9d: ChaseCamera avoids clipping behind wall (cam_z=%.2f > -138.0)" % _cam.global_position.z)
				_check(absf(_cam.fov - _cam.base_fov) < 0.5, "Test 9e: Reduced Camera Motion locks FOV cleanly (fov=%.1f)" % _cam.fov)
				print("=== STAGE 1 SUMMARY: %d failure(s) ===" % _failures.size())
				quit(0 if _failures.is_empty() else 1)
				return true

	return false


func _next_phase(next_p: int) -> void:
	_phase = next_p
	_tick = 0
