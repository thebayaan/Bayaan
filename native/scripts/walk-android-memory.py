#!/usr/bin/env python3
# @ai-generated
"""Repeats what people do many times in the installed app, and fails when its memory keeps growing.

Every flow repeats one action, such as turning a page. After a warm-up, which fills the app's caches, it
writes down how much memory the app uses after a garbage collection, how many screens Android still keeps
for it, and how many threads and files it has open. Then it goes on and compares.

Prerequisites: those of walk-android.py, and an emulator that allows `adb root`.

Usage:
  ./scripts/walk-android-memory.py <output-dir> [flow ...]

Output: one line of numbers per flow, and a screenshot at its end. Exits with 1 when a flow failed.
"""

import json
import re
import sys
import time
from pathlib import Path

import walk_android_phone as phone

walk, reading = phone.walk, phone.load("walk-android-reading")
Failed, PACKAGE, shell, expect, find = walk.Failed, walk.PACKAGE, walk.shell, walk.expect, walk.find

# What may be added after the warm-up: MB of memory, threads and open files.
MORE_MEMORY, MORE_THREADS, MORE_FILES = 60, 25, 40


class Use:
    """What the app uses now, after a garbage collection."""

    def __init__(self):
        found = shell(f"pidof {PACKAGE}").split()
        expect(found, "the app is not running")
        for _ in range(2):
            # ART collects its garbage on SIGUSR1. The second time takes what the first one freed for others.
            shell(f"kill -10 {found[0]}")
            time.sleep(2)
        said = shell(f"dumpsys meminfo {found[0]}")

        def number(name, unit=1):
            value = re.search(rf"\b{name}:\s+(\d+)", said)
            expect(value, f"dumpsys meminfo does not name {name}")
            return round(int(value[1]) / unit)

        self.memory = number("TOTAL PSS", 1024) + number(r"TOTAL SWAP(?: PSS| \(KB\))", 1024)
        self.java, self.native, self.graphics = (number(n, 1024) for n in ("Java Heap", "Native Heap", "Graphics"))
        self.screens, self.windows, self.views = number("Activities"), number("ViewRootImpl"), number("Views")
        self.threads = len(shell(f"ls /proc/{found[0]}/task").split())
        self.files = len(shell(f"ls /proc/{found[0]}/fd").split())

    def __str__(self):
        return (
            f"{self.memory} MB (Java {self.java}, native {self.native}, graphics {self.graphics}), {self.screens} screens,"
            f" {self.windows} windows, {self.views} views, {self.threads} threads, {self.files} files"
        )


def repeat(action, each, rounds=4, warm_up=None):
    """Does `action(n)` a few times, measures, and measures again after every `each` times more."""
    n, uses = 0, []
    for times in [each if warm_up is None else warm_up] + [each] * rounds:
        for _ in range(times):
            action(n)
            n += 1
        time.sleep(2)
        uses.append(Use())
        print(f"        after {n}: {uses[-1]}", flush=True)
    first, last = uses[0], uses[-1]
    for name, most in (("memory", MORE_MEMORY), ("threads", MORE_THREADS), ("files", MORE_FILES)):
        grown = getattr(last, name) - getattr(first, name)
        steps = [getattr(use, name) for use in uses]
        # A cache that fills up later than the warm-up stands still again at the end.
        still = steps[-1] - steps[-2] <= most / 10
        expect(grown <= most or still, f"the app's {name} grew with every round: {steps}")
    expect(last.screens <= max(first.screens, 1), f"Android keeps {last.screens} screens of the app")
    expect(last.windows <= first.windows, f"{last.windows} windows are open, first {first.windows}")
    return uses


def swipe_page(_):
    """The next page of the mushaf, which lies on the left."""
    shell("input swipe 200 1100 920 1100 120")
    time.sleep(0.7)


def expect_page(at_least):
    title = find(re.compile(r"^Page \d+\b")).text
    page = int(re.search(r"\d+", title)[0])
    expect(page >= at_least, f"the reader is only on page {page}")


# ── The flows ────────────────────────────────────────────────────────────────────────────────────


