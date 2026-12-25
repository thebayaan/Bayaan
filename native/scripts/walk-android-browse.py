#!/usr/bin/env python3
# @ai-generated
"""Walks through browsing, the collection, settings, links and the Back button.

What must last is checked again after a restart. Every flow removes what would disturb the next one.

Prerequisites: as for walk-android.py, but with an app that was never opened: the first flow looks at
the welcome cards.

Usage:
  ./scripts/walk-android-browse.py <output-dir> [flow ...]

Output: a screenshot and the element tree of every checked screen. Exits with 1 when a flow failed.
"""

import importlib.util
import re
import sys
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

spec = importlib.util.spec_from_file_location("walk", Path(__file__).with_name("walk-android.py"))
walk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(walk)

from_walk = (
    "Failed", "back", "elements", "expect", "find", "media", "open_link", "open_tab", "save",
    "shell", "shows", "tap", "type_text", "wait_for_media",
)
(Failed, back, elements, expect, find, media, open_link, open_tab, save,
 shell, shows, tap, type_text, wait_for_media) = (getattr(walk, name) for name in from_walk)
PACKAGE, ACTIVITY, PLAYING, PAUSED = walk.PACKAGE, walk.ACTIVITY, walk.PLAYING, walk.PAUSED

RECITER = "Mishary Alafasi"
RECITER_LINK = "bayaan://reciter/mishary-alafasi"
# A field has no other name while the cursor is in it.
ANY_FIELD = re.compile("")


# ── What walk-android.py does not have ───────────────────────────────────────────────────────────


def screen_size():
    size = re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1]
    return int(size[0]), int(size[1])


def scroll(down=True):
    width, height = screen_size()
    low, high = int(height * 0.68), int(height * 0.32)
    start, end = (low, high) if down else (high, low)
    shell(f"input swipe {width // 2} {start} {width // 2} {end} 400")
    time.sleep(1.2)


def is_reachable(element):
    """Not under the tab bar, which lies over the lists."""
    return element.center[1] < screen_size()[1] * 0.84


def scroll_to(wanted, tries=8):
    """Scrolls down until something that says `wanted` can be tapped."""
    for _ in range(tries):
        seen = elements()
        # A sheet lies over the tab bar.
        is_sheet = any(element.says("Close sheet") for element in seen)
        for element in seen:
            if element.says(wanted) and (is_sheet or is_reachable(element)):
                return element
        scroll()
    label = wanted.pattern if isinstance(wanted, re.Pattern) else wanted
    raise Failed(f"nothing in the list says '{label}'")


def tap_at(element):
    shell("input tap {} {}".format(*element.center))
    time.sleep(1.5)


def wait_gone(wanted, seconds=15):
    end = time.monotonic() + seconds
    while shows(wanted):
        label = wanted.pattern if isinstance(wanted, re.Pattern) else wanted
        expect(time.monotonic() < end, f"'{label}' is still on the screen")
        time.sleep(1)


def is_on(label):
    """Whether the row, switch or choice around the text `label` is selected or switched on."""
    try:
        root = ElementTree.fromstring(walk.read_tree())
    except ElementTree.ParseError:
        return False

    def on(node):
        return node.get("selected") == "true" or node.get("checked") == "true"

    def search(node, inherited):
        state = inherited or on(node)
        if label in (node.get("text"), node.get("content-desc")):
            return state or any(on(child) for child in node.iter("node"))
        return any(search(child, state) for child in node.findall("node"))

    return any(search(child, False) for child in root.findall("node"))


def expect_on(label, wanted=True, seconds=10):
    end = time.monotonic() + seconds
    while is_on(label) != wanted:
        expect(time.monotonic() < end, f"'{label}' is {'off' if wanted else 'on'}")
        time.sleep(1)


def restart():
    shell(f"am force-stop {PACKAGE}")
    shell(f"am start -W -n {ACTIVITY}")
    time.sleep(4)


