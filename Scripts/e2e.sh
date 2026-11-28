#!/bin/bash
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_E2E_DIR="$(mktemp -d "${TMPDIR:-/tmp}/flyder-e2e.XXXXXX")"
trap 'rm -rf "$FLYDER_E2E_DIR"; /usr/bin/killall Flyder >/dev/null 2>&1 || true' EXIT

"$FLYDER_ROOT_DIR/Scripts/build-app.sh" debug
# Real mouse clicks and drags, and reading text styles, for the tests (see Tests/E2E/Support).
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/click.swift" -o "$FLYDER_E2E_DIR/click"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/drag.swift" -o "$FLYDER_E2E_DIR/drag"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/text_styles.swift" -o "$FLYDER_E2E_DIR/text_styles"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/mouse.swift" -o "$FLYDER_E2E_DIR/mouse"
/usr/bin/killall Flyder >/dev/null 2>&1 || true
status=0
for test in "$FLYDER_ROOT_DIR"/Tests/E2E/*.py; do
    printf '\n== %s\n' "$(basename "$test")"
    python3 -I "$test" "$FLYDER_ROOT_DIR/build/Flyder.app" "$FLYDER_E2E_DIR" || status=1
done
exit "$status"
