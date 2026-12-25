#!/usr/bin/env python3
# @ai-generated
"""Counts what the app draws and how much of a processor it uses, screen by screen, silent and playing.

An emulator draws without a graphics chip, so its frames take long: compare one run with another, not with
a phone.

Nobody touches the phone while a screen is measured, so a quiet screen draws next to nothing. The second
part flings through the long lists and turns pages, with and without audio.

Prerequisites: as for walk-android.py, with the release-like build.

Usage:
  ./scripts/walk-android-frames.py <output-dir> [flow ...]

Output: the numbers in the log and in frames.md, and a screenshot of every measured screen.
"""

import importlib.util
import re
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("lists", Path(__file__).with_name("walk-android-browse2.py"))
lists = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lists)
listening, browse, walk = lists.listening, lists.browse, lists.walk

find, open_link, open_tab, save, shell, shows, tap = (
    getattr(walk, name) for name in ("find", "open_link", "open_tab", "save", "shell", "shows", "tap")
)
PACKAGE = walk.PACKAGE
SECONDS = 10
PAGE_3 = re.compile(r"^Page 3\b")
rows = []


def processor_ms():
    """The processor time the app has used so far, in milliseconds."""
    stat = shell(f"cat /proc/$(pidof {PACKAGE})/stat").rsplit(")", 1)[-1].split()
    # Fields 14 and 15 of the whole line, in hundredths of a second.
    return (int(stat[11]) + int(stat[12])) * 10


def drawn():
    """Frames, late frames, and the middle and the 95th percentile of a frame's time."""
    report = shell(f"dumpsys gfxinfo {PACKAGE}")

    def number(pattern):
        found = re.search(pattern, report)
        return int(found.group(1)) if found else 0

    return (
        number(r"Total frames rendered: (\d+)"), number(r"Janky frames: (\d+)"),
        number(r"50th percentile: (\d+)ms"), number(r"95th percentile: (\d+)ms"),
    )


def measure(name, act=None):
    """Counts while nothing is touched, or while `act` runs."""
    time.sleep(3)
    shell(f"dumpsys gfxinfo {PACKAGE} reset")
    before, start = processor_ms(), time.monotonic()
    if act:
        act()
    else:
        time.sleep(SECONDS)
    seconds, used = time.monotonic() - start, processor_ms() - before
    frames, late, middle, slow = drawn()
    row = (name, f"{frames / seconds:.1f}", str(late), str(middle), str(slow), f"{used / seconds / 10:.1f}")
    rows.append(row)
    print("        " + " | ".join(row), flush=True)
    (walk.out / "frames.md").write_text(
        "| Screen | Frames a second | Late frames | Middle ms | 95th ms | Processor % |\n|---|---|---|---|---|---|\n"
        + "".join(f"| {' | '.join(r)} |\n" for r in rows)
    )
    save(re.sub(r"[^a-z]+", "-", name.lower()))


def fling(times=10):
    width, height = browse.screen_size()
    for number in range(times):
        start, end = (0.75, 0.25) if number < times / 2 else (0.25, 0.75)
        shell(f"input swipe {width // 2} {int(height * start)} {width // 2} {int(height * end)} 120")
        time.sleep(0.6)


def turn_pages(times=20):
    width, height = browse.screen_size()
    for _ in range(times):
        shell(f"input swipe {int(width * 0.2)} {height // 2} {int(width * 0.85)} {height // 2} 120")
        time.sleep(0.5)


def to_tab(name):
    return lambda: open_tab(name)


def to_reciter():
    """The page of a reciter who does not play, so that no bars move in its rows."""
    open_link(f"bayaan://reciter/{lists.OTHER_SLUG}")
    find("Play all")


def to_page():
    open_link("bayaan://mushaf?page=3")
    find(PAGE_3, seconds=40)


def choose_view(name):
    to_page()
    tap("Mushaf settings")
    tap(name)
    walk.back()
    time.sleep(2)


def to_verses():
    choose_view("List")


def to_adhkar():
    open_link("bayaan://adhkar/morning-adhkar")
    find(re.compile("^Morning"))


def start_audio():
    lists.reciter_page(order="Asc")
    walk.tap(re.compile("^Surah Al-Baqarah,"))
    lists.wait_for_track("Al-Baqarah")


SCREENS = (
    ("Home", to_tab("Home")), ("Surahs", to_tab("Surahs")), ("Search", to_tab("Search")),
    ("Collection", to_tab("Collection")), ("Settings", to_tab("Settings")), ("Reciter", to_reciter),
    ("Adhkar", to_adhkar), ("Page", to_page), ("Verse list", to_verses),
)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def untouched(kind):
    for name, go in SCREENS:
        go()
        if kind == "playing":
            expect_playing()
        measure(f"{name}, {kind}")
    choose_view("Mushaf")


def expect_playing():
    walk.expect(walk.media()[0] == walk.PLAYING, "the recitation stopped")


def silent():
    """Every screen without audio."""
    listening.headset("pause")
    untouched("silent")


def playing():
    """Every screen while a long surah plays, and the full player."""
    start_audio()
    untouched("playing")
    open_link("bayaan://player")
    find("Close player")
    measure("Full player, playing")
    # The page under the player rests.
    tap("Close player")
    open_tab("Home")
    open_link("bayaan://player")
    find("Close player")
    measure("Full player over Home, playing")
    tap("Close player")


def moving(kind):
    open_tab("Surahs")
    measure(f"Fling Surahs, {kind}", fling)
    to_reciter()
    measure(f"Fling a reciter, {kind}", fling)
    to_verses()
    measure(f"Fling the verse list, {kind}", fling)
    choose_view("Mushaf")
    to_page()
    measure(f"Turn 20 pages, {kind}", turn_pages)


def moving_silent():
    """Lists and pages move without audio."""
    listening.headset("pause")
    moving("silent")


def moving_playing():
    """Lists and pages move while a surah plays."""
    start_audio()
    moving("playing")


FLOWS = [silent, playing, moving_silent, moving_playing]


if __name__ == "__main__":
    sys.exit(listening.start([lists.guarded(flow) for flow in FLOWS], "frames", __doc__))
