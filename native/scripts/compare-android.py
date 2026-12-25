#!/usr/bin/env python3
# @ai-generated
"""Takes pictures of the same screens in the React Native app and in the native app.

Both run on one emulator with one user's data: the old app gets the data of the update lab, and the
native app is installed over it. Both share their texts, so one list of steps opens the screens in both.

A push that changes something in native/ and has "[compare-android]" in its message runs it on GitHub.

Prerequisites: `adb` on the PATH, one emulator that allows `adb root`, and two apps signed with one key.

Usage:
  ./scripts/compare-android.py <rn.apk> <native.apk> <output-dir> <rn.tar> [screen ...]

Output: <output-dir>/rn and <output-dir>/new with a picture and the element tree of every screen, and
missed.txt with the steps that found nothing to tap. log-<app>.txt is the phone's log. It fails when the
emulator hung and pages are missing.
"""

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("lab", Path(__file__).with_name("upgrade-lab.py"))
lab = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lab)
walk = lab.walk
shell, elements, PACKAGE = walk.shell, walk.elements, walk.PACKAGE

TABS = {"Home": 150, "Surahs": 345, "Search": 540, "Collection": 735, "Settings": 930}
ICON = re.compile(r"^(?:[\ue000-\uf8ff]|&#\d+;|[\U000f0000-\U0010ffff])$")
NASSER = lab.NASSER
# Words among the screens that change how the run goes: without the old app, with pictures in ordinary memory,
# with Android's other renderer. With the usual one the emulator hangs on our Surahs page at a tablet's size.
SETTINGS = {
    "new-only": "",
    "software-bitmaps": "settings put global bayaan_software_bitmaps 1",
    "vulkan": "setprop debug.hwui.renderer skiavk",
}
MISHARY = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"

# What a run without names takes: groups ("light", "dark", "arabic", "large", "narrow", "tablet", "portrait", "new") or
# screens ("light-home").
USUAL = ["light", "new"]

only, missed, gave_up = [], [], []
app, group = "rn", "light"
is_tablet = False


def arabic_texts():
    """Every English text of the old app with its Arabic ones, so that one list of steps serves both languages."""
    texts, folder = {}, Path(__file__).parents[2] / "i18n" / "locales"

    def pair(english, arabic):
        if isinstance(english, dict) and isinstance(arabic, dict):
            for key, value in english.items():
                pair(value, arabic.get(key))
        elif isinstance(english, str) and isinstance(arabic, str):
            texts.setdefault(english, set()).add(arabic)

    for file in sorted((folder / "en").glob("*.json")):
        other = folder / "ar" / file.name
        if other.exists():
            pair(json.loads(file.read_text(encoding="utf-8")), json.loads(other.read_text(encoding="utf-8")))
    return texts


ARABIC = arabic_texts()


# ── The phone ────────────────────────────────────────────────────────────────────────────────────


def calm_phone():
    """The same clock and icons in every picture, and no moving parts."""
    for scale in ("animator_duration_scale", "transition_animation_scale", "window_animation_scale"):
        shell(f"settings put global {scale} 0")
    shell("settings put global sysui_demo_allowed 1")
    demo = "am broadcast -a com.android.systemui.demo -e command"
    shell(f"{demo} enter; {demo} clock -e hhmm 1200; {demo} notifications -e visible false")
    shell(f"{demo} battery -e level 100 -e plugged false; {demo} network -e wifi show -e level 4 -e mobile hide")


def record_log():
    """Writes the phone's log as it comes, because a phone that hangs tells nothing afterwards."""
    log = (root / f"log-{app}.txt").open("ab")
    subprocess.Popen(["adb", "logcat", "-v", "time", "*:I"], stdout=log, stderr=subprocess.DEVNULL)


def start():
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {PACKAGE}/{'.MainActivity' if app == 'rn' else 'com.bayaan.nativeapp.MainActivity'}")
    time.sleep(9 if app == "rn" else 5)


def link(address, wait=6):
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -a android.intent.action.VIEW -d 'bayaan://{address}' {PACKAGE}")
    time.sleep(wait + (5 if app == "rn" else 0))


