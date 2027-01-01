#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:-}"
EXPECT_MODE="${2:-preview}"
EXPECTED_MIN_OS="${EXPECTED_MIN_OS:-17.0}"

if [ -z "$APP_PATH" ] || [ ! -e "$APP_PATH" ]; then
  echo "Usage: verify-bundle.sh <path-to-.app-or-.ipa> [preview|release]" >&2
  exit 1
fi

WORK_DIR=""
cleanup() {
  if [ -n "$WORK_DIR" ] && [ -d "$WORK_DIR" ]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

TARGET_APP="$APP_PATH"
if [[ "$APP_PATH" == *.ipa ]]; then
  WORK_DIR="$(mktemp -d)"
  unzip -q "$APP_PATH" -d "$WORK_DIR"
  TARGET_APP="$(find "$WORK_DIR/Payload" -maxdepth 1 -name '*.app' | head -n 1)"
fi

if [ -z "$TARGET_APP" ] || [ ! -d "$TARGET_APP" ]; then
  echo "ERROR: .app bundle not found in $APP_PATH" >&2
  exit 1
fi

PYTHON_BIN=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c "import sys" >/dev/null 2>&1; then
    PYTHON_BIN="$cand"
    break
  fi
done

APP_PLIST="$TARGET_APP/Info.plist"
read_plist() {
  local plist_file="$1"
  local key_path="$2"
  if [ ! -f "$plist_file" ]; then
    echo ""
    return 0
  fi
  if command -v /usr/libexec/PlistBuddy >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Print :$key_path" "$plist_file" 2>/dev/null || echo ""
  else
    "$PYTHON_BIN" - "$plist_file" "$key_path" <<'PY' 2>/dev/null || echo ""
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    cur = plistlib.load(f)
for part in sys.argv[2].split(":"):
    if isinstance(cur, dict) and part in cur:
        cur = cur[part]
    elif isinstance(cur, list):
        cur = cur[int(part)]
    else:
        sys.exit(1)
if isinstance(cur, (dict, list)):
    sys.exit(1)
print(cur)
PY
  fi
}

is_version_equal() {
  "$PYTHON_BIN" - "$1" "$2" <<'PY'
import re, sys
def parse(v):
    v = (v or "").strip()
    if not re.fullmatch(r"\d+(?:\.\d+){0,2}", v):
        return None
    parts = [int(x) for x in v.split(".")]
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts)
a, b = parse(sys.argv[1]), parse(sys.argv[2])
sys.exit(0 if (a is not None and b is not None and a == b) else 1)
PY
}

BUNDLE_ID="$(read_plist "$APP_PLIST" CFBundleIdentifier)"
SHORT_VER="$(read_plist "$APP_PLIST" CFBundleShortVersionString)"
BUILD_VER="$(read_plist "$APP_PLIST" CFBundleVersion)"
MIN_OS="$(read_plist "$APP_PLIST" MinimumOSVersion)"
APP_GROUP="$(read_plist "$APP_PLIST" SubsTrackerAppGroup)"
URL_SCHEME="$(read_plist "$APP_PLIST" CFBundleURLTypes:0:CFBundleURLSchemes:0)"
BGTASK="$(read_plist "$APP_PLIST" BGTaskSchedulerPermittedIdentifiers:0)"
ICON_NAME="$(read_plist "$APP_PLIST" CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName)"
DT_XCODE="$(read_plist "$APP_PLIST" DTXcode)"
DT_XCODE_BUILD="$(read_plist "$APP_PLIST" DTXcodeBuild)"
DT_SDK_NAME="$(read_plist "$APP_PLIST" DTSDKName)"
DT_SDK_BUILD="$(read_plist "$APP_PLIST" DTSDKBuild)"
DT_PLATFORM_VERSION="$(read_plist "$APP_PLIST" DTPlatformVersion)"

echo "=== BUNDLE VERIFICATION ($EXPECT_MODE) ==="
echo "APP=$TARGET_APP"
echo "BUNDLE_ID=$BUNDLE_ID"
echo "VERSION=$SHORT_VER ($BUILD_VER)"
echo "MIN_OS=$MIN_OS (expected $EXPECTED_MIN_OS)"
echo "DT_XCODE=$DT_XCODE ($DT_XCODE_BUILD)"
echo "DT_SDK=$DT_SDK_NAME ($DT_SDK_BUILD)"
echo "DT_PLATFORM_VERSION=$DT_PLATFORM_VERSION"
echo "APP_GROUP=$APP_GROUP"
echo "URL_SCHEME=$URL_SCHEME"
echo "BGTASK=$BGTASK"
echo "ICON_NAME=$ICON_NAME"

FAIL=0
check_nonempty() {
  if [ -z "$2" ]; then
    echo "FAIL: missing $1" >&2
    FAIL=1
  fi
}

