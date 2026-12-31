# CANYON RUSH — Project State

## Current Stage
- **Active Stage:** Stage 1 — Greybox Vehicle Physics Prototype (Completed)
- **Next Stage:** Stage 2 — Racing Loop, AI & HUD on Test Circuit (Awaiting `APPROVE STAGE 2`)

## Verified Environment
- **Engine:** Godot Engine `4.8.stable.official.6b1d9928d` (Standard Windows x86_64)
- **Binary Path:** `C:\Users\Shubham yadav\Tools\Godot_4.8\Godot_v4.8-stable_win64_console.exe` (and `Godot_v4.8-stable_win64.exe`)
- **Git:** `git version 2.51.0.windows.1`
- **Project Root:** `C:\Users\Shubham yadav\.gemini\antigravity\scratch\CANYON-RUSH`
- **Renderer:** Forward+ (`forward_plus`), `1920 x 1080` (`canvas_items`, `expand`)
- **Physics Clock:** `60 Hz` fixed tick with native **3D Physics Interpolation** enabled (`physics/common/physics_interpolation = true`)

## Standardized 3D Collision Layers
| Layer | Name | Purpose |
|---|---|---|
| 1 | `world_drivable` | Road mesh, drivable terrain, waterbed floor (Suspension Raycasts Mask: Layer 1 ONLY) |
| 2 | `world_obstacles` | Canyon walls, boulders, solid props |
| 3 | `vehicles` | Player and AI `RigidBody3D` chassis colliders (`collision_layer = 4`, `collision_mask = 7`) |
| 4 | `triggers` | Checkpoints, finish line, water splash volume (`Area3D` only) |

## Stage 1 Architecture Decisions
- **Vehicle Physics:** Custom 4-raycast `RigidBody3D` (`VehicleController`) using decoupled `VehicleInput` contract (`PlayerInput` writes only to `VehicleInput`). Zero `VehicleBody3D`.
- **Visual Isolation:** Meshes reside inside `VisualPivot/BodyRoot` and `VisualPivot/Wheels` so Stage 3 GLB/FBX imports align visually without altering physics.
- **Chase Camera:** Velocity-aligned spring-damped `ChaseCamera` with turn look-ahead, speed/nitro FOV widening, Layer 1+2 raycast obstruction avoidance, and `[M]` Reduced Camera Motion toggle.
- **Greybox Arena:** Procedural proving ground (`GreyboxArenaBuilder`) with 12 m reference straightaway, 6 washboard bumps, 13° launch ramp, 11.5° sloped hill/plateau, Layer 2 crash barrier & slalom bollards, and 1 parked physics dummy car (`TestDummyVehicle`) on Layer 3.
- See `docs/VEHICLE_PHYSICS.md` for full tuning parameters and formulas.

## Active Tuning Values (Stage 1 Baseline)
- Mass: `1300 kg`, Custom CoM: `(0, -0.28, 0.05) m`
- Suspension: Rest `0.56 m`, Wheel Radius `0.39 m`, Stiffness `26,000 N/m`, Damping `3,400 N·s/m`, Anti-Roll `7,500 N/m`
- Powertrain: Max Engine `14,800 N`, Brake `18,500 N`, Base Max Speed `34.0 m/s` (~76 mph), Nitro `1.68×` thrust / `1.24×` speed (~94 mph)
- Steering & Grip: `31.0° -> 11.5°` speed curve, Front/Rear Grip `9.2 / 8.8`, Handbrake Rear Factor `0.28`

## Pre-Supplied Local Asset Archives (Located — Untouched Until Stage 3)
Located in `C:\Users\Shubham yadav\Downloads\`:
1. `kenney_car-kit.zip` (3,668,013 bytes)
2. `extras.zip` (268,232 bytes)
3. `Designersoup Low Poly Car Pack Volume 1 updated (1).zip` (928,693 bytes)
4. `Free Low Poly Vehicles Pack by Rgsdev.zip` (1,443,472 bytes)

## Passing Automated Tests
- `tests/test_stage0_foundation.gd` — 32/32 PASS (Stage 0 regression)
- `tests/test_stage1_vehicle_physics.gd` — 33/33 PASS across all 9 Section 6 acceptance criteria + ChaseCamera obstruction & Reduced Camera Motion checks.

## Known Issues / Notes
- Interactive driving feel, visual wheel alignment in motion, and real RTX 2050 144 Hz frame times require interactive window verification (`NEEDS INTERACTIVE VERIFICATION`).
- `scripts/race/stage0_boot.gd` is retained unused for reference until Stage 5 cleanup (or replaced by Stage 2 `RaceManager`).
