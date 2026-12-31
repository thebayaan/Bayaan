#!/usr/bin/env bash
# @ai-generated
# Walks through the app in a simulator: runs one class of UI tests of BayaanUITests, which taps through
# the app and checks what the screen shows, then saves its screenshots and prints a line for each flow.
# The app is removed first, so that the walk starts as a new install does.
#
# Prerequisites (macOS with Xcode): the Xcode project, and a Debug `build-for-testing` for the
# simulator in <path/to/native/ios>/DerivedData. The flows need a network connection for audio.
#
# Usage:
#   ./scripts/walk-ios.sh <path/to/native/ios> <output-dir> [device-names] [test-class]
#
# device-names: how the name of the simulator starts, "iPhone" by default. Of several, separated by
# commas, the first that exists is taken.
# test-class: AppWalkUITests (iPhone, the default) or AppWalkPadUITests (iPad), or single flows such as
# AppWalkUITests/testB_Bookmark; several are separated by commas.
# IOS_VERSION (environment): only simulators whose iOS version starts so, such as 18 or 18.5.
# STORE_BUILD (environment): "1" walks through the Release build of the same DerivedData.
# WALK_SEED (environment): repeats the random presses of AppWalkMonkeyUITests.
#
# Output: the screenshots and the log of xcodebuild in <output-dir>, a line for each flow, and a GitHub
# error annotation for each flow that failed. Exits with 1 when a flow failed or none ran.

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <path/to/native/ios> <output-dir> [device-names] [test-class]" >&2
  exit 1
fi

IOS="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
DEVICE="${3:-iPhone}"
CLASS="${4:-AppWalkUITests}"
FLOW_SECONDS="${FLOW_SECONDS:-360}"
# A flow that has to wait, such as for the sleep timer, may ask for more with executionTimeAllowance.
FLOW_LIMIT="${FLOW_LIMIT:-900}"
REPORTS="$HOME/Library/Logs/DiagnosticReports"

PRODUCTS="$IOS/DerivedData/Build/Products/Debug-iphonesimulator"
APP="$PRODUCTS/Bayaan.app"
RUNNER="$PRODUCTS/BayaanUITests-Runner.app"
if [[ -n "${STORE_BUILD:-}" ]]; then
  # xcodebuild takes the app from the Debug products, next to the tests.
  rm -rf "$APP"
  ditto "$IOS/DerivedData/Build/Products/Release-iphonesimulator/Bayaan.app" "$APP"
  export TEST_RUNNER_BAYAAN_WALK_STORE_BUILD=1
fi
for product in "$APP" "$RUNNER"; do
  if [[ ! -d "$product" ]]; then
    echo "::error::$product is missing; run build-for-testing first"
    exit 1
  fi
done
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")"
RUNNER_ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$RUNNER/Info.plist")"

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

work="$(mktemp -d)"
touch "$work/started"
cleanup() {
  [[ -z "${helper:-}" ]] || kill "$helper" 2>/dev/null || true
  [[ -z "${services:-}" ]] || kill "$services" 2>/dev/null || true
  [[ -z "${listener:-}" ]] || kill "$listener" 2>/dev/null || true
  [[ -z "${picker:-}" ]] || kill "$picker" 2>/dev/null || true
  [[ ! -e "$work/offline" ]] || network on
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
  # A sample that the watcher started can still be writing into the folder. What is left over fails no walk.
  rm -rf "$work" 2>/dev/null || { sleep 5; rm -rf "$work" 2>/dev/null || true; }
}
trap cleanup EXIT
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl uninstall "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl uninstall "$UDID" "$RUNNER_ID" >/dev/null 2>&1 || true
# smoke-ios.sh leaves the simulator dark. A new one has never been dark, and on such a one the queue stayed light
# when a walk switched it, twice, while it followed after smoke-ios.sh had run. That this is why is not proven.
xcrun simctl ui "$UDID" appearance dark >/dev/null 2>&1 || true
sleep 2
xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1 || true
# A new simulator explains swipe typing on top of its first keyboard.
xcrun simctl spawn "$UDID" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true \
  >/dev/null 2>&1 || true
