#!/usr/bin/env python3
# @ai-generated
"""Uses the React Native app as a person does, updates it to the native app, and compares.

The data of the old app is copied after the first part, so the harder cases (killed during the
import, no network, ...) start from the same data without using the old app again.

Prerequisites: `adb` on the PATH and one emulator that allows `adb root`.

Usage:
  ./scripts/upgrade-lab.py <rn.apk> <native.apk> <output-dir>

Output: screenshots, element trees, logs, and the data directories before and after the update.
"""

import importlib.util
import re
import subprocess
import sys
import time
import wave
import xml.etree.ElementTree as ElementTree
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

PACKAGE = walk.PACKAGE
DATA = f"/data/data/{PACKAGE}"
NATIVE_ACTIVITY = walk.ACTIVITY
Failed, shell, adb, find, tap, save = walk.Failed, walk.shell, walk.adb, walk.find, walk.tap, walk.save

NASSER = "bcaade68-f0c8-4d6b-b3b6-725515bbd952"
# The animated Home screen of the old app has no readable tree: its tabs are tapped by place.
TABS = {"Home": 150, "Surahs": 345, "Search": 540, "Collection": 735, "Settings": 930}

results = []


def step(name, action):
    try:
        action()
        results.append((name, "ok"))
        print(f"ok      {name}", flush=True)
    except (Failed, subprocess.TimeoutExpired, IndexError) as problem:
        results.append((name, f"FAILED: {problem}"))
        print(f"::warning::{name}: {problem}", flush=True)
        save("FAILED-" + re.sub(r"\W+", "-", name))


# ── The device ───────────────────────────────────────────────────────────────────────────────────


def install(apk, *flags):
    result = subprocess.run(["adb", "install", *flags, apk], capture_output=True, text=True, timeout=600, check=False)
    if result.returncode:
        raise SystemExit(f"could not install {apk}: {result.stdout[-400:]} {result.stderr[-400:]}")


def start_old():
    shell(f"am start -W -n {PACKAGE}/.MainActivity")


def stop():
    shell(f"am force-stop {PACKAGE}")


def pull_data(name):
    """Copies the app's own files to the output directory. The copy stays on the device too."""
    shell(f"tar -cf /data/local/tmp/{name}.tar -C /data/data --exclude='{PACKAGE}/cache' {PACKAGE}", timeout=300)
    subprocess.run(
        ["adb", "pull", f"/data/local/tmp/{name}.tar", str(walk.out / f"{name}.tar")],
        capture_output=True, timeout=300, check=False,
    )


def restore_data(name):
    """Puts a copy of the data back as the files of the app that is installed now."""
    stop()
    owner = shell(f"stat -c %u:%g {DATA}").strip()
    shell(f"rm -rf {DATA}/* && tar -xf /data/local/tmp/{name}.tar -C /data/data", timeout=300)
    shell(f"chown -R {owner} {DATA} && restorecon -RF {DATA}", timeout=120)


def nodes():
    try:
        return list(ElementTree.fromstring(walk.read_tree()).iter("node"))
    except ElementTree.ParseError:
        return []


def bounds(node):
    return tuple(map(int, re.findall(r"-?\d+", node.get("bounds", "[0,0][0,0]"))))


def tap_at(x, y, pause=1.5):
    shell(f"input tap {x} {y}")
    time.sleep(pause)


def tab(name):
    tap_at(TABS[name], 2240, 3)


def scroll_to(wanted, times=8):
    for _ in range(times):
        if walk.shows(wanted):
            return
        shell("input swipe 540 1700 540 900 400")
        time.sleep(1.5)
    raise Failed(f"nothing on the page says '{getattr(wanted, 'pattern', wanted)}'")


# ── The old app ──────────────────────────────────────────────────────────────────────────────────


def surah_options(surah):
    """Opens the options of a row on the page of a reciter."""
    row = find(re.compile(rf"^Surah {surah},"))
    buttons = [e for e in walk.elements() if e.says("More options")]
    x, y = min((b.center for b in buttons), key=lambda c: abs(c[1] - row.center[1]))
    tap_at(x, y, 2.5)


