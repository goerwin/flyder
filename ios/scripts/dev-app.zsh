#!/usr/bin/env zsh
set -euo pipefail

APP_NAME="FlyderMobile"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_PATH="$PROJECT_DIR/$APP_NAME.xcodeproj"
SCHEME="${SCHEME:-FlyderMobile}"
CONFIGURATION="${CONFIGURATION:-Debug}"
BUNDLE_ID="${BUNDLE_ID:-com.goerwin.FlyderMobile}"
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-$PROJECT_DIR/.build/DerivedData}"
SIMULATOR_ID="${SIMULATOR_ID:-}"

developer_dir="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
if [[ -z "$developer_dir" ]]; then
  print -u2 -- "No active Xcode developer directory found. Select Xcode with xcode-select or set DEVELOPER_DIR."
  exit 1
fi

device_hub_app="$(dirname "$developer_dir")/Applications/DeviceHub.app"
if [[ ! -d "$device_hub_app" ]]; then
  print -u2 -- "Device Hub not found at $device_hub_app. This target requires Xcode 27 or later."
  exit 1
fi

if [[ -z "$SIMULATOR_ID" ]]; then
  SIMULATOR_ID="$(zsh "$SCRIPT_DIR/simulator-id.zsh")"
fi

APP_PATH="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION-iphonesimulator/$APP_NAME.app"

print -- "Using Simulator $SIMULATOR_ID ($CONFIGURATION)"
xcrun simctl boot "$SIMULATOR_ID" 2>/dev/null || true
xcrun simctl bootstatus "$SIMULATOR_ID" -b

xcodebuild -quiet \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "id=$SIMULATOR_ID" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  build

xcrun simctl install "$SIMULATOR_ID" "$APP_PATH"
open -a "$device_hub_app"
xcrun simctl launch "$SIMULATOR_ID" "$BUNDLE_ID"
