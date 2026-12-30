# Terra Formica 3D

A 3D polygon-voxel ant colony strategy & building game built with **Godot 4.8** (`Forward Plus`).

## Features

- **5 Playable Ant Races** (selectable at start with a live rotating 3D specimen preview):
  - **Mushroom Agriculture Ants**: Harvest surface leaves to feed 3D Fungus Gardens, growing high-yield edible mushrooms (`+8` yield). `+35%` carry capacity & faster soil digging.
  - **Nectar Ants**: Translucent honey-gold gaster that swells and glows while hauling nectar from flowers and fallen fruit. Food Storage tiles passively refine bonus amber Resin.
  - **Vampire Ants**: Obligate apex predators with ruby-tipped fangs, life-steal (`28%`), and a night speed & damage bonus while hunting roaming surface insects (Grubs, Termites, Beetles, Wolf Spiders).
  - **Red Ants (Adjusted)**: Aggressive builders & venom-swarm raiders (`+22%` stacking pack bonus) that hunt prey and raid fallen fruit, dig/build `25%` faster, and have cheaper Soldiers.
  - **Common Black Ants (Adjusted)**: Resilient omnivore engineers that gather from all food sources & fungi, with `+25%` room storage capacity, `-25%` building/room costs, and `-20%` food upkeep.
- **Chunk-Based 3D Polygon-Voxel World (`64 × 12 × 64`)**:
  - `8 × 8 = 64` chunks (`8 × 8` columns) with chunk-local meshes, tight frustum culling, camera-driven render distance streaming (`R = 2..6`), and toggleable `F3` chunk boundary wireframes.
  - Watertight faceted strata terrain (`Topsoil`, `Dirt`, `Clay`, `Stone`, `Amber Resin Vein`, `Bedrock`) + buildable `Clay Wall`, `Tunnel Ramp`, `Stone Masonry`, and `Resin Seal`.
  - Instant cutaway layer slicing (`Tab`, `R`/`F`) with dark cross-section caps and exact bilinear floor-height grounding.
- **Room Building & Storage Caps**:
  - Build **Food Storage**, **Resource Depot**, **Fungus Garden**, **Brood Nursery**, and **Guard Barracks**.
  - Resources clamp strictly to built room capacities, with 3D stockpiled props that scale visually as rooms fill.
- **Detailed Connected 3D Ant & Prey Rigs**:
  - Point-to-point joint-aligned anatomy (3-segment mesosoma, cervix, sculpted head, 2-joint elbowed antennae, race-specific mandibles/fangs/shears, 2-node petiole waist, 4-tergite gaster, and 6 animated 3-segment legs planted flush at `y = 0`).

## Controls

- `WASD` / Arrow Keys: Pan camera
- Right-drag / `Q` / `E`: Orbit camera
- Scroll Wheel: Zoom
- `Left-click / drag`: Apply active tool
- `1`: Mine | `2`: Build | `3`: Rooms | `4`: Clear | `5`: Pheromone Rally
- `Tab`: Toggle Surface ↔ Nest cutaway
- `R` / `F` (or `PageUp` / `PageDown`): Step cutaway layer up/down
- `F3`: Toggle chunk boundary wireframe grid
- `Space`: Pause / Resume

## Running the Game

Open `project.godot` in **Godot 4.8** and press **F5**, or run from terminal:

```bash
godot --path .
```

## Headless Verification

```bash
godot --headless --path . -s res://scripts/tests/VerifySimulation.gd
```
