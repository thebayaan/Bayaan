#!/usr/bin/env bash
# Starts an APK on the running emulator or device, opens the main screens one after another and
# saves a screenshot of each. Fails when the app does not start or stops running on a screen.
#
# Prerequisites: `adb` on the PATH and one emulator or device that has finished booting.
#
# Usage:
#   ./scripts/smoke-android.sh <path/to/app.apk> <output-dir>
#
# Output: a PNG and the element tree (XML) of each screen, plus logcat.txt, and crashes.txt after a crash.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <path/to/app.apk> <output-dir>" >&2
  exit 1
fi

APK="$1"
OUT="$2"
PACKAGE="com.bayaan.app"
SETTLE_SECONDS="${SETTLE_SECONDS:-7}"

# An emulator that died leaves `adb` waiting for ever.
adb() {
  local seconds=60
  [[ "$1" == install ]] && seconds=300
  timeout "$seconds" adb "$@"
}

mkdir -p "$OUT"
adb logcat -c || true
# INSTALL_FLAGS (environment): options for `adb install`, such as `--abi arm64-v8a`.
# shellcheck disable=SC2086
adb install -r -g ${INSTALL_FLAGS:-} "$APK"

failed=0

take_picture() {
  adb exec-out screencap -p >"$OUT/$1.png" || true
  adb shell uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1 &&
    adb exec-out cat /data/local/tmp/ui.xml >"$OUT/$1.xml" || true
}

# Whether Android's own message covers the screen that something else hangs, such as its System UI.
shows_foreign_message() {
  grep -q 'android:id/aerr_' "$OUT/$1.xml" 2>/dev/null &&
    ! grep -qE 'text="Bayaan[^"]*(responding|stopping|stopped)"' "$OUT/$1.xml"
}

# check_screen <name>: saves a screenshot and checks that the app still runs.
check_screen() {
  local name="$1" running crashes
  sleep "$SETTLE_SECONDS"
  take_picture "$name"
  if shows_foreign_message "$name"; then
    tap_text "Close app"
    take_picture "$name"
  fi
  running="$(adb shell pidof "$PACKAGE" | tr -d '\r' || true)"
  crashes="$(adb logcat -d -b crash || true)"
  # Android's own message about a crash keeps the process alive until someone closes it.
  if [[ -n "$running" && "$crashes" != *"Process: $PACKAGE"* ]] && ! grep -q 'android:id/aerr_' "$OUT/$name.xml" 2>/dev/null; then
    echo "ok      $name"
  else
    echo "::error::The app stopped running on '$name'"
    failed=1
    printf '== %s\n%s\n' "$name" "$crashes" >>"$OUT/crashes.txt"
    # The error and the first lines of the app's own code.
    grep -E 'FATAL|Exception|Error|Caused by|com\.bayaan|signal [0-9]' <<<"$crashes" | head -25 || true
    adb logcat -b crash -c || true
  fi
}

# After a change of the window's size the emulator's own graphics can hang for good.
emulator_answers() {
  [[ "$(adb shell echo yes 2>/dev/null | tr -d '\r')" == yes ]]
}

# Starts a hung emulator anew, with everything that was installed and saved.
start_emulator_again() {
  python3 -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("walk", sys.argv[1])
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)
sys.exit(not walk.start_emulator_again())' "$(dirname "$0")/walk-android.py"
}

# Android 14 and newer: the emulator hangs at unusual sizes with Android's usual renderer.
use_renderer() {
  local sdk
  sdk="$(adb shell getprop ro.build.version.sdk | tr -d '\r' || true)"
  if [[ "$sdk" =~ ^[0-9]+$ ]] && ((sdk >= 34)); then
    adb shell setprop debug.hwui.renderer "$1" || true
    adb shell am force-stop "$PACKAGE" || true
  fi
}

# The function that gives the window its size, and what goes with it.
window=true

start_link() {
  adb shell am start -W -a android.intent.action.VIEW -d "'$1'" "$PACKAGE" >/dev/null || true
  sleep "$SETTLE_SECONDS"
}

# open_link <name> <link>
open_link() {
  start_link "$2"
  if ! emulator_answers && start_emulator_again; then
    "$window"
    start_link "$2"
  fi
  SETTLE_SECONDS=0 check_screen "$1"
}

# tap_text <text>: taps the first element with this text or this name. Does nothing when there is none.
tap_text() {
  local bounds
  adb shell uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1 || true
  bounds="$(adb shell cat /data/local/tmp/ui.xml 2>/dev/null | tr '>' '\n' | grep -m1 -F -e "text=\"$1\"" -e "content-desc=\"$1\"" |
    sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p' || true)"
  if [[ -z "$bounds" ]]; then
    echo "::warning::Nothing on the screen says '$1'"
    return 0
  fi
  read -r left top right bottom <<<"$bounds"
  adb shell input tap $(((left + right) / 2)) $(((top + bottom) / 2))
  sleep 3
}

# switch_tajweed: turns the tajweed colours on or off in the reader's settings, which it closes again.
switch_tajweed() {
  local step found=''
  tap_text 'Mushaf settings'
  # In small steps: how far the switch is down depends on the sizes of the system.
  for step in {1..10}; do
    if adb shell uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1 &&
      adb shell cat /data/local/tmp/ui.xml | grep -qF 'text="Tajweed Coloring"'; then
      found="$step"
      break
    fi
    adb shell input swipe 540 1700 540 1200 700
    sleep 1
  done
  if [[ -z "$found" ]]; then
    echo "::error::The reader's settings have no 'Tajweed Coloring'"
    take_picture 14-no-tajweed-switch
    failed=1
  fi
  tap_text 'Tajweed Coloring'
  adb shell input keyevent KEYCODE_BACK
  sleep 1
}