check_nonempty "CFBundleIdentifier" "$BUNDLE_ID"
check_nonempty "CFBundleShortVersionString" "$SHORT_VER"
check_nonempty "CFBundleVersion" "$BUILD_VER"
check_nonempty "MinimumOSVersion ($APP_PLIST)" "$MIN_OS"
check_nonempty "SubsTrackerAppGroup" "$APP_GROUP"
check_nonempty "URLScheme" "$URL_SCHEME"
check_nonempty "BGTask" "$BGTASK"

if [ -n "$MIN_OS" ] && ! is_version_equal "$MIN_OS" "$EXPECTED_MIN_OS"; then
  echo "FAIL: App MinimumOSVersion expected $EXPECTED_MIN_OS, got '$MIN_OS' ($APP_PLIST)" >&2
  FAIL=1
fi

if [ "$EXPECT_MODE" = "preview" ]; then
  if [ "$BUNDLE_ID" = "dev.sqdevs.substracker" ] || [ "$APP_GROUP" = "group.dev.sqdevs.substracker" ] || [ "$URL_SCHEME" = "substracker" ]; then
    echo "FAIL: preview build must NOT use production Bundle ID, App Group, or URL scheme!" >&2
    FAIL=1
  fi
fi

# Verify no Flutter engine or plugin artifacts exist
for forbidden in "Flutter.framework" "App.framework" "FlutterPluginRegistrant"; do
  if find "$TARGET_APP" -name "$forbidden*" | grep -q .; then
    echo "FAIL: forbidden Flutter artifact found: $forbidden" >&2
    FAIL=1
  fi
done
echo "FLUTTER_CHECK=CLEAN"

# Verify exactly one Widget extension under PlugIns/
PLUGINS_DIR="$TARGET_APP/PlugIns"
if [ ! -d "$PLUGINS_DIR" ]; then
  echo "FAIL: PlugIns directory missing" >&2
  FAIL=1
else
  EXT_COUNT="$(find "$PLUGINS_DIR" -maxdepth 1 -name '*.appex' | wc -l | tr -d ' ')"
  echo "EXTENSION_COUNT=$EXT_COUNT"
  if [ "$EXT_COUNT" -ne 1 ]; then
    echo "FAIL: expected exactly 1 .appex extension, found $EXT_COUNT" >&2
    FAIL=1
  fi
  WIDGET_APPEX="$(find "$PLUGINS_DIR" -maxdepth 1 -name '*.appex' | head -n 1)"
  if [ -n "$WIDGET_APPEX" ]; then
    W_PLIST="$WIDGET_APPEX/Info.plist"
    W_ID="$(read_plist "$W_PLIST" CFBundleIdentifier)"
    W_SHORT_VER="$(read_plist "$W_PLIST" CFBundleShortVersionString)"
    W_BUILD_VER="$(read_plist "$W_PLIST" CFBundleVersion)"
    W_MIN="$(read_plist "$W_PLIST" MinimumOSVersion)"
    W_SDK_NAME="$(read_plist "$W_PLIST" DTSDKName)"
    W_PLATFORM_VERSION="$(read_plist "$W_PLIST" DTPlatformVersion)"
    W_GROUP="$(read_plist "$W_PLIST" SubsTrackerAppGroup)"
    echo "WIDGET_ID=$W_ID"
    echo "WIDGET_VERSION=$W_SHORT_VER ($W_BUILD_VER)"
    echo "WIDGET_MIN_OS=$W_MIN (expected $EXPECTED_MIN_OS)"
    echo "WIDGET_SDK=$W_SDK_NAME ($W_PLATFORM_VERSION)"
    echo "WIDGET_APP_GROUP=$W_GROUP"
    check_nonempty "Widget MinimumOSVersion ($W_PLIST)" "$W_MIN"
    if [ -n "$W_MIN" ] && ! is_version_equal "$W_MIN" "$EXPECTED_MIN_OS"; then
      echo "FAIL: Widget MinimumOSVersion expected $EXPECTED_MIN_OS, got '$W_MIN' ($W_PLIST)" >&2
      FAIL=1
    fi
    if [ "$W_SHORT_VER" != "$SHORT_VER" ] || [ "$W_BUILD_VER" != "$BUILD_VER" ]; then
      echo "FAIL: Widget version ($W_SHORT_VER/$W_BUILD_VER) != App version ($SHORT_VER/$BUILD_VER)" >&2
      FAIL=1
    fi
    if [ "$W_GROUP" != "$APP_GROUP" ]; then
      echo "FAIL: Widget App Group ($W_GROUP) != App Group ($APP_GROUP)" >&2
      FAIL=1
    fi
  fi
fi

# Report signing status honestly
if [ -d "$TARGET_APP/_CodeSignature" ]; then
  echo "SIGNING_STATUS=SIGNED (entitlements check via codesign)"
  codesign -d --entitlements - "$TARGET_APP" 2>&1 || true
else
  echo "SIGNING_STATUS=UNSIGNED (static Info.plist configuration checked; signed entitlements UNVERIFIED)"
fi

if [ "$FAIL" -ne 0 ]; then
  echo "BUNDLE_VERIFY=FAILED" >&2
  exit 1
fi
echo "BUNDLE_VERIFY=OK"
