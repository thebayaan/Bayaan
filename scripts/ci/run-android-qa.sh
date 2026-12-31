#!/usr/bin/env bash
# Runs the Maestro flows in .maestro/flows on the running emulator.
#
#   scripts/ci/run-android-qa.sh <app.apk>
#
# Each flow starts from a clean install. Screenshots land in $QA_OUT (default
# ./qa-output), one folder per flow, with the device log beside them. Exits
# non-zero if any flow failed or the app crashed, after running all of them.
set -euo pipefail

APK=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${QA_OUT:-$PWD/qa-output}
FAILED=()

mkdir -p "$OUT"

for flow in "$ROOT"/.maestro/flows/*.yaml; do
  name=$(basename "$flow" .yaml)
  dir="$OUT/$name"
  mkdir -p "$dir"
  echo "::group::$name"
  adb uninstall com.bayaan.app >/dev/null 2>&1 || true
  adb install -g "$APK"
  adb logcat -c
  if ! (cd "$dir" && maestro test --format junit --output "$dir/report.xml" \
    --test-output-dir "$dir/maestro" "$flow"); then
    FAILED+=("$name")
  fi
  adb logcat -d >"$dir/logcat.txt" || true
  if grep -q "FATAL EXCEPTION" "$dir/logcat.txt"; then
    echo "::error::$name: the app crashed"
    grep -A25 "FATAL EXCEPTION" "$dir/logcat.txt" | head -60
    FAILED+=("$name (crash)")
  fi
  echo "::endgroup::"
done

if [ ${#FAILED[@]} -gt 0 ]; then
  echo "::error::Failed: ${FAILED[*]}"
  exit 1
fi
echo "All flows passed."