def in_front():
    """Whether the app is what the person looks at."""
    dump = shell("dumpsys activity activities")
    resumed = re.search(r"(?:topResumedActivity|mResumedActivity|ResumedActivity)[=:] ?(.*)", dump)
    return bool(resumed) and PACKAGE in resumed.group(1)


def clear_field(length=40):
    shell("input keyevent KEYCODE_MOVE_END")
    shell("input keyevent " + " ".join(["KEYCODE_DEL"] * length))
    time.sleep(1)


def open_verse_sheet():
    """Holds a finger on page 3. After a cold start the page takes a moment before it answers."""
    open_link("bayaan://mushaf?page=3")
    find(re.compile(r"^Page 3\b"), seconds=40)
    for _ in range(3):
        time.sleep(2)
        shell("input swipe 540 1000 540 1000 900")
        time.sleep(2)
        if shows("Play from Here"):
            return
    raise Failed("holding a finger on a verse opens nothing")


def surah_options(name):
    """Opens the menu of a surah in the list of the reciter's page."""
    row = scroll_to(re.compile(rf"^Surah {re.escape(name)},"))
    buttons = [e for e in elements() if e.says("More options") and abs(e.center[1] - row.center[1]) < 90]
    expect(buttons, f"{name} has no 'More options'")
    tap_at(buttons[0])
    find("Play Now")


def open_section(name):
    open_tab("Collection")
    tap_at(scroll_to(name))


def order_of(names):
    """The names from top to bottom, as they stand on the screen."""
    places = {}
    for element in elements():
        for name in names:
            if name not in places and element.says(re.compile(rf"^\d+\. {re.escape(name)}$")):
                places[name] = element.center[1]
    return sorted(places, key=places.get)


# ── Flows ────────────────────────────────────────────────────────────────────────────────────────


def whats_new():
    """The welcome cards come once, can be skipped, and open again from the settings."""
    shell(f"am start -W -n {ACTIVITY}")
    # The first start unpacks the databases.
    find("Welcome to Bayaan", seconds=90)
    save("welcome")
    tap("Next")
    wait_gone("Welcome to Bayaan")
    save("welcome-second-card")
    tap("Skip")
    find("Home")
    restart()
    find("Home", seconds=40)
    time.sleep(4)
    expect(not shows("Skip"), "the welcome cards came back after a restart")

    open_tab("Settings")
    tap_at(scroll_to("What's New"))
    find(re.compile(r"^Version [\d.]+ · "))
    save("whats-new-page")
    replay = [e for e in elements() if e.description == "What's New"]
    expect(replay, "the page has no button for the cards")
    tap_at(replay[0])
    find("Skip")
    save("welcome-again")
    tap("Skip")
    find(re.compile(r"^Version [\d.]+ · "))


def search_and_recents():
    """English, Arabic and a reciter's name find something; what was opened is remembered until cleared.

    `adb` types only Latin letters: "hgvplk" are the keys of the Arabic word for "the Merciful".
    """
    open_tab("Search")
    for typed, wanted in (
        ("kahf", re.compile("^Surah Al-Kahf,")),
        ("husary", re.compile("Hussary")),
        ("hgvplk", re.compile("^Surah Ar-Rahman,")),
    ):
        tap(ANY_FIELD, kind="EditText")
        clear_field(10)
        type_text(typed)
        # The field itself says what was typed.
        end = time.monotonic() + 40
        while not any(e.says(wanted) and "EditText" not in e.kind for e in elements()):
            expect(time.monotonic() < end, f"'{typed}' does not find {wanted.pattern}")
            time.sleep(1)
        save(f"search-{typed}")
    tap(re.compile("^Surah Ar-Rahman,"))
    find(re.compile(r"^Page 53\d\b"))

    def open_recents():
        open_tab("Search")
        if shows("Cancel"):
            tap("Cancel")
        tap(ANY_FIELD, kind="EditText")

    open_recents()
    find(re.compile("^Surah Ar-Rahman,"))
    save("recents")
    restart()
    open_recents()
    find(re.compile("^Surah Ar-Rahman,"))
    tap("Clear")
    find("No recent searches")
    save("recents-cleared")
    restart()
    open_recents()
    find("No recent searches")
    back()


