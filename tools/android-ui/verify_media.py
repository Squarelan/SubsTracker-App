#!/usr/bin/env python3
"""Validate Android UI screenshots, segmented MP4 recordings, ANR logs, and 3-round repeatability."""
from __future__ import annotations

import argparse
import json
import math
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def png_dimensions(path: Path) -> tuple[int, int]:
    raw = path.read_bytes()
    if not raw.startswith(b"\x89PNG\r\n\x1a\n") or len(raw) < 24:
        raise ValueError(f"Invalid PNG header: {path}")
    return struct.unpack(">II", raw[16:24])


def decode_rgb_stats(image_path: Path, scale: str = "160:-1") -> tuple[float, float, bytes]:
    cmd = [
        "ffmpeg", "-v", "error", "-i", str(image_path),
        "-vf", f"scale={scale}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"
    ]
    res = subprocess.run(cmd, capture_output=True)
    if res.returncode != 0 or not res.stdout:
        raise ValueError(f"ffmpeg failed to decode image {image_path}: {res.stderr.decode(errors='replace')}")
    buf = res.stdout
    step = 3
    count = len(buf) // step
    if count == 0:
        raise ValueError(f"Empty decoded frame for {image_path}")
    lumas = [0.299 * buf[i] + 0.587 * buf[i + 1] + 0.114 * buf[i + 2] for i in range(0, count * step, step)]
    mean = sum(lumas) / count
    var = sum((x - mean) ** 2 for x in lumas) / count
    return mean, math.sqrt(var), buf


def validate_screenshot(path: Path) -> dict:
    if not path.exists() or path.stat().st_size == 0:
        raise ValueError(f"Missing or empty screenshot: {path}")
    w, h = png_dimensions(path)
    if min(w, h) < 320:
        raise ValueError(f"Screenshot too small ({w}x{h}): {path}")
    mean, stddev, _ = decode_rgb_stats(path)
    if mean <= 5.0:
        raise ValueError(f"Solid black screenshot detected (mean={mean:.2f}): {path}")
    if mean >= 250.0:
        raise ValueError(f"Solid white screenshot detected (mean={mean:.2f}): {path}")
    if stddev < 6.0:
        raise ValueError(f"Low-variance / blank screenshot detected (std={stddev:.2f}): {path}")
    return {"file": path.name, "width": w, "height": h, "meanLuma": round(mean, 2), "stdLuma": round(stddev, 2)}


def validate_video(path: Path) -> dict:
    if not path.exists() or path.stat().st_size < 1024:
        raise ValueError(f"Missing or truncated video: {path}")
    probe = subprocess.run(
        [
            "ffprobe", "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=width,height,codec_name:format=duration",
            "-of", "json", str(path)
        ],
        capture_output=True, text=True
    )
    if probe.returncode != 0:
        raise ValueError(f"ffprobe failed for {path}: {probe.stderr}")
    info = json.loads(probe.stdout)
    streams = info.get("streams") or []
    if not streams:
        raise ValueError(f"No video stream in {path}")
    w = int(streams[0].get("width", 0))
    h = int(streams[0].get("height", 0))
    duration = float((info.get("format") or {}).get("duration", 0.0))
    if min(w, h) < 320 or duration < 1.5:
        raise ValueError(f"Invalid video dimensions/duration ({w}x{h}, {duration:.2f}s): {path}")

    with tempfile.TemporaryDirectory() as td:
        out_pattern = str(Path(td) / "f_%02d.png")
        fps = min(1.0, max(0.2, 4.0 / max(duration, 1.0)))
        ex = subprocess.run(
            ["ffmpeg", "-v", "error", "-i", str(path), "-vf", f"fps={fps:.3f}", "-frames:v", "6", out_pattern],
            capture_output=True, text=True
        )
        if ex.returncode != 0:
            raise ValueError(f"ffmpeg frame extract failed for {path}: {ex.stderr}")
        frames = sorted(Path(td).glob("f_*.png"))
        if not frames:
            raise ValueError(f"No decodable frames extracted from {path}")
        stats = [decode_rgb_stats(f) for f in frames]
        good_frames = [s for s in stats if 5.0 < s[0] < 250.0 and s[1] >= 6.0]
        if not good_frames:
            raise ValueError(f"Video frames are blank/black/white: {path}")
        max_delta = 0.0
        for i in range(1, len(stats)):
            b1, b2 = stats[i - 1][2], stats[i][2]
            n = min(len(b1), len(b2))
            if n > 0:
                delta = sum(abs(b1[k] - b2[k]) for k in range(0, n, 3)) / (n / 3)
                if delta > max_delta:
                    max_delta = delta
    return {
        "file": path.name, "width": w, "height": h,
        "durationSec": round(duration, 2), "framesSampled": len(frames),
        "maxFrameDelta": round(max_delta, 2)
    }


