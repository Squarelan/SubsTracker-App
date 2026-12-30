#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJ_DIR"

MODE="all"
DEVICE_KIND="iphone"
EXPLICIT_UDID=""
RESULT_PATH="$PROJ_DIR/test-results.xcresult"

while [ $# -gt 0 ]; do
  case "$1" in
    all|unit|ui|ipad)
      MODE="$1"
      if [ "$1" = "ipad" ]; then
        DEVICE_KIND="ipad"
      fi
      shift
      ;;
    --device)
      DEVICE_KIND="${2:-iphone}"
      shift 2
      ;;
    --udid)
      EXPLICIT_UDID="${2:-}"
      shift 2
      ;;
    --result)
      RESULT_PATH="${2:-$RESULT_PATH}"
      shift 2
      ;;
    *)
      RESULT_PATH="$1"
      shift
      ;;
  esac
done

echo "RUNNER_ARCH=$(uname -m)"
echo "MODE=$MODE DEVICE_KIND=$DEVICE_KIND"
xcodebuild -version
echo "IPHONESIMULATOR_SDK=$(xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null || echo unknown)"

SIM_JSON_FILE="$(mktemp)"
trap 'rm -f "$SIM_JSON_FILE"' EXIT
xcrun simctl list devices available -j > "$SIM_JSON_FILE"
read -r UDID DEV_NAME DEV_RUNTIME < <(python3 - "$DEVICE_KIND" "$EXPLICIT_UDID" "$SIM_JSON_FILE" <<'PY'
import json, re, subprocess, sys

kind = sys.argv[1].lower()
explicit = sys.argv[2].strip()
with open(sys.argv[3], "r", encoding="utf-8") as f:
    data = json.load(f)

if explicit:
    for rt, items in data.get("devices", {}).items():
        for d in items:
            if d.get("udid") == explicit:
                print(d["udid"], d["name"].replace(" ", "_"), rt)
                sys.exit(0)
    print(explicit, "ExplicitDevice", "unknown")
    sys.exit(0)

try:
    sdk_out = subprocess.check_output(
        ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"],
        text=True,
        timeout=30,
    ).strip()
    sdk_major = int(sdk_out.split(".")[0])
except Exception:
    sdk_major = 999

prefix = "iPad" if kind == "ipad" else "iPhone"
candidates = []
for rt, items in data.get("devices", {}).items():
    m = re.search(r"iOS[- ](\d+)(?:[.-](\d+))?", rt)
    if not m:
        continue
    ver = (int(m.group(1)), int(m.group(2) or 0))
    if ver[0] < 17:
        continue
    sdk_match = 1 if ver[0] <= sdk_major else 0
    for d in items:
        if d.get("isAvailable") and d.get("name", "").startswith(prefix):
            name = d["name"]
            pref = 1 if ("Pro" in name and "Max" not in name) or "A16" in name else 0
            candidates.append((sdk_match, ver, pref, name, d["udid"], rt))

candidates.sort(reverse=True)
if not candidates:
    sys.exit(1)
chosen = candidates[0]
print(chosen[4], chosen[3].replace(" ", "_"), chosen[5])
PY
)

echo "Selected simulator: $DEV_NAME ($DEV_RUNTIME) UDID=$UDID"
rm -rf "$RESULT_PATH"

ARGS=(-project SubsTrackerNative.xcodeproj -scheme SubsTrackerNative -configuration Debug -destination "platform=iOS Simulator,id=$UDID" -resultBundlePath "$RESULT_PATH")
if [ "$MODE" = "unit" ]; then
  ARGS+=(-only-testing:SubsTrackerNativeTests)
elif [ "$MODE" = "ui" ]; then
  ARGS+=(-only-testing:SubsTrackerNativeUITests)
elif [ "$MODE" = "ipad" ]; then
  ARGS+=(
    -only-testing:SubsTrackerNativeUITests/AdaptiveJourney
    -only-testing:SubsTrackerNativeUITests/PadMutationJourney
    -only-testing:SubsTrackerNativeUITests/PadAnalyticsJourney
    -only-testing:SubsTrackerNativeUITests/PadSettingsJourney
  )
fi

xcodebuild test "${ARGS[@]}"
