#!/usr/bin/env bash
set -euo pipefail

BASE_REF="${1:-origin/main}"
REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

if git rev-parse --verify "$BASE_REF" >/dev/null 2>&1; then
  MERGE_BASE="$(git merge-base "$BASE_REF" HEAD)"
  CHANGED="$(git diff --name-only "$MERGE_BASE"...HEAD)"
else
  echo "ERROR: base ref '$BASE_REF' not found." >&2
  exit 1
fi

UNTRACKED="$(git ls-files --others --exclude-standard)"
ALL_PATHS="$(printf "%s\n%s\n" "$CHANGED" "$UNTRACKED" | sed '/^$/d' | sort -u)"

if [ -z "$ALL_PATHS" ]; then
  echo "SCOPE_OK: no changes detected against $BASE_REF."
  exit 0
fi

BAD=0
while IFS= read -r path; do
  case "$path" in
    ios-native/*|docs/ios-native/*|.github/workflows/ios-native-ci.yml)
      ;;
    *)
      echo "SCOPE_VIOLATION: $path" >&2
      BAD=1
      ;;
  esac
done <<< "$ALL_PATHS"

if [ "$BAD" -ne 0 ]; then
  echo "FAILED: non-whitelisted files modified." >&2
  exit 1
fi

COUNT="$(echo "$ALL_PATHS" | wc -l | tr -d ' ')"
echo "SCOPE_OK: $COUNT file(s) within whitelist (ios-native/**, docs/ios-native/**, .github/workflows/ios-native-ci.yml)."
