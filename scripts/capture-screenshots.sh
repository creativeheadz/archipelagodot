#!/usr/bin/env bash
# Captures the Design Bible Section 18 Contact Sheet on a hidden virtual display (Xvfb).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/assets/screenshots}"
GODOT_BIN="${GODOT_BIN:-$HOME/.local/bin/godot4}"
LAVAPIPE_ICD="${LAVAPIPE_ICD:-/usr/share/vulkan/icd.d/lvp_icd.json}"

mkdir -p "$OUT_DIR"

echo "Running headless tests first..."
"$GODOT_BIN" --headless --path "$ROOT_DIR" --script res://scripts/run_tests.gd

echo "Rendering Design Bible Contact Sheet into $OUT_DIR ..."
# Use lavapipe Vulkan if available (Forward+ with SSAO, shadows, glow); falls back to opengl3 if needed
if [[ -f "$LAVAPIPE_ICD" ]]; then
  VK_ICD_FILENAMES="$LAVAPIPE_ICD" \
    timeout 180 xvfb-run -a -s "-screen 0 1440x900x24" \
    "$GODOT_BIN" --path "$ROOT_DIR" -- --showcase-dir="$OUT_DIR"
else
  timeout 180 xvfb-run -a -s "-screen 0 1440x900x24" \
    "$GODOT_BIN" --rendering-driver opengl3 --path "$ROOT_DIR" -- --showcase-dir="$OUT_DIR"
fi

echo "Captured screenshots:"
ls -lh "$OUT_DIR"/*.png