# The products are built without signing. An ad-hoc signature is all a simulator asks of the runner,
# which Xcode assembles from its own signed template and then changes.
for bundle in "$RUNNER/PlugIns/BayaanUITests.xctest" "$RUNNER"; do
  codesign --force --sign - --preserve-metadata=entitlements "$bundle" >/dev/null 2>&1 ||
    echo "warning: could not sign $bundle"
done

# Without a signature the app has no folder that it shares with its widgets and the share extension.
if [[ "$CLASS" == *Lab* ]]; then
  find "$APP" \( -name '*.dylib' -o -name '*.framework' \) -prune -exec codesign --force --sign - {} \; >/dev/null 2>&1 || true
  for bundle in "$APP"/PlugIns/*.appex "$APP"; do
    codesign --force --sign - --entitlements "$IOS/BayaanWidgets/BayaanWidgets.entitlements" "$bundle" ||
      echo "warning: could not sign $(basename "$bundle")"
  done
  codesign -d --entitlements - "$APP" 2>/dev/null | grep -a application-groups || echo "warning: the app has no shared folder"
fi

# Two recordings of different length in the Files app, for the flows that import one.
storage=""
files="$(grep -l 'group.com.apple.FileProvider.LocalStorage' \
  "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Containers/Shared/AppGroup"/*/.com.apple.mobile_container_manager.metadata.plist \
  2>/dev/null | head -1 || true)"
if [[ -n "$files" ]]; then
  storage="$(dirname "$files")/File Provider Storage"
  mkdir -p "$storage"
  # Copies that a flow of an earlier walk asked for.
  rm -f "$storage"/walk-*-[0-9].m4a
  python3 -I - "$work" <<'PY'
import math, struct, sys, wave

for name, seconds, tone in (("walk-short", 180, 330), ("walk-long", 240, 440)):
    with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as file:
        file.setparams((1, 2, 22050, 0, "NONE", ""))
        file.writeframes(b"".join(
            struct.pack("<h", int(6000 * math.sin(2 * math.pi * tone * i / 22050))) for i in range(22050 * seconds)
        ))
PY
  for name in walk-short walk-long; do
    afconvert -f m4af -d aac "$work/$name.wav" "$storage/$name.m4a" || echo "warning: could not make $name.m4a"
  done
else
  echo "warning: no storage of the Files app; the flows that import a recording will fail"
fi

# The simulator has the network of the Mac, and so has GitHub's runner beside it: a job that GitHub does not
# hear from is lost, which happened with the whole network off, and with all but GitHub's addresses blocked.
# So "off" blocks the servers of the recitations and nothing else. What still plays comes from a file.
audio_hosts() {
  printf 'server%s.mp3quran.net\n' 6 7 8 9 10 11 12 13 14 16
  printf '%s\n' download.quranicaudio.com audio.qurancdn.com cdn.thebayaan.com clients3.google.com
}

audio_addresses() {
  audio_hosts | xargs dig +short +time=2 +tries=1 2>/dev/null | grep -E '^[0-9.]+$' | sort -u || true
}

network() {
  if [[ "$1" == off ]]; then
    audio_addresses >"$work/audio"
    [[ -s "$work/audio" ]] || { echo "no address of the recitations, so they stay reachable" >&2; return 1; }
    touch "$work/offline"
    cat >"$work/pf.conf" <<PF
table <audio> persist file "$work/audio"
block return out quick inet proto { tcp udp } from any to <audio>
PF
    sudo -n pfctl -q -E -f "$work/pf.conf" 2>&1 | grep -v ALTQ >&2 || true
    if curl -s -m 5 -o /dev/null https://server8.mp3quran.net; then
      echo "the recitations are still reachable" >&2
      network on
      return 1
    fi
  else
    sudo -n pfctl -q -f /etc/pf.conf >/dev/null 2>&1 || true
    sudo -n pfctl -q -d >/dev/null 2>&1 || true
    rm -f "$work/offline"
  fi
}

# A name can lead to new addresses.
follow_audio_hosts() {
  audio_addresses | xargs sudo -n pfctl -q -t audio -T add >/dev/null 2>&1 || true
}

app_pid() { ps -Ao pid=,comm= | awk '/\/Bayaan.app\/Bayaan$/ {print $1; exit}'; }

