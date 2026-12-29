# CANYON RUSH

A single-level 3D off-road arcade racing game built in **Godot 4.8 Stable** (GDScript, Forward+ renderer) featuring custom raycast-based vehicle physics, 5 AI opponents sharing the same vehicle simulation, a desert canyon closed circuit, and progressive graphics tuned for 1080p on an NVIDIA RTX 2050.

## Requirements
- **Godot Engine 4.8 Stable** (Standard Windows x86_64 build, Forward+)
- 100% offline execution, zero external plugins or cloud dependencies

## Controls
| Action | Keys |
|---|---|
| Accelerate | `W` / `Up` |
| Brake / Reverse | `S` / `Down` |
| Steer Left | `A` / `Left` |
| Steer Right | `D` / `Right` |
| Handbrake | `Space` |
| Nitro Boost | `Shift` |
| Reset Vehicle to Track | `R` |
| Pause / Resume | `Esc` |

## Project Structure
```text
CANYON-RUSH/
├── project.godot
├── scenes/       # Main launcher, levels, vehicles, HUD/UI
├── scripts/      # Modular vehicle, AI, race, world, camera, UI scripts
├── assets/       # Verified, actively used local models/textures/materials
├── shaders/      # Water/caustics, terrain detail, nitro/dust shaders
├── tests/        # Headless GDScript verification & physics telemetry tests
└── docs/         # Living state, architecture, physics, graphics, QA reports
```

## Development Status
- **Stage 0 — Environment & Project Foundation:** Complete (see `docs/PROJECT_STATE.md`).
- **Stage 1 — Greybox Vehicle Physics Prototype:** Pending approval.
