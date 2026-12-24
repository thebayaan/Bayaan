#!/usr/bin/env bash
# Starts an APK on the running emulator or device, opens the main screens one after another and
# saves a screenshot of each. Fails when the app does not start or stops running on a screen.
#
# Prerequisites: `adb` on the PATH and one emulator or device that has finished booting.
#
# Usage:
#   ./scripts/smoke-android.sh <path/to/app.apk> <output-dir>
#
# Output: one PNG for each screen, plus logcat.txt.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <path/to/app.apk> <output-dir>" >&2
  exit 1
fi

APK="$1"
OUT="$2"
PACKAGE="com.bayaan.app"
SETTLE_SECONDS="${SETTLE_SECONDS:-7}"

mkdir -p "$OUT"
adb logcat -c || true
adb install -r -g "$APK"

failed=0

# check_screen <name>: saves a screenshot and checks that the app still runs.
check_screen() {
  local name="$1" running crashes
  sleep "$SETTLE_SECONDS"
  adb exec-out screencap -p >"$OUT/$name.png" || true
  running="$(adb shell pidof "$PACKAGE" | tr -d '\r' || true)"
  crashes="$(adb logcat -d -b crash || true)"
  if [[ -n "$running" && "$crashes" != *"Process: $PACKAGE"* ]]; then
    echo "ok      $name"
  else
    echo "::error::The app stopped running on '$name'"
    failed=1
    adb logcat -b crash -c || true
  fi
}

# open_link <name> <link>
open_link() {
  adb shell am start -W -a android.intent.action.VIEW -d "'$2'" "$PACKAGE" >/dev/null || true
  check_screen "$1"
}

adb shell am start -W -n "$PACKAGE/com.bayaan.nativeapp.MainActivity" || failed=1
# The first start unpacks the databases.
SETTLE_SECONDS=30 check_screen 01-first-start
adb shell input keyevent KEYCODE_BACK
adb shell am force-stop "$PACKAGE"
adb shell am start -W -n "$PACKAGE/com.bayaan.nativeapp.MainActivity" >/dev/null || failed=1
check_screen 02-second-start

open_link 03-home 'bayaan://home'
open_link 04-surahs 'bayaan://surahs'
open_link 05-search 'bayaan://search'
open_link 06-collection 'bayaan://collection'
open_link 07-settings 'bayaan://settings'
open_link 08-adhkar 'bayaan://adhkar'
open_link 09-mushaf-page-1 'bayaan://mushaf?page=1'
open_link 10-mushaf-page-42 'bayaan://mushaf?page=42'
open_link 11-mushaf-verse 'bayaan://quran/18/10'
open_link 12-mushaf-warsh 'bayaan://quran/2/255?rewayah=warsh'
open_link 13-player 'bayaan://player'

adb logcat -d >"$OUT/logcat.txt" || true
exit "$failed"
