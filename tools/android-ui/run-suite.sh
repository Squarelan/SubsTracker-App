#!/usr/bin/env bash
set -euo pipefail

SUITE="smoke"
SERIAL=""
THEME="dark"
SEED="20261231"
PARTS=""
APP_ID="dev.sqdevs.substracker"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --suite) SUITE="${2:?missing suite}"; shift 2 ;;
    --device) SERIAL="${2:?missing device serial}"; shift 2 ;;
    --theme) THEME="${2:?missing theme}"; shift 2 ;;
    --seed) SEED="${2:?missing seed}"; shift 2 ;;
    --parts) PARTS="${2:-}"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$SERIAL" ]]; then
  echo "Usage: $0 --suite <smoke|baseline|baseline-repeat|persistence|negative> --device <serial> [--theme light|dark] [--seed <seed>] [--parts 1,3,4]" >&2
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

prepare_device() {
  local tries=0
  while [[ "$(adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" != "1" ]]; do
    tries=$((tries + 1))
    if [[ "$tries" -gt 60 ]]; then
      echo "ERROR: Device boot_completed timeout" >&2
      exit 1
    fi
    sleep 2
  done
  adb -s "$SERIAL" shell settings put secure anr_show_background 0 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global window_animation_scale 0 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global transition_animation_scale 0 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell settings put global animator_duration_scale 0 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell wm dismiss-keyguard >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell input keyevent 82 >/dev/null 2>&1 || true
  adb -s "$SERIAL" shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
  adb -s "$SERIAL" logcat -c >/dev/null 2>&1 || true
}

REC_PID=""
REC_STOP_FILE="$(mktemp)"
rm -f "$REC_STOP_FILE"
EXPECTED_SHOTS='[]'

start_recording() {
  rm -f "$REC_STOP_FILE"
  local seg_idx=1
  (
    while [[ ! -f "$REC_STOP_FILE" && "$seg_idx" -le 4 ]]; do
      local remote="/sdcard/r2_${SUITE}_seg${seg_idx}.mp4"
      adb -s "$SERIAL" shell screenrecord --time-limit 120 "$remote" >/dev/null 2>&1 || true
      seg_idx=$((seg_idx + 1))
    done
  ) &
  REC_PID=$!
  sleep 1
}

stop_and_pull_recording() {
  touch "$REC_STOP_FILE"
  timeout 15 adb -s "$SERIAL" shell pkill -INT screenrecord >/dev/null 2>&1 || true
  sleep 2
  if [[ -n "$REC_PID" ]]; then
    kill "$REC_PID" >/dev/null 2>&1 || true
    wait "$REC_PID" >/dev/null 2>&1 || true
    REC_PID=""
  fi
  for i in 1 2 3 4; do
    local remote="/sdcard/r2_${SUITE}_seg${i}.mp4"
    if timeout 15 adb -s "$SERIAL" shell "test -f $remote" >/dev/null 2>&1; then
      local local_mp4="evidence/video/${SUITE}_${THEME}_seg${i}.mp4"
      timeout 15 adb -s "$SERIAL" pull "$remote" "$local_mp4" >/dev/null 2>&1 || true
      timeout 15 adb -s "$SERIAL" shell rm -f "$remote" >/dev/null 2>&1 || true
    fi
  done
}

build_and_install() {
  local target="$1"
  shift
  echo "=== Building debug APK for $target $* ==="
  flutter build apk --debug --target="$target" "$@"
  prepare_device
  adb -s "$SERIAL" install -r -t build/app/outputs/flutter-apk/app-debug.apk
}