def names(element):
    """What an element is called: the old app puts the signs of its icon font into its labels."""
    for label in (element.text, element.description):
        parts = [part for part in label.strip().split(", ") if not ICON.match(part)]
        if parts:
            yield ", ".join(parts)


def look(*wanted, last=False):
    """The first element with one of these names, or one whose name begins with it."""
    seen = elements()
    if group == "arabic":
        wanted = [*wanted, *(text for want in wanted if isinstance(want, str) for text in sorted(ARABIC.get(want, ())))]
    for want in wanted:
        for exact in (True, False):
            found = [
                e for e in seen for name in names(e)
                if (want.search(name) if isinstance(want, re.Pattern) else name == want or (not exact and name.startswith((want + ",", want + "،"))))
            ]
            if found:
                return found[-1 if last else 0]
    return None


def tap(*wanted, last=False, seconds=12, pause=2.0):
    end = time.monotonic() + seconds
    while True:
        found = look(*wanted, last=last)
        if found:
            shell("input tap {} {}".format(*found.center))
            time.sleep(pause)
            return True
        if time.monotonic() > end:
            label = getattr(wanted[0], "pattern", wanted[0])
            missed.append(f"{app} {group} {current}: nothing says '{label}'")
            print(f"        {missed[-1]}", flush=True)
            return False
        time.sleep(1)


def tap_at(x, y, pause=2.0):
    x = 1080 - x if group == "arabic" else x
    shell(f"input tap {x} {y}")
    time.sleep(pause)


def scroll(times=1):
    """Slowly and with a rest at the end, so that both lists move by the finger's way and no further."""
    for _ in range(times):
        shell("input swipe 540 1700 540 700 1500" if not is_tablet else "input swipe 1000 900 1000 400 1500")
        time.sleep(1.5)


def scroll_and_tap(*wanted, times=6):
    for _ in range(times):
        found = look(*wanted)
        if found and found.center[1] < 2050:
            shell("input tap {} {}".format(*found.center))
            time.sleep(2.5)
            return True
        scroll()
    return tap(*wanted, seconds=1)


def hold(x, y):
    shell(f"input swipe {x} {y} {x} {y} 900")
    time.sleep(2.5)


def type_text(text):
    walk.type_text(text)
    time.sleep(3)


def hide_keyboard():
    if "mInputShown=true" in shell("dumpsys input_method"):
        walk.back()


def tab(name):
    """Taps the tab. The old Home has no readable tree while something moves, so there the place counts."""
    found = look(name, last=not is_tablet)
    if found:
        shell("input tap {} {}".format(*found.center))
    elif not is_tablet:
        tap_at(TABS[name], 2260, 0)
    time.sleep(3)


def picture(name):
    shell("rm -f /data/local/tmp/s.png; screencap -p /data/local/tmp/s.png")
    target = root / app / f"{group}-{name}"
    subprocess.run(["adb", "pull", "/data/local/tmp/s.png", f"{target}.png"], capture_output=True, timeout=60, check=False)
    Path(f"{target}.xml").write_text(walk.read_tree(), encoding="utf-8")


# ── The screens ──────────────────────────────────────────────────────────────────────────────────


def at(name):
    """Starts the app and opens a tab."""
    start()
    tab(name)


def home():
    at("Home")
    picture("home")
    scroll()
    picture("home-2")
    scroll()
    picture("home-3")


def surahs():
    at("Surahs")
    picture("surahs")
    # The sign for the other look stands at the end of the row with the orders.
    row = look("Rev")
    if row:
        tap_at(1005, row.center[1])
        picture("surahs-other-look")
        tap_at(1005, row.center[1])
    scroll()
    picture("surahs-2")


def reciter():
    link(f"reciter/{MISHARY}")
    picture("reciter")
    scroll()
    picture("reciter-2")
    link(f"reciter/{MISHARY}")
    tap("My Uploads")
    picture("reciter-uploads")


def surah_menu():
    link(f"reciter/{MISHARY}")
    tap("More options")
    picture("surah-menu")
    tap("Learn About Surah")
    picture("about-surah")


