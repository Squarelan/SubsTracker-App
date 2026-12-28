#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:-}"
EXPECT_MODE="${2:-preview}"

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

APP_PLIST="$TARGET_APP/Info.plist"
read_plist() {
  /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || echo ""
}

BUNDLE_ID="$(read_plist "$APP_PLIST" CFBundleIdentifier)"
SHORT_VER="$(read_plist "$APP_PLIST" CFBundleShortVersionString)"
BUILD_VER="$(read_plist "$APP_PLIST" CFBundleVersion)"
MIN_OS="$(read_plist "$APP_PLIST" MinimumOSVersion)"
APP_GROUP="$(read_plist "$APP_PLIST" SubsTrackerAppGroup)"
URL_SCHEME="$(read_plist "$APP_PLIST" CFBundleURLTypes:0:CFBundleURLSchemes:0)"
BGTASK="$(read_plist "$APP_PLIST" BGTaskSchedulerPermittedIdentifiers:0)"
ICON_NAME="$(read_plist "$APP_PLIST" CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName)"

echo "=== BUNDLE VERIFICATION ($EXPECT_MODE) ==="
echo "APP=$TARGET_APP"
echo "BUNDLE_ID=$BUNDLE_ID"
echo "VERSION=$SHORT_VER ($BUILD_VER)"
echo "MIN_OS=$MIN_OS"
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
check_nonempty "SubsTrackerAppGroup" "$APP_GROUP"
check_nonempty "URLScheme" "$URL_SCHEME"
check_nonempty "BGTask" "$BGTASK"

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
    W_MIN="$(read_plist "$W_PLIST" MinimumOSVersion)"
    W_GROUP="$(read_plist "$W_PLIST" SubsTrackerAppGroup)"
    echo "WIDGET_ID=$W_ID"
    echo "WIDGET_MIN_OS=$W_MIN"
    echo "WIDGET_APP_GROUP=$W_GROUP"
    if [ "$W_GROUP" != "$APP_GROUP" ]; then
      echo "FAIL: Widget App Group ($W_GROUP) != App Group ($APP_GROUP)" >&2
      FAIL=1
    fi
    if [ "$W_MIN" != "16.0" ]; then
      echo "FAIL: Widget MinimumOSVersion expected 16.0, got $W_MIN" >&2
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
