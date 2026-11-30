#!/bin/bash
# Writes docs/COMMANDS.md (from the app's menus) and the README's settings table (from
# Config.settings) with the built app. `make test` fails while either is out of date.
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="$FLYDER_ROOT_DIR/.build/app/Flyder.app/Contents/MacOS/Flyder"
README="$FLYDER_ROOT_DIR/README.md"
COMMANDS="$FLYDER_ROOT_DIR/docs/COMMANDS.md"

commands="$("$APP" --print-commands)"
settings="$(mktemp)"; trap 'rm -f "$settings"' EXIT
"$APP" --print-settings > "$settings"
# The README with the lines between the settings markers replaced.
readme="$(awk -v table="$settings" '
    /<!-- settings:end -->/ { skipping = 0 }
    !skipping { print }
    /<!-- settings:start/ { while ((getline line < table) > 0) print line; skipping = 1 }
' "$README")"

printf '%s\n' "$commands" > "$COMMANDS"
printf '%s\n' "$readme" > "$README"
