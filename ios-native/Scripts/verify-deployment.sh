#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
EXPECTED_TARGET="17.0"
SELF_TEST_ONLY=0

if [ "${1:-}" = "--self-test-only" ]; then
  SELF_TEST_ONLY=1
fi

PYTHON_BIN=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c "import sys" >/dev/null 2>&1; then
    PYTHON_BIN="$cand"
    break
  fi
done
if [ -z "$PYTHON_BIN" ]; then
  echo "FAIL: no working python3/python interpreter found" >&2
  exit 1
fi

echo "=== SYNTHETIC PLIST GATE SELF-TESTS (expected $EXPECTED_TARGET) ==="
"$PYTHON_BIN" - "$SCRIPT_DIR/verify-bundle.sh" "$EXPECTED_TARGET" <<'PY'
import os, plistlib, shutil, subprocess, sys, tempfile

verify_sh = sys.argv[1]
expected = sys.argv[2]

def make_bundle(base, name, app_min, widget_min, app_ver="1.1.0", widget_ver="1.1.0"):
    app = os.path.join(base, f"{name}.app")
    w = os.path.join(app, "PlugIns", "SubsTrackerNativeWidget.appex")
    os.makedirs(w, exist_ok=True)
    app_plist = {
        "CFBundleIdentifier": "dev.sqdevs.substracker.native.preview",
        "CFBundleShortVersionString": app_ver,
        "CFBundleVersion": "2002",
        "SubsTrackerAppGroup": "group.dev.sqdevs.substracker.native.preview",
        "CFBundleURLTypes": [{"CFBundleURLSchemes": ["substracker-preview"]}],
        "BGTaskSchedulerPermittedIdentifiers": ["dev.sqdevs.substracker.native.preview.refresh"],
    }
    if app_min is not None:
        app_plist["MinimumOSVersion"] = app_min
    w_plist = {
        "CFBundleIdentifier": "dev.sqdevs.substracker.native.preview.widget",
        "CFBundleShortVersionString": widget_ver,
        "CFBundleVersion": "2002",
        "SubsTrackerAppGroup": "group.dev.sqdevs.substracker.native.preview",
    }
    if widget_min is not None:
        w_plist["MinimumOSVersion"] = widget_min
    with open(os.path.join(app, "Info.plist"), "wb") as f:
        plistlib.dump(app_plist, f)
    with open(os.path.join(w, "Info.plist"), "wb") as f:
        plistlib.dump(w_plist, f)
    return app

cases = [
    ("main15_widget17", "15.0", "17.0", "1.1.0", "1.1.0", False),
    ("main17_widget16", "17.0", "16.0", "1.1.0", "1.1.0", False),
    ("main_missing", None, "17.0", "1.1.0", "1.1.0", False),
    ("widget_missing", "17.0", None, "1.1.0", "1.1.0", False),
    ("main18_unexpected", "18.0", "18.0", "1.1.0", "1.1.0", False),
    ("version_mismatch", "17.0", "17.0", "1.1.0", "1.2.0", False),
    ("valid_17_both", "17.0", "17.0", "1.1.0", "1.1.0", True),
]

tmp = tempfile.mkdtemp(prefix="substracker-dep-selftest-")
try:
    for name, a_min, w_min, a_ver, w_ver, expect_ok in cases:
        bundle = make_bundle(tmp, name, a_min, w_min, a_ver, w_ver)
        res = subprocess.run(
            ["bash", verify_sh, bundle, "preview"],
            env={**os.environ, "EXPECTED_MIN_OS": expected},
            capture_output=True,
            text=True,
        )
        ok = res.returncode == 0
        status = "PASS" if ok == expect_ok else "FAIL"
        print(f"  [{status}] {name}: rc={res.returncode} expected_ok={expect_ok}")
        if ok != expect_ok:
            print("STDOUT:", res.stdout, file=sys.stderr)
            print("STDERR:", res.stderr, file=sys.stderr)
            sys.exit(1)
finally:
    shutil.rmtree(tmp, ignore_errors=True)
PY

if [ "$SELF_TEST_ONLY" -eq 1 ]; then
  echo "DEPLOYMENT_SELF_TEST=OK"
  exit 0
fi

echo "=== XCODE BUILD SETTINGS DEPLOYMENT TARGET CHECK ==="
REQUIRED_TARGETS="SubsTrackerShared,SubsTrackerCore,SubsTrackerNative,SubsTrackerNativeWidget,SubsTrackerNativeTests,SubsTrackerNativeUITests"

cd "$PROJ_DIR"
TMP_SETTINGS="$(mktemp)"
trap 'rm -f "$TMP_SETTINGS"' EXIT
for cfg in Debug Preview Release; do
  echo "--- Configuration: $cfg ---"
  xcodebuild -project SubsTrackerNative.xcodeproj -alltargets -configuration "$cfg" -showBuildSettings > "$TMP_SETTINGS"
  "$PYTHON_BIN" - "$cfg" "$EXPECTED_TARGET" "$REQUIRED_TARGETS" "$TMP_SETTINGS" <<'PY'
import re, sys

cfg = sys.argv[1]
expected = sys.argv[2]
required = [t.strip() for t in sys.argv[3].split(",") if t.strip()]
with open(sys.argv[4], "r", encoding="utf-8", errors="replace") as f:
    raw = f.read()

def parse_ver(v):
    v = (v or "").strip()
    if not re.fullmatch(r"\d+(?:\.\d+){0,2}", v):
        return None
    parts = [int(x) for x in v.split(".")]
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts)

exp_tuple = parse_ver(expected)
found = {}
current_target = None
header_re = re.compile(r"Build settings for action \S+ and target (.+?):")
kv_re = re.compile(r"^\s*IPHONEOS_DEPLOYMENT_TARGET\s*=\s*(.+?)\s*$")

for line in raw.splitlines():
    m = header_re.search(line)
    if m:
        current_target = m.group(1).strip()
        continue
    if current_target:
        km = kv_re.match(line)
        if km:
            found[current_target] = km.group(1).strip()

if not found:
    print(f"FAIL: [{cfg}] No target build settings parsed from xcodebuild output!", file=sys.stderr)
    sys.exit(1)

failed = False
for tgt in required:
    actual = found.get(tgt)
    if actual is None:
        print(f"FAIL: [{cfg}] Missing target '{tgt}' in showBuildSettings output", file=sys.stderr)
        failed = True
        continue
    act_tuple = parse_ver(actual)
    if act_tuple != exp_tuple:
        print(f"FAIL: [{cfg}] {tgt} IPHONEOS_DEPLOYMENT_TARGET='{actual}' (expected {expected})", file=sys.stderr)
        failed = True
    else:
        print(f"  [OK] {cfg} / {tgt}: IPHONEOS_DEPLOYMENT_TARGET={actual}")

if failed:
    sys.exit(1)
PY
done

echo "DEPLOYMENT_VERIFY=OK"
