#!/bin/bash
set -euo pipefail

FLYDER_ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
FLYDER_BUILD_CONFIGURATION="${1:-release}"
FLYDER_APP_BUNDLE="$FLYDER_ROOT_DIR/.build/app/Flyder.app"
FLYDER_MODULE_CACHE="$FLYDER_ROOT_DIR/.build/module-cache"
# Releases pass the version and an Apple certificate; local builds are 0.0.0 and ad-hoc.
FLYDER_VERSION="${FLYDER_VERSION:-0.0.0}"
FLYDER_SIGNING_IDENTITY="${CODE_SIGNING_IDENTITY:--}"
if [[ ! "$FLYDER_VERSION" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "FLYDER_VERSION must be a MAJOR.MINOR.PATCH version." >&2
    exit 2
fi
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
mkdir -p "$FLYDER_APP_BUNDLE/Contents/MacOS" "$FLYDER_APP_BUNDLE/Contents/Resources" "$FLYDER_APP_BUNDLE/Contents/Frameworks"
cp "$FLYDER_BUILD_BIN_DIR/Flyder" "$FLYDER_APP_BUNDLE/Contents/MacOS/Flyder"
# Sparkle loads from Contents/Frameworks; drop the build folder's absolute rpaths.
ditto "$FLYDER_ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" \
    "$FLYDER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
while IFS= read -r rpath; do
    if [[ "$rpath" == /* ]]; then
        /usr/bin/install_name_tool -delete_rpath "$rpath" "$FLYDER_APP_BUNDLE/Contents/MacOS/Flyder"
    fi
done < <(/usr/bin/otool -l "$FLYDER_APP_BUNDLE/Contents/MacOS/Flyder" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }')
cp "$FLYDER_BUILD_BIN_DIR/FlyderCLI" "$FLYDER_APP_BUNDLE/Contents/MacOS/flyder-cli"
cp "$FLYDER_ROOT_DIR/Resources/Info.plist" "$FLYDER_APP_BUNDLE/Contents/Info.plist"
cp "$FLYDER_ROOT_DIR/Resources/Icon/AppIcon.icns" "$FLYDER_ROOT_DIR/Resources/Icon/MenuBarIcon.svg" "$FLYDER_APP_BUNDLE/Contents/Resources/"
cp "$("$FLYDER_ROOT_DIR/Scripts/fetch-tool.sh" rg)" "$FLYDER_APP_BUNDLE/Contents/MacOS/rg"
cp "$("$FLYDER_ROOT_DIR/Scripts/fetch-tool.sh" fd)" "$FLYDER_APP_BUNDLE/Contents/MacOS/fd"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $FLYDER_VERSION" "$FLYDER_APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $FLYDER_VERSION" "$FLYDER_APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$FLYDER_APP_BUNDLE/Contents/PkgInfo"

# The hardened runtime only with a certificate: it would refuse to load an ad-hoc Sparkle.
flyder_sign() {
    if [[ "$FLYDER_SIGNING_IDENTITY" == - ]]; then
        /usr/bin/codesign --force --sign - "$@"
    else
        /usr/bin/codesign --force --options runtime --timestamp --sign "$FLYDER_SIGNING_IDENTITY" "$@"
    fi
}
FLYDER_SPARKLE="$FLYDER_APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
for component in XPCServices/Installer.xpc XPCServices/Downloader.xpc Updater.app Autoupdate; do
    flyder_sign "$FLYDER_SPARKLE/Versions/B/$component"
done
flyder_sign "$FLYDER_SPARKLE"
flyder_sign "$FLYDER_APP_BUNDLE/Contents/MacOS/flyder-cli"
flyder_sign "$FLYDER_APP_BUNDLE/Contents/MacOS/rg"
flyder_sign "$FLYDER_APP_BUNDLE/Contents/MacOS/fd"
flyder_sign "$FLYDER_APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$FLYDER_APP_BUNDLE"
printf 'Built %s\n' "$FLYDER_APP_BUNDLE"
