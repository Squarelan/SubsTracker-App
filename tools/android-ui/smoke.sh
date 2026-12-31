#!/usr/bin/env bash
set -euo pipefail
serial="${1:?missing AVD serial}"
mkdir -p evidence/screens
adb -s "$serial" get-state
adb -s "$serial" shell getprop ro.build.version.sdk > evidence/api.txt
adb -s "$serial" shell getprop ro.product.cpu.abi > evidence/abi.txt
adb -s "$serial" shell wm size > evidence/screen.txt
adb -s "$serial" shell wm density >> evidence/screen.txt
if [[ "$(tr -d '\r\n' < evidence/api.txt)" != 35 ]]; then exit 1; fi
if [[ "$(tr -d '\r\n' < evidence/abi.txt)" != x86_64 ]]; then exit 1; fi
capture_failure() {
  status=$?
  if [[ "$status" != 0 ]]; then
    adb -s "$serial" exec-out screencap -p > evidence/failure.png || true
    adb -s "$serial" logcat -d -t 120 AndroidRuntime:E '*:S' | sed -E 's/(Bearer |token=|password=)[^ ]+/\1[REDACTED]/Ig' > evidence/crash.txt || true
  fi
  exit "$status"
}
trap capture_failure EXIT
timeout --signal=TERM --kill-after=45s 22m flutter drive --debug -d "$serial" \
  --driver=test_driver/screenshot_driver.dart \
  --target=integration_test/miuix_v2_slices_test.dart 2>&1 | tee evidence/drive.log
python3 - <<'PY'
from pathlib import Path
import struct
for name in ['S01-scrolled','S02-search']:
    raw = (Path('evidence/screens') / (name + '.png')).read_bytes()
    if not raw.startswith(b'\x89PNG\r\n\x1a\n') or min(struct.unpack('>II', raw[16:24])) < 320:
        raise SystemExit(f'Invalid capture: {name}')
    print('Verified', name)
PY
