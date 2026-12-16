# Archipelagodot (`v0.1.0`) — Archipelago in Godot 4 (`Lantern Diorama`)

A standalone **Godot 4.4 (GDScript, Forward+ Vulkan)** clone of **Archipelago**, built directly around [`docs/DESIGN_BIBLE.md`](docs/DESIGN_BIBLE.md) to evaluate Godot's lighting, shaders, terrain, architecture, articulated characters, ships, and UI.

It loads the exact same layered TOML content packs (`data/packs/01_dawn`, `02_forge_and_academy`, `03_digital_age`), uses the same bundled CC0 acoustic music & ocean surf (`assets/sounds/`), and bundles SIL OFL 1.1 serif & sans typography (`assets/fonts/`).

---

## Screenshots (Captured Directly from Godot 4.4 Forward+)

### 1. Golden Afternoon — Coastal Town & Harbor Overview
![Hero Afternoon](assets/screenshots/hero_afternoon.png)

### 2. Warm Peach Dusk — Lit Windows & Brass Street Lanterns
![Dusk Lanterns](assets/screenshots/dusk_lanterns.png)

### 3. Intimate Street Close-Up — Timber Frames, Characters & Market Carts
![Street Close-Up](assets/screenshots/street_closeup.png)

### 4. Harbor Quay, Shipyard Slipway & Curved Wooden Fleet
![Harbor and Ships](assets/screenshots/harbor_and_ships.png)

### 5. Industries, Chapel Spire, Academy Dome & Sculpted Geological Ridges
![Industries and Hills](assets/screenshots/industries_and_hills.png)

### 6. Mixamo-Rigged Characters Close-Up (Skeleton3D + AnimationPlayer + BoneAttachment3D)
![Characters Close-Up](assets/screenshots/characters_closeup.png)

---

## Quick Launch on Linux

Requires **Godot 4.4+** (Standard / GDScript edition):

```bash
git clone https://github.com/creativeheadz/archipelagodot.git
cd archipelagodot

# Play immediately (opens into a living multi-tier harbor town on Alderhaven)
./play.sh

# Open in the Godot 4 Editor to inspect scenes, shaders, and materials
./play.sh --editor

# Run headless tests + recapture the 6-shot contact sheet (offscreen Xvfb)
./scripts/capture-screenshots.sh
```

*(Set `GODOT_BIN=/path/to/godot4` if Godot is installed outside `~/.local/bin/godot4`.)*

---

## What Godot 4 Unlocks for Archipelago's Look

- **Lighting & Atmosphere (`scripts/render/atmosphere.gd`)**:
  - Forward+ PBR with ACES Filmic tonemapping, SSAO + SSIL (softly grounding every building, wall, and tree), 4-cascade soft PCF shadows with cool sky fill, aerial-perspective horizon fog, and subtle bloom reserved strictly for `#FFC56B` windows and brass lanterns.
  - Live **4-Key Light Switcher** on the top bar: **Morning · Afternoon (hero default) · Dusk · Night · Auto Cycle**.
- **Seamless Sculpted Terrain & Ocean (`shaders/terrain.gdshader`, `shaders/water.gdshader`)**:
  - Zero visible grid, zero mountain cones, zero grey paving plinth slabs.
  - Subdivided geological heightfield with smooth cliff-slate ridges, wide beaches, blended meadows/forest floors, dynamic soft-edged dirt & cobbled roads, organic trodden yards, and depth-ramped animated water (`Shallows → Shelf → Sea → Deep`) with moving shoreline foam.
- **Lantern Diorama Architecture (`scripts/render/building_builder.gd`)**:
  - Real 3D timber-frame geometry (posts, rails, braces), integrated fieldstone base courses, 45–52° steep overhanging roofs with bargeboards & subtle ridge sag, jettied upper floors, tall shuttered emissive windows, hanging function-accent signs (≤ 10% surface rule), warm brass door lanterns (`OmniLight3D` light pools at dusk), soft billboard chimney smoke, and 3 variants per house tier (`Founders → Homesteaders → Townsfolk → Guildfolk → retrofitted Digital Citizens` with solar slates).
- **Mixamo-Compatible Skinned Characters, Curved Ships & Wildlife (`character_builder.gd`, `ship_builder.gd`, `wildlife_manager.gd`)**:
  - Three in-repo sculpted **20-bone Mixamo-rigged `.glb` archetypes** (`humanoid_tunic.glb`, `humanoid_gown.glb`, `humanoid_guard.glb`, generated via `tools/generate_rigged_characters.py`) with smooth 4-bone skinning, baked `Idle` / `Walk` / `Carry` / `Work` skeletal animations (`AnimationPlayer`), and trade hats, helmets, axes, halberds, shields, baskets, and backpacks attached directly to `mixamorig_*` bones via `BoneAttachment3D`.
  - **Drop-in Mixamo `.glb` support**: drop any `.glb` exported from `mixamo.com` into `assets/characters/mixamo/` (see [`assets/characters/README.md`](assets/characters/README.md)) and `character_builder.gd` auto-loads, scales, maps its animations, and attaches trade gear to its Mixamo skeleton.
  - Parametric curved planked wooden hulls (Fishing Boats, Hanseatic Trade Cogs, Twin-Mast Caravels) with wind-billowing sails, trailing wakes, grazing sheep in farm folds, circling harbor gulls, and offshore fish shoals.
- **Dark Oak, Parchment & Brass UI (`scripts/ui/hud.gd`, `scripts/ui/icon_studio.gd`)**:
  - Live 3D-rendered building thumbnails (offscreen `SubViewport`) so cards and 3D silhouettes never drift, flat parchment-roundel goods emblems with trend indicators (`▲ • ▼`), clickable minimap, single docked inspector, named JSON saves (`user://saves/`), and period audio mixer.

---

## Controls

| Input | Action |
| :--- | :--- |
| `WASD` / Arrow Keys / Middle-Drag / `Space + Drag` | Pan camera |
| `Q` / `E` or `Alt + Right-Drag` | Orbit camera yaw |
| `R` / `F` | Adjust camera pitch |
| Mouse Wheel | Smooth zoom (street close-up → sea-chart overview) |
| `V` | Toggle `28° Model-Village` vs `45° Classic` FOV |
| Left-Click | Select building, house, ship, or NPC (or place active structure) |
| Left-Drag (with Road selected) | Draw snapped L-shape Dirt or Cobbled Road run |
| Right-Click | Move selected units/ships, set Rally Point, or cancel placement |
| `X` | Toggle Demolish mode |
| `Space` | Pause / Resume simulation |
| `Esc` | Cancel tool or open Charter & Display Menu |
