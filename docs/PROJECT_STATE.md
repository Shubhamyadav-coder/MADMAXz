# CANYON RUSH — Project State

## Current Stage
- **Active Stage:** Stage 0 — Environment & Project Foundation (Completed)
- **Next Stage:** Stage 1 — Greybox Vehicle Physics Prototype (Awaiting `APPROVE STAGE 1`)

## Verified Environment
- **Engine:** Godot Engine `4.8.stable.official.6b1d9928d` (Standard Windows x86_64)
- **Binary Path:** `C:\Users\Shubham yadav\Tools\Godot_4.8\Godot_v4.8-stable_win64_console.exe` (and `Godot_v4.8-stable_win64.exe`)
- **Git:** `git version 2.51.0.windows.1`
- **Project Root:** `C:\Users\Shubham yadav\.gemini\antigravity\scratch\CANYON-RUSH`
- **Renderer:** Forward+ (`forward_plus`)
- **Display Target:** `1920 x 1080` (`canvas_items`, `expand`)
- **Physics Clock:** `60 Hz` fixed tick with native **3D Physics Interpolation** enabled (`physics/common/physics_interpolation = true`)

## Standardized 3D Collision Layers
| Layer | Name | Purpose |
|---|---|---|
| 1 | `world_drivable` | Road mesh, drivable terrain, waterbed floor (Suspension Raycasts Mask: Layer 1 ONLY) |
| 2 | `world_obstacles` | Canyon walls, boulders, solid props |
| 3 | `vehicles` | Player and AI `RigidBody3D` chassis colliders |
| 4 | `triggers` | Checkpoints, finish line, water splash volume (`Area3D` only) |

## Configured Input Actions
- `accelerate`: `W`, `Up`
- `brake_reverse`: `S`, `Down`
- `steer_left`: `A`, `Left`
- `steer_right`: `D`, `Right`
- `handbrake`: `Space`
- `nitro`: `Shift`
- `reset_vehicle`: `R`
- `pause`: `Esc`

## Pre-Supplied Local Asset Archives (Located — Untouched Until Stage 3)
Located in `C:\Users\Shubham yadav\Downloads\`:
1. `kenney_car-kit.zip` (3,668,013 bytes) — Primary GLB vehicles, separate wheels, cones/debris props
2. `extras.zip` (268,232 bytes) — Trackside storytelling props (tireRack, oildrum, windsock, cone, offroadSpareWheel)
3. `Designersoup Low Poly Car Pack Volume 1 updated (1).zip` (928,693 bytes) — Optional FBX off-road vehicles
4. `Free Low Poly Vehicles Pack by Rgsdev.zip` (1,443,472 bytes) — Optional FBX vehicles

## Active Tuning Values
- None yet (vehicle physics begins in Stage 1).

## Passing Automated Tests
- `tests/test_stage0_foundation.gd` — Verifies Godot 4.8 Stable, Forward+, 60 Hz tick, 3D Physics Interpolation, 1080p viewport, 4 named collision layers, 8 input actions with expected key bindings, and clean `res://scenes/main/main.tscn` load/instantiation.

## Known Issues / Notes
- `Godot_v4.8-stable_win64_console.exe` is not on the system PATH by default; CLI commands reference `C:\Users\Shubham yadav\Tools\Godot_4.8\Godot_v4.8-stable_win64_console.exe` directly.
- Interactive GPU frame-time checks will begin once playable geometry and vehicle physics exist in Stage 1+.
