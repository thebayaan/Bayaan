#!/usr/bin/env python3
# @ai-generated
"""Interrupts the installed app while it plays, the way a phone does, and checks how it goes on.

Calls, an alarm, unplugged headphones, media keys, a lost network, a killed process and a sleep timer
that ends while the phone sleeps. What is right is what the React Native app does.

Prerequisites: as for walk-android.py, with an emulator whose image allows `adb root` (google_apis).

Usage:
  ./scripts/interrupt-android.py <output-dir> [flow ...]

Output: a line per flow, and a screenshot and the element tree of every failed one. Exits with 1 when
a flow failed.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

from_walk = ("adb", "shell", "expect", "find", "media", "open_link", "shows", "tap", "wait_for_media")
adb, shell, expect, find, media, open_link, shows, tap, wait_for_media = (getattr(walk, n) for n in from_walk)
PLAYING, PAUSED, PACKAGE = walk.PLAYING, walk.PAUSED, walk.PACKAGE

CALLER = "5551234"


def key(name):
    shell(f"input keyevent {name}")


def headset(name):
    """A key of a headset. `input` keys do not reach the app while the phone sleeps; these do."""
    shell(f"cmd media_session dispatch {name} || media dispatch {name}")


def position():
    """Where playback is now. The session tells a position with the time it was true at."""
    dump = shell("dumpsys media_session; echo uptime=$(cat /proc/uptime)")
    session = dump[dump.find(f"package={PACKAGE}"):]
    state = re.search(r"state=(?:\w+\()?(\d+)\)?, position=(\d+).*?speed=([\d.]+), updated=(\d+)", session)
    now = re.search(r"uptime=([\d.]+)", dump)
    if not state or not now:
        return 0
    at = int(state.group(2))
    if int(state.group(1)) == PLAYING:
        at += (float(now.group(1)) * 1000 - int(state.group(4))) * float(state.group(3))
    return int(at)


def stays(state, seconds, why):
    """The session keeps this state all the time."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        now = media()[0]
        expect(now == state, f"{why}: the media session went to state {now}, not {state}")
        time.sleep(1)


def goes_on_from(place, title):
    """It plays the same recitation, from the same place on."""
    wait_for_media(PLAYING, seconds=30)
    time.sleep(3)
    now, at = media(), position()
    expect(now[2] == title, f"it went on with '{now[2]}', not '{title}'")
    expect(place - 3000 <= at <= place + 20000, f"it went on at {at} ms, not at {place} ms")


def play_surah():
    open_link("bayaan://reciter/mishary-alafasi")
    tap(re.compile("^Surah Al-Baqarah,"))
    started = wait_for_media(PLAYING)
    expect("Al-Baqarah" in started[2], f"it plays '{started[2]}'")
    time.sleep(6)
    return media()[2]


def play_verses():
    open_link("bayaan://mushaf?page=2")
    find(re.compile(r"^Page 2\b"))
    tap("Play")
    if shows("Playback Settings"):
        tap("Select Reciter")
        tap(re.compile(rf"^{walk.RECITER}"))
        tap("Play")
    wait_for_media(PLAYING)
    time.sleep(6)
    return media()[2]


def play_adhkar():
    open_link("bayaan://adhkar/morning-adhkar")
    tap(re.compile("(?i)^play all"))
    wait_for_media(PLAYING)
    time.sleep(3)
    return media()[2]


def ring():
    adb("emu", "gsm", "call", CALLER)


def hang_up():
    adb("emu", "gsm", "cancel", CALLER)


def call_during(play, same_item=True):
    title = play()
    ring()
    paused = wait_for_media(PAUSED, seconds=20)
    adb("emu", "gsm", "accept", CALLER)
    stays(PAUSED, 6, "during the call")
    place = position()
    expect(abs(place - paused[1]) < 1500, f"it moved from {paused[1]} to {place} ms during the call")
    hang_up()
    if same_item:
        goes_on_from(place, title)
    else:
        wait_for_media(PLAYING, seconds=30)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def call_surah():
    """A surah pauses when the phone rings and goes on after the call."""
    call_during(play_surah)


def call_verses():
    """So do verses in the Mushaf."""
    call_during(play_verses)


def call_adhkar():
    """So do adhkar. They are short, so the next one may be on already."""
    call_during(play_adhkar, same_item=False)


def call_declined():
    """A call that nobody takes only interrupts while it rings."""
    title = play_surah()
    ring()
    wait_for_media(PAUSED, seconds=20)
    place = position()
    hang_up()
    goes_on_from(place, title)


def call_while_paused():
    """What the listener paused before a call stays paused after it."""
    play_surah()
    headset("pause")
    wait_for_media(PAUSED)
    ring()
    time.sleep(3)
    adb("emu", "gsm", "accept", CALLER)
    time.sleep(3)
    hang_up()
    stays(PAUSED, 10, "after the call")


def alarm():
    """The timer of the clock app takes the sound for a while."""
    title = play_surah()
    extra = "android.intent.extra.alarm"
    shell(f"am start -a android.intent.action.SET_TIMER --ei {extra}.LENGTH 4 --ez {extra}.SKIP_UI true")
    wait_for_media(PAUSED, seconds=30)
    place = position()
    shell("am start -a android.intent.action.DISMISS_TIMER")
    goes_on_from(place, title)