def open_nasser():
    walk.open_link(f"bayaan://reciter/{NASSER}")
    find(re.compile("^Surah Al-Fatihah,"), 30)


def favourite():
    open_nasser()
    save("rn-reciter")
    tap("Favorite")


def love():
    open_nasser()
    surah_options("Al-Fatihah")
    save("rn-surah-options")
    tap("Add to Loved")


def download():
    open_nasser()
    surah_options("Al-Fatihah")
    tap("Download")
    time.sleep(15)
    save("rn-download")


def playlist():
    open_nasser()
    surah_options("Al-Fatihah")
    tap("Add to Collection")
    save("rn-select-playlist")
    tap("Create New Playlist")
    tap(re.compile("Morning Recitations"))
    walk.type_text("Lab list")
    save("rn-playlist-name")
    tap("Save")
    time.sleep(3)
    open_nasser()
    surah_options("Al-Baqarah")
    tap("Add to Collection")
    tap("Lab list")
    time.sleep(2)
    save("rn-playlist-second")


def verse_sheet(page):
    walk.open_link(f"bayaan://mushaf?page={page}")
    find(re.compile(rf"^Page {page}\b"), 30)
    time.sleep(3)
    shell("input swipe 540 1000 540 1000 900")
    find("Play from Here")


def bookmark():
    verse_sheet(3)
    save("rn-verse-sheet")
    tap("Bookmark")