def playlist():
    """A playlist is renamed, its surahs are moved and removed, and it is deleted."""
    names = ["Al-Fatihah", "Al-Baqarah", "Ali 'Imran"]
    open_tab("Collection")
    tap("Add to Collection")
    tap("Create New Playlist")
    tap("Playlist Name")
    type_text("First name")
    tap("Save")
    for name in names:
        open_link(RECITER_LINK)
        surah_options(name)
        tap("Add to Collection")
        tap(re.compile("^First name"))

    def open_playlist(title):
        open_section("Playlists")
        tap(title)
        find(re.compile(r"^\d+ surahs?$"))

    open_playlist("First name")
    save("playlist-three")
    # What was added last stands first.
    names.reverse()
    expect(order_of(names) == names, f"the order is {order_of(names)}")

    tap("More options for First name")
    tap("Edit Playlist")
    tap("First name", kind="EditText")
    clear_field()
    type_text("Second name")
    save("playlist-edit")
    tap("Save")
    find("More options for Second name")

    # The last row goes to the top by the handle at its start.
    rows = {name: find(f"More options for {name}").center[1] for name in names}
    handle = int(screen_size()[0] * 0.083)
    step = rows[names[1]] - rows[names[0]]
    shell(f"input swipe {handle} {rows[names[2]]} {handle} {rows[names[0]] - step // 2} 1500")
    time.sleep(2)
    moved = [names[2], names[0], names[1]]
    save("playlist-moved")
    expect(order_of(names) == moved, f"after the move the order is {order_of(names)}")

    tap(f"More options for {names[0]}")
    tap_at(scroll_to("Remove from Playlist"))
    wait_gone(f"More options for {names[0]}")
    restart()
    open_playlist("Second name")
    save("playlist-after-restart")
    expect(order_of(names) == [names[2], names[1]], f"after the restart: {order_of(names)}")

    tap("More options for Second name")
    tap("Delete Playlist")
    save("playlist-delete")
    tap("Delete")
    open_section("Playlists")
    find("No playlists yet")


def favourite_and_loved():
    """A favourite reciter and a loved surah are in the collection until they are taken out."""
    open_link(RECITER_LINK)
    tap("Favorite")
    find("Favorited")
    surah_options("Al-Fatihah")
    tap("Add to Loved")
    restart()
    open_section("Reciters")
    find(re.compile(rf"^{RECITER}"))
    save("favourite")
    open_section("Loved")
    find("More options for Al-Fatihah")
    save("loved")

    tap("More options for Al-Fatihah")
    tap("Remove from Loved")
    find("No loved surahs yet")
    open_link(RECITER_LINK)
    tap("Favorited")
    find("Favorite")
    open_section("Reciters")
    find("No favorite reciters yet")
    save("no-favourite")


def system_playlist():
    """A playlist of the app opens from the search page and plays."""
    open_tab("Search")
    tap("Juz Amma")
    find("Play")
    save("system-playlist")
    tap("Play")
    # The small player says "Pause" as soon as something is loaded.
    now = wait_for_media(PLAYING)
    save("system-playlist-playing")
    expect(now[2], "the player has no title")
    if shows("Close player"):
        tap("Close player")
    tap("Pause")
    wait_for_media(PAUSED)
    open_link("bayaan://home")
    find("Continue Listening")