def headphones():
    """Playback pauses when the headphones come out, and stays paused."""
    play_surah()
    shell("am broadcast -a android.media.AUDIO_BECOMING_NOISY")
    wait_for_media(PAUSED, seconds=10)
    stays(PAUSED, 8, "without headphones")


def media_keys():
    """The keys of a headset work with the app in the background and the screen off."""
    title = play_surah()
    key("KEYCODE_HOME")
    key("KEYCODE_SLEEP")
    time.sleep(2)
    headset("play-pause")
    wait_for_media(PAUSED, seconds=10)
    place = position()
    headset("play-pause")
    goes_on_from(place, title)
    headset("next")
    time.sleep(6)
    following = wait_for_media(PLAYING)[2]
    expect(following != title, f"the next key left it at '{title}'")
    # The first one can lead back to the start of the surah that plays.
    headset("previous")
    time.sleep(3)
    if media()[2] == following:
        headset("previous")
    time.sleep(6)
    expect(wait_for_media(PLAYING)[2] == title, f"the previous key did not lead back to '{title}'")


def notification():
    """The buttons in the shade pause and play."""
    title = play_surah()
    headset("pause")
    place = wait_for_media(PAUSED)[1]
    key("KEYCODE_HOME")
    shell("cmd statusbar expand-notifications")
    time.sleep(2)
    # While it plays the shade moves all the time and its elements cannot be read.
    x, y = find("Play").center
    shell(f"input tap {x} {y}")
    goes_on_from(place, title)
    shell(f"input tap {x} {y}")
    wait_for_media(PAUSED, seconds=10)
    shell("cmd statusbar collapse")


def killed():
    """Android may end the process while the phone is asleep. The queue is back at its place then."""
    title = play_surah()
    headset("pause")
    wait_for_media(PAUSED)
    place = position()
    key("KEYCODE_HOME")
    time.sleep(3)
    shell(f"kill -9 $(pidof {PACKAGE})")
    time.sleep(3)
    headset("play-pause")
    time.sleep(5)
    if media()[0] == PLAYING:
        goes_on_from(place, title)
        return
    shell(f"am start -W -n {walk.ACTIVITY}")
    find(re.compile(r"^Al-Baqarah(, .*)?$"), seconds=40)
    tap("Play")
    goes_on_from(place, title)


def network_blink():
    """A few seconds without a network are not heard."""
    title = play_surah()
    time.sleep(10)
    shell("svc wifi disable; svc data disable")
    stays(PLAYING, 12, "with what was loaded already")
    shell("svc wifi enable; svc data enable")
    stays(PLAYING, 10, "back in the network")
    expect(media()[2] == title, "it plays something else")


def network_lost():
    """Without a network it stops where the loaded part ends. Play goes on there once it is back."""
    title = play_surah()
    shell("svc wifi disable; svc data disable")
    end = time.monotonic() + 240
    place = 0
    while media()[0] == PLAYING and time.monotonic() < end:
        place = position()
        time.sleep(3)
    first = media()
    print(f"        without a network: state {first[0]} at {position()} ms", flush=True)
    expect(first[0] != PLAYING, "it still says that it plays")
    time.sleep(45)
    stopped = media()
    print(f"        45 s later: state {stopped[0]} at {stopped[1]} ms, last heard at {place} ms", flush=True)
    expect(stopped[1] >= place - 3000, "the lock screen lost the place")
    walk.save("network-lost")
    shell("svc wifi enable; svc data enable")
    time.sleep(12)
    if media()[0] != PLAYING:
        headset("play")
    goes_on_from(place, title)


def sleep_timer():
    """The timer ends playback on time while the phone sleeps."""
    play_surah()
    if not shows("Sleep Timer"):
        tap(re.compile(r"^Al-Baqarah(, .*)?$"))
    tap("Sleep Timer")
    # The menu is a window of its own.
    entry = next((e for e in walk.elements("--windows") if e.says("5 min")), None)
    expect(entry, "the menu does not offer 5 minutes")
    shell("input tap {} {}".format(*entry.center))
    set_at = time.monotonic()
    key("KEYCODE_SLEEP")
    shell("dumpsys battery unplug; dumpsys deviceidle force-idle")
    stays(PLAYING, 270, "before the timer ends")
    wait_for_media(PAUSED, seconds=60)
    print(f"        it paused after {time.monotonic() - set_at:.0f} s", flush=True)
    stays(PAUSED, 10, "after the timer")


FLOWS = [
    call_surah,
    call_verses,
    call_adhkar,
    call_declined,
    call_while_paused,
    alarm,
    headphones,
    media_keys,
    notification,
    network_blink,
    network_lost,
    killed,
    sleep_timer,
]


def restore():
    """Leaves the phone as the next flow expects it, also after a failed one."""
    hang_up()
    shell("svc wifi enable; svc data enable; cmd statusbar collapse")
    shell("am start -a android.intent.action.DISMISS_TIMER; dumpsys deviceidle unforce; dumpsys battery reset")
    key("KEYCODE_WAKEUP")
    shell("wm dismiss-keyguard")
    headset("pause")
    time.sleep(2)


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    # Only root may say that the headphones came out, or end the process.
    adb("root")
    adb("wait-for-device")
    restore()
    return walk.run(FLOWS, after_each=restore, prefix="interrupt")


if __name__ == "__main__":
    sys.exit(main())
