# CANYON RUSH — Vehicle Physics Architecture (`Stage 1`)

## Design Overview
Canyon Rush uses a custom 4-raycast `RigidBody3D` vehicle simulation (`scripts/vehicle/vehicle_controller.gd`) — no `VehicleBody3D` and no kinematic/transform faking. The exact same `VehicleController` scene (`scenes/vehicles/vehicle_base.tscn`) drives both the player and all Stage 2+ AI opponents through the decoupled `VehicleInput` contract (`scripts/vehicle/vehicle_input.gd`).

## Coordinate System & Scale Ruler (1 Unit = 1 Meter)
- Forward: `-Z`, Right: `+X`, Up: `+Y`.
- Chassis Footprint: `4.20 m` long × `1.84 m` body width (`2.12 m` outer tire track) × `~1.60 m` tall.
- Wheel Radius: `0.39 m` (`0.78 m` diameter), width `0.32 m`.
- Wheelbase: `2.70 m` (`FL/FR z = -1.36 m`, `RL/RR z = +1.34 m`), Track center-to-center: `1.80 m` (`x = ±0.90 m`).
- Visual Isolation: All body and wheel meshes live inside `VisualPivot` (`BodyRoot` + `Wheels`) so Stage 3 GLB/FBX axis differences can be corrected visually without touching physics math.

## Collision Layers
- Chassis `RigidBody3D`: Layer 3 (`vehicles`, bit 4), Mask: Layers 1 + 2 + 3 (`7`), `continuous_cd = true`.
- Suspension `RayCast3D` (4 wheels): Mask **Layer 1 (`world_drivable`, bit 1) ONLY** (`exclude_parent = true`).
- Chase Camera Obstruction Ray: Mask **Layers 1 + 2 (`3`) ONLY**.

## Physics Subsystems
1. **4-Wheel Independent Raycast Suspension:**
   - Ray length = `suspension_rest_length (0.56 m) + wheel_radius (0.39 m) = 0.95 m`.
   - `wheel_dist = clamp(hit_dist - wheel_radius, 0.10, 0.56)` aligns visual tire bottom directly to raycast ground hit (`0.0001 m` verified rest contact error).
   - `F_spring = k * compression`, `F_damp = c * compression_velocity`, clamped `>= 0` (suspension never pulls vehicle downward).
   - Progressive bump stop engages above `78%` travel (`bump_stop_stiffness = 18,000 N/m`) to prevent hard jump landings from bottoming out or clipping.
   - Left/right **anti-roll bar** (`anti_roll_stiffness = 7,500 N/m`) transfers roll resistance between paired wheels while preserving independent bump absorption.
2. **Global-Space Force Application:**
   - Suspension forces apply at `hit_point - global_position`.
   - Tire longitudinal/lateral forces apply at `(hit_point + up * 0.22 m) - global_position` (roll-center height offset) so throttle squat (`+1.14°`) and braking nose-dive (`-0.83°`) read physically without causing bicycle-like high-speed rollovers.
3. **Powertrain, Braking, Reverse & Nitro:**
   - AWD off-road torque bias (`38%` front / `62%` rear), `max_engine_force = 14,800 N`, base top speed `34.0 m/s` (`~76 mph`), reverse cap `12.0 m/s` (`~27 mph`).
   - Holding brake decelerates cleanly to near-zero before seamlessly engaging reverse.
   - Nitro multiplies engine force (`1.68×`) and top speed (`1.24×`, `~94 mph`), drains `34/s` from `100` capacity, stops immediately on release or empty, and regenerates (`11/s`) after `1.25 s` cooldown. State-driven per-tick application prevents duplicate boost stacking on rapid key spam.
4. **Speed-Sensitive Steering & Handbrake Drift:**
   - Max steer angle scales smoothly from `31.0°` at low speed to `11.5°` at top speed.
   - Lateral grip uses load-scaled slip softening and traction-circle clamping (`max_lateral_force_per_wheel = 6,400 N`).
   - Handbrake brakes rear wheels and blends rear lateral grip down to `0.28×` for controlled drift initiation, then recovers smoothly (`4.2/s`) on release without violent snapping.
5. **Airborne Stabilization & Clean Reset:**
   - When 0 wheels are grounded, gentle angular damping (`1.8`) and upright torque (`450 N·m`) prevent chaotic mid-air tumbling without overriding natural jump arcs.
   - Reset (`R`) zeros `linear_velocity` and `angular_velocity`, restores an upright `last_safe_transform` (`+0.45 m` drop clearance), clears steering/handbrake/nitro states, and calls `reset_physics_interpolation()`.

## Active Stage 1 Tuning Table
| Parameter | Value |
|---|---|
| `mass` | `1300 kg` |
| `custom_center_of_mass` | `(0.0, -0.28, 0.05) m` |
| `suspension_rest_length` / `wheel_radius` | `0.56 m` / `0.39 m` |
| `spring_stiffness` / `spring_damping` | `26,000 N/m` / `3,400 N·s/m` |
| `bump_stop_stiffness` / `anti_roll_stiffness` | `18,000 N/m` / `7,500 N/m` |
| `max_engine_force` / `brake_force` | `14,800 N` / `18,500 N` |
| `max_speed_mps` / `max_reverse_speed_mps` | `34.0 m/s` / `12.0 m/s` |
| `front_lateral_grip` / `rear_lateral_grip` | `9.2` / `8.8` |
| `handbrake_rear_grip_factor` | `0.28` |
| `nitro_force_multiplier` / `nitro_top_speed_multiplier` | `1.68×` / `1.24×` |