# system <command...>: Android's own switches. An old version lacks some of them: `uimode` came with
# Android 10 and `locale` with Android 13, so its screens stay light and English.
system() {
  # As root where the emulator allows it: Android 10 refuses `uimode` to the shell.
  adb shell su 0 cmd "$@" >/dev/null 2>&1 || adb shell cmd "$@" >/dev/null 2>&1 || true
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
adb shell input tap 540 220
# Read as the Arabic letters on the same keys: "the Merciful".
adb shell input text hgvplk
SETTLE_SECONDS=10 check_screen 05-search-results
open_link 06-collection 'bayaan://collection'
open_link 07-settings 'bayaan://settings'
open_link 08-adhkar 'bayaan://adhkar'
open_link 09-mushaf-page-1 'bayaan://mushaf?page=1'
open_link 10-mushaf-page-42 'bayaan://mushaf?page=42'
open_link 11-mushaf-verse 'bayaan://quran/18/10'
open_link 12-mushaf-warsh 'bayaan://mushaf?surah=2&ayah=255&rewayah=warsh'
# A long press on the text opens the actions of that verse.
open_link 13-mushaf-page-3 'bayaan://mushaf?page=3'
adb shell input swipe 540 1000 540 1000 900
SETTLE_SECONDS=4 check_screen 14-verse-sheet
tap_text 'Share'
SETTLE_SECONDS=6 check_screen 14-share-card
adb shell input keyevent KEYCODE_BACK

# Colours inside words, on the page and in the list, whose text Android shapes itself.
open_link 14-mushaf-before-tajweed 'bayaan://mushaf?page=50'
switch_tajweed
open_link 14-mushaf-tajweed 'bayaan://mushaf?page=50'
tap_text 'Mushaf settings'
tap_text 'List'
adb shell input keyevent KEYCODE_BACK
open_link 14-verse-list-tajweed 'bayaan://quran/3/3'
# Back to what the later screens expect.
tap_text 'Mushaf settings'
tap_text 'Mushaf'
adb shell input keyevent KEYCODE_BACK
open_link 14-mushaf-again 'bayaan://mushaf?page=50'
switch_tajweed

# The play button of the reader asks for a reciter first. Then a recitation in the main player.
# Both stream.
open_link 15-mushaf-before-play 'bayaan://mushaf?page=1'
tap_text 'Play'
SETTLE_SECONDS=4 check_screen 15-playback-settings
tap_text 'Select Reciter'
SETTLE_SECONDS=4 check_screen 15-select-reciter
tap_text 'Mishary Alafasi'
tap_text 'Play'
SETTLE_SECONDS=15 check_screen 16-mushaf-playing
open_link 17-reciter-link 'bayaan://reciter/mishary-alafasi/18'
SETTLE_SECONDS=15 open_link 18-player 'bayaan://player'
system statusbar expand-notifications
SETTLE_SECONDS=5 check_screen 18-notification
system statusbar collapse

system uimode night yes
open_link 19-home-dark 'bayaan://home'
open_link 20-mushaf-dark 'bayaan://mushaf?page=42'
system uimode night no

system locale set-app-locales "$PACKAGE" --locales ar
open_link 21-home-arabic 'bayaan://home'
open_link 22-surahs-arabic 'bayaan://surahs'
open_link 23-settings-arabic 'bayaan://settings'
system locale set-app-locales "$PACKAGE" --locales en

# A window the size of a tablet held sideways.
tablet_window() {
  use_renderer skiavk
  adb shell wm size 2560x1600 || true
  adb shell wm density 240 || true
}
window=tablet_window
"$window"
open_link 24-home-tablet 'bayaan://home'
open_link 24-surahs-tablet 'bayaan://surahs'
open_link 24-reciter-tablet 'bayaan://reciter/mishary-alafasi'
open_link 25-mushaf-tablet 'bayaan://mushaf?page=42'
open_link 26-player-tablet 'bayaan://player'
# A small phone with larger text and the three buttons at the bottom. 2 stands for gestures.
navigation="$(adb shell settings get secure navigation_mode | tr -d '\r' || true)"
small_window() {
  use_renderer skiavk
  adb shell wm size 720x1280 || true
  adb shell wm density 320 || true
  adb shell settings put system font_scale 1.3 || true
  if [[ "$navigation" == 2 ]]; then system overlay enable com.android.internal.systemui.navbar.threebutton; fi
}
window=small_window
"$window"
open_link 27-home-small 'bayaan://home'
open_link 27-surahs-small 'bayaan://surahs'
open_link 27-collection-small 'bayaan://collection'
open_link 27-settings-small 'bayaan://settings'
open_link 27-adhkar-small 'bayaan://adhkar'
open_link 27-reciter-small 'bayaan://reciter/mishary-alafasi'
open_link 27-player-small 'bayaan://player'
open_link 27-mushaf-small 'bayaan://mushaf?page=3'
adb shell input swipe 360 600 360 600 900
SETTLE_SECONDS=4 check_screen 27-verse-sheet-small
adb shell input keyevent KEYCODE_BACK
[[ "$navigation" == 2 ]] && system overlay enable com.android.internal.systemui.navbar.gestural
adb shell settings put system font_scale 1.0
adb shell wm size reset
adb shell wm density reset
use_renderer skiagl

adb logcat -d >"$OUT/logcat.txt" || true
exit "$failed"
