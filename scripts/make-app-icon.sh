#!/usr/bin/env bash
# Build a complete macOS icns (16–1024, 1x and 2x) from the 1024 master.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_ICNS="$ROOT/menubar/Resources/AppIcon.icns"
MASTER="/tmp/narada-icon-master.png"
ICONSET="$(mktemp -d -t narada-iconset)"
ICONSET_DIR="$ICONSET/AppIcon.iconset"

mkdir -p "$ICONSET_DIR"

if [[ -f "$SRC_ICNS" ]]; then
  sips -s format png "$SRC_ICNS" --out "$MASTER" >/dev/null
else
  echo "error: missing $SRC_ICNS" >&2
  exit 1
fi

# Prefer a 1024/512 PNG drop-in if present (Resources).
for candidate in \
  "$ROOT/menubar/Resources/NaradaKartalIconDark.png" \
  "$ROOT/menubar/Resources/NaradaKartalIconDark-512.png" \
  "$ROOT/menubar/Resources/NaradaKartalIcon.png" \
  "$ROOT/menubar/Resources/AppIcon.png" \
  "$ROOT/menubar/Resources/Narada-app-icon.png"
do
  if [[ -f "$candidate" ]]; then
    MASTER="$candidate"
    break
  fi
done

make_size() {
  local px="$1" name="$2"
  sips -z "$px" "$px" "$MASTER" --out "$ICONSET_DIR/$name" >/dev/null
}

make_size 16   icon_16x16.png
make_size 32   icon_16x16@2x.png
make_size 32   icon_32x32.png
make_size 64   icon_32x32@2x.png
make_size 128  icon_128x128.png
make_size 256  icon_128x128@2x.png
make_size 256  icon_256x256.png
make_size 512  icon_256x256@2x.png
make_size 512  icon_512x512.png
make_size 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET_DIR" -o "$SRC_ICNS"
rm -rf "$ICONSET"
echo "Wrote complete icns: $SRC_ICNS"
