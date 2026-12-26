#!/usr/bin/env python3
# @ai-generated
"""What walk-android-devotion.py and walk-android-conditions.py share: the phone itself (its disk, clock,
network and home screen), what the pictures show, and the app's own files. Everything here needs `adb root`.

Not a script of its own.
"""

import importlib.util
import re
import struct
import subprocess
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


listening = load("walk-android-listening")
walk = listening.walk

adb, back, elements, expect, find, media, open_link, open_tab, save, shell, shows, tap, type_text = (
    getattr(walk, name)
    for name in (
        "adb", "back", "elements", "expect", "find", "media", "open_link", "open_tab", "save", "shell", "shows",
        "tap", "type_text",
    )
)
headset, network, network_speed, playback, wait_for = (
    getattr(listening, name)
    for name in ("headset", "network", "network_speed", "playback", "wait_for")
)
Failed, PACKAGE, PLAYING, PAUSED = walk.Failed, walk.PACKAGE, walk.PLAYING, walk.PAUSED
FILES = f"/data/data/{PACKAGE}/files"
DATABASE = f"{FILES}/bayaan_user.db"
FILLER = "/data/local/tmp/filler"


# ── The screen ───────────────────────────────────────────────────────────────────────────────────


def tap_at(element):
    shell("input tap {} {}".format(*element.center))
    time.sleep(1.5)


def scroll_to(wanted, swipes=12):
    """The first thing that says `wanted` and is not under the bar at the bottom. The other walks' helper
    leaves out what stands at the top, as on the page of a reciter."""
    for _ in range(swipes):
        for element in elements():
            if element.says(wanted) and element.box[3] < 2020:
                return element
        shell("input swipe 540 1500 540 800 400")
        time.sleep(1)
    raise Failed(f"nothing in the list says '{getattr(wanted, 'pattern', wanted)}'")


def hold(x, y):
    shell(f"input swipe {x} {y} {x} {y} 900")
    time.sleep(1.5)


def texts():
    return [e.text for e in elements() if e.text]


def is_checked(label):
    """Whether the switch or choice in the row of the text `label` is on."""
    row = find(label)
    for node in re.findall(r"<node [^>]*>", walk.read_tree()):
        if 'checkable="true"' not in node and 'selected="true"' not in node:
            continue
        left, top, right, bottom = map(int, re.findall(r"-?\d+", re.search(r'bounds="([^"]*)"', node)[1]))
        if left <= row.center[0] <= right and top <= row.center[1] <= bottom:
            return 'checked="true"' in node or 'selected="true"' in node
    raise Failed(f"'{label}' has no switch")