def pages():
    """A hundred and twenty pages of the mushaf."""
    reading.page_view()
    walk.open_link("bayaan://mushaf?page=50")
    repeat(swipe_page, 25, warm_up=20)
    expect_page(150)


def pages_of_another_rewayah():
    reading.page_view()
    reading.verse_link(2, 1, "warsh")
    repeat(swipe_page, 20, rounds=3)
    expect_page(60)


def verse_list():
    """The list with the translation, from Al-Baqarah on."""
    reading.list_view()
    repeat(lambda _: shell("input swipe 540 1700 540 500 150") or time.sleep(0.6), 40)
    reading.page_view()


def verse_sheet():
    """The actions of a verse, opened and closed."""
    reading.page_view()

    def once(_):
        shell("input swipe 540 1000 540 1000 900")
        time.sleep(1.2)
        shell("input keyevent KEYCODE_BACK")
        time.sleep(1)

    repeat(once, 15)


def full_player():
    phone.play("Al-Baqarah")

    def once(_):
        walk.open_link("bayaan://player")
        shell("input keyevent KEYCODE_BACK")
        time.sleep(1)

    repeat(once, 10)


def next_surah():
    """The next surah forty times, each with its sound, its timings and its look."""
    phone.play("Al-Baqarah")
    repeat(lambda _: shell("input keyevent KEYCODE_MEDIA_NEXT") or time.sleep(3), 10)


def reciters():
    """The pages and portraits of fifty reciters."""
    names = [r["name"] for r in json.loads((phone.ROOT / "data/reciters-fallback.json").read_text(encoding="utf-8"))]
    links = [re.sub(r"[^a-z]+", "-", n.lower()).strip("-") for n in names if re.fullmatch(r"[A-Za-z ]+", n)]

    def once(n):
        walk.open_link(f"bayaan://reciter/{links[n % len(links)]}")
        shell("input keyevent KEYCODE_BACK")
        time.sleep(0.7)

    walk.open_link("bayaan://home")
    repeat(once, 10)


def tabs():
    walk.open_link("bayaan://home")
    centers = [find(name).center for name in ("Surahs", "Search", "Collection", "Home")]
    repeat(lambda n: shell("input tap {} {}".format(*centers[n % 4])) or time.sleep(0.8), 40)


def adhkar():
    """Forty adhkar, each opened from its list and closed."""

    def once(n):
        walk.open_link(f"bayaan://adhkar/morning-adhkar?dhikr={75 + n % 20}")
        shell("input keyevent KEYCODE_BACK")
        time.sleep(0.7)

    repeat(once, 10)


def search():
    """The same field, another word each time."""
    words = ("husary", "kahf", "mercy", "yasin", "sudais", "light", "rahman", "patience")
    walk.open_tab("Search")
    walk.tap(re.compile("^Search surahs, reciters or ayahs"), kind="EditText")

    def once(n):
        shell(f"input text {words[n % len(words)]}")
        time.sleep(1.5)
        shell("input keyevent " + "KEYCODE_DEL " * 12)
        time.sleep(0.5)

    repeat(once, 10)


def turned():
    """The phone turned in the reader, then the dark look switched on and off, which builds every screen again."""
    reading.page_view()

    def once(n):
        if n % 2:
            shell(f"cmd window user-rotation lock {n // 2 % 2}")
        else:
            shell(f"cmd uimode night {'yes' if n // 2 % 2 else 'no'}")
        time.sleep(2)

    repeat(once, 10)


FLOWS = [
    pages, pages_of_another_rewayah, verse_list, verse_sheet, full_player, next_surah, reciters, tabs, adhkar, search,
    turned,
]


def restore():
    shell("cmd window user-rotation lock 0; cmd uimode night no")
    # Every flow starts with a fresh app.
    phone.stop_app()
    phone.start_app()


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    walk.out = Path(sys.argv[1])
    walk.out.mkdir(parents=True, exist_ok=True)
    phone.become_root()
    shell(f"am start -W -n {walk.ACTIVITY}")
    phone.skip_welcome()
    return walk.run(FLOWS, after_each=restore, prefix="memory")


if __name__ == "__main__":
    sys.exit(main())
