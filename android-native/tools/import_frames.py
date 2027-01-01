#!/usr/bin/env python3
"""Import first-round light/dark frames from an AutoCaptureTest run into docs evidence and status.

Usage (repo root):
  python3 android-native/tools/import_frames.py --capture-root /path/to/capture \
      [--rounds-report /path/to/rounds-report.json]
Requires Pillow and a manifest.json produced by AutoCaptureTest.
"""
from __future__ import annotations
import argparse, csv, json, shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_DEST = ROOT / "docs/android-native/evidence/auto"
DEFAULT_STATUS = ROOT / "docs/android-native/capture-status.csv"
DEFAULT_REPORT = ROOT / "docs/android-native/evidence/auto-rounds-report.json"

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--capture-root", type=Path, required=True)
    ap.add_argument("--dest", type=Path, default=DEFAULT_DEST)
    ap.add_argument("--status", type=Path, default=DEFAULT_STATUS)
    ap.add_argument("--rounds-report", type=Path, default=DEFAULT_REPORT)
    a = ap.parse_args()
    manifest = json.loads((a.capture_root / "manifest.json").read_text(encoding="utf-8"))
    ids = [str(x) for x in manifest["ids"]]
    copied = 0
    for theme in ("light", "dark"):
        src_dir = a.capture_root / theme / "r1"
        dst_dir = a.dest / theme
        dst_dir.mkdir(parents=True, exist_ok=True)
        for cid in ids:
            src = src_dir / f"{cid}.png"
            if not src.is_file():
                raise SystemExit(f"missing capture: {src}")
            shutil.copy2(src, dst_dir / src.name)
            copied += 1
    rows = list(csv.DictReader(a.status.open(encoding="utf-8")))
    fields = list(rows[0].keys())
    mapped = 0
    for row in rows:
        cid = row["ID"].strip()
        if cid not in ids:
            continue
        rel_light = f"docs/android-native/evidence/auto/light/{cid}.png"
        rel_dark = f"docs/android-native/evidence/auto/dark/{cid}.png"
        row["检查点状态"] = "已采集"
        row["证据"] = f"{rel_light};{rel_dark}"
        row["备注"] = "AutoCaptureTest light/dark ×3；MAE 见 evidence/auto-rounds-report.json"
        mapped += 1
    with a.status.open("w", newline="\n", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=fields, lineterminator="\n")
        w.writeheader(); w.writerows(rows)
    if a.rounds_report.is_file():
        shutil.copy2(a.rounds_report, DEFAULT_REPORT)
    captured = sum(1 for r in rows if r["证据"].strip())
    print(f"imported {copied} images for {mapped} checkpoints; total captured ids {captured}/107")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
