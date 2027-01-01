#!/usr/bin/env python3
"""Validate screenshot evidence against the 107-checkpoint capture matrix and a baseline.

Usage (from repo root):
  python3 android-native/tools/check_frames.py [--update-baseline]
  python3 android-native/tools/check_frames.py --three-round-root docs/android-native/evidence/rounds --require-complete
Requires Pillow.
"""
from __future__ import annotations
import argparse, csv, hashlib, itertools, json, sys
from pathlib import Path
from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parents[2]
DEFAULTS = {
    "captures": ROOT / "docs/android-native/capture-status.csv",
    "screenshots": ROOT / "docs/android-native/evidence/screenshots",
    "baseline": ROOT / "docs/android-native/evidence/screenshots-baseline.json",
    "report": ROOT / "docs/android-native/evidence/screenshots-check-report.json",
}
THUMB = (160, 256)
DUP_GROUPS = [("D01-due7", "D01-payments", "D01-breakdown"), ("A03-servers", "A03-server-edit"), ("S07-date", "S07-lunar")]

def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

def inspect_image(p: Path):
    with Image.open(p) as im:
        if im.format != "PNG" or min(im.size) < 320:
            raise ValueError("not a PNG or image smaller than 320px")
        size = im.size
        thumb = im.convert("RGB").resize(THUMB, Image.Resampling.BOX)
        stats = ImageStat.Stat(thumb.convert("L"))
        if not (5 < stats.mean[0] < 250) or stats.stddev[0] < 6:
            raise ValueError(f"blank or low-variance image mean={stats.mean[0]:.1f} stddev={stats.stddev[0]:.1f}")
        return {"width": size[0], "height": size[1], "thumb_sha256": hashlib.sha256(thumb.tobytes()).hexdigest()}

