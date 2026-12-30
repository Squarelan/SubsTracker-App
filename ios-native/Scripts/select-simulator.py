"""Select an exact iOS major for CI; never substitute a different test runtime."""
import json
import os
import re
import subprocess
import sys
import time


def select(devices, family, major):
    candidates = []
    for runtime, items in devices.items():
        match = re.search(r"SimRuntime\.iOS-(\d+)(?:-(\d+))?(?:-(\d+))?$", runtime)
        if not match or int(match[1]) != major:
            continue
        version = tuple(int(v or 0) for v in match.groups())
        for item in items:
            name = item["name"]
            if not item.get("isAvailable") or not name.startswith(family):
                continue
            if family == "iPad":
                pref = (4 if "A16" in name or name == "iPad" else
                        3 if "Air 11" in name else 2 if "mini" in name else
                        1 if "11-inch" in name else -1 if "13-inch" in name else 0)
            else:
                pref = int("Pro" in name and "Max" not in name)
            candidates.append((version, pref, name, item["udid"], runtime))
    if not candidates:
        raise SystemExit(f"::error::No available {family} on iOS {major}.x. "
                         "Runtime coverage BLOCKED; no fallback to another major.")
    return max(candidates)[2:]


def devices():
    for attempt in range(1, 5):
        try:
            return json.loads(subprocess.check_output(
                ["xcrun", "simctl", "list", "devices", "available", "-j"],
                timeout=60, text=True))["devices"]
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError,
                json.JSONDecodeError, KeyError) as error:
            print(f"simctl attempt {attempt}: {error}", file=sys.stderr)
            if attempt == 4:
                raise
            subprocess.run(["killall", "-9", "com.apple.CoreSimulator.CoreSimulatorService"],
                           check=False, stderr=subprocess.DEVNULL)
            time.sleep(3)


if __name__ == "__main__":
    family = sys.argv[1]
    major = int(os.environ["IOS_RUNTIME_MAJOR"])
    if family not in ("iPad", "iPhone") or major not in (17, 18, 26, 27):
        raise SystemExit("Unsupported device or iOS version")
    name, udid, runtime = select(devices(), family, major)
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        for key, value in (("udid", udid), ("name", name), ("runtime", runtime)):
            print(f"{family.lower()}_{key}={value}", file=out)
    print(f"Selected {name} ({udid}), runtime {runtime}")
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as out:
        print(f"\nSimulator: {name} · {runtime}", file=out)