# Runs `heap` or `leaks` on the app, as root, as the user, and then with the simulator's own copy, until one
# of them answers. A report has "<n> leaks for" or a table of "COUNT BYTES".
inspect() {
  local tool="$1" pid="$2" out="$3" way
  for way in "sudo -n" "" "xcrun simctl spawn $UDID"; do
    # Unquoted: the words before the tool. `leaks` ends with 1 when it finds something.
    $way "$tool" "$pid" >"$out" 2>&1 || true
    if grep -qE '[0-9] leaks? for |COUNT +BYTES' "$out"; then return 0; fi
    echo "$tool gave no report${way:+ with $way}: $(tail -1 "$out" | cut -c1-160)" >&2
  done
}

# Measures the app for AppWalkMemoryUITests and prints one fact a line: "process <id>", "footprint <MB>", "threads <n>",
# "files <n>", and "object <n> <class>" for the live objects of the app's own classes.
measure() {
  local name="$1" lists_objects="$2" pid
  pid="$(app_pid)"
  [[ -n "$pid" ]] || return 0
  sudo -n footprint "$pid" >"$OUT/memory-$name-footprint.txt" 2>&1 || true
  : >"$OUT/memory-$name-heap.txt"
  if [[ "$lists_objects" == yes ]]; then inspect heap "$pid" "$OUT/memory-$name-heap.txt"; fi
  echo "process $pid"
  python3 -I - "$OUT/memory-$name-footprint.txt" "$OUT/memory-$name-heap.txt" <<'PY' || true
import re, sys
from pathlib import Path

footprint, heap = (Path(name).read_text(encoding="utf-8", errors="replace") for name in sys.argv[1:])
found = re.search(r"Footprint: ([\d.]+) (KB|MB|GB)", footprint)
if found:
    print("footprint", round(float(found[1]) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[found[2]]))
# "    12    1152    96.0   BayaanUI.SomeModel   Swift   Bayaan"
for count, name in re.findall(r"^\s*(\d+)\s+\d+\s+[\d.]+\s+(Bayaan\w*\.\S+)", heap, re.M):
    print("object", count, name)
PY
  echo "threads $(($(ps -M -p "$pid" | wc -l) - 1))"
  echo "files $(sudo -n lsof -n -P -p "$pid" 2>/dev/null | awk '$4 ~ /^[0-9]/' | wc -l | tr -d ' ')"
}

# How much of one processor core the app uses while nobody asks it anything, for AppWalkProcessorUITests.
# "15-home" is 15 seconds of the screen "home". Prints "percent <n>", or nothing when the app ended meanwhile,
# and "links <n>", the display links that wait for a glass surface to come into view.
# Where the app is far too busy, its threads are recorded once: naming the functions took seven minutes.
processor() {
  local seconds="${1%%-*}" name="${1#*-}" pid answer
  pid="$(app_pid)"
  [[ -n "$pid" ]] || return 0
  answer="$(python3 -I - "$pid" "$seconds" <<'PY'
import subprocess, sys, time


def used():
    """Seconds of processor time so far, from "1:02.34" or "1:02:03.45"."""
    text = subprocess.run(["ps", "-o", "time=", "-p", sys.argv[1]], capture_output=True, text=True).stdout.strip()
    if not text:
        sys.exit()
    total = 0.0
    for part in text.replace(",", ".").replace("-", ":").split(":"):
        total = total * 60 + float(part)
    return total


before, start = used(), time.monotonic()
time.sleep(float(sys.argv[2]))
after, end = used(), time.monotonic()
print(f"percent {100 * (after - before) / (end - start):.1f}")
PY
  )" || true
  echo "$answer"
  echo "links $(sed -nE 's/.*Bayaan\['"$pid"'[]:].*Display links running: ([0-9]+).*/\1/p' "$OUT/mini-player.log" 2>/dev/null | tail -1 | grep . || echo 0)"
  if [[ "$answer" =~ ^percent\ ([0-9]+) && "${BASH_REMATCH[1]}" -ge 40 ]] &&
    [[ "$(find "$OUT" -name 'processor-*.txt' | wc -l)" -lt 1 ]]; then
    sudo -n spindump "$pid" 3 10 -file "$work/processor.txt" >/dev/null 2>&1 || true
    sudo -n cat "$work/processor.txt" 2>/dev/null |
      awk '/^Process: /{keep = /^Process: +Bayaan /} NR < 40 || keep' >"$OUT/processor-$name.txt" || true
    sudo -n rm -f "$work/processor.txt"
  fi
}

