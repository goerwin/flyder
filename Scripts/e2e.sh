#!/bin/bash
# Runs every suite in Tests/E2E, or only one: SUITE=palette.
# FLYDER_E2E_SCREENSHOTS=<folder> saves a screenshot there for each failed check.
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_E2E_SUITES=("$FLYDER_ROOT_DIR"/Tests/E2E/${SUITE:-*}.py)
if [ ! -f "${FLYDER_E2E_SUITES[0]}" ]; then
    echo "There is no suite ${SUITE:-} in Tests/E2E." >&2
    exit 2
fi
FLYDER_E2E_DIR="$(mktemp -d "${TMPDIR:-/tmp}/flyder-e2e.XXXXXX")"
trap 'rm -rf "$FLYDER_E2E_DIR"; /usr/bin/killall Flyder >/dev/null 2>&1 || true' EXIT

"$FLYDER_ROOT_DIR/Scripts/build-app.sh" debug
# Real mouse clicks and drags, held keys, and reading text styles, for the tests (see Tests/E2E/Support).
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/click.swift" -o "$FLYDER_E2E_DIR/click"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/drag.swift" -o "$FLYDER_E2E_DIR/drag"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/text_styles.swift" -o "$FLYDER_E2E_DIR/text_styles"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/mouse.swift" -o "$FLYDER_E2E_DIR/mouse"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/cursor.swift" -o "$FLYDER_E2E_DIR/cursor"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/caret_place.swift" -o "$FLYDER_E2E_DIR/caret_place"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/driver.swift" -o "$FLYDER_E2E_DIR/driver"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/hold.swift" -o "$FLYDER_E2E_DIR/hold"
swiftc -O "$FLYDER_ROOT_DIR/Tests/E2E/Support/caps_lock.swift" -o "$FLYDER_E2E_DIR/caps_lock"
/usr/bin/killall Flyder >/dev/null 2>&1 || true
# The suites use their own session and config; a run must never change the real ones.
real_files() {
    shasum "$HOME/Library/Application Support/Flyder/session.json" "$HOME/.config/flyder/config.json" 2>/dev/null || true
    find "$HOME/Library/Application Support/Flyder/History" -type f -exec shasum {} + 2>/dev/null || true
}
real_before="$(real_files)"
status=0
# Runs a suite with the watchdog beside it. Returns 0 if it passed, 1 if it failed, and 2 if it
# failed while an alert or dialog was in the way (worth one more try).
run_suite() {
    local log="$FLYDER_E2E_DIR/watchdog.log"
    python3 -I "$FLYDER_ROOT_DIR/Tests/E2E/Support/watchdog.py" > "$log" &
    local watchdog=$!
    local result=0
    python3 -Iu "$1" "$FLYDER_ROOT_DIR/.build/app/Flyder.app" "$FLYDER_E2E_DIR" || result=1
    kill "$watchdog"; wait "$watchdog" 2>/dev/null || true
    if [ "$result" -ne 0 ]; then
        printf -- '-- seen during the suite:\n'; sed 's/^/   /' "$log"
        grep -q "alert or dialog" "$log" && result=2
    fi
    return "$result"
}
for test in "${FLYDER_E2E_SUITES[@]}"; do
    # Typed text would come out in capitals, and the suites would fail for no real reason.
    if [ "$("$FLYDER_E2E_DIR/caps_lock")" = on ]; then
        printf '\nStopped before %s: Caps Lock is on. Turn it off and run again.\n' "$(basename "$test")"
        exit 1
    fi
    printf '\n== %s\n' "$(basename "$test")"
    started=$SECONDS
    run_suite "$test" && { printf -- '-- %ss\n' "$((SECONDS - started))"; continue; }
    if [ $? -eq 2 ]; then
        printf -- '-- an alert got in the way: running the suite again\n'
        /usr/bin/killall Flyder >/dev/null 2>&1 || true
        run_suite "$test" && continue
    fi
    status=1
done
if [ "$(real_files)" != "$real_before" ]; then
    echo "FAIL a suite changed the real session, config or history"; status=1
fi
exit "$status"
