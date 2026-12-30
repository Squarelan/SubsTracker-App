#!/usr/bin/env bash
# Only change this job's DEVELOPER_DIR. All subsequent xcrun calls inherit it.
set -euo pipefail
case "${1:?expected iOS runtime major}" in
  27) xcode=27; sdk=27 ;;
  26) xcode=26; sdk=26 ;;
  17|18) xcode=16; sdk=18 ;;
  *) echo "::error::Unsupported iOS major: $1"; exit 1 ;;
esac

DEVELOPER_DIR="$(python3 - "$xcode" <<'PY'
import pathlib, re, sys
major = int(sys.argv[1])
choices = {}
for app in pathlib.Path("/Applications").glob("Xcode*.app"):
    # Runner images can alias Xcode_27.3.app to an RC. Inspect the real path.
    resolved = app.resolve()
    m = re.fullmatch(r"Xcode_(\d+(?:\.\d+)*)\.app", resolved.name)
    if m and int(m[1].split(".")[0]) == major:
        choices[tuple(map(int, m[1].split(".")))] = resolved / "Contents/Developer"
if not choices:
    sys.exit(f"No stable Xcode {major}.x found in /Applications")
print(choices[max(choices)])
PY
)"
export DEVELOPER_DIR
echo "Runner $(uname -m) · $DEVELOPER_DIR"
sw_vers
version="$(xcodebuild -version)"
echo "$version"
device_sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
sim_sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
if [[ "$version" != "Xcode $xcode."* || "${device_sdk%%.*}" != "$sdk" || "${sim_sdk%%.*}" != "$sdk" ]]; then
  echo "::error::Expected Xcode $xcode / iOS SDK $sdk, got $version / $device_sdk / $sim_sdk"
  exit 1
fi
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
echo "IOS_RUNTIME_MAJOR=$1" >> "$GITHUB_ENV"
echo "### ${version%%$'\n'*} · SDK $device_sdk · simulator SDK $sim_sdk · requested iOS $1.x" >> "$GITHUB_STEP_SUMMARY"
xcrun simctl list runtimes available
