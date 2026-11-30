#!/bin/bash
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_BASELINE_APP="$FLYDER_ROOT_DIR/.build/app/BenchBaseline.app"

"$FLYDER_ROOT_DIR/Scripts/build-app.sh" release
FLYDER_BUILD_BIN_DIR="$(swift build --package-path "$FLYDER_ROOT_DIR" --configuration release --show-bin-path)"
swift build --package-path "$FLYDER_ROOT_DIR" --configuration release --product BenchBaseline
swift build --package-path "$FLYDER_ROOT_DIR" --configuration release --product FlyderBench
swift build --package-path "$FLYDER_ROOT_DIR" --configuration release --product SearchBench
swift build --package-path "$FLYDER_ROOT_DIR" --configuration release --product SwitchBench

rm -rf "$FLYDER_BASELINE_APP"
mkdir -p "$FLYDER_BASELINE_APP/Contents/MacOS"
cp "$FLYDER_BUILD_BIN_DIR/BenchBaseline" "$FLYDER_BASELINE_APP/Contents/MacOS/"
/usr/libexec/PlistBuddy \
    -c "Add :CFBundleExecutable string BenchBaseline" \
    -c "Add :CFBundleIdentifier string com.goerwin.Flyder.BenchBaseline" \
    -c "Add :CFBundlePackageType string APPL" \
    -c "Add :NSPrincipalClass string NSApplication" \
    "$FLYDER_BASELINE_APP/Contents/Info.plist" >/dev/null
/usr/bin/codesign --force --sign - "$FLYDER_BASELINE_APP"

"$FLYDER_BUILD_BIN_DIR/FlyderBench" "$FLYDER_ROOT_DIR/.build/app/Flyder.app" "$FLYDER_BASELINE_APP"
"$FLYDER_BUILD_BIN_DIR/SearchBench" "$FLYDER_ROOT_DIR/.build/app/Flyder.app/Contents/MacOS"
"$FLYDER_BUILD_BIN_DIR/SwitchBench" "$FLYDER_ROOT_DIR/.build/app/Flyder.app"