# Where the traces of files that were shared into the app are: the note that the share extension leaves
# (bayaanShareKey), the shared files and the app's own copies. Only paths below the simulator's containers.
share_state() {
  local data="$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Containers" db
  [[ -d "$data" ]] || { echo "no containers"; return 0; }
  cd "$data" || return 0
  echo "groups:"
  grep -la 'group.com.bayaan' Shared/AppGroup/*/.com.apple.mobile_container_manager.metadata.plist 2>/dev/null | cut -d/ -f3 | tr '\n' ' '
  echo "| note in:"
  grep -rla bayaanShareKey --include='*.plist' --include='*.db*' . 2>/dev/null | head -8 || true
  echo "| ShareInbox:"
  find . -path '*ShareInbox*' 2>/dev/null | head -8
  echo "| own copies:"
  find . -path '*user-recitations*' 2>/dev/null | head -8
  echo "| handoffs:"
  find Data -name '*.db' -path '*Application*' 2>/dev/null | while read -r db; do
    sqlite3 -readonly "$db" "select '$(basename "$db")', id, processed_at_ms, files_json from share_extension_handoffs" 2>/dev/null | cut -c1-600
  done
  echo "| log:"
  xcrun simctl spawn "$UDID" log show --last 4m --style compact \
    --predicate 'eventMessage CONTAINS "BayaanShareExtension" OR (eventMessage CONTAINS "group.com.bayaan" AND messageType >= 16)' 2>/dev/null |
    tail -8 | cut -c1-260
}

# Does what a flow asks for by an empty file, and answers with one. The network comes back by itself.
help_flows() {
  local ask="$OUT/live/ask" request name
  while sleep 1; do
    for request in "$ask"/measure-* "$ask"/footprint-* "$ask"/leaks-* "$ask"/processor-*; do
      [[ -e "$request" && "$request" != *-done && "$request" != *-part ]] || continue
      rm -f "$request"
      name="$(basename "$request")"
      touch "$work/measuring"
      if [[ "$name" == measure-* ]]; then
        measure "${name#measure-}" yes >"$request-part" || true
      elif [[ "$name" == footprint-* ]]; then
        measure "${name#footprint-}" no >"$request-part" || true
      elif [[ "$name" == processor-* ]]; then
        processor "${name#processor-}" >"$request-part" || true
      else
        inspect leaks "$(app_pid)" "$OUT/memory-$name.txt"
        cp "$OUT/memory-$name.txt" "$request-part"
      fi
      rm -f "$work/measuring"
      mv "$request-part" "$request-done"
    done
    if [[ -e "$ask/widget-snapshot" ]]; then
      rm -f "$ask/widget-snapshot"
      # What the app last wrote for its widgets.
      find "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Containers/Shared/AppGroup" \
        -name snapshot.json -exec cat {} + >"$ask/widget-snapshot-part" 2>/dev/null || true
      mv "$ask/widget-snapshot-part" "$ask/widget-snapshot-done"
    fi
    for request in "$ask"/film-*; do
      [[ -e "$request" && "$request" != *-done ]] || continue
      rm -f "$request"
      (
        xcrun simctl io "$UDID" recordVideo --codec h264 --force "$OUT/$(basename "$request").mp4" >/dev/null 2>&1 &
        film=$!
        sleep 20
        # It writes the end of the film only when it is interrupted.
        kill -INT "$film"
        wait "$film"
      ) >/dev/null 2>&1 &
      sleep 2
      touch "$request-done"
    done
    # The Files app indexes On My iPhone after the first look into it since the simulator started. Its picker was
    # seen to list a file and then not find it only before that. Answered once the storage provider says it is done.
    if [[ -e "$ask/files-indexed" ]] &&
      grep -q 'LocalStorageFileProvider\[.*index one batch: done' "$OUT/picker.log" 2>/dev/null; then
      rm -f "$ask/files-indexed"
      touch "$ask/files-indexed-done"
    fi
    # "recording-walk-short-2" asks for walk-short once more under that name, after the Files app would not hand
    # over the one it listed. It is made elsewhere and moved in, so that it arrives whole.
    for request in "$ask"/recording-*; do
      [[ -e "$request" && "$request" != *-done ]] || continue
      rm -f "$request"
      name="${request##*/recording-}"
      if afconvert -f m4af -d aac "$work/${name%-*}.wav" "$work/$name.m4a" && mv "$work/$name.m4a" "$storage/$name.m4a"; then
        touch "$request-done"
      fi
    done
    if [[ -e "$ask/share-state" ]]; then
      rm -f "$ask/share-state"
      (share_state) 2>&1 | tr '\n' ' ' | cut -c1-3000 >"$ask/share-state-part" || true
      mv "$ask/share-state-part" "$ask/share-state-done"
    fi
    if [[ -e "$ask/network-off" ]]; then
      rm -f "$ask/network-off"
      if network off; then touch "$ask/network-off-done"; fi
    elif [[ -e "$ask/network-on" ]]; then
      rm -f "$ask/network-on"
      network on
      touch "$ask/network-on-done"
    elif [[ -n "$(find "$work/offline" -mmin +4 2>/dev/null)" ]]; then
      network on
    elif [[ -e "$work/offline" ]] && ((SECONDS % 15 == 0)); then
      follow_audio_hosts
    fi
  done
}

