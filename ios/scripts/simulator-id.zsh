#!/usr/bin/env zsh
set -euo pipefail

if ! simulator_inventory="$(xcrun simctl list devices runtimes available -j 2>/dev/null)"; then
  print -u2 -- "Couldn't read the Simulator list. Check that Xcode is installed and selected with xcode-select."
  exit 1
fi

simulator_id="$(python3 -c '
import json
import sys

inventory = json.load(sys.stdin)
runtimes = []
for runtime in inventory["runtimes"]:
    if runtime.get("platform") != "iOS":
        continue
    version = tuple(int(part) for part in runtime["version"].split("."))
    # Device-specific runtimes (e.g. iOS-27-2-iPhone19-4) share a version with the general one.
    is_general = runtime["identifier"].endswith("iOS-" + runtime["version"].replace(".", "-"))
    if version >= (26,):
        runtimes.append(((version, is_general), inventory["devices"].get(runtime["identifier"], [])))

devices = [
    device
    for _, runtime_devices in sorted(runtimes, reverse=True, key=lambda item: item[0])
    for device in runtime_devices
]
for family in ("iPhone", "iPad"):
    match = next((d for d in devices if d.get("name", "").startswith(family)), None)
    if match:
        print(match["udid"])
        break
' <<< "$simulator_inventory")"

if [[ -z "$simulator_id" ]]; then
  print -u2 -- "No available iOS 26 or later Simulator found. Install a Simulator runtime in Xcode or pass SIMULATOR_ID=<uuid>."
  exit 1
fi

print -r -- "$simulator_id"
