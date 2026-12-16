# Archipelagodot — Project Engineering Instructions

## Design Bible & Ownership
- [`docs/DESIGN_BIBLE.md`](docs/DESIGN_BIBLE.md) is the source of truth for look, motion, sound, interface, and wording ("Lantern Diorama").
- **All visual assets are authored in this repository** (GDScript procedural builders, GLSL shaders, procedural PBR textures, and Python glTF generators under `tools/`). Do not commit downloaded model, texture, or icon packs. Bundled third-party media is limited to SIL OFL fonts (`assets/fonts/CREDITS.txt`) and CC0 audio (`assets/sounds/CREDITS.txt`).
- Local Mixamo test `.glb` files go in `assets/characters/mixamo/` (gitignored).

## Verification & Screenshots
- Run `./scripts/capture-screenshots.sh` before tagging or shipping visual changes. It runs `scripts/run_tests.gd` headless first, then captures the Design Bible contact sheet on a hidden virtual display (`xvfb-run`); never open a game window on the desktop to capture.
- Inspect every captured screenshot in `assets/screenshots/` before committing.
- Keep `README.md` in sync with controls, features, packs (`data/packs/*`), and screenshots.

## Naming
- The game is called **Archipelago** (repository slug: `archipelagodot`). Player-facing text, pack names, code comments, and documentation never name other games.
- Population tiers display as **Founders, Homesteaders, Townsfolk, Guildfolk, Digital Citizens**; internal IDs stay `pioneers`, `settlers`, `citizens`, `merchants`, `innovators` so content packs and saves stay compatible. The dwelling is the **House**.

## Git
- Never add attribution trailers (`Co-Authored-By`, session trailers, or "Generated with ..." lines) to commit messages or PR descriptions. A commit message ends with its own last line.