cleanup() {
  status=$?
  set +e
  stop_and_pull_recording
  rm -f "$REC_STOP_FILE"
  timeout 15 adb -s "$SERIAL" exec-out screencap -p > evidence/screens/system-final.png 2>/dev/null || true
  if [[ "$status" != 0 ]]; then
    timeout 15 adb -s "$SERIAL" exec-out screencap -p > evidence/failure.png 2>/dev/null || true
    timeout 15 adb -s "$SERIAL" logcat -d -t 250 AndroidRuntime:E ActivityManager:E '*:S' \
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
actual_shots = sorted(p.stem for p in screens_dir.rglob("*.png")) if screens_dir.exists() else []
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

BASELINE_SHOTS=(
  A01-cold-lock A02-login A02-login-error A03-servers A03-server-edit
  S01-list S01-scrolled S01-last-row S01-empty
  S02-search S02-zero S02-filter
  S03-detail S03-more S03-delete-confirm
  S04-create S04-clone S04-discard S05-edit S05-edit-conflict
  S06-calculator S06-category S07-date S07-lunar S08-renew S08-verify S09-payment S09-payment-delete
  R01-rules R01-rule-item R01-template R02-ack R02-reconcile-error
  D01-dashboard D01-due7 D01-payments D01-breakdown
  L01-logs L01-log-detail L01-scheduler
  T01-settings T01-settings-error T02-account T02-lock T03-schedule T03-timezone
  T04-channels T05-channel T05-bark-success T05-bark-failure T05-webhook
  T06-integration T06-copy-confirm T07-backup T07-restore-review T07-restore-result
  T08-notify T08-notify-denied
  T09-theme T09-dock T09-glass T09-preset T10-update T10-update-failed
  N01-shell N01-hidden-menu N02-deep-link N02-cross-server
  I01-icon-picker I01-icon-custom I01-icon-auto I02-icon-conflict
  W01-tablet W01-resize
)
BASELINE_SHOTS_JSON='["A01-cold-lock","A02-login","A02-login-error","A03-servers","A03-server-edit","S01-list","S01-scrolled","S01-last-row","S01-empty","S02-search","S02-zero","S02-filter","S03-detail","S03-more","S03-delete-confirm","S04-create","S04-clone","S04-discard","S05-edit","S05-edit-conflict","S06-calculator","S06-category","S07-date","S07-lunar","S08-renew","S08-verify","S09-payment","S09-payment-delete","R01-rules","R01-rule-item","R01-template","R02-ack","R02-reconcile-error","D01-dashboard","D01-due7","D01-payments","D01-breakdown","L01-logs","L01-log-detail","L01-scheduler","T01-settings","T01-settings-error","T02-account","T02-lock","T03-schedule","T03-timezone","T04-channels","T05-channel","T05-bark-success","T05-bark-failure","T05-webhook","T06-integration","T06-copy-confirm","T07-backup","T07-restore-review","T07-restore-result","T08-notify","T08-notify-denied","T09-theme","T09-dock","T09-glass","T09-preset","T10-update","T10-update-failed","N01-shell","N01-hidden-menu","N02-deep-link","N02-cross-server","I01-icon-picker","I01-icon-custom","I01-icon-auto","I02-icon-conflict","W01-tablet","W01-resize"]'

PART_1_SHOTS=(A01-cold-lock A02-login A02-login-error A03-servers A03-server-edit S01-list S01-scrolled S01-last-row S01-empty)
PART_2_SHOTS=(S02-search S02-zero S02-filter S03-detail S03-more S03-delete-confirm S04-create S04-clone S04-discard S05-edit S05-edit-conflict)
PART_3_SHOTS=(S06-calculator S06-category S07-date S07-lunar S08-renew S08-verify S09-payment S09-payment-delete)
PART_4_SHOTS=(R01-rules R01-rule-item R01-template R02-ack R02-reconcile-error D01-dashboard D01-due7 D01-payments D01-breakdown L01-logs L01-log-detail L01-scheduler)
PART_5_SHOTS=(T01-settings T01-settings-error T02-account T02-lock T03-schedule T03-timezone T04-channels T05-channel T05-bark-success T05-bark-failure T05-webhook)
PART_6_SHOTS=(T06-integration T06-copy-confirm T07-backup T07-restore-review T07-restore-result T08-notify T08-notify-denied)
PART_7_SHOTS=(T09-theme T09-dock T09-glass T09-preset T10-update)
PART_8_SHOTS=(T10-update-failed N01-shell N01-hidden-menu N02-deep-link N02-cross-server)
PART_9_SHOTS=(I01-icon-picker I01-icon-custom I01-icon-auto I02-icon-conflict W01-tablet W01-resize)

ACTIVE_PARTS=()
ACTIVE_SHOTS=()
if [[ -z "$PARTS" || "$PARTS" == "all" ]]; then
  ACTIVE_PARTS=(1 2 3 4 5 6 7 8 9)
  ACTIVE_SHOTS=("${BASELINE_SHOTS[@]}")
else
  IFS=',' read -r -a RAW_PARTS <<< "$PARTS"
  for raw_p in "${RAW_PARTS[@]}"; do
    p="$(echo "$raw_p" | tr -d '[:space:]')"
    case "$p" in
      1) ACTIVE_PARTS+=(1); ACTIVE_SHOTS+=("${PART_1_SHOTS[@]}") ;;
      2) ACTIVE_PARTS+=(2); ACTIVE_SHOTS+=("${PART_2_SHOTS[@]}") ;;
      3) ACTIVE_PARTS+=(3); ACTIVE_SHOTS+=("${PART_3_SHOTS[@]}") ;;
      4) ACTIVE_PARTS+=(4); ACTIVE_SHOTS+=("${PART_4_SHOTS[@]}") ;;
      5) ACTIVE_PARTS+=(5); ACTIVE_SHOTS+=("${PART_5_SHOTS[@]}") ;;
      6) ACTIVE_PARTS+=(6); ACTIVE_SHOTS+=("${PART_6_SHOTS[@]}") ;;
      7) ACTIVE_PARTS+=(7); ACTIVE_SHOTS+=("${PART_7_SHOTS[@]}") ;;
      8) ACTIVE_PARTS+=(8); ACTIVE_SHOTS+=("${PART_8_SHOTS[@]}") ;;
      9) ACTIVE_PARTS+=(9); ACTIVE_SHOTS+=("${PART_9_SHOTS[@]}") ;;
      *) echo "ERROR: Invalid part '$p' in --parts '$PARTS'" >&2; exit 2 ;;
    esac
  done