def browse():
    at("Search")
    tap("Reciters")
    picture("browse-reciters")
    tap("Filter Reciters")
    picture("browse-filter")
    at("Search")
    tap("Surahs", last=False)
    picture("browse-surahs")
    at("Search")
    tap("Juz Amma")
    picture("system-playlist")


def search():
    at("Search")
    picture("search")
    tap("Search surahs, reciters or ayahs")
    hide_keyboard()
    picture("search-open")
    for name, text in (("results", "kahf"), ("reciter", "husary"), ("arabic", "hgvplk"), ("root", "wfv")):
        at("Search")
        tap("Search surahs, reciters or ayahs")
        type_text(text)
        hide_keyboard()
        picture(f"search-{name}")
    tap(re.compile("ص ب ر"))
    hide_keyboard()
    picture("search-root-opened")


def collection():
    at("Collection")
    picture("collection")
    tap("Add to Collection")
    picture("collection-add")
    if group != "light":
        return
    tap("Create New Playlist")
    hide_keyboard()
    picture("playlist-new")
    for section in ("Playlists", "Reciters", "Downloads", "Loved", "Bookmarks", "Notes", "Uploads"):
        at("Collection")
        tap(section)
        picture(f"collection-{section.lower()}")
    # Each list's own menu.
    for section, row in (("Playlists", "Lab list"), ("Uploads", "lab-upload")):
        at("Collection")
        tap(section)
        tap(row, re.compile(row))
        picture(f"collection-{section.lower()}-opened")


def settings():
    at("Settings")
    picture("settings")
    scroll()
    picture("settings-2")
    scroll()
    picture("settings-3")
    for name in ("Mushaf Settings", "Language") if group != "light" else (
        "Mushaf Settings", "Translations & Tafaseer", "Default Reciter", "Reciter Choice", "Language", "Storage",
        "What's New", "About Bayaan", "Credits",
    ):
        at("Settings")
        scroll_and_tap(name)
        slug = re.sub("[^a-z]+", "-", name.lower())
        picture(f"settings-{slug}")
        if name in ("Mushaf Settings", "Translations & Tafaseer", "What's New", "About Bayaan", "Credits"):
            scroll()
            picture(f"settings-{slug}-2")
        if name == "Mushaf Settings":
            for number in (3, 4, 5) if group == "light" else ():
                scroll()
                picture(f"settings-{slug}-{number}")
        if name.startswith("Translations"):
            tap("Tafaseer")
            picture("settings-tafaseer")
    at("Settings")
    scroll_and_tap("Mushaf Settings")
    tap(re.compile("^(Cream|Dark Navy|Parchment)"))
    picture("settings-reading-theme")


def adhkar():
    link("adhkar")
    picture("adhkar")
    scroll()
    picture("adhkar-2")
    link("adhkar")
    tap("Morning", re.compile("الصباح"))
    picture("adhkar-list")
    tap_at(540, 700, 4)
    picture("adhkar-reader")
    link("adhkar")
    tap("After Salah", re.compile("بعد الصلاة"))
    scroll()
    tap_at(540, 1100, 4)
    picture("adhkar-reader-2")
    tap("Layout settings")
    picture("adhkar-layout")


MINI = re.compile("^(Al-Fatihah|الفاتحة), ")


def player():
    # A downloaded surah, so that it also starts without the network.
    link(f"reciter/{NASSER}")
    tap("Surah Al-Fatihah", re.compile("الفاتحة"))
    time.sleep(6)
    shell("cmd media_session dispatch pause")
    time.sleep(2)
    if not look("Close player"):
        tap(MINI, last=True, pause=4)
    picture("player")
    for name, labels in (
        ("queue", ("Queue",)), ("speed", (re.compile("^Playback [Ss]peed"), "Playback speed", "Playback Speed")),
        ("sleep", (re.compile("^Sleep [Tt]imer"), "Sleep timer", "Sleep Timer")),
        ("ambient", (re.compile("^Ambient [Ss]ounds"), "Ambient sounds", "Ambient Sounds")),
        ("display", ("Display options",)), ("options", ("More options",)),
    ):
        start()
        tap(MINI, last=True, pause=4)
        # The verses have buttons with the same name below the header's.
        tap(*labels, pause=3)
        picture(f"player-{name}")
        if group != "light" and name == "queue":
            return
    start()
    tap(MINI, last=True, pause=4)
    found = look("Repeat")
    if found:
        hold(*found.center)
        picture("player-repeat")