def check_three_rounds(root: Path, captures: dict[str, dict], required_ids: list[str] | None = None):
    errors, report = [], {}
    auto_ids = [i for i, r in captures.items() if r["channel"] == "自动化"]
    if required_ids is not None:
        unknown = [i for i in required_ids if i not in captures or captures[i]["channel"] != "自动化"]
        if unknown:
            errors.append(f"manifest contains non-automated/unknown ids: {sorted(set(unknown))}")
        auto_ids = [i for i in required_ids if i in captures and captures[i]["channel"] == "自动化"]
        if not auto_ids:
            errors.append("manifest has no automated checkpoint ids")
    round_set = set(auto_ids)
    theme_thumbs: dict[str, dict[str, Image.Image]] = {}
    for theme in ("light", "dark"):
        dirs = [root / theme / f"r{i}" for i in (1, 2, 3)]
        for d in dirs:
            actual = {f.stem for f in d.glob("*.png")}
            if actual != round_set:
                errors.append(f"{d}: expected set differs {sorted(actual ^ round_set)}")
        thumbs, digests = [], [{} for _ in dirs]
        for i, d in enumerate(dirs):
            for name in auto_ids:
                p = d / f"{name}.png"
                try:
                    img = inspect_image(p)
                    with Image.open(p) as im:
                        thumbs.append((name, im.convert("RGB").resize(THUMB, Image.Resampling.BOX)))
                    digests[i][name] = img["thumb_sha256"]
                except Exception as e:
                    errors.append(f"{p}: {e}")
        for i, d in enumerate(digests):
            for group in DUP_GROUPS:
                vals = [d[n] for n in group if n in d]
                if len(vals) == len(set(vals)):
                    pass
                elif len(vals) > 1:
                    errors.append(f"{theme}/r{i+1}: identical states {group}")
        by_name = {}
        for name, im in thumbs:
            by_name.setdefault(name, []).append(im)
        for name, ims in by_name.items():
            if len(ims) == 3:
                worst = max(sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3 for a, b in itertools.combinations(ims, 2))
                report[f"{theme}/{name}"] = round(worst, 3)
                if worst > 5:
                    errors.append(f"{theme}/{name}: MAE {worst:.3f}")
        theme_thumbs[theme] = {name: ims[0] for name, ims in by_name.items() if ims}
    # The same checkpoint in light and dark must render differently.
    for name in auto_ids:
        if name in theme_thumbs.get("light", {}) and name in theme_thumbs.get("dark", {}):
            diff = sum(ImageStat.Stat(ImageChops.difference(
                theme_thumbs["light"][name], theme_thumbs["dark"][name]
            )).mean) / 3
            report[f"light-dark/{name}"] = round(diff, 3)
            if diff < 0.5:
                errors.append(f"{name}: light/dark captures are nearly identical (diff {diff:.3f})")
    return errors, report, sorted(round_set)

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--captures", type=Path, default=DEFAULTS["captures"])
    ap.add_argument("--screenshots", type=Path, default=DEFAULTS["screenshots"])
    ap.add_argument("--baseline", type=Path, default=DEFAULTS["baseline"])
    ap.add_argument("--report", type=Path, default=DEFAULTS["report"])
    ap.add_argument("--three-round-root", type=Path)
    ap.add_argument("--rounds-manifest", type=Path, help="JSON manifest with ids captured for the three-round run")
    ap.add_argument("--rounds-report", type=Path, help="optional separate JSON output path for three-round MAE results")
    ap.add_argument("--require-round-set", action="store_true", help="fail when round directories do not match the manifest id set")
    ap.add_argument("--update-baseline", action="store_true")
    ap.add_argument("--require-complete", action="store_true", help="fail unless all 96 automated checkpoints have evidence")
    a = ap.parse_args()

    errors, warnings = [], []
    with a.captures.open(encoding="utf-8-sig") as f:
        rows = list(csv.DictReader(f))
    captures = {}
    for r in rows:
        cid = r["ID"].strip()
        if not cid or cid in captures:
            errors.append(f"duplicate or empty capture id: {cid!r}")
            continue
        captures[cid] = {"channel": r["渠道"].strip(), "status": r.get("状态", "").strip(), "evidence": r.get("证据", "").strip()}
    if len(captures) != 107:
        errors.append(f"capture matrix must contain 107 unique IDs, got {len(captures)}")
    auto_ids = [i for i, r in captures.items() if r["channel"] == "自动化"]
    real_ids = [i for i, r in captures.items() if r["channel"] == "真机"]
    if len(auto_ids) != 96 or len(real_ids) != 11:
        errors.append(f"expected 96 automated + 11 real checkpoints, got {len(auto_ids)} + {len(real_ids)}")

    evidence_files = {}
    for cid, meta in captures.items():
        for rel in (x.strip() for x in meta["evidence"].split(";")):
            if not rel:
                continue
            p = ROOT / rel
            if not p.is_file():
                errors.append(f"{cid}: evidence file missing {rel}")
            elif p.suffix.lower() != ".png":
                errors.append(f"{cid}: evidence is not PNG {rel}")
            else:
                evidence_files.setdefault(rel, []).append(cid)

    images = sorted(a.screenshots.glob("*.png"))
    current, by_sha, by_thumb, by_size = {}, {}, {}, {}
    for p in images:
        try:
            meta = inspect_image(p)
        except Exception as e:
            errors.append(f"{p.name}: {e}")
            continue
        meta["sha256"] = sha256_file(p)
        meta["bytes"] = p.stat().st_size
        current[p.name] = meta
        by_sha.setdefault(meta["sha256"], []).append(p.name)
        by_thumb.setdefault(meta["thumb_sha256"], []).append(p.name)
        by_size.setdefault((meta["width"], meta["height"]), []).append(p.name)
    for val, names in by_sha.items():
        if len(names) > 1:
            errors.append(f"exact duplicate screenshot bytes: {names}")
    for val, names in by_thumb.items():
        if len(names) > 1:
            errors.append(f"identical thumbnail/baseline risk: {names}")
    if len(by_size) == 1 and len(images) > 20:
        warnings.append(f"all {len(images)} screenshots share one dimension {next(iter(by_size))}; verify device matrix")

    baseline = None
    if a.update_baseline:
        a.baseline.parent.mkdir(parents=True, exist_ok=True)
        a.baseline.write_text(json.dumps({"files": {k: {kk: vv for kk, vv in v.items() if kk != "thumb_sha256"} for k, v in current.items()}}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        baseline = {"files": current}
    elif a.baseline.is_file():
        baseline = json.loads(a.baseline.read_text(encoding="utf-8"))
        expected = baseline.get("files", {})
        for name, meta in expected.items():
            got = current.get(name)
            if got is None:
                errors.append(f"baseline screenshot missing: {name}")
            elif got["sha256"] != meta["sha256"] or (got["width"], got["height"]) != (meta["width"], meta["height"]):
                errors.append(f"baseline drift: {name}")
        for name in current:
            if name not in expected:
                warnings.append(f"screenshot not in baseline: {name}")
    else:
        warnings.append(f"baseline not found yet: {a.baseline}")

    captured_ids = [cid for cid, m in captures.items() if m["evidence"]]
    auto_captured = [cid for cid in auto_ids if cid in captured_ids]
    real_captured = [cid for cid in real_ids if cid in captured_ids]
    unmapped = [p.name for p in images if not any((p.parent / p.name).resolve() == (ROOT / rel).resolve() for rel in evidence_files)]
    if a.require_complete and len(auto_captured) != 96:
        errors.append(f"automated capture coverage incomplete: {len(auto_captured)}/96")

    round_errors, round_report, round_ids = [], {}, []
    if a.three_round_root:
        required_ids = None
        if a.rounds_manifest:
            try:
                manifest = json.loads(a.rounds_manifest.read_text(encoding="utf-8"))
                ids = manifest.get("ids", [])
                if not isinstance(ids, list) or not ids:
                    raise ValueError("manifest.ids must be a non-empty array")
                required_ids = [str(i) for i in ids]
                if manifest.get("rounds") not in (None, 3) or set(manifest.get("themes", ["light", "dark"])) != {"light", "dark"}:
                    raise ValueError("manifest must declare themes light+dark and 3 rounds")
            except Exception as e:
                errors.append(f"rounds manifest invalid: {e}")
        round_errors, round_report, round_ids = check_three_rounds(a.three_round_root, captures, required_ids)
        errors.extend(round_errors)
        if a.require_round_set and a.rounds_manifest and not round_errors:
            print(f"three-round set verified: {len(round_ids)} checkpoints x light/dark x 3 rounds")

    report = {
        "expected": len(captures), "automated": len(auto_ids), "real": len(real_ids),
        "automated_captured": len(auto_captured), "real_captured": len(real_captured),
        "screenshot_files": len(images), "baseline_files": len(baseline["files"]) if baseline else 0,
        "coverage_percent": round(100 * len(captured_ids) / len(captures), 1) if captures else 0,
        "passed": not errors, "errors": errors, "warnings": warnings,
        "captured_ids": sorted(captured_ids), "pending_automated": sorted(set(auto_ids) - set(auto_captured)),
        "pending_real": sorted(set(real_ids) - set(real_captured)), "unmapped_files": unmapped,
        "three_round_available": bool(a.three_round_root), "three_round_errors": round_errors,
        "three_round_checkpoints": len(round_ids), "three_round_mae": round_report,
    }
    a.report.parent.mkdir(parents=True, exist_ok=True)
    a.report.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if a.rounds_report:
        a.rounds_report.parent.mkdir(parents=True, exist_ok=True)
        a.rounds_report.write_text(json.dumps({
            "checkpoints": round_ids, "errors": round_errors, "mae": round_report,
            "passed": not round_errors,
        }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"checkpoints {len(captured_ids)}/{len(captures)} (auto {len(auto_captured)}/{len(auto_ids)}, real {len(real_captured)}/{len(real_ids)}); images={len(images)}; errors={len(errors)}; warnings={len(warnings)}")
    for e in errors[:20]: print("ERROR", e)
    for w in warnings[:10]: print("WARN", w)
    return 0 if not errors else 1

if __name__ == "__main__":
    sys.exit(main())