# xcodebuild hands a TEST_RUNNER_ variable to the tests without that prefix.
export TEST_RUNNER_BAYAAN_WALK_CLEAN_INSTALL=1
export TEST_RUNNER_BAYAAN_WALK_SCREENS="$OUT/live"
export TEST_RUNNER_BAYAAN_WALK_SEED="${WALK_SEED:-${GITHUB_RUN_NUMBER:-1}}"

# The services that a build with keys talks to.
if [[ "$CLASS" == *Keys* ]]; then
  "$IOS/../scripts/keys_server.py" --port 8099 --out "$OUT" &
  services=$!
  curl -sf --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null http://localhost:8099/_control
  export TEST_RUNNER_BAYAAN_WALK_SERVER=http://localhost:8099
fi

# A walk only sees that the app does not answer. This keeps what it was doing then: when the app is busy
# for half a minute, or nothing has been logged for a while, a few seconds of its threads are recorded.
watch_for_hangs() {
  local busy=0 taken=0 line pid cpu quiet load
  while sleep 10; do
    [[ "$taken" -lt 10 ]] || return 0
    line="$(ps -Ao pid=,pcpu=,comm= | grep '/Bayaan.app/Bayaan$' | head -1 || true)"
    [[ -n "$line" ]] || { busy=0; continue; }
    read -r pid cpu _ <<<"$line"
    if [[ "${cpu%%[.,]*}" -ge 85 ]]; then busy=$((busy + 1)); else busy=0; fi
    quiet=0
    if [[ -f "$OUT/xcodebuild.log" ]]; then quiet=$(($(date +%s) - $(stat -f %m "$OUT/xcodebuild.log"))); fi
    # Measuring stops the app for a while.
    [[ ! -e "$work/measuring" ]] || continue
    # A flow that waits for the Files app logs nothing for minutes.
    [[ -z "$(find "$OUT/live/ask/files-indexed" -mmin -5 2>/dev/null)" ]] || continue
    if [[ "$busy" -ge 3 || "$quiet" -ge 15 ]]; then
      taken=$((taken + 1))
      load="$(sysctl -n vm.loadavg | awk '{print $2}')"
      # `sample` writes a call graph without a single call here, also as root. XCTest takes spindump too.
      # In the background: naming the functions took minutes and slowed the walk itself down.
      sudo -n taskpolicy -b spindump "$pid" 3 10 -file "$work/busy.txt" >/dev/null 2>&1 || true
      # SpringBoard and backboardd tell a stalled simulator from a stalled app.
      sudo -n cat "$work/busy.txt" 2>/dev/null |
        awk '/^Process: /{keep = /^Process: +(Bayaan|SpringBoard|backboardd) /} NR < 40 || keep' >"$OUT/busy-$taken.txt" || true
      sudo -n rm -f "$work/busy.txt"
      # A load far above the number of processors means a starved Mac, not a slow app.
      echo "sampled the app: ${cpu}% busy, ${quiet} s without a line in the log ($(date +%H:%M:%S), busy-$taken.txt, load $load)"
      busy=0
      sleep 20
    fi
  done
}

