#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_BIN="${GODOT_BIN:-$HOME/.local/bin/godot4}"

if [[ ! -d "$ROOT_DIR/.godot/imported" ]]; then
  echo "First run: importing Godot assets..."
  "$GODOT_BIN" --headless --path "$ROOT_DIR" --import >/dev/null 2>&1 || true
fi

if [[ "${1:-}" == "--editor" ]]; then
  exec "$GODOT_BIN" --editor --path "$ROOT_DIR"
else
  exec "$GODOT_BIN" --path "$ROOT_DIR" "$@"
fi
