#!/usr/bin/env bash
# Starts a simulator build of the app, opens its main screens one after another and saves a
# screenshot of each. Fails when the app does not start or stops running on a screen.
#
# Prerequisites (macOS with Xcode): a Debug build for the simulator. The `-Bayaan…` launch
# arguments it uses exist only in Debug builds.
#
# Usage:
#   ./scripts/smoke-ios.sh <path/to/Bayaan.app> <output-dir> [device-names]
#
# device-names: how the name of the simulator starts, "iPhone" by default. Of several, separated by
# commas, the first that exists is taken.
# IOS_VERSION (environment): only simulators whose iOS version starts so, such as 18 or 18.5.
#
# Output: one PNG for each screen, plus the crash reports of a run that failed.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <path/to/Bayaan.app> <output-dir> [device-names]" >&2
  exit 1
fi

APP="$1"
OUT="$2"
DEVICE="${3:-iPhone}"
SETTLE_SECONDS="${SETTLE_SECONDS:-7}"
REPORTS="$HOME/Library/Logs/DiagnosticReports"

mkdir -p "$OUT"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")"

# The first available device with that name, on the newest iOS that has one.
UDID="$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
runtimes = json.load(sys.stdin)["devices"]
version = lambda name: [int(part) for part in re.findall(r"\d+", name.split("SimRuntime.")[-1])]
wanted = [int(part) for part in sys.argv[2].split(".") if part]
usable = (r for r in runtimes if "iOS" in r and version(r)[:len(wanted)] == wanted)
newest_first = sorted(usable, key=version, reverse=True)
for name in sys.argv[1].split(","):
    for runtime in newest_first:
        for device in runtimes[runtime]:
            if device["name"].startswith(name):
                print(device["udid"])
                print(device["name"], runtime.split(".")[-1], file=sys.stderr)
                sys.exit()
sys.exit("no simulator named " + sys.argv[1])
' "$DEVICE" "${IOS_VERSION:-}")"

WORK="$(mktemp -d)"
started_at="$WORK/started"
touch "$started_at"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT
xcrun simctl install "$UDID" "$APP"

failed=0

# is_black: whether the screen shows next to nothing. The app's darkest theme is brighter than this.
is_black() {
  xcrun simctl io "$UDID" screenshot --type=bmp "$WORK/now.bmp" >/dev/null 2>&1 || return 1
  python3 - "$WORK/now.bmp" <<'EOF'
import struct, sys
data = open(sys.argv[1], "rb").read()
pixels = data[struct.unpack_from("<I", data, 10)[0]:]
size = struct.unpack_from("<H", data, 28)[0] // 8
colors = [pixels[i + part] for i in range(0, len(pixels) - size, size * 397) for part in range(3)]
sys.exit(0 if sum(colors) / len(colors) < 4 else 1)
EOF
}

# open_screen <name> [launch argument...]
open_screen() {
  local name="$1" pid
  shift
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  if ! pid="$(xcrun simctl launch "$UDID" "$BUNDLE_ID" "$@" | awk '{print $NF}')" || [[ -z "$pid" ]]; then
    echo "::error::The app did not start for '$name'"
    failed=1
    return
  fi
  sleep "$SETTLE_SECONDS"
  if is_black; then
    echo "black   $name after $SETTLE_SECONDS s, waiting"
    xcrun simctl io "$UDID" screenshot "$OUT/$name-black.png" >/dev/null 2>&1 || true
    sleep 12
    if is_black; then
      echo "::error::The screen stayed black on '$name'"
      failed=1
      xcrun simctl spawn "$UDID" log show --last 40s --style compact --predicate 'process == "Bayaan" OR eventMessage CONTAINS "com.bayaan"' \
        >"$OUT/$name-black.log" 2>&1 || true
    fi
  fi
  xcrun simctl io "$UDID" screenshot "$OUT/$name.png" >/dev/null 2>&1 || true
  # A simulator app is a process of the Mac.
  if kill -0 "$pid" 2>/dev/null; then
    echo "ok      $name"
  else
    echo "::error::The app stopped running on '$name'"
    failed=1
  fi
}

SETTLE_SECONDS=15 open_screen 01-first-start
open_screen 02-home -BayaanStartTab home -BayaanLanguage en
open_screen 03-surahs -BayaanStartTab surahs
open_screen 04-search -BayaanStartTab search
open_screen 05-collection -BayaanStartTab collection
open_screen 06-settings -BayaanStartTab settings
open_screen 07-adhkar -BayaanStartTab adhkar
open_screen 08-reciters -BayaanStartTab reciters
open_screen 09-player -BayaanStartTab player
open_screen 10-mushaf-page-1 -BayaanStartMushafPage 1
open_screen 11-mushaf-page-42 -BayaanStartMushafPage 42
open_screen 12-mushaf-verse -BayaanOpenURL 'bayaan://quran/18/10'
open_screen 13-mushaf-warsh -BayaanOpenURL 'bayaan://mushaf?surah=2&ayah=255&rewayah=warsh'
open_screen 14-home-arabic -BayaanStartTab home -BayaanLanguage ar
open_screen 15-settings-arabic -BayaanStartTab settings
open_screen 16-mushaf-arabic -BayaanStartMushafPage 3
open_screen 16-reciter-arabic -BayaanOpenURL 'bayaan://reciter/mishary-alafasi'

xcrun simctl ui "$UDID" appearance dark
open_screen 17-home-dark -BayaanStartTab home -BayaanTheme system -BayaanLanguage en
open_screen 18-mushaf-dark -BayaanStartMushafPage 42 -BayaanTheme system
open_screen 19-reciter-link -BayaanOpenURL 'bayaan://reciter/mishary-alafasi/18'
open_screen 20-settings-dark -BayaanStartTab settings
# The link above left a surah in the player.
open_screen 21-player-dark -BayaanStartTab player

# Text two steps larger than usual.
xcrun simctl ui "$UDID" appearance light
xcrun simctl ui "$UDID" content_size extra-extra-large || true
open_screen 22-home-large-text -BayaanStartTab home -BayaanTheme system
open_screen 22-surahs-large-text -BayaanStartTab surahs
open_screen 22-collection-large-text -BayaanStartTab collection
open_screen 22-settings-large-text -BayaanStartTab settings
open_screen 22-adhkar-large-text -BayaanStartTab adhkar
open_screen 22-reciter-large-text -BayaanOpenURL 'bayaan://reciter/mishary-alafasi'
open_screen 22-player-large-text -BayaanStartTab player
open_screen 22-mushaf-large-text -BayaanStartMushafPage 3
xcrun simctl ui "$UDID" content_size large || true

if [[ "$failed" -ne 0 ]]; then
  find "$REPORTS" -name 'Bayaan*' -newer "$started_at" -exec cp {} "$OUT/" \; 2>/dev/null || true
  exit 1
fi
