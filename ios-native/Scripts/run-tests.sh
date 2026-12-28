#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJ_DIR"

MODE="${1:-all}"
RESULT_PATH="${2:-$PROJ_DIR/test-results.xcresult}"

SIM_JSON="$(xcrun simctl list devices available -j)"
UDID="$(python3 -c '
import json, sys
data = json.loads(sys.stdin.read())
devices = []
for rt, items in data.get("devices", {}).items():
    if "iOS" not in rt:
        continue
    for d in items:
        if d.get("isAvailable") and "iPhone" in d.get("name", ""):
            devices.append((rt, d["name"], d["udid"]))
devices.sort(reverse=True)
if not devices:
    sys.exit(1)
print(devices[0][2])
' <<< "$SIM_JSON")"

echo "Selected simulator UDID: $UDID"
rm -rf "$RESULT_PATH"

ARGS=(-project SubsTrackerNative.xcodeproj -scheme SubsTrackerNative -configuration Debug -destination "platform=iOS Simulator,id=$UDID" -resultBundlePath "$RESULT_PATH")
if [ "$MODE" = "unit" ]; then
  ARGS+=(-only-testing:SubsTrackerNativeTests)
elif [ "$MODE" = "ui" ]; then
  ARGS+=(-only-testing:SubsTrackerNativeUITests)
fi

xcodebuild test "${ARGS[@]}"