def downloads():
    """A download survives a restart, can be removed alone, and "remove all" and "clear cache" do as they say."""

    def download(name):
        open_link(RECITER_LINK)
        tap("Desc")
        surah_options(name)
        tap("Download")
        open_section("Downloads")
        end = time.monotonic() + 60
        while not shows(RECITER):
            expect(time.monotonic() < end, f"{name} is not in the downloads")
            time.sleep(2)

    download("An-Nas")
    save("downloaded")
    restart()
    open_section("Downloads")
    tap(RECITER)
    tap("More options for An-Nas")
    tap("Remove Download")
    save("remove-download")
    tap("Remove")
    open_section("Downloads")
    find("No downloads yet")

    download("Al-Falaq")
    open_tab("Settings")
    tap_at(scroll_to("Storage"))
    find("Remove all downloads")
    save("storage")
    tap("Remove")
    find(re.compile("^Are you sure"))
    tap("Remove")
    find("All downloads have been removed.")
    save("storage-removed")
    tap_at(scroll_to("Clear"))
    find(re.compile("^This clears temporary files"))
    tap("Clear")
    find("Cache has been cleared.")
    open_section("Downloads")
    find("No downloads yet")
    open_link("bayaan://home")
    find("Featured Reciters")
    expect(not shows("Continue Listening"), "Continue Listening is still there")
    save("home-after-clear")


def settings_kept():
    """What is chosen in the settings is still chosen after a restart."""
    analytics = "Share anonymous usage data"

    def open_setting(name):
        open_tab("Settings")
        tap_at(scroll_to(name))

    open_tab("Settings")
    tap("Dark")
    scroll_to(analytics)
    was_on = is_on(analytics)
    tap(analytics)
    expect_on(analytics, not was_on)
    save("settings-analytics")

    open_setting("Mushaf Settings")
    tap_at(scroll_to(re.compile("^Dark Navy$")))
    tap_at(scroll_to("Dark Sepia"))
    save("settings-theme")

    open_setting("Default Reciter")
    tap(re.compile("^Search reciters"), kind="EditText")
    type_text("husary")
    found = [e for e in elements() if e.says(re.compile("Hussary"))]
    expect(found, "the default reciter's search does not find 'husary'")
    reciter = found[0]
    name = reciter.text or reciter.description
    save("settings-default-reciter")
    tap_at(reciter)

    open_setting("Reciter Choice")
    tap("Ask Every Time")
    tap("Random Reciter")
    save("settings-reciter-choice")
    open_setting("Language")
    tap("العربية")
    find("الإعدادات", seconds=30)

    restart()
    open_link("bayaan://settings")
    find("الإعدادات", seconds=30)
    save("settings-arabic-after-restart")
    tap("اللغة")
    tap("English")
    find("Settings", seconds=30)

    lost = []

    def check(what, holds):
        if not holds:
            lost.append(what)

    open_tab("Settings")
    check("dark mode", is_on("Dark"))
    scroll_to(analytics)
    check("the choice about usage data", is_on(analytics) != was_on)
    open_setting("Mushaf Settings")
    time.sleep(2)
    for _ in range(4):
        if shows("Dark Sepia"):
            break
        scroll()
    check("the reading theme", shows("Dark Sepia"))
    save("settings-theme-after-restart")
    open_setting("Default Reciter")
    time.sleep(2)
    check(f"the default reciter {name}", shows(name))
    save("settings-default-reciter-after-restart")
    open_setting("Reciter Choice")
    time.sleep(2)
    check("the random reciter", is_on("Random Reciter"))
    save("settings-reciter-choice-after-restart")

    # As it was, for the flows after this one.
    if shows("Random Reciter"):
        tap("Ask Every Time")
    open_tab("Settings")
    tap("Light")
    expect(not lost, f"gone after a restart: {', '.join(lost)}")


