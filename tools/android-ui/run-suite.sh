#!/usr/bin/env bash
set -euo pipefail

SUITE="smoke"
SERIAL=""
THEME="dark"
SEED="20261231"
APP_ID="dev.sqdevs.substracker"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --suite) SUITE="${2:?missing suite}"; shift 2 ;;
    --device) SERIAL="${2:?missing device serial}"; shift 2 ;;
    --theme) THEME="${2:?missing theme}"; shift 2 ;;
    --seed) SEED="${2:?missing seed}"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$SERIAL" ]]; then
  echo "Usage: $0 --suite <smoke|baseline|persistence> --device <serial> [--theme light|dark] [--seed <seed>]" >&2
  exit 2
fi

mkdir -p evidence/screens evidence/video
START_TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
GIT_SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
adb -s "$SERIAL" get-state >/dev/null
API="$(adb -s "$SERIAL" shell getprop ro.build.version.sdk | tr -d '\r\n')"
ABI="$(adb -s "$SERIAL" shell getprop ro.product.cpu.abi | tr -d '\r\n')"
MODEL="$(adb -s "$SERIAL" shell getprop ro.product.model | tr -d '\r\n')"
WM_SIZE="$(adb -s "$SERIAL" shell wm size | tr -d '\r')"
WM_DENSITY="$(adb -s "$SERIAL" shell wm density | tr -d '\r')"
FLUTTER_VER="$(flutter --version 2>/dev/null | head -n 1 || echo unknown)"

printf '%s\n' "$API" > evidence/api.txt
printf '%s\n' "$ABI" > evidence/abi.txt
printf '%s\n%s\n' "$WM_SIZE" "$WM_DENSITY" > evidence/screen.txt

REC_PID=""
REC_STOP_FILE="$(mktemp)"
rm -f "$REC_STOP_FILE"
VIDEO_SEGMENTS=()

start_recording() {
  local seg_idx=1
  (
    while [[ ! -f "$REC_STOP_FILE" && "$seg_idx" -le 3 ]]; do
      local remote="/sdcard/r2_${SUITE}_seg${seg_idx}.mp4"
      adb -s "$SERIAL" shell screenrecord --time-limit 120 "$remote" >/dev/null 2>&1 || true
      seg_idx=$((seg_idx + 1))
    done
  ) &
  REC_PID=$!
}

stop_and_pull_recording() {
  touch "$REC_STOP_FILE"
  adb -s "$SERIAL" shell pkill -INT screenrecord >/dev/null 2>&1 || true
  sleep 2
  if [[ -n "$REC_PID" ]]; then
    kill "$REC_PID" >/dev/null 2>&1 || true
    wait "$REC_PID" >/dev/null 2>&1 || true
  fi
  rm -f "$REC_STOP_FILE"
  for i in 1 2 3; do
    local remote="/sdcard/r2_${SUITE}_seg${i}.mp4"
    if adb -s "$SERIAL" shell "test -f $remote" >/dev/null 2>&1; then
      local local_mp4="evidence/video/${SUITE}_${THEME}_seg${i}.mp4"
      adb -s "$SERIAL" pull "$remote" "$local_mp4" >/dev/null 2>&1 || true
      adb -s "$SERIAL" shell rm -f "$remote" >/dev/null 2>&1 || true
      if [[ -s "$local_mp4" ]]; then
        VIDEO_SEGMENTS+=("$local_mp4")
        if command -v ffprobe >/dev/null 2>&1; then
          ffprobe -v error -select_streams v:0 -show_entries stream=width,height,duration -of default=nw=1 "$local_mp4" >> evidence/video/ffprobe.txt 2>&1 || true
        fi
      fi
    fi
  done
}