only=()
while read -r part; do only+=("-only-testing:BayaanUITests/$part"); done < <(tr ',' '\n' <<<"$CLASS")

cd "$IOS"
set +e
watch_for_hangs &
watcher=$!
help_flows &
helper=$!
# What the mini player says about each tap on it, and how many display links the glass surfaces run. Written
# while the walk runs, so that a walk that is cut short has it too.
xcrun simctl spawn "$UDID" log stream --level info --style compact \
  --predicate 'subsystem == "com.bayaan.app" AND category IN {"MiniPlayer", "DisplayLinks"}' >"$OUT/mini-player.log" 2>/dev/null &
listener=$!
# What Apple's file picker handed to the app, why it handed over nothing, and when its storage had indexed.
xcrun simctl spawn "$UDID" log stream --level info --style compact --predicate \
  'eventMessage CONTAINS "did Pick URLs" OR eventMessage CONTAINS "Cannot get URL for item ID" OR eventMessage CONTAINS "forcing full rescan" OR eventMessage CONTAINS "resolve did=" OR (process == "LocalStorageFileProvider" AND eventMessage CONTAINS "index one batch")' \
  >"$OUT/picker.log" 2>/dev/null &
picker=$!
xcodebuild test-without-building \
  -project Bayaan.xcodeproj \
  -scheme Bayaan \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=$UDID" \
  -derivedDataPath DerivedData \
  "${only[@]}" \
  -resultBundlePath "$work/walk.xcresult" \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES \
  -default-test-execution-time-allowance "$FLOW_SECONDS" \
  -maximum-test-execution-time-allowance "$FLOW_LIMIT" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  2>&1 | tee "$OUT/xcodebuild.log" | grep --line-buffered -E "^Test (Case|Suite) |: error: |TEST EXECUTE|^by hand: |^memory: |^TAP LOST: |^PICKER: "
status=${PIPESTATUS[0]}
kill "$watcher" "$helper" "$listener" "$picker" 2>/dev/null
wait "$watcher" "$helper" "$listener" "$picker" 2>/dev/null
set -e

if [[ -d "$work/walk.xcresult" ]]; then
  xcrun xcresulttool export attachments --path "$work/walk.xcresult" --output-path "$work/attachments" \
    >/dev/null || echo "warning: the screenshots could not be exported"
  xcrun xcresulttool get test-results tests --path "$work/walk.xcresult" >"$work/tests.json" ||
    echo "warning: the results could not be read"
fi

# How often the mini player missed a tap, and how often its rescue came too early or saw nothing to do.
sed -nE 's/.*(The mini player.*|A touch over the mini player.*)/mini player: \1/p' "$OUT/mini-player.log" 2>/dev/null |
  sort | uniq -c || true

# What a flow had to do over, such as a file chosen again or a tap made again, is said on the run page, also
# when the flow passed.
grep -hE '^(PICKER|TAP LOST): ' "$OUT/xcodebuild.log" 2>/dev/null | sed 's/^/::warning::/' || true
grep -m1 'LocalStorageFileProvider\[.*index one batch: done' "$OUT/picker.log" 2>/dev/null | cut -c1-120 || true
grep -v '^Filtering' "$OUT/picker.log" 2>/dev/null |
  grep -E 'did Pick URLs|Cannot get URL|full rescan|resolve did=' | cut -c1-240 | tail -12 || true

failed=0
python3 -I - "$work/tests.json" "$OUT/xcodebuild.log" <<'PY' || failed=1
import json, re, sys
from pathlib import Path

flows = []  # (name, result, messages)


def messages(node):
    for child in node.get("children", []):
        if child.get("nodeType") == "Failure Message":
            yield child.get("name", "")
        yield from messages(child)