def highlight():
    verse_sheet(50)
    tap("Highlight")
    find("CHOOSE COLOR")
    save("rn-highlight")
    top = next(bounds(n)[3] for n in nodes() if n.get("text") == "CHOOSE COLOR")
    colours = [bounds(n) for n in nodes() if n.get("clickable") == "true" and bounds(n)[1] >= top]
    left, upper, right, lower = colours[1]
    tap_at((left + right) // 2, (upper + lower) // 2, 2)


def note():
    verse_sheet(100)
    tap("Add Note")
    tap("Write your note here...")
    walk.type_text("lab note")
    save("rn-note")
    tap("Save Note")


def dhikr():
    walk.open_link("bayaan://adhkar")
    tap("Morning")
    time.sleep(3)
    save("rn-morning")
    cards = [n for n in nodes() if n.get("clickable") == "true" and bounds(n)[3] - bounds(n)[1] > 250]
    left, upper, right, lower = bounds(cards[0])
    tap_at((left + right) // 2, (upper + min(lower, 1900)) // 2, 4)
    save("rn-dhikr")
    tap(re.compile("(?i)add.*(bookmark|saved)|^save"))
    save("rn-dhikr-saved")


def upload():
    path = walk.out / "lab-upload.wav"
    with wave.open(str(path), "wb") as sound:
        sound.setnchannels(1)
        sound.setsampwidth(2)
        sound.setframerate(8000)
        sound.writeframes(b"\0\0" * 8000 * 20)
    adb("push", str(path), "/sdcard/Download/lab-upload.wav")
    shell("content call --uri content://media --method scan_file --arg /sdcard/Download/lab-upload.wav")
    time.sleep(3)
    listed = shell("content query --uri content://media/external/audio/media --projection _id:_display_name")
    found = re.search(r"_id=(\d+), _display_name=lab-upload", listed)
    if not found:
        raise Failed(f"the media store does not list the file: {listed[-200:]}")
    uri = f"content://media/external/audio/media/{found.group(1)}"
    shell(
        f"am start -W -a android.intent.action.SEND -t audio/x-wav --eu android.intent.extra.STREAM {uri} "
        f"--grant-read-uri-permission -n {PACKAGE}/.MainActivity"
    )
    time.sleep(8)
    save("rn-upload")


def listen():
    """Plays on from the second surah, so that a queue, a place in it and a position are saved."""
    open_nasser()
    tap(re.compile("^Surah Al-Baqarah,"))
    time.sleep(30)
    save("rn-playing")
    (walk.out / "rn-media-session.txt").write_text(shell("dumpsys media_session"), encoding="utf-8")
    shell("cmd media_session dispatch pause")
    time.sleep(4)
    save("rn-paused")
    print("        ", walk.media(), flush=True)


def old_settings():
    tab("Home")
    tab("Settings")
    save("rn-settings")
    tap("Dark")
    tap("Mushaf Settings")
    save("rn-mushaf-settings")
    scroll_to("IndoPak")
    tap("IndoPak")
    save("rn-font")
    walk.back()
    scroll_to("Default Reciter")
    tap("Default Reciter")
    tap("Search reciters...")
    walk.type_text("Husary")
    save("rn-default-reciter")
    shell("input keyevent KEYCODE_ENTER")
    tap(re.compile("Husary$|Husary,"), kind="")
    save("rn-default-reciter-chosen")


def translation():
    tab("Home")
    tab("Settings")
    tap("Translations & Tafaseer")
    time.sleep(4)
    save("rn-translations")


def last_page():
    walk.open_link("bayaan://mushaf?page=293")
    find(re.compile(r"^Page 293\b"), 30)
    time.sleep(4)
    walk.back()
    time.sleep(2)


def collection():
    tab("Home")
    tab("Collection")
    save("rn-collection")


def restarted(action):
    """A sheet that stayed open must not spoil the next step."""

    def run():
        time.sleep(2)
        stop()
        start_old()
        time.sleep(9)
        action()

    return run


def use_old_app(rn):
    install(rn, "-r", "-g")
    start_old()
    time.sleep(30)
    step("welcome", lambda: tap("Skip", 60))
    for action in (
        favourite, love, playlist, download, bookmark, highlight, note, dhikr, old_settings, translation,
        listen, last_page, upload, collection,
    ):
        step(action.__name__, restarted(action))
    time.sleep(3)
    stop()
    pull_data("rn")


# ── The update ───────────────────────────────────────────────────────────────────────────────────


def start_new():
    shell(f"am start -W -n {NATIVE_ACTIVITY}")


def update(native):
    install(native, "-r", "-d", "-g")
    start_new()
    for second in (1, 3, 8):
        time.sleep(second)
        save(f"new-after-{second}")
    step("the new app opens", lambda: find("Settings", 120))
    time.sleep(10)
    save("new-open")


def look_around():
    for name in ("home", "collection", "settings", "surahs"):
        walk.open_link(f"bayaan://{name}")
        time.sleep(4)
        save(f"new-{name}")
    for section in ("Playlists", "Reciters", "Loved", "Downloads", "Bookmarks", "Notes", "Uploads"):

        def look(section=section):
            walk.open_tab("Collection")
            scroll_to(re.compile(rf"^{section}"))
            tap(re.compile(rf"^{section}"))
            time.sleep(2)
            save(f"new-{section.lower().replace(' ', '-')}")

        step(f"new: {section}", look)


def main():
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 1
    rn, native = sys.argv[1:3]
    walk.out = Path(sys.argv[3])
    walk.out.mkdir(parents=True, exist_ok=True)
    adb("root")
    time.sleep(3)
    adb("wait-for-device")
    shell("logcat -G 16M")

    try:
        run(rn, native)
    finally:
        (walk.out / "logcat.txt").write_text(adb("logcat", "-d", timeout=120), encoding="utf-8")
        (walk.out / "steps.txt").write_text("\n".join(f"{n}: {r}" for n, r in results) + "\n", encoding="utf-8")
    return 0


def run(rn, native):
    use_old_app(rn)
    update(native)
    look_around()
    stop()
    pull_data("new")
    start_new()
    step("the second start", lambda: find("Settings", 60))
    save("new-second-start")
    stop()
    pull_data("new-second")


if __name__ == "__main__":
    sys.exit(main())
