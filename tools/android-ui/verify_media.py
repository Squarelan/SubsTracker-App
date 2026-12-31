#!/usr/bin/env python3
"""Validate Android UI screenshots, segmented MP4 recordings, ANR logs, and 3-round repeatability."""
from __future__ import annotations

import argparse
import hashlib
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


def mean_abs_diff(a: Path, b: Path, scale: str = "120:-1") -> float:
    _, _, ba = decode_rgb_stats(a, scale=scale)
    _, _, bb = decode_rgb_stats(b, scale=scale)
    n = min(len(ba), len(bb))
    if n == 0:
        return 255.0
    return sum(abs(ba[i] - bb[i]) for i in range(n)) / n


def check_distinct_screenshots(
    screens_dir: Path,
    names: list[str],
    min_pixel_diff: float = 0.05,
) -> dict:
    """Reject exact or near-identical screenshots across distinct checkpoint names."""
    by_sha: dict[str, list[str]] = {}
    decoded: dict[str, bytes] = {}
    for name in sorted(names):
        p = screens_dir / f"{name}.png"
        digest = hashlib.sha256(p.read_bytes()).hexdigest()
        by_sha.setdefault(digest, []).append(name)
        _, _, decoded[name] = decode_rgb_stats(p, scale="64:-1")

    exact_dups = {k: v for k, v in by_sha.items() if len(v) > 1}
    if exact_dups:
        groups = [v for v in exact_dups.values()]
        raise ValueError(f"Duplicate identical screenshots detected in {screens_dir}: {groups}")

    near_dups: list[dict] = []
    sorted_names = sorted(names)
    for i in range(len(sorted_names)):
        for j in range(i + 1, len(sorted_names)):
            na, nb = sorted_names[i], sorted_names[j]
            ba, bb = decoded[na], decoded[nb]
            n = min(len(ba), len(bb))
            if n == 0 or len(ba) != len(bb):
                continue
            diff = sum(abs(ba[k] - bb[k]) for k in range(n)) / n
            if diff < min_pixel_diff:
                near_dups.append({"pair": [na, nb], "meanAbsDiff": round(diff, 4)})
    if near_dups:
        raise ValueError(
            f"Near-identical screenshots detected across distinct checkpoints in {screens_dir} "
            f"(minPixelDiff={min_pixel_diff}): {near_dups}"
        )
    return {"checkedCount": len(sorted_names), "minPixelDiff": min_pixel_diff, "passed": True}


def compare_rounds(
    dirs: list[Path],
    expected: list[str] | None = None,
    max_diff: float = 5.0,
    out_json: Path | None = None,
) -> dict:
    sets = [{p.stem for p in d.glob("*.png")} for d in dirs]
    if any(len(s) == 0 for s in sets):
        raise ValueError(f"One or more round directories are empty: {[len(s) for s in sets]}")
    base = sets[0]
    for idx, s in enumerate(sets[1:], start=2):
        if s != base:
            raise ValueError(f"Round mismatch: r1={len(base)} vs r{idx}={len(s)}, diff={sorted(base ^ s)}")

    expected_set = set(expected) if expected else None
    if expected_set is not None:
        missing = sorted(expected_set - base)
        extra = sorted(base - expected_set)
        if missing:
            raise ValueError(f"Missing expected screenshots in rounds ({len(missing)}): {missing}")
        if extra:
            raise ValueError(f"Unexpected extra screenshots in rounds ({len(extra)}): {extra}")

    # Validate every screenshot across all rounds (reject black/white/blank and duplicate states)
    distinct_checks = []
    for d in dirs:
        for name in sorted(base):
            validate_screenshot(d / f"{name}.png")
        distinct_checks.append(check_distinct_screenshots(d, sorted(base)))

    diffs: dict[str, float] = {}
    violations: dict[str, float] = {}
    max_seen = 0.0
    for name in sorted(base):
        paths = [d / f"{name}.png" for d in dirs]
        worst = 0.0
        for i in range(len(paths)):
            for j in range(i + 1, len(paths)):
                val = mean_abs_diff(paths[i], paths[j])
                if val > worst:
                    worst = val
        rounded = round(worst, 2)
        diffs[name] = rounded
        if rounded > max_seen:
            max_seen = rounded
        if worst > max_diff:
            violations[name] = rounded

    report = {
        "roundCount": len(dirs),
        "expectedCount": len(expected_set) if expected_set is not None else len(base),
        "screenshotCount": len(base),
        "maxAllowedDiff": max_diff,
        "maxMeanAbsDiff": round(max_seen, 2),
        "passed": len(violations) == 0,
        "distinctChecks": distinct_checks,
        "violations": violations,
        "diffs": diffs,
    }
    encoded = json.dumps(report, ensure_ascii=False, indent=2)
    if out_json:
        out_json.write_text(encoded + "\n", encoding="utf-8")
    print(encoded)
    if violations:
        raise ValueError(f"Repeatability diff threshold exceeded (maxAllowed={max_diff}): {violations}")
    return report


