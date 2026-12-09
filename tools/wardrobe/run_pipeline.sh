#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${1:-$ROOT/assets/wardrobe}"

if command -v blender >/dev/null 2>&1; then
  BLENDER="$(command -v blender)"
elif [[ -x "/Applications/Blender.app/Contents/MacOS/blender" ]]; then
  BLENDER="/Applications/Blender.app/Contents/MacOS/blender"
else
  echo "Error: Blender not found on PATH or at /Applications/Blender.app/Contents/MacOS/blender" >&2
  exit 1
fi

echo "==> [1/3] Building Golden Mannequin bases (CPU)..."
"$BLENDER" --background \
  --python "$ROOT/tools/wardrobe/build_mannequin.py" -- \
  --out "$OUT/bases"

echo "==> [2/3] Building Tier A + Tier B starter kit (CPU)..."
"$BLENDER" --background \
  --python "$ROOT/tools/wardrobe/build_starter_kit.py" -- \
  --bases "$OUT/bases" \
  --out "$OUT"

echo "==> [3/3] Validating all generated GLBs with Cauldron3D.Formats.Mannequin..."
(cd "$ROOT/cauldron_3d_formats" && mix cauldron.wardrobe.validate --manifest "$OUT/manifest.json")
