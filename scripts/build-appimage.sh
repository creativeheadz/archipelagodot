#!/usr/bin/env bash
# Builds a self-contained Linux x86_64 AppImage for Archipelago (Godot 4.4.1).
# Automatically downloads Godot 4.4.1 Linux export template & appimagetool if missing.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APPDIR="$DIST_DIR/Archipelagodot.AppDir"
OUT_APPIMAGE="$DIST_DIR/Archipelago-Godot-x86_64.AppImage"
TOOL="$DIST_DIR/appimagetool-x86_64.AppImage"
GODOT_BIN="${GODOT_BIN:-$HOME/.local/bin/godot4}"
GODOT_VER="${GODOT_VER:-4.4.1-stable}"
TEMPLATE_DIR="$HOME/.local/share/godot/export_templates/${GODOT_VER//-/.}"

cd "$ROOT_DIR"
mkdir -p "$DIST_DIR/linux"

# 1. Ensure Godot 4.4.1 export templates exist (linux_release.x86_64)
if [[ ! -f "$TEMPLATE_DIR/linux_release.x86_64" ]]; then
  echo "==> Installing Godot ${GODOT_VER} export templates into $TEMPLATE_DIR ..."
  mkdir -p "$TEMPLATE_DIR"
  TPZ="$DIST_DIR/Godot_v${GODOT_VER}_export_templates.tpz"
  if [[ ! -f "$TPZ" ]]; then
    curl -fSL --progress-bar -o "$TPZ" \
      "https://github.com/godotengine/godot/releases/download/${GODOT_VER}/Godot_v${GODOT_VER}_export_templates.tpz"
  fi
  python3 - "$TPZ" "$TEMPLATE_DIR" << 'PY'
import os, sys, zipfile
tpz, out_dir = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(tpz) as zf:
    for info in zf.infolist():
        name = os.path.basename(info.filename)
        if not name:
            continue
        if name.startswith("linux_") or name.startswith("windows_") or name == "version.txt":
            dest = os.path.join(out_dir, name)
            with zf.open(info) as src, open(dest, "wb") as dst:
                dst.write(src.read())
            if name.startswith("linux_"):
                os.chmod(dest, 0o755)
print("Extracted Linux & Windows templates to", out_dir)
PY
fi

# 2. Ensure project resources are imported cleanly
echo "==> Importing Godot project assets..."
"$GODOT_BIN" --headless --path "$ROOT_DIR" --import >/dev/null 2>&1 || true

# 3. Export self-contained Linux x86_64 binary (embedded PCK)
echo "==> Exporting Linux x86_64 release binary..."
"$GODOT_BIN" --headless --path "$ROOT_DIR" --export-release "Linux" "$DIST_DIR/linux/archipelagodot.x86_64"

if [[ ! -f "$DIST_DIR/linux/archipelagodot.x86_64" ]]; then
  echo "ERROR: Godot export failed — $DIST_DIR/linux/archipelagodot.x86_64 not found."
  exit 1
fi

# 4. Assemble AppDir
echo "==> Assembling AppDir..."
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin"
mkdir -p "$APPDIR/usr/share/archipelagodot"
mkdir -p "$APPDIR/usr/share/icons/hicolor/256x256/apps"
mkdir -p "$APPDIR/usr/share/icons/hicolor/scalable/apps"

cp "$DIST_DIR/linux/archipelagodot.x86_64" "$APPDIR/usr/bin/archipelagodot"
chmod +x "$APPDIR/usr/bin/archipelagodot"
if [[ -f "$DIST_DIR/linux/archipelagodot.pck" ]]; then
  cp "$DIST_DIR/linux/archipelagodot.pck" "$APPDIR/usr/bin/archipelagodot.pck"
fi

# Bundle external copy of data/packs so users can inspect or override via ARCHIPELAGO_PACKS_DIR
cp -r "$ROOT_DIR/data" "$APPDIR/usr/share/archipelagodot/data"
cp "$ROOT_DIR/packaging/archipelagodot.desktop" "$APPDIR/archipelagodot.desktop"
cp "$ROOT_DIR/packaging/archipelagodot.png" "$APPDIR/archipelagodot.png"
cp "$ROOT_DIR/packaging/archipelagodot.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/archipelagodot.png"
cp "$ROOT_DIR/packaging/archipelagodot.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/archipelagodot.svg"
ln -sf archipelagodot.png "$APPDIR/.DirIcon"

cat > "$APPDIR/AppRun" << 'EOF'
#!/usr/bin/env bash
HERE="$(dirname "$(readlink -f "$0")")"
exec "${HERE}/usr/bin/archipelagodot" "$@"
EOF
chmod +x "$APPDIR/AppRun"

# 5. Download appimagetool if needed & package AppImage
if [[ ! -x "$TOOL" ]]; then
  echo "==> Downloading appimagetool..."
  curl -fsSL -o "$TOOL" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  chmod +x "$TOOL"
fi

echo "==> Packaging $OUT_APPIMAGE..."
rm -f "$OUT_APPIMAGE"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" "$APPDIR" "$OUT_APPIMAGE"
chmod +x "$OUT_APPIMAGE"

echo "==> Done: $OUT_APPIMAGE ($(du -h "$OUT_APPIMAGE" | cut -f1))"
