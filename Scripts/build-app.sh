#!/bin/bash
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_BUILD_CONFIGURATION="${1:-release}"
FLYDER_APP_BUNDLE="$FLYDER_ROOT_DIR/.build/app/Flyder.app"
FLYDER_MODULE_CACHE="$FLYDER_ROOT_DIR/.build/module-cache"
FLYDER_SPM_ARGS=(
    --package-path "$FLYDER_ROOT_DIR"
    --cache-path "$FLYDER_ROOT_DIR/.build/spm-cache"
    --config-path "$FLYDER_ROOT_DIR/.build/spm-config"
    --security-path "$FLYDER_ROOT_DIR/.build/spm-security"
    --manifest-cache local
    --disable-sandbox
    --configuration "$FLYDER_BUILD_CONFIGURATION"
)

mkdir -p "$FLYDER_MODULE_CACHE"
export SWIFTPM_MODULECACHE_OVERRIDE="$FLYDER_MODULE_CACHE"
swift build "${FLYDER_SPM_ARGS[@]}"
FLYDER_BUILD_BIN_DIR="$(swift build "${FLYDER_SPM_ARGS[@]}" --show-bin-path)"

rm -rf "$FLYDER_APP_BUNDLE"
mkdir -p "$FLYDER_APP_BUNDLE/Contents/MacOS" "$FLYDER_APP_BUNDLE/Contents/Resources"
cp "$FLYDER_BUILD_BIN_DIR/Flyder" "$FLYDER_APP_BUNDLE/Contents/MacOS/Flyder"
cp "$FLYDER_BUILD_BIN_DIR/FlyderCLI" "$FLYDER_APP_BUNDLE/Contents/MacOS/flyder-cli"
cp "$FLYDER_ROOT_DIR/Resources/Info.plist" "$FLYDER_APP_BUNDLE/Contents/Info.plist"
cp "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.icns" "$FLYDER_ROOT_DIR/Resources/Icon/MenuBarIcon.svg" "$FLYDER_APP_BUNDLE/Contents/Resources/"
cp "$("$FLYDER_ROOT_DIR/Scripts/fetch-tool.sh" rg)" "$FLYDER_APP_BUNDLE/Contents/MacOS/rg"
cp "$("$FLYDER_ROOT_DIR/Scripts/fetch-tool.sh" fd)" "$FLYDER_APP_BUNDLE/Contents/MacOS/fd"
printf 'APPL????' > "$FLYDER_APP_BUNDLE/Contents/PkgInfo"

/usr/bin/codesign --force --sign - "$FLYDER_APP_BUNDLE/Contents/MacOS/flyder-cli"
/usr/bin/codesign --force --sign - "$FLYDER_APP_BUNDLE/Contents/MacOS/rg"
/usr/bin/codesign --force --sign - "$FLYDER_APP_BUNDLE/Contents/MacOS/fd"
/usr/bin/codesign --force --sign - "$FLYDER_APP_BUNDLE"
printf 'Built %s\n' "$FLYDER_APP_BUNDLE"
