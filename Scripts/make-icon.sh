#!/bin/bash
# Rebuilds Resources/Icon/AppIcon.icns from Resources/Icon/AppIcon.svg. Run after editing the SVG.
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$FLYDER_ICONSET"
for size in 16 32 128 256 512; do
    swift "$FLYDER_ROOT_DIR/Scripts/render-svg.swift" "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.svg" "$FLYDER_ICONSET/icon_${size}x${size}.png" "$size"
    swift "$FLYDER_ROOT_DIR/Scripts/render-svg.swift" "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.svg" "$FLYDER_ICONSET/icon_${size}x${size}@2x.png" "$((size * 2))"
done
iconutil -c icns "$FLYDER_ICONSET" -o "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.icns"
rm -rf "$(dirname "$FLYDER_ICONSET")"
printf 'Wrote %s\n' "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.icns"
