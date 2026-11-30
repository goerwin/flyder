#!/bin/bash
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

/usr/bin/killall -TERM Flyder >/dev/null 2>&1 || true
"$FLYDER_ROOT_DIR/Scripts/build-app.sh" debug
/usr/bin/open "$FLYDER_ROOT_DIR/.build/app/Flyder.app" --args "$@"