fi
ACTIVE_SHOTS_JSON="$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "${ACTIVE_SHOTS[@]}")"

case "$SUITE" in
  smoke)
    EXPECTED_SHOTS='["S01-scrolled","S02-search"]'
    build_and_install integration_test/miuix_v2_slices_test.dart
    # Recording starts ONLY AFTER build + install completes!
    start_recording
    R2_ALLOW_OVERWRITE=1 R2_SCREEN_DIR="evidence/screens" timeout --signal=TERM --kill-after=45s 18m \
      flutter drive --no-pub --no-enable-impeller -d "$SERIAL" \
      --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
      --keep-app-running \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/miuix_v2_slices_test.dart 2>&1 | tee evidence/drive.log
    stop_and_pull_recording
    adb -s "$SERIAL" logcat -d -t 400 > evidence/logcat-tail.txt 2>/dev/null || true
    python3 tools/android-ui/verify_media.py \
      --screens-dir evidence/screens \
      --video-dir evidence/video \
      --expected S01-scrolled S02-search \
      --log evidence/logcat-tail.txt \
      --require-motion \
      --out-json evidence/media-verify.json
    ;;

  baseline)
    EXPECTED_SHOTS="$ACTIVE_SHOTS_JSON"
    OUT_DIR="evidence/screens/${THEME}"
    mkdir -p "$OUT_DIR"
    start_flag=0
    for part in "${ACTIVE_PARTS[@]}"; do
      build_and_install integration_test/r2_baseline_80_test.dart \
        --dart-define=R2_THEME="$THEME" \
        --dart-define=R2_SEED="$SEED" \
        --dart-define=R2_PART="$part"
      if [[ "$start_flag" == 0 ]]; then
        start_recording
        start_flag=1
      fi
      adb -s "$SERIAL" shell am force-stop "$APP_ID" >/dev/null 2>&1 || true
      adb -s "$SERIAL" forward --remove-all >/dev/null 2>&1 || true
      sleep 1
      R2_ALLOW_OVERWRITE=1 R2_SCREEN_DIR="$OUT_DIR" timeout --signal=TERM --kill-after=45s 15m \
        flutter drive --no-pub --no-enable-impeller -d "$SERIAL" \
        --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
        --driver=test_driver/screenshot_driver.dart \
        --target=integration_test/r2_baseline_80_test.dart 2>&1 | tee -a evidence/drive.log
    done
    grep -q "R2_THEME_APPLIED=${THEME}" evidence/drive.log
    grep -q "R2_SEED_APPLIED=${SEED}" evidence/drive.log
    stop_and_pull_recording
    python3 tools/android-ui/verify_media.py \
      --screens-dir "$OUT_DIR" \
      --expected "${ACTIVE_SHOTS[@]}" \
      --video-dir evidence/video \
      --out-json evidence/media-verify.json
    ;;

  baseline-repeat)
    EXPECTED_SHOTS="$ACTIVE_SHOTS_JSON"
    mkdir -p build/r2-parts
    for part in "${ACTIVE_PARTS[@]}"; do
      echo "=== Prebuilding shared APK for baseline-repeat part $part ==="
      flutter build apk --debug --target=integration_test/r2_baseline_80_test.dart \
        --dart-define=R2_THEME="$THEME" \
        --dart-define=R2_SEED="$SEED" \
        --dart-define=R2_PART="$part"
      cp -f build/app/outputs/flutter-apk/app-debug.apk "build/r2-parts/part-${part}.apk"
    done
    prepare_device
    for r in 1 2 3; do
      OUT_DIR="evidence/screens/${THEME}-r${r}"
      mkdir -p "$OUT_DIR"
      for part in "${ACTIVE_PARTS[@]}"; do
        adb -s "$SERIAL" install -r -t "build/r2-parts/part-${part}.apk"
        if [[ "$r" == 1 && "$part" == "${ACTIVE_PARTS[0]}" ]]; then
          start_recording
        fi
        adb -s "$SERIAL" shell am force-stop "$APP_ID" >/dev/null 2>&1 || true
        adb -s "$SERIAL" forward --remove-all >/dev/null 2>&1 || true
        sleep 1
        R2_ALLOW_OVERWRITE=1 R2_SCREEN_DIR="$OUT_DIR" timeout --signal=TERM --kill-after=45s 15m \
          flutter drive --no-pub --no-enable-impeller -d "$SERIAL" \
          --use-application-binary="build/r2-parts/part-${part}.apk" \
          --driver=test_driver/screenshot_driver.dart \
          --target=integration_test/r2_baseline_80_test.dart 2>&1 | tee -a evidence/drive.log
      done
    done
    grep -q "R2_THEME_APPLIED=${THEME}" evidence/drive.log
    grep -q "R2_SEED_APPLIED=${SEED}" evidence/drive.log
    stop_and_pull_recording
    python3 tools/android-ui/verify_media.py \
      --compare-rounds "evidence/screens/${THEME}-r1" "evidence/screens/${THEME}-r2" "evidence/screens/${THEME}-r3" \
      --expected "${ACTIVE_SHOTS[@]}" \
      --max-diff 5.0 \
      --out-json evidence/repeatability.json
    python3 tools/android-ui/verify_media.py \
      --video-dir evidence/video \
      --out-json evidence/media-verify.json
    ;;

  persistence)
    EXPECTED_SHOTS='[]'
    build_and_install integration_test/batch_f_persistence_test.dart --dart-define=V05_PHASE=auto
    INSTALL_TIME_1="$(adb -s "$SERIAL" shell dumpsys package "$APP_ID" | grep -m1 firstInstallTime | tr -d '\r')"
    printf 'INSTALL_TIME_1=%s\n' "$INSTALL_TIME_1" | tee evidence/drive.log

    # Recording starts AFTER build + install completes!
    start_recording
    echo "=== C04 Phase 1 ===" | tee -a evidence/drive.log
    timeout --signal=TERM --kill-after=45s 12m flutter drive --no-pub --no-enable-impeller -d "$SERIAL" \
      --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
      --keep-app-running \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/batch_f_persistence_test.dart 2>&1 | tee -a evidence/drive.log
    grep -q "V05_PHASE1_PERSISTED=" evidence/drive.log
    PID1="$(grep -oE 'V05_OS_PID=[0-9]+' evidence/drive.log | head -n1 | cut -d= -f2 || true)"
    echo "PID1=$PID1" | tee -a evidence/drive.log
    if [[ -z "$PID1" ]]; then
      echo "ERROR: PID1 is empty" >&2
      exit 1
    fi

    echo "=== C04 Force Stop (NO uninstall / NO pm clear) ===" | tee -a evidence/drive.log
    adb -s "$SERIAL" shell am force-stop "$APP_ID"
    sleep 2
    if [[ -n "$(adb -s "$SERIAL" shell pidof "$APP_ID" 2>/dev/null | tr -d '\r\n')" ]]; then
      echo "ERROR: App still running after force-stop" >&2
      exit 1
    fi
    adb -s "$SERIAL" shell "run-as $APP_ID grep -q r2_v05_phase1_done shared_prefs/FlutterSharedPreferences.xml"

    echo "=== C04 Phase 2 (SAME APK binary, NO reinstall) ===" | tee -a evidence/drive.log
    timeout --signal=TERM --kill-after=45s 12m flutter drive --no-pub --no-enable-impeller -d "$SERIAL" \
      --use-application-binary=build/app/outputs/flutter-apk/app-debug.apk \
      --keep-app-running \
      --driver=test_driver/screenshot_driver.dart \
      --target=integration_test/batch_f_persistence_test.dart 2>&1 | tee -a evidence/drive.log
    grep -q "V05_PHASE2_RESTORED=" evidence/drive.log
    PID2="$(grep -oE 'V05_OS_PID=[0-9]+' evidence/drive.log | tail -n1 | cut -d= -f2 || true)"
    INSTALL_TIME_2="$(adb -s "$SERIAL" shell dumpsys package "$APP_ID" | grep -m1 firstInstallTime | tr -d '\r')"
    printf 'PID2=%s\nINSTALL_TIME_2=%s\n' "$PID2" "$INSTALL_TIME_2" | tee -a evidence/drive.log

    if [[ -z "$PID1" || -z "$PID2" || "$PID1" == "$PID2" ]]; then
      echo "ERROR: Invalid PIDs across force-stop (PID1='$PID1', PID2='$PID2')" >&2
      exit 1
    fi
    if [[ "$INSTALL_TIME_1" != "$INSTALL_TIME_2" ]]; then
      echo "ERROR: Package appears reinstalled/uninstalled ($INSTALL_TIME_1 != $INSTALL_TIME_2)" >&2
      exit 1
    fi
    stop_and_pull_recording
    python3 tools/android-ui/verify_media.py --video-dir evidence/video --out-json evidence/media-verify.json
    ;;

  negative)
    EXPECTED_SHOTS='[]'
    python3 tools/android-ui/verify_media.py --selftest | tee evidence/negative-selftest.txt
    ;;

  *)
    echo "Unsupported suite: $SUITE" >&2
    exit 2
    ;;
esac