def to_page(page=3):
    link(f"mushaf?page={page}", 9)


def leave_page():
    """Both apps open the reader again when it was left there."""
    walk.back()
    walk.back()
    time.sleep(2)


def mushaf():
    to_page()
    picture("mushaf")
    to_page(1)
    picture("mushaf-first")
    to_page(293)
    picture("mushaf-surah-start")
    to_page()
    if is_tablet:
        tap("Search surahs", pause=4)
    else:
        tap_at(540, 260, 4)
    hide_keyboard()
    picture("mushaf-jump")
    to_page()
    tap("Search")
    hide_keyboard()
    picture("mushaf-search")
    to_page()
    tap("Playback options")
    picture("mushaf-playback")
    to_page()
    tap("Mushaf settings")
    picture("mushaf-settings")
    leave_page()


def turned():
    """The sizes stay the same after the phone was held sideways."""
    shell("settings put system accelerometer_rotation 0")
    to_page()
    shell("settings put system user_rotation 1")
    time.sleep(4)
    picture("mushaf-sideways")
    shell("settings put system user_rotation 0")
    time.sleep(4)
    leave_page()
    tab("Settings")
    picture("settings-after-turning")


def fonts():
    for font in ("Madani 1405", "Madani 1421", "IndoPak", "Mushaf 1440"):
        at("Settings")
        scroll_and_tap("Mushaf Settings")
        scroll_and_tap(font, times=8)
        to_page()
        picture("mushaf-" + font.lower().replace(" ", "-"))
        leave_page()
    at("Settings")
    scroll_and_tap("Mushaf Settings")
    scroll_and_tap("Madani 1405", times=8)


def verse_list():
    at("Settings")
    scroll_and_tap("Mushaf Settings")
    tap("List")
    to_page()
    picture("verse-list")
    scroll()
    picture("verse-list-2")
    leave_page()
    at("Settings")
    scroll_and_tap("Mushaf Settings")
    tap("Mushaf", last=True)


def verse():
    to_page()
    hold(540, 1000)
    picture("verse-sheet")
    for name in ("Tafseer", "Word Study", "Share") if group != "light" else ("Repeat", "Highlight", "Add Note", "Translation", "Tafseer", "Theme", "Word by Word", "Word Study",
                 "Shared Phrases", "Copy", "Share"):
        to_page()
        hold(540, 1000)
        tap(name)
        hide_keyboard()
        time.sleep(2)
        picture("verse-" + name.lower().replace(" ", "-"))
    leave_page()


def welcome():
    # The old app's card zooms in, and with the animations off it never comes.
    shell("settings put global animator_duration_scale 1")
    shell(f"pm clear {PACKAGE}")
    start()
    time.sleep(35)
    picture("welcome")
    if not tap("Next", seconds=5):
        tap_at(540, 1700)
    picture("welcome-2")
    if not tap("Skip", seconds=5):
        tap_at(900, 670)
    picture("home-new-user")


LIGHT = (
    home, surahs, reciter, surah_menu, browse, search, collection, settings, adhkar, player, mushaf, turned, fonts, verse_list, verse,
)
MAIN = (home, surahs, reciter, search, collection, settings, adhkar, player, mushaf, verse)


# ── The run ──────────────────────────────────────────────────────────────────────────────────────


current = ""