def check_anr(log_path: Path) -> None:
    if not log_path.exists():
        return
    txt = log_path.read_text(encoding="utf-8", errors="replace")
    for needle in ["ANR in com.google.android.apps.nexuslauncher", "ANR in dev.sqdevs.substracker", "Pixel Launcher isn't responding"]:
        if needle in txt:
            raise ValueError(f"Detected ANR in {log_path}: {needle}")


def mean_abs_diff(a: Path, b: Path) -> float:
    _, _, ba = decode_rgb_stats(a, scale="120:-1")
    _, _, bb = decode_rgb_stats(b, scale="120:-1")
    n = min(len(ba), len(bb))
    if n == 0:
        return 255.0
    return sum(abs(ba[i] - bb[i]) for i in range(n)) / n


def run_selftest() -> int:
    print("Running verify_media negative self-tests...")
    with tempfile.TemporaryDirectory() as td:
        d = Path(td)
        black = d / "black.png"
        white = d / "white.png"
        corrupt_mp4 = d / "corrupt.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=400x400", "-frames:v", "1", str(black)], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=white:s=400x400", "-frames:v", "1", str(white)], check=True)
        corrupt_mp4.write_bytes(b"not-a-valid-mp4" * 200)

        cases = [
            ("black_png", lambda: validate_screenshot(black)),
            ("white_png", lambda: validate_screenshot(white)),
            ("missing_png", lambda: validate_screenshot(d / "does_not_exist.png")),
            ("corrupt_mp4", lambda: validate_video(corrupt_mp4)),
        ]
        results = {}
        for name, fn in cases:
            try:
                fn()
                raise SystemExit(f"SELFTEST FAILED: {name} unexpectedly passed!")
            except ValueError as exc:
                print(f"  PASS rejected {name}: {exc}")
                results[name] = f"rejected: {exc}"
        print(json.dumps({"selftest": "passed", "cases": results}, ensure_ascii=False, indent=2))
    return 0


def compare_rounds(dirs: list[Path]) -> int:
    sets = [{p.stem for p in d.glob("*.png")} for d in dirs]
    base = sets[0]
    for idx, s in enumerate(sets[1:], start=2):
        if s != base:
            raise SystemExit(f"Round mismatch: r1={len(base)} vs r{idx}={len(s)}, diff={base ^ s}")
    report = {"roundCount": len(dirs), "screenshotCount": len(base), "maxMeanAbsDiff": 0.0, "diffs": {}}
    for name in sorted(base):
        ref = dirs[0] / f"{name}.png"
        worst = max(mean_abs_diff(ref, d / f"{name}.png") for d in dirs[1:])
        report["diffs"][name] = round(worst, 2)
        if worst > report["maxMeanAbsDiff"]:
            report["maxMeanAbsDiff"] = round(worst, 2)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--screens-dir", type=Path)
    ap.add_argument("--video-dir", type=Path)
    ap.add_argument("--expected", nargs="*", default=[])
    ap.add_argument("--log", type=Path)
    ap.add_argument("--require-motion", action="store_true")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--compare-rounds", nargs=3, type=Path)
    ap.add_argument("--out-json", type=Path)
    args = ap.parse_args()

    if args.selftest:
        return run_selftest()
    if args.compare_rounds:
        return compare_rounds(args.compare_rounds)

    summary = {"screens": [], "videos": [], "status": "passed"}
    if args.log:
        check_anr(args.log)

    if args.screens_dir:
        for name in args.expected:
            summary["screens"].append(validate_screenshot(args.screens_dir / f"{name}.png"))
        if not args.expected:
            for p in sorted(args.screens_dir.glob("*.png")):
                summary["screens"].append(validate_screenshot(p))

    if args.video_dir and args.video_dir.exists():
        mp4s = sorted(args.video_dir.glob("*.mp4"))
        if not mp4s:
            raise SystemExit(f"No MP4 recordings found in {args.video_dir}")
        max_overall_delta = 0.0
        for p in mp4s:
            v = validate_video(p)
            summary["videos"].append(v)
            if v["maxFrameDelta"] > max_overall_delta:
                max_overall_delta = v["maxFrameDelta"]
        if args.require_motion and max_overall_delta < 1.0:
            raise SystemExit(f"Recorded video appears static (maxFrameDelta={max_overall_delta:.2f})")

    encoded = json.dumps(summary, ensure_ascii=False, indent=2)
    if args.out_json:
        args.out_json.write_text(encoded + "\n", encoding="utf-8")
    print(encoded)
    return 0


if __name__ == "__main__":
    sys.exit(main())
