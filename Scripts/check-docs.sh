#!/bin/bash
# Fails if docs/COMMANDS.md doesn't match the menus of the built app (fix: make docs).
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if ! "$FLYDER_ROOT_DIR/build/Flyder.app/Contents/MacOS/Flyder" --print-commands | diff -q - "$FLYDER_ROOT_DIR/docs/COMMANDS.md" >/dev/null; then
    echo "docs/COMMANDS.md is out of date: run make docs"; exit 1
fi