class Picture:
    """The screen's pixels."""

    def __init__(self):
        raw = subprocess.run(["adb", "exec-out", "screencap"], capture_output=True, check=False).stdout
        self.width, self.height = struct.unpack("<II", raw[:8]) if len(raw) > 16 else (0, 0)
        expect(self.width, "no picture of the screen")
        self.pixels = raw[len(raw) - self.width * self.height * 4:]

    def brightness(self, box, step=5):
        """The brightness from 0 to 255 of every `step`th pixel of the box."""
        left, top, right, bottom = box
        found = []
        for y in range(max(top, 0), min(bottom, self.height), step):
            for x in range(max(left, 0), min(right, self.width), step):
                at = (y * self.width + x) * 4
                found.append(sum(self.pixels[at:at + 3]) // 3)
        return found


def ink(box):
    """The share of the box that differs clearly from its most frequent brightness: text or drawings."""
    values = [v // 8 for v in Picture().brightness(box, 3)]
    paper = max(set(values), key=values.count)
    return sum(1 for v in values if abs(v - paper) > 6) / len(values)


def paper(box=(20, 400, 1060, 2000)):
    """The most frequent brightness, which is that of the background."""
    values = Picture().brightness(box)
    return max(set(values), key=values.count)


# ── The phone ────────────────────────────────────────────────────────────────────────────────────


def become_root():
    adb("root")
    time.sleep(3)
    adb("wait-for-device")
    # On a full disk other apps crash as well, and their message would cover the screen.
    shell("settings put global hide_error_dialogs 1")


def stop_app():
    shell(f"am force-stop {PACKAGE}")
    time.sleep(1)


def start_app(seconds=60):
    """Opens the app, which begins in the Mushaf when it was left there."""
    shell(f"am start -W -n {walk.ACTIVITY}")
    find(re.compile(r"^(Home|Page \d+\b.*)$"), seconds)
    time.sleep(2)


def close_app():
    """Ends the app as Android does when it needs the memory. After a force-stop its widgets are switched off."""
    go_home()
    time.sleep(3)
    shell(f"am kill {PACKAGE}")
    time.sleep(1)
    if shell(f"pidof {PACKAGE}").strip():
        shell(f"kill -9 $(pidof {PACKAGE})")
        time.sleep(2)


def restart():
    # A moment to write down what has just happened.
    time.sleep(4)
    stop_app()
    start_app()


def keep_crash(name):
    """Prints and keeps the app's last crash. The next flow empties this log."""
    crash = adb("logcat", "-d", "-b", "crash")
    if f"Process: {PACKAGE}" in crash:
        name = re.sub(r"\W+", "-", name)
        (walk.out / f"crash-{name}.txt").write_text(crash, encoding="utf-8")
        print("        " + "\n        ".join(crash.splitlines()[:25]), flush=True)


def skip_welcome(seconds=120):
    """The first start unpacks the databases and shows the welcome cards."""
    find(re.compile("^(Skip|Home)$"), seconds)
    time.sleep(2)
    if shows("Skip"):
        tap("Skip")
    find("Home")


def fill_disk(leave_kb=0):
    """Fills the partition of the apps. The element tree then goes to memory."""
    free = int(shell("df -k /data | tail -1 | awk '{print $4}'").strip() or 0)
    shell(f"fallocate -l {max(free - leave_kb, 0)}K {FILLER}", timeout=300)
    if leave_kb < 1000:
        # What `fallocate` left behind, down to the last block.
        shell(f"dd if=/dev/zero of={FILLER}2 bs=4096 2>/dev/null; sync", timeout=300)
    walk.read_tree = lambda options="": shell(
        f"rm -f /dev/walk.xml; uiautomator dump {options} /dev/walk.xml >/dev/null 2>&1; cat /dev/walk.xml"
    )
    print("        " + shell("df -k /data | tail -1").strip(), flush=True)


read_tree = walk.read_tree


def free_disk():
    shell(f"rm -f {FILLER} {FILLER}2; sync")
    walk.read_tree = read_tree


def set_clock(when):
    """`when` is local time as the phone's `date` takes it: MMDDhhmmCCYY.ss, or None for the real time."""
    if when is None:
        shell("settings put global auto_time 1")
        shell(f"date -u @{int(time.time())} >/dev/null")
    else:
        shell("settings put global auto_time 0")
        shell(f"date {when} >/dev/null")
    # What Android itself sends when a person changes the clock.
    shell("am broadcast -a android.intent.action.TIME_SET >/dev/null")
    time.sleep(2)


def clock(days=0, hour=12, minute=0):
    """Sets the phone to an hour of today, or of a day after it."""
    day = time.gmtime(time.time() + days * 86400)
    set_clock(time.strftime("%m%d", day) + f"{hour:02d}{minute:02d}" + time.strftime("%Y", day) + ".00")


def zone(name):
    shell(f"cmd alarm set-timezone {name}")
    time.sleep(2)


def sql(statement):
    return shell(f'sqlite3 {DATABASE} "{statement}"').strip()


def put_database(change):
    """Runs `change(connection)` on a copy of the app's database and puts it back. The app is stopped."""
    import sqlite3
    import tempfile

    stop_app()
    owner = shell(f"stat -c %u:%g {DATABASE}").strip()
    sql("PRAGMA wal_checkpoint(TRUNCATE)")
    with tempfile.TemporaryDirectory() as folder:
        copy = Path(folder) / "user.db"
        adb("pull", DATABASE, str(copy))
        connection = sqlite3.connect(copy)
        with connection:
            change(connection)
        connection.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        connection.close()
        adb("push", str(copy), DATABASE)
    shell(f"rm -f {DATABASE}-wal {DATABASE}-shm; chown {owner} {DATABASE}; chmod 600 {DATABASE}; restorecon {DATABASE}")


# ── Widgets on the home screen ───────────────────────────────────────────────────────────────────


def go_home():
    shell("input keyevent KEYCODE_HOME")
    time.sleep(2)


def widget_ids():
    """The numbers of the app's widgets on the home screen, by the name of their receiver."""
    dump = shell("dumpsys appwidget")
    placed = dump[dump.find("\nWidgets:"):dump.find("\nHosts:")]
    found = {}
    for part in re.split(r"\n\s*\[\d+\] id=", placed)[1:]:
        name = re.search(rf"{re.escape(PACKAGE)}/[\w.]*?(\w+)Receiver", part)
        if name:
            found[name[1]] = int(re.match(r"\d+", part)[0])
    return found


def place_widget(title, receiver):
    """Puts a widget on the home screen through the launcher's own list."""
    go_home()
    for attempt in range(2):
        hold(540, 1300 if attempt == 0 else 700)
        if shows("Widgets"):
            break
        go_home()
    tap("Widgets")
    time.sleep(3)
    save(f"widgets-{receiver}-list")
    tap(re.compile("^Search"))
    type_text("Bayaan")
    time.sleep(2)
    # The closed entry of the app names the first widgets in one line.
    if not shows(title):
        tap(re.compile(r"^Bayaan"), kind="TextView")
        time.sleep(2)
    # The list holds twelve widgets.
    for _ in range(12):
        found = [e for e in elements() if e.says(title) and e.box[3] < 2250]
        if found:
            break
        shell("input swipe 540 1700 540 1100 500")
        time.sleep(1)
    expect(found, f"the launcher does not offer '{title}'")
    save(f"widgets-{receiver}-offered")
    tap_at(found[0])
    if shows(re.compile("^Add")):
        tap(re.compile("^Add"))
    else:
        x, y = found[0].center
        shell(f"input draganddrop {x} {y - 200} 540 900 2500")
    time.sleep(4)
    save(f"widgets-{receiver}-placed")
    expect(receiver in widget_ids(), f"the widget '{title}' is not on the home screen: {widget_ids()}")


# ── The app ──────────────────────────────────────────────────────────────────────────────────────


def open_verse_sheet(page):
    open_link(f"bayaan://mushaf?page={page}")
    find(re.compile(rf"^Page {page}\b"))
    time.sleep(1)
    # On the last page a basmala stands in the middle.
    hold(540, 1130 if page == 604 else 1000)
    find("Play from Here")


def open_dhikr(dhikr, category="morning-adhkar"):
    """Opens the reader of one dhikr through the link that puts its card at the top of its list."""
    open_link(f"bayaan://adhkar/{category}?dhikr={dhikr}")
    wait_for(lambda: reader_is_open() or cards(), 120, "the list does not open")
    if not reader_is_open():
        tap_first_card()


def reader_is_open():
    """A long dhikr pushes everything under it out of sight, but not its number in the list."""
    return shows("Layout settings") or shows(re.compile(r"^\d+ of \d+$"))


def cards():
    """The adhkar cards of the open list, from top to bottom."""
    return [e for e in elements() if len(e.description) > 15 and e.box[2] - e.box[0] > 900 and e.box[1] > 250]


def tap_first_card():
    found = cards()
    expect(found, "the list shows no dhikr")
    left, top, right, bottom = found[0].box
    shell(f"input tap 540 {(top + min(bottom, 2200)) // 2}")
    time.sleep(2)
    expect(reader_is_open(), "a tap on the card does not open the dhikr")


def open_counter(dhikr="80", category="morning-adhkar"):
    open_dhikr(dhikr, category)
    return counted()


def counted():
    if not shows(re.compile("^Tasbeeh counter")):
        # The counter opens under the number of times.
        tap(re.compile(r"^Recite \d+ times?$"))
    counter = find(re.compile(r"^Tasbeeh counter, \d+ of \d+"))
    return int(re.search(r"(\d+) of", counter.description)[1])


def count():
    tap(re.compile(r"^Tasbeeh counter, \d+ of \d+"))


def play(surah, slug="mishary-alafasi", reciter=walk.RECITER, order="Desc"):
    listening.reciter_page(slug, reciter, order)
    tap_at(listening.surah_row(surah))
    listening.wait_for_title(surah)


def back_to_home_tab(seconds=30):
    open_link("bayaan://home")
    # The cards of the reciters name the rewayah. What was played may stand above them.
    find(re.compile("(Hafs|rewayat available)$"), seconds)