def run_selftest() -> int:
    print("Running verify_media negative self-tests...")
    with tempfile.TemporaryDirectory() as td:
        d = Path(td)
        black = d / "black.png"
        white = d / "white.png"
        pattern_a = d / "pattern_a.png"
        pattern_b = d / "pattern_b.png"
        corrupt_mp4 = d / "corrupt.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=400x400", "-frames:v", "1", str(black)], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "color=c=white:s=400x400", "-frames:v", "1", str(white)], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=size=400x400:rate=1", "-frames:v", "1", str(pattern_a)], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "smptebars=size=400x400:rate=1", "-frames:v", "1", str(pattern_b)], check=True)
        corrupt_mp4.write_bytes(b"not-a-valid-mp4" * 200)

        r_diff = [d / "diff_r1", d / "diff_r2", d / "diff_r3"]
        for idx, rd in enumerate(r_diff):
            rd.mkdir()
            src = pattern_b if idx == 1 else pattern_a
            (rd / "shot1.png").write_bytes(src.read_bytes())

        r_miss = [d / "miss_r1", d / "miss_r2", d / "miss_r3"]
        for rd in r_miss:
            rd.mkdir()
            (rd / "shot1.png").write_bytes(pattern_a.read_bytes())

        r_dup = d / "dup_distinct"
        r_dup.mkdir()
        (r_dup / "state_a.png").write_bytes(pattern_a.read_bytes())
        (r_dup / "state_b.png").write_bytes(pattern_a.read_bytes())

        cases = [
            ("black_png", lambda: validate_screenshot(black)),
            ("white_png", lambda: validate_screenshot(white)),
            ("missing_png", lambda: validate_screenshot(d / "does_not_exist.png")),
            ("corrupt_mp4", lambda: validate_video(corrupt_mp4)),
            ("round_diff_exceeds_threshold", lambda: compare_rounds(r_diff, expected=["shot1"], max_diff=5.0)),
            ("round_missing_expected", lambda: compare_rounds(r_miss, expected=["shot1", "shot2"], max_diff=5.0)),
            ("duplicate_distinct_shots", lambda: check_distinct_screenshots(r_dup, ["state_a", "state_b"])),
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


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--screens-dir", type=Path)
    ap.add_argument("--video-dir", type=Path)
    ap.add_argument("--expected", nargs="*", default=[])
    ap.add_argument("--log", type=Path)
    ap.add_argument("--require-motion", action="store_true")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--compare-rounds", nargs=3, type=Path)
    ap.add_argument("--max-diff", type=float, default=5.0)
    ap.add_argument("--out-json", type=Path)
    args = ap.parse_args()

    try:
        if args.selftest:
            return run_selftest()
        if args.compare_rounds:
            compare_rounds(
                args.compare_rounds,
                expected=args.expected if args.expected else None,
                max_diff=args.max_diff,
                out_json=args.out_json,
            )
            return 0

        summary = {"screens": [], "videos": [], "status": "passed"}
        if args.log:
            check_anr(args.log)

        if args.screens_dir:
            shot_names = list(args.expected) if args.expected else sorted(p.stem for p in args.screens_dir.glob("*.png"))
            for name in shot_names:
                summary["screens"].append(validate_screenshot(args.screens_dir / f"{name}.png"))
            summary["distinctCheck"] = check_distinct_screenshots(args.screens_dir, shot_names)

        if args.video_dir and args.video_dir.exists():
            mp4s = sorted(args.video_dir.glob("*.mp4"))
            if not mp4s:
                raise ValueError(f"No MP4 recordings found in {args.video_dir}")
            max_overall_delta = 0.0
            for p in mp4s:
                v = validate_video(p)
                summary["videos"].append(v)
                if v["maxFrameDelta"] > max_overall_delta:
                    max_overall_delta = v["maxFrameDelta"]
            if args.require_motion and max_overall_delta < 1.0:
                raise ValueError(f"Recorded video appears static (maxFrameDelta={max_overall_delta:.2f})")

        encoded = json.dumps(summary, ensure_ascii=False, indent=2)
        if args.out_json:
            args.out_json.write_text(encoded + "\n", encoding="utf-8")
        print(encoded)
        return 0
    except ValueError as exc:
        print(f"MEDIA VERIFY FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