def walk(node):
    if node.get("nodeType") == "Test Case":
        flows.append((node.get("name", "?").removesuffix("()"), node.get("result", "?"), list(messages(node))))
        return
    for child in node.get("children", []):
        walk(child)


try:
    for root in json.loads(Path(sys.argv[1]).read_text(encoding="utf-8")).get("testNodes", []):
        walk(root)
except (OSError, ValueError):
    pass

# Without a result bundle, the log still names the tests.
if not flows:
    log = Path(sys.argv[2]).read_text(encoding="utf-8", errors="replace")
    for name, result in re.findall(r"Test Case '-\[\S+ (\w+)\]' (passed|failed|skipped)", log):
        found = re.findall(rf"error: -\[\S+ {name}\] : (.*)", log)
        flows.append((name, result.capitalize(), found))


# GitHub's escapes for the text of a workflow command, and the two more for a property of it.
def data(text):
    return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def prop(text):
    return data(text).replace(":", "%3A").replace(",", "%2C")


failed = 0
for name, result, found in flows:
    if result in ("Passed", "Expected Failure"):
        print(f"passed   {name}")
    elif result == "Skipped":
        print(f"skipped  {name}")
    else:
        failed += 1
        # The first failure, on one line: it stops the flow, and what follows it comes from stopping.
        message = " ".join((found[0] if found else result).split())
        print(f"failed   {name}: {message}")
        print(f"::error title={prop('Walk: ' + name)}::{data(message)}")
if not flows:
    print("::error::No flow ran")
sys.exit(1 if failed or not flows else 0)
PY

# Gives the exported files their names. The copies written during the walk are then not needed.
python3 -I - "$work/attachments" "$OUT" <<'PY'
import json, re, shutil, sys
from pathlib import Path

source, out = Path(sys.argv[1]), Path(sys.argv[2])
manifest = source / "manifest.json"
pictures = 0
if manifest.is_file():
    for test in json.loads(manifest.read_text(encoding="utf-8")):
        for item in test.get("attachments", []):
            exported = source / item.get("exportedFileName", "")
            if not exported.is_file():
                continue
            # The name ends in "_<number>_<UUID>".
            name = item.get("suggestedHumanReadableName") or exported.name
            name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(?=\.|$)", "", name)
            # GitHub refuses a whole upload for one of these in a file name.
            name = re.sub(r'["/\\:<>|*?\r\n]', "-", name)
            stem, suffix = Path(name).stem, Path(name).suffix or exported.suffix
            target, copy = out / f"{stem}{suffix}", 1
            while target.exists():
                copy += 1
                target = out / f"{stem}-{copy}{suffix}"
            shutil.copyfile(exported, target)
            pictures += suffix.lower() in (".png", ".jpg", ".jpeg")
if pictures:
    shutil.rmtree(out / "live", ignore_errors=True)
PY

# What was on the screen when a flow failed, so that the log alone can explain it.
for tree in "$OUT"/*-failure-elements*.txt; do
  [[ -s "$tree" ]] || continue
  echo "Elements at the failure, $(basename "$tree" .txt):"
  grep -E "identifier: '|label: '|value: " "$tree" | sed -E 's/, 0x[0-9a-f]+//' | cut -c1-260 | head -150 || true
  echo
done

# What the accessibility audit listed, also as notes on the run page. It never fails the walk.
for list in "$OUT"/*-accessibility.txt; do
  [[ -s "$list" ]] || continue
  echo "Accessibility audit, $(basename "$list"):"
  cat "$list"
  echo
  python3 -I - "$list" <<'PY'
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding="utf-8")[:60000]
print("::notice title=Accessibility audit::" + text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A"))
PY
done

# A run that stopped outside a flow, such as a runner that did not start.
if [[ "$status" -ne 0 && "$failed" -eq 0 ]]; then
  echo "::error::xcodebuild ended with $status"
  failed=1
fi

if [[ "$failed" -ne 0 ]]; then
  [[ "$status" -eq 0 ]] || tail -40 "$OUT/xcodebuild.log"
  find "$REPORTS" -name 'Bayaan*' -newer "$work/started" -exec cp {} "$OUT/" \; 2>/dev/null || true
  exit 1
fi