def take(name, screens, prepare=""):
    """All screens in one look, which the shell command [prepare] sets. A screen that goes wrong costs only
    itself; when the emulator hangs, as it can after a change of the screen size, it is started again once."""
    global group, current
    group = name
    if prepare:
        shell(prepare)
    has_restarted = False
    remaining = [s for s in screens if name in only or f"{name}-{s.__name__}" in only]
    while remaining:
        screen = remaining.pop(0)
        current, begun = screen.__name__, time.monotonic()
        try:
            screen()
            problem = ""
        except (walk.Failed, subprocess.TimeoutExpired, IndexError, AttributeError) as found:
            problem = str(found)
        if not walk.answers():
            missed.append(f"{app} {name} {current}: the emulator hangs")
            if has_restarted or not walk.start_emulator_again():
                print(f"::error::{missed[-1]}", flush=True)
                gave_up.append(missed[-1])
                return
            has_restarted = True
            walk.adb("root")
            walk.adb("wait-for-device")
            calm_phone()
            set_up_run()
            record_log()
            if prepare:
                shell(prepare)
            remaining.insert(0, screen)
        elif problem:
            missed.append(f"{app} {name} {current}: {problem}")
            print(f"::warning::{missed[-1]}", flush=True)
        else:
            print(f"ok      {app} {name} {current} ({time.monotonic() - begun:.0f} s)", flush=True)


def set_up_run():
    for word in only:
        if SETTINGS.get(word):
            shell(SETTINGS[word])


def wants(name):
    return any(entry.split("-")[0] == name for entry in only)


def appearance(name):
    at("Settings")
    tap(name)


def pictures():
    global is_tablet
    calm_phone()
    appearance("Light")
    lab.walk.back()
    take("light", LIGHT)
    if wants("dark"):
        appearance("Dark")
        take("dark", MAIN)
        appearance("Light")
    if wants("large"):
        take("large", MAIN, "settings put system font_scale 2.0")
        shell("settings put system font_scale 1.0")
    # 360 dp, where the old app draws nearly at plain size.
    if wants("narrow"):
        take("narrow", MAIN, "wm density 480")
        shell("wm density reset")
    # 1280 x 800 dp and turned. Few pixels: at the size of a real tablet the emulator stopped answering.
    for name, size in (("tablet", "1920x1200"), ("portrait", "1200x1920")):
        if wants(name):
            is_tablet = True
            take(name, (*MAIN[:3], browse, *MAIN[3:]), f"wm size {size}; wm density 240")
            is_tablet = False
            shell("wm size reset; wm density reset")
    if wants("arabic"):
        at("Settings")
        scroll_and_tap("Language")
        tap("العربية")
        tap("RESTART", "Restart", seconds=4)
        time.sleep(8)
        take("arabic", MAIN)
    if wants("new"):
        take("new", (welcome,))


def main():
    global app, root, only
    if len(sys.argv) < 5:
        print(__doc__, file=sys.stderr)
        return 1
    old, new, root, data = sys.argv[1], sys.argv[2], Path(sys.argv[3]), sys.argv[4]
    only = sys.argv[5:] or USUAL
    walk.out, walk.files = root, "step"
    for name in ("rn", "new"):
        (root / name).mkdir(parents=True, exist_ok=True)
    walk.adb("root")
    walk.adb("wait-for-device")
    subprocess.run(["adb", "push", data, "/data/local/tmp/rn.tar"], capture_output=True, timeout=300, check=False)

    set_up_run()
    lab.install(old, "-r", "-g")
    start()
    time.sleep(20)
    lab.restore_data("rn")
    if "new-only" not in only:
        record_log()
        pictures()

    # The native app takes over what the old one had at the start.
    lab.restore_data("rn")
    lab.install(new, "-r", "-g")
    app = "new"
    record_log()
    start()
    time.sleep(60)
    if look("Skip"):
        tap("Skip")
    pictures()

    (root / "missed.txt").write_text("\n".join(missed), encoding="utf-8")
    print(f"{len(missed)} steps found nothing to tap")
    log = Path(os.environ.get("RUNNER_TEMP", ""), "emulator.log")
    if log.is_file():
        shutil.copy(log, root / "emulator.log")
    # Pages are missing: that must not look like a success.
    return 1 if gave_up else 0


if __name__ == "__main__":
    sys.exit(main())
