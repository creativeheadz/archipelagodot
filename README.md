# Archipelagodot (`v0.2.2`) — Archipelago in Godot 4 (`Lantern Diorama`)

A standalone **Godot 4.4 (GDScript, Forward+ Vulkan)** edition of **Archipelago** — an island city-builder & real-time strategy game built around [`docs/DESIGN_BIBLE.md`](docs/DESIGN_BIBLE.md) ("Lantern Diorama").

It loads layered TOML content packs (`data/packs/01_dawn`, `02_forge_and_academy`, `03_digital_age`), streams live **Old Forge Radio** (`radio.oldforge.tech` Global & UK AzuraCast streams + Now-Playing metadata), plays custom local music folders (`.ogg`/`.mp3`/`.wav`), custom MP3 stream URLs, and bundled CC0 acoustic period music, combat/victory/defeat cues & coastal surf (`assets/sounds/`), and bundles SIL OFL 1.1 serif & sans typography (`assets/fonts/`). All visual assets (3D architecture, procedural PBR materials, GLSL shaders, sculpted 20-bone Mixamo-compatible `.glb` characters, ships, and flying craft) are authored in this repository.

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

### 7. Rival AI Culture Under Siege & Digital Age Flying Craft
![Siege and Airships](assets/screenshots/siege_and_airships.png)

---

## Quick Play on Linux (Prebuilt AppImage — No Godot Install Required)