EXPECTED_SHOTS='[]'
cleanup() {
  status=$?
  set +e
  stop_and_pull_recording
  adb -s "$SERIAL" exec-out screencap -p > evidence/screens/system-final.png 2>/dev/null || true
  if [[ "$status" != 0 ]]; then
    adb -s "$SERIAL" exec-out screencap -p > evidence/failure.png 2>/dev/null || true
    adb -s "$SERIAL" logcat -d -t 200 AndroidRuntime:E '*:S' \
      | sed -E 's/(Bearer |token=|password=)[^ ]+/\1[REDACTED]/Ig' > evidence/crash.txt 2>/dev/null || true
  fi
  END_TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  SUITE="$SUITE" GIT_SHA="$GIT_SHA" API="$API" ABI="$ABI" MODEL="$MODEL" \
  THEME="$THEME" SEED="$SEED" START_TS="$START_TS" END_TS="$END_TS" \
  STATUS="$status" FLUTTER_VER="$FLUTTER_VER" EXPECTED_SHOTS="$EXPECTED_SHOTS" \
  python3 - <<'PY'
import json, os
from pathlib import Path

screens_dir = Path("evidence/screens")
video_dir = Path("evidence/video")
actual_shots = sorted(p.stem for p in screens_dir.glob("*.png")) if screens_dir.exists() else []
videos = sorted(str(p) for p in video_dir.glob("*.mp4")) if video_dir.exists() else []
manifest = {
    "suite": os.environ["SUITE"],
    "gitSha": os.environ["GIT_SHA"],
    "api": os.environ["API"],
    "abi": os.environ["ABI"],
    "model": os.environ["MODEL"],
    "theme": os.environ["THEME"],
    "seed": os.environ["SEED"],
    "flutterVersion": os.environ["FLUTTER_VER"],
    "startedAt": os.environ["START_TS"],
    "endedAt": os.environ["END_TS"],
    "exitCode": int(os.environ["STATUS"]),
    "expectedScreenshots": json.loads(os.environ["EXPECTED_SHOTS"]),
    "actualScreenshots": actual_shots,
    "videos": videos,
}
Path("evidence/manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
  exit "$status"
}
trap cleanup EXIT

start_recording

case "$SUITE" in
  smoke)
    EXPECTED_SHOTS='["S01-scrolled","S02-search"]'
    timeout --signal=TERM --kill-after=45s 22m flutter drive --debug -d "$SERIAL" \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/miuix_v2_slices_test.dart 2>&1 | tee evidence/drive.log
    python3 - <<'PY'
from pathlib import Path
import struct
for name in ['S01-scrolled', 'S02-search']:
    raw = (Path('evidence/screens') / (name + '.png')).read_bytes()
    if not raw.startswith(b'\x89PNG\r\n\x1a\n') or min(struct.unpack('>II', raw[16:24])) < 320:
        raise SystemExit(f'Invalid capture: {name}')
    print('Verified', name)
PY
    ;;
  baseline)
    EXPECTED_SHOTS='["S01-scrolled","S02-search"]'
    timeout --signal=TERM --kill-after=45s 22m flutter drive --debug -d "$SERIAL" \
      --dart-define=R2_THEME="$THEME" \
      --dart-define=R2_SEED="$SEED" \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/miuix_v2_slices_test.dart 2>&1 | tee evidence/drive.log
    python3 - <<'PY'
from pathlib import Path
import struct
for name in ['S01-scrolled', 'S02-search']:
    raw = (Path('evidence/screens') / (name + '.png')).read_bytes()
    if not raw.startswith(b'\x89PNG\r\n\x1a\n') or min(struct.unpack('>II', raw[16:24])) < 320:
        raise SystemExit(f'Invalid capture: {name}')
    print('Verified', name)
PY
    ;;
  persistence)
    EXPECTED_SHOTS='[]'
    echo "=== C04 Phase 1 ===" | tee evidence/drive.log
    timeout --signal=TERM --kill-after=45s 15m flutter drive --debug -d "$SERIAL" \
      --keep-app-running \
      --dart-define=V05_PHASE=1 \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/batch_f_persistence_test.dart 2>&1 | tee -a evidence/drive.log
    grep -q "V05_PHASE1_PERSISTED=" evidence/drive.log
    PID1="$(adb -s "$SERIAL" shell pidof "$APP_ID" 2>/dev/null | tr -d '\r\n' || echo '')"
    printf 'PID1=%s\n' "$PID1" | tee -a evidence/drive.log

    echo "=== C04 Force Stop (preserving app data) ===" | tee -a evidence/drive.log
    adb -s "$SERIAL" shell am force-stop "$APP_ID"
    sleep 2

    echo "=== C04 Phase 2 ===" | tee -a evidence/drive.log
    timeout --signal=TERM --kill-after=45s 15m flutter drive --debug -d "$SERIAL" \
      --no-pub \
      --dart-define=V05_PHASE=2 \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/batch_f_persistence_test.dart 2>&1 | tee -a evidence/drive.log
    grep -q "V05_PHASE2_RESTORED=" evidence/drive.log
    PID2="$(adb -s "$SERIAL" shell pidof "$APP_ID" 2>/dev/null | tr -d '\r\n' || echo '')"
    printf 'PID2=%s\n' "$PID2" | tee -a evidence/drive.log
    if [[ -n "$PID1" && -n "$PID2" && "$PID1" == "$PID2" ]]; then
      echo "ERROR: PID did not change across force-stop ($PID1 == $PID2)" >&2
      exit 1
    fi
    ;;
  *)
    echo "Unsupported suite: $SUITE" >&2
    exit 2
    ;;
esac