def links():
    """A link opens its page while the app is closed, in the background, or on another tab."""
    kinds = (
        ("bayaan://mushaf?page=3", re.compile(r"^Page 3\b")),
        ("bayaan://quran/18", re.compile("^Al-Kahf$")),
        (RECITER_LINK, "Play all"),
        ("bayaan://collection/playlists", "Create New Playlist"),
        ("bayaan://collection/downloads", "No downloads yet"),
        ("bayaan://adhkar/morning-adhkar", re.compile("^Morning")),
        ("bayaan://adhkar", "Before Sleep"),
        # Without anything loaded there is no player to show.
        ("bayaan://player", re.compile("^(Home|Close player)$")),
    )
    wrong = []
    for link, wanted in kinds:
        for state in ("closed", "background", "settings"):
            if state == "closed":
                shell(f"am force-stop {PACKAGE}")
            elif state == "background":
                shell("input keyevent KEYCODE_HOME")
                time.sleep(1)
            else:
                open_tab("Settings")
            open_link(link)
            try:
                find(wanted, seconds=25)
            except Failed:
                wrong.append(f"{link} ({state})")
                save("FAILED-link")
    expect(not wrong, "; ".join(wrong))


def back_button():
    """From every depth, Back ends on Home and then leaves the app."""

    def to_verse_sheet():
        open_verse_sheet()

    def to_reciter_options():
        open_link(RECITER_LINK)
        tap("Asc")
        surah_options("Al-Fatihah")

    def to_storage():
        open_tab("Settings")
        tap_at(scroll_to("Storage"))
        find("Remove all downloads")

    def to_theme():
        open_tab("Settings")
        tap("Mushaf Settings")
        find("VIEW TYPE")

    def to_notes():
        open_section("Notes")
        find("Add Note")

    def to_system_playlist():
        open_tab("Search")
        tap("Juz Amma")
        find("Play")

    wrong = []
    for go in (to_verse_sheet, to_reciter_options, to_storage, to_theme, to_notes, to_system_playlist):
        shell(f"am force-stop {PACKAGE}")
        go()
        was_home = False
        for _ in range(7):
            was_home = in_front() and shows("Home") and is_on("Home") and shows("Featured Reciters")
            back()
            if not in_front():
                break
        place = go.__name__.removeprefix("to_")
        if in_front():
            wrong.append(f"{place}: seven times Back do not leave the app")
        elif not was_home:
            wrong.append(f"{place}: left the app without showing Home")
        if wrong and wrong[-1].startswith(place):
            save("FAILED-back")
        shell(f"am start -W -n {ACTIVITY}")
        time.sleep(2)
    expect(not wrong, "; ".join(wrong))


def changes_under_a_sheet():
    """Turning the phone or dark mode keeps an open sheet and what was typed into it."""
    try:
        open_verse_sheet()
        tap("Add Note")
        if shows("Write your note here..."):
            tap("Write your note here...")
        type_text("half a note")
        shell("settings put system accelerometer_rotation 0; settings put system user_rotation 1")
        time.sleep(4)
        save("note-turned")
        shell("settings put system user_rotation 0")
        time.sleep(4)
        find(re.compile("half a note"))
        shell("cmd uimode night yes")
        time.sleep(3)
        save("note-dark")
        find(re.compile("half a note"))
        shell("cmd uimode night no")
        time.sleep(3)
        find(re.compile("half a note"))
        back()

        open_tab("Collection")
        tap("Add to Collection")
        tap("Create New Playlist")
        tap("Playlist Name")
        type_text("half a name")
        shell("cmd uimode night yes")
        time.sleep(3)
        save("playlist-dark")
        find(re.compile("half a name"))
        tap("Cancel")
    finally:
        shell("settings put system user_rotation 0; cmd uimode night no")


FLOWS = [
    whats_new,
    search_and_recents,
    playlist,
    favourite_and_loved,
    system_playlist,
    downloads,
    settings_kept,
    links,
    back_button,
    changes_under_a_sheet,
]


def main():
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 1
    return walk.run(FLOWS, prefix="browse")


if __name__ == "__main__":
    sys.exit(main())