Download `Archipelago-Godot-x86_64.AppImage` from the [GitHub Releases](https://github.com/creativeheadz/archipelagodot/releases) page, then run:

```bash
chmod +x Archipelago-Godot-x86_64.AppImage
./Archipelago-Godot-x86_64.AppImage
```

*(Pass `--rendering-driver opengl3` if running on older hardware without Vulkan. Custom content packs can be loaded anytime with `ARCHIPELAGO_PACKS_DIR=/path/to/packs ./Archipelago-Godot-x86_64.AppImage`.)*

### Build & Run from Source (Requires Godot 4.4+)

```bash
git clone https://github.com/creativeheadz/archipelagodot.git
cd archipelagodot

# Play immediately (opens into a living multi-tier harbor town on Alderhaven)
./play.sh

# Open in the Godot 4 Editor to inspect scenes, shaders, and materials
./play.sh --editor

# Run full headless parity test suite + recapture the 7-shot contact sheet (offscreen Xvfb)
./scripts/capture-screenshots.sh

# Build a self-contained Linux x86_64 AppImage locally (outputs dist/Archipelago-Godot-x86_64.AppImage)
./scripts/build-appimage.sh
```

*(Set `GODOT_BIN=/path/to/godot4` if Godot is installed outside `~/.local/bin/godot4`.)*

---

## Highlights & Feature Parity

- **Autonomous AI Rival Cultures & Full Diplomacy (`scripts/core/diplomacy_data.gd`, `sim_engine.gd`)**:
  - Up to 5 distinct autonomous AI settlements (*Hanseatic Guild of Bergedorf*, *Sovereign Duchy of Valen*, *Maritima Free Republic*, *Aurelian Scholars' League*, *Solis Ironworks Syndicate*) grow across outer islands from Founders to Guildfolk with faction pennants and trade vessels.
  - Sail a ship or fly an aircraft near their shores to discover them, then open **Diplomacy** to send gifts, sign **Trade Pacts**, forge **Alliances** (sharing sea charts), import/export specialty goods, or wage war.
- **Combat, Skirmish Mode & Siege Warfare**:
  - Land, naval, and aerial combat with animated projectiles, Watchtower defensive bolts, and an optional **Skirmish Mode** with **Corsair Raiders** (plus a manual **Spawn Raider Wave** button in the Menu).
  - Besiege enemy buildings during war: world-space HP bars, animated flames, dark damage smoke, scorched rubble on collapse, and passive repair when undisturbed. Taking a rival's Contor forces **surrender** — **Demand Tribute (Vassal)** or **Annex Island & Treasury**.
  - Dynamic combat soundtrack automatically transitions to battle, victory, and defeat cues (`music_battle.ogg`, `music_victory_theme.ogg`, `music_defeat_theme.ogg`).
- **Formations, Drag Box-Selection, Overseas Transport & Trade Routes**:
  - Left-drag a screen-space selection box or **double-click** any unit to select all units of that type in view; command them in **Box / Line / Wedge / Loose** formations.
  - **Troop Transports** embark up to 4 land units and disembark them onto distant island beaches; **Fishing Boats** harvest offshore fish shoals; **Trade Cogs** load/unload cargo and run **automated trade routes** with diplomatic partners.
  - Set **3D Meeting Point (Rally Point)** flags on training buildings (`Barracks`, `Archery Range`, `Harbor Shipyard`, `Skyport Aerodrome`) with 20-slot queues (`Shift+Click` queues 5; click queue chips for 100% refund).
- **Tech Tree, Packs Manager & 5 Archipelago Map Sizes**:
  - Research technologies in the **Techs** ledger (accelerated by `+35%` per active **Royal Academy**) to boost workshop output, Market Cart speed, and tax revenue.
  - Toggle optional content packs (`02_forge_and_academy`, `03_digital_age`, or custom packs) in **Packs**, and generate worlds across 5 map sizes: **Standard (72×56 · 3 Islands)**, **Large (128×96 · 8 Islands)**, **Huge (192×144 · 14 Islands)**, **Grand (256×192 · 22 Islands)**, and **Continental (320×240 · 30 Islands)**.
- **Lantern Diorama Visuals, Mixamo Characters & Digital Age Flying Craft**:
  - Forward+ PBR with ACES tonemapping, SSAO/SSIL, 4-key lighting (**Morning · Afternoon · Dusk · Night · Cycle**), seamless sculpted terrain & depth-ramped water, 3D timber-framed architecture across 5 tiers (**Founders → Homesteaders → Townsfolk → Guildfolk → retrofitted Digital Citizens**), and warm brass/canvas **Recon Gyrocopters** & **Sky-Courier Airships**.
  - Three sculpted **20-bone Mixamo-rigged `.glb` archetypes** (`humanoid_tunic.glb`, `humanoid_gown.glb`, `humanoid_guard.glb`) with `Idle / Walk / Carry / Work` animations, `BoneAttachment3D` trade tools/weapons/carried logs & crates, conversing townsfolk pairs, and automatic drop-in Mixamo `.glb` override support (`assets/characters/mixamo/` or `user://mixamo/`).
- **Live Old Forge Radio, Custom Music, Graphics Presets, 4K UI Scale, Named+Autosaves & Update Checker**:
  - Live **Old Forge Radio** streaming (`radio.oldforge.tech` Global & UK MP3 streams with AzuraCast live Now-Playing metadata & phase-aligned crossfade buffering), **Custom Music Folder** (`.ogg`/`.mp3`/`.wav`), **Custom Radio Stream URL**, and 10 bundled CC0 acoustic tracks — all with independent channel toggles & volume sliders.
  - Persisted **Low / Medium / High** graphics presets, **Auto / 100%–200% UI Scale** (`Ctrl +` / `Ctrl -` / `Ctrl 0`), **Named Saves + 3 rotating autosaves** with **Keep As...** promotion, and non-blocking GitHub Release update checks (`Updates`).

---

## Content Packs (`data/packs/`)

| Pack | ID | Contents |
| :--- | :--- | :--- |
| `01_dawn/` | `dawn` | Core founding economy, 3 tiers (Founders, Homesteaders, Townsfolk), Market Stalls, Dirt & Cobbled Roads, Harbor Shipyard fleet (`fishing_boat`, `trade_ship`, `troop_transport`), land units, and early techs |
| `02_forge_and_academy/` | `forge_and_academy` | Steel, Manuscripts, Metal Forge (`forge_aura`), Royal Academy (`academy_research`), Archery Range, Crossbowmen, Tier 4 **Guildfolk** (`merchants`), and Guild techs |
| `03_digital_age/` | `digital_age` | Silicon, Microchips, Electronics, Composites, retrofitted Solar/Cleanroom/Data Tower buildings, Skyport Aerodrome, Tier 5 **Digital Citizens** (`innovators`), **Recon Gyrocopter**, **Sky-Courier Airship**, and Digital techs |

---

## Controls

| Input | Action |
| :--- | :--- |
| `WASD` / Arrow Keys / Middle-Drag / `Space + Drag` | Pan camera |
| `Q` / `E` or `Alt + Right-Drag` | Orbit camera yaw |
| `R` / `F` | Adjust camera pitch |
| Mouse Wheel | Smooth zoom (street close-up → sea-chart overview) |
| Click / Drag Minimap | Jump or pan directly to any island |
| `V` | Toggle `28° Model-Village` vs `45° Classic` FOV |
| Left-Click | Select building, house, ship, aircraft, or NPC (or place active structure; `Shift+Click` keeps placing) |
| Left-Drag (Select Mode) | Drag selection box to select multiple units, ships, or aircraft |
| Double-Click a Unit | Select every unit of that type currently in view |
| Left-Drag (Road Selected) | Draw snapped L-shape Dirt or Cobbled Road run |
| Right-Click (Units Selected) | Move in formation, **Gather** (Villagers), **Fish** (Fishing Boats), **Board** Troop Transport, **Disembark** ashore, **Attack** hostile unit, or **Besiege** wartime building |
| Right-Click (Training Building Selected) | Set the 3D **Meeting Point (Rally Point)** flag |
| `Ctrl +` / `Ctrl -` / `Ctrl 0` | Adjust **UI Scale** (`100%–200%` or `Auto`; persisted) |
| `X` | Toggle Demolish mode (50% refund) |
| `Space` | Pause / Resume simulation |
| `Esc` | Cancel tool or open Charter & Display Menu |
