#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT/Artwork/AppIcon.svg"
OUT="$ROOT/Resources/Assets.xcassets/AppIcon.appiconset"

if ! command -v rsvg-convert >/dev/null 2>&1; then
  printf '%s\n' 'rsvg-convert is required. Install librsvg with: brew install librsvg' >&2
  exit 1
fi

mkdir -p "$OUT"
rsvg-convert --width 1024 --height 1024 --output "$OUT/AppIcon.png" "$SOURCE"
# The onboarding screen shows the icon too.
cp "$OUT/AppIcon.png" "$ROOT/Resources/Assets.xcassets/Logo.imageset/Logo.png"
printf 'Generated %s\n' "${OUT#"$ROOT/"}/AppIcon.png"
